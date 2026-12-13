//! Single-use account activation and email-confirmation tokens.
//!
//! A site manager never sees or chooses a resident's password. Creating an
//! account issues a random 256-bit token that is delivered to the person's own
//! email address; the person sets a password with it (`ACTIVATE`). A login
//! email change is applied only after the new address confirms it
//! (`EMAIL_CHANGE`). Only the SHA-256 digest of a token is stored, a newer token
//! of the same purpose voids the older ones, and every token expires.

use chrono::{DateTime, Duration, Utc};
use deadpool_postgres::{GenericClient, Pool};
use serde::Deserialize;

use crate::db::activation_repository::{self as repo, ActivationLookup};
use crate::db::Storage;
use crate::domain::kvkk::DeliveryChannel;
use crate::services::notification_service::Recipient;
use crate::state::AppState;

/// How long an activation or confirmation link stays valid.
pub const ACTIVATION_TTL_HOURS: i64 = 72;

// Bound concurrent recovery deliveries so a slow gateway cannot exhaust workers.
static RECOVERY_DELIVERY_SLOTS: tokio::sync::Semaphore = tokio::sync::Semaphore::const_new(8);
/// The one message for every unusable token, so a caller learns nothing about why.
pub const INVALID_TOKEN: &str =
    "This link is invalid or has expired. Ask your site manager for a new one.";

/// Why an activation operation was refused.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum ActivationError {
    /// Unknown, used, expired or wrong-purpose token, or an address taken meanwhile.
    #[error("{INVALID_TOKEN}")]
    InvalidToken,
    /// The chosen password breaks the password policy.
    #[error("{0}")]
    Password(String),
    /// The unit is not in the caller's site.
    #[error("Unit not found")]
    UnitNotFound,
    /// The person has no login account.
    #[error("This person has no login account.")]
    NoLoginAccount,
    /// The account already has a password (or a linked Google sign-in).
    #[error("This account is already active.")]
    AlreadyActive,
    /// Persistence failed; the message is logged, never shown.
    #[error("Activation storage error: {0}")]
    Storage(String),
}

fn storage(e: impl std::fmt::Display) -> ActivationError {
    ActivationError::Storage(e.to_string())
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ActivationPurpose {
    Activate,
    EmailChange,
    PasswordReset,
}

impl ActivationPurpose {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Activate => "ACTIVATE",
            Self::EmailChange => "EMAIL_CHANGE",
            Self::PasswordReset => "PASSWORD_RESET",
        }
    }
    #[cfg(test)]
    fn parse(value: &str) -> Option<Self> {
        match value {
            "ACTIVATE" => Some(Self::Activate),
            "EMAIL_CHANGE" => Some(Self::EmailChange),
            "PASSWORD_RESET" => Some(Self::PasswordReset),
            _ => None,
        }
    }
}

const ACCESS_GRANTED_SUBJECT: &str = "SitePulse'ta yeni göreviniz";
const ACCESS_GRANTED_BODY: &str = "Bir site yönetimi SitePulse hesabınıza yeni bir görev tanımladı. Mevcut şifrenizle giriş yapıp görevler arasında geçiş yapabilirsiniz.";

/// Subject, app path and opening line of the message that carries a link.
fn link_template(purpose: ActivationPurpose) -> (&'static str, &'static str, &'static str) {
    match purpose {
        ActivationPurpose::Activate => (
            "SitePulse hesabınızı etkinleştirin",
            "activate",
            "SitePulse hesabınız oluşturuldu. Şifrenizi belirlemek için bağlantıyı açın:",
        ),
        ActivationPurpose::PasswordReset => (
            "SitePulse şifre sıfırlama",
            "reset-password",
            "Şifrenizi sıfırlamak için bağlantıyı açın:",
        ),
        ActivationPurpose::EmailChange => (
            "SitePulse e-posta değişikliğini onaylayın",
            "confirm-email",
            "Giriş e-posta adresinizin bu adresle değiştirilmesi istendi. Onaylamak için bağlantıyı açın:",
        ),
    }
}

/// A token as handed to the delivery step. The plaintext never leaves the server
/// except inside the message sent to the person.
#[derive(Debug, Clone)]
pub struct IssuedToken {
    pub token: String,
    pub expires_at: DateTime<Utc>,
}

pub use crate::models::ActivationDelivery;

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ActivateAccountRequest {
    pub token: String,
    pub new_password: String,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ConfirmEmailRequest {
    pub token: String,
}

/// An in-memory token, used only when the service runs without PostgreSQL.
#[derive(Debug, Clone)]
pub struct MemoryActivation {
    pub user_id: String,
    pub purpose: ActivationPurpose,
    pub new_email: Option<String>,
    pub recovery_email: Option<String>,
    pub expires_at: DateTime<Utc>,
    pub used: bool,
}

pub(crate) fn new_token() -> String {
    use rand::RngExt;
    let mut bytes = [0u8; 32];
    rand::rng().fill(&mut bytes[..]);
    hex::encode(bytes)
}

pub(crate) fn prepare_issued_token() -> (IssuedToken, String) {
    let token = new_token();
    let expires_at = Utc::now() + Duration::hours(ACTIVATION_TTL_HOURS);
    let digest = crate::auth::token_digest(&token);
    (IssuedToken { token, expires_at }, digest)
}

/// Issue a token inside the caller's transaction, voiding older unused tokens of the same purpose.
///
/// # Errors
/// [`ActivationError::Storage`] when the token cannot be stored.
pub async fn issue_in<C: GenericClient + Sync>(
    client: &C,
    user_id: i64,
    site_id: Option<i64>,
    purpose: ActivationPurpose,
    new_email: Option<&str>,
) -> Result<IssuedToken, ActivationError> {
    let (issued, digest) = prepare_issued_token();
    repo::tx_store_activation_token(
        client,
        user_id,
        site_id,
        purpose.as_str(),
        new_email,
        &digest,
        issued.expires_at,
    )
    .await
    .map_err(storage)?;
    Ok(issued)
}

/// Issue a token in the in-memory store.
pub fn issue_in_memory(
    inner: &mut crate::state::AppStateInner,
    user_id: &str,
    purpose: ActivationPurpose,
    new_email: Option<&str>,
) -> IssuedToken {
    let token = new_token();
    let expires_at = Utc::now() + Duration::hours(ACTIVATION_TTL_HOURS);
    for existing in inner.account_activations.values_mut() {
        if existing.user_id == user_id && existing.purpose == purpose {
            existing.used = true;
        }
    }
    let recovery_email = if purpose == ActivationPurpose::PasswordReset {
        inner
            .users
            .iter()
            .find(|u| u.id == user_id)
            .map(|u| u.email.clone())
    } else {
        None
    };
    inner.account_activations.insert(
        crate::auth::token_digest(&token),
        MemoryActivation {
            user_id: user_id.to_string(),
            purpose,
            new_email: new_email.map(str::to_string),
            recovery_email,
            expires_at,
            used: false,
        },
    );
    IssuedToken { token, expires_at }
}

/// A login account a token is issued for.
struct ActivationTarget {
    user_id: String,
    name: String,
    email: String,
    issued: IssuedToken,
}

pub struct AccountActivationService {
    state: AppState,
    store: Storage,
}

impl AccountActivationService {
    pub fn new(state: AppState) -> Self {
        let store = Storage::from_pool(state.db_pool());
        Self { state, store }
    }

    /// Send the link to the person's own address. Delivery failure is reported,
    /// not hidden; the token stays valid so the manager can resend.
    pub async fn deliver(
        &self,
        reference: &str,
        name: &str,
        email: &str,
        purpose: ActivationPurpose,
        issued: &IssuedToken,
    ) -> ActivationDelivery {
        if email.trim().is_empty() {
            return ActivationDelivery::no_email();
        }
        let (subject, path, intro) = link_template(purpose);
        let body = format!(
            "{}\n{}\n\nBağlantı {} tarihine kadar geçerlidir ve bir kez kullanılabilir.",
            intro,
            self.state.settings.app_link_with_token(path, &issued.token),
            issued.expires_at.format("%d.%m.%Y %H:%M UTC")
        );
        let recipient = Recipient {
            reference: reference.to_string(),
            name: name.to_string(),
            email: Some(email.to_string()),
            phone: None,
            has_app: false,
        };
        let status = match crate::services::notification_service::deliver_with_settings(
            self.state.settings.clone(),
            DeliveryChannel::Email,
            recipient,
            subject.to_string(),
            body,
        )
        .await
        {
            Ok(_) => "SENT",
            Err(e) => {
                tracing::warn!(recipient = %reference, error = %e, "Activation link could not be delivered");
                "DELIVERY_FAILED"
            }
        };
        ActivationDelivery {
            status: status.to_string(),
            expires_at: Some(issued.expires_at),
        }
    }

    /// Tell an existing account that a site gave it another role. Returns the
    /// delivery status, `SENT` or `DELIVERY_FAILED`.
    pub async fn notify_access_granted(&self, reference: &str, name: &str, email: &str) -> String {
        let recipient = Recipient {
            reference: reference.to_string(),
            name: name.to_string(),
            email: Some(email.to_string()),
            phone: None,
            has_app: false,
        };
        match crate::services::notification_service::deliver_with_settings(
            self.state.settings.clone(),
            DeliveryChannel::Email,
            recipient,
            ACCESS_GRANTED_SUBJECT.to_string(),
            ACCESS_GRANTED_BODY.to_string(),
        )
        .await
        {
            Ok(_) => "SENT".to_string(),
            Err(e) => {
                tracing::warn!(recipient = %reference, error = %e, "Access notice could not be delivered");
                "DELIVERY_FAILED".to_string()
            }
        }
    }

    /// Tell the previous address that the login email is being changed.
    pub async fn notify_previous_email(&self, reference: &str, name: &str, previous_email: &str) {
        if previous_email.trim().is_empty() {
            return;
        }
        let recipient = Recipient {
            reference: reference.to_string(),
            name: name.to_string(),
            email: Some(previous_email.to_string()),
            phone: None,
            has_app: false,
        };
        let body = "Site yöneticiniz giriş e-posta adresinizin değiştirilmesini istedi. Değişiklik, yeni adres onaylandığında geçerli olur. Bu isteği siz yapmadıysanız site yönetiminize başvurun.";
        if let Err(e) = crate::services::notification_service::deliver_with_settings(
            self.state.settings.clone(),
            DeliveryChannel::Email,
            recipient,
            "SitePulse e-posta değişikliği isteği".to_string(),
            body.to_string(),
        )
        .await
        {
            tracing::warn!(recipient = %reference, error = %e, "Email change notice could not be delivered");
        }
    }

    /// Issue and send a fresh activation link to a unit's owner (or tenant).
    /// Only an account that has never set a password can be activated this way.
    ///
    /// # Errors
    /// Unknown unit, no login account, an already active account, or storage failure.
    pub async fn resend_for_unit(
        &self,
        site_id: &str,
        unit_id: &str,
        tenant: bool,
    ) -> Result<ActivationDelivery, ActivationError> {
        let site = crate::db::parse_id_to_i64(site_id).ok_or(ActivationError::UnitNotFound)?;
        let unit = crate::db::parse_id_to_i64(unit_id).ok_or(ActivationError::UnitNotFound)?;
        let target = match &self.store {
            Storage::Postgres(pool) => Self::resend_target_in_db(pool, site, unit, tenant).await?,
            Storage::Memory => self.resend_target_in_memory(site_id, unit, tenant).await?,
        };
        Ok(self
            .deliver(
                &format!("user-{}", target.user_id),
                &target.name,
                &target.email,
                ActivationPurpose::Activate,
                &target.issued,
            )
            .await)
    }

    async fn resend_target_in_db(
        pool: &Pool,
        site: i64,
        unit: i64,
        tenant: bool,
    ) -> Result<ActivationTarget, ActivationError> {
        let (issued, digest) = prepare_issued_token();
        match repo::issue_unit_activation_in_db(
            pool,
            site,
            unit,
            tenant,
            &digest,
            issued.expires_at,
        )
        .await
        .map_err(storage)?
        {
            ActivationLookup::Ok {
                user_id,
                name,
                email,
            } => Ok(ActivationTarget {
                user_id: user_id.to_string(),
                name,
                email,
                issued,
            }),
            ActivationLookup::UnitNotFound => Err(ActivationError::UnitNotFound),
            ActivationLookup::NoLoginAccount => Err(ActivationError::NoLoginAccount),
            ActivationLookup::AlreadyActive => Err(ActivationError::AlreadyActive),
        }
    }

    async fn resend_target_in_memory(
        &self,
        site_id: &str,
        unit: i64,
        tenant: bool,
    ) -> Result<ActivationTarget, ActivationError> {
        let mut inner = self.state.inner.write().await;
        let target = inner
            .units
            .iter()
            .find(|u| {
                crate::db::parse_id_to_i64(&u.id) == Some(unit)
                    && crate::auth::same_id(&u.site_id, site_id)
            })
            .ok_or(ActivationError::UnitNotFound)?;
        let user_id = if tenant {
            target.tenant_user_id.clone()
        } else {
            target.owner_user_id.clone()
        }
        .ok_or(ActivationError::NoLoginAccount)?;
        let user = inner
            .users
            .iter()
            .find(|u| u.id == user_id)
            .cloned()
            .ok_or(ActivationError::NoLoginAccount)?;
        if user.password_hash.is_some() || user.google_sub.is_some() {
            return Err(ActivationError::AlreadyActive);
        }
        let issued = issue_in_memory(&mut inner, &user.id, ActivationPurpose::Activate, None);
        Ok(ActivationTarget {
            user_id: user.id,
            name: user.full_name,
            email: user.email,
            issued,
        })
    }

    /// Issue a recovery link without revealing whether an account exists.
    pub async fn request_password_reset(&self, email: &str) -> Result<(), ActivationError> {
        let email = crate::domain::email::NormalizedEmail::normalize(email);
        if email.is_empty() || email.len() > 320 {
            return Ok(());
        }
        let target = match &self.store {
            Storage::Postgres(pool) => {
                let (mut issued, digest) = prepare_issued_token();
                issued.expires_at = Utc::now() + Duration::hours(1);
                repo::issue_password_reset(pool, &email, &digest, issued.expires_at)
                    .await
                    .map_err(storage)?
                    .map(|(id, name, email)| (id.to_string(), name, email, issued))
            }
            Storage::Memory => {
                let mut inner = self.state.inner.write().await;
                let user = inner
                    .users
                    .iter()
                    .find(|u| {
                        crate::domain::email::same_email(&u.email, &email)
                            && (u.password_hash.is_some() || u.google_sub.is_none())
                    })
                    .cloned();
                user.and_then(|u| {
                    if inner.account_activations.values().any(|entry| {
                        entry.user_id == u.id
                            && entry.purpose == ActivationPurpose::PasswordReset
                            && entry.expires_at > Utc::now() + Duration::minutes(59)
                    }) {
                        return None;
                    }
                    let mut issued =
                        issue_in_memory(&mut inner, &u.id, ActivationPurpose::PasswordReset, None);
                    issued.expires_at = Utc::now() + Duration::hours(1);
                    if let Some(entry) = inner
                        .account_activations
                        .get_mut(&crate::auth::token_digest(&issued.token))
                    {
                        entry.expires_at = issued.expires_at;
                    }
                    Some((u.id, u.full_name, u.email, issued))
                })
            }
        };
        if let Some((id, name, email, issued)) = target {
            let _permit = RECOVERY_DELIVERY_SLOTS.acquire().await.map_err(storage)?;
            AccountActivationService::new(self.state.clone())
                .deliver(
                    &id,
                    &name,
                    &email,
                    ActivationPurpose::PasswordReset,
                    &issued,
                )
                .await;
        }
        Ok(())
    }

    /// Consume a recovery token and revoke the account's sessions.
    pub async fn reset_password(
        &self,
        request: ActivateAccountRequest,
    ) -> Result<(), ActivationError> {
        crate::auth::validate_password_for_account(&request.new_password, "", "")
            .map_err(ActivationError::Password)?;
        let hash = crate::auth::hash_password_async(request.new_password.clone())
            .await
            .map_err(storage)?;
        let digest = crate::auth::token_digest(request.token.trim());
        let user_id = match &self.store {
            Storage::Postgres(pool) => {
                match repo::reset_password_in_db(pool, &digest, &hash, &request.new_password)
                    .await
                    .map_err(storage)?
                {
                    repo::PasswordResetResult::InvalidToken => {
                        return Err(ActivationError::InvalidToken)
                    }
                    repo::PasswordResetResult::PasswordRejected(message) => {
                        return Err(ActivationError::Password(message))
                    }
                    repo::PasswordResetResult::Reset(id) => id.to_string(),
                }
            }
            Storage::Memory => {
                let mut inner = self.state.inner.write().await;
                let valid = inner.account_activations.get(&digest).is_some_and(|entry| {
                    entry.purpose == ActivationPurpose::PasswordReset
                        && !entry.used
                        && entry.expires_at > Utc::now()
                        && entry.recovery_email.as_ref().is_some_and(|email| {
                            inner.users.iter().any(|u| {
                                u.id == entry.user_id
                                    && crate::domain::email::same_email(&u.email, email)
                                    && (u.password_hash.is_some() || u.google_sub.is_none())
                            })
                        })
                });
                if !valid {
                    return Err(ActivationError::InvalidToken);
                }
                let email = inner
                    .account_activations
                    .get(&digest)
                    .and_then(|entry| inner.users.iter().find(|u| u.id == entry.user_id))
                    .map(|u| u.email.clone())
                    .ok_or(ActivationError::InvalidToken)?;
                crate::auth::validate_password_for_account(&request.new_password, &email, "")
                    .map_err(ActivationError::Password)?;
                let (id, _) =
                    Self::consume_in_memory(&mut inner, &digest, ActivationPurpose::PasswordReset)?;
                Self::apply_password(&mut inner, &id, hash.clone());
                id
            }
        };
        if matches!(self.store, Storage::Postgres(_)) {
            let mut inner = self.state.inner.write().await;
            Self::apply_password(&mut inner, &user_id, hash);
        } else {
            crate::security::revoke(&self.state, &user_id, None)
                .await
                .map_err(storage)?;
        }
        Ok(())
    }

    /// Set the first password of an account with an activation token.
    ///
    /// # Errors
    /// [`ActivationError::InvalidToken`] for any unusable token, or a password policy refusal.
    pub async fn activate(&self, request: ActivateAccountRequest) -> Result<(), ActivationError> {
        crate::auth::validate_password_for_account(&request.new_password, "", "")
            .map_err(ActivationError::Password)?;
        let hash = crate::auth::hash_password_async(request.new_password.clone())
            .await
            .map_err(storage)?;
        let digest = crate::auth::token_digest(request.token.trim());
        let mut inner = match &self.store {
            Storage::Postgres(pool) => {
                let Some(user_id) = repo::activate_account_in_db(pool, &digest, &hash)
                    .await
                    .map_err(storage)?
                else {
                    return Err(ActivationError::InvalidToken);
                };
                let mut inner = self.state.inner.write().await;
                Self::apply_password(&mut inner, &user_id.to_string(), hash);
                tracing::info!(user_id = %user_id, "Account activated");
                return Ok(());
            }
            Storage::Memory => self.state.inner.write().await,
        };
        let eligible = inner.account_activations.get(&digest).is_some_and(|entry| {
            inner.users.iter().any(|user| {
                user.id == entry.user_id
                    && user.password_hash.is_none()
                    && user.google_sub.is_none()
            })
        });
        if !eligible {
            return Err(ActivationError::InvalidToken);
        }
        let (user_id, _) =
            Self::consume_in_memory(&mut inner, &digest, ActivationPurpose::Activate)?;
        Self::apply_password(&mut inner, &user_id, hash);
        tracing::info!(user_id = %user_id, "Account activated");
        Ok(())
    }

    fn apply_password(inner: &mut crate::state::AppStateInner, user_id: &str, hash: String) {
        if let Some(user) = inner.users.iter_mut().find(|u| {
            u.id == user_id
                || crate::db::parse_id_to_i64(&u.id)
                    .is_some_and(|id| Some(id) == crate::db::parse_id_to_i64(user_id))
        }) {
            user.password_hash = Some(hash);
            user.must_change_password = false;
        }
    }

    /// Apply a pending login email change once the new address confirms it.
    ///
    /// # Errors
    /// [`ActivationError::InvalidToken`] for any unusable token or an address taken meanwhile.
    pub async fn confirm_email(&self, request: ConfirmEmailRequest) -> Result<(), ActivationError> {
        let digest = crate::auth::token_digest(request.token.trim());
        let (user_id, new_email) = match &self.store {
            Storage::Postgres(pool) => Self::confirm_email_in_db(pool, &digest).await?,
            Storage::Memory => {
                let mut inner = self.state.inner.write().await;
                let (id, email) =
                    Self::consume_in_memory(&mut inner, &digest, ActivationPurpose::EmailChange)?;
                let email = email.ok_or(ActivationError::InvalidToken)?;
                if inner
                    .users
                    .iter()
                    .any(|u| u.id != id && crate::domain::email::same_email(&u.email, &email))
                {
                    return Err(ActivationError::InvalidToken);
                }
                for entry in inner.account_activations.values_mut() {
                    if entry.user_id == id && entry.purpose == ActivationPurpose::PasswordReset {
                        entry.used = true;
                    }
                }
                if let Some(user) = inner.users.iter_mut().find(|u| u.id == id) {
                    user.email = email;
                }
                tracing::info!(user_id = %id, "Login email change confirmed");
                return Ok(());
            }
        };
        let mut inner = self.state.inner.write().await;
        if let Some(user) = inner
            .users
            .iter_mut()
            .find(|u| crate::db::parse_id_to_i64(&u.id) == crate::db::parse_id_to_i64(&user_id))
        {
            user.email = new_email;
        }
        tracing::info!(user_id = %user_id, "Login email change confirmed");
        Ok(())
    }

    async fn confirm_email_in_db(
        pool: &Pool,
        digest: &str,
    ) -> Result<(String, String), ActivationError> {
        repo::confirm_email_change_in_db(pool, digest)
            .await
            .map_err(storage)?
            .ok_or(ActivationError::InvalidToken)
    }

    fn consume_in_memory(
        inner: &mut crate::state::AppStateInner,
        digest: &str,
        purpose: ActivationPurpose,
    ) -> Result<(String, Option<String>), ActivationError> {
        let entry = inner
            .account_activations
            .get_mut(digest)
            .filter(|a| !a.used && a.expires_at > Utc::now() && a.purpose == purpose)
            .ok_or(ActivationError::InvalidToken)?;
        entry.used = true;
        Ok((entry.user_id.clone(), entry.new_email.clone()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tokens_are_256_bit_hex_and_unique() {
        let a = new_token();
        let b = new_token();
        assert_eq!(a.len(), 64);
        assert!(a.chars().all(|c| c.is_ascii_hexdigit()));
        assert_ne!(a, b);
    }

    #[test]
    fn purpose_round_trips() {
        for purpose in [ActivationPurpose::Activate, ActivationPurpose::EmailChange] {
            assert_eq!(ActivationPurpose::parse(purpose.as_str()), Some(purpose));
        }
        assert_eq!(ActivationPurpose::parse("RESET"), None);
    }

    #[test]
    fn link_carries_the_token_under_the_public_url() {
        let settings = crate::state::AppSettings::from_env();
        let link = settings.app_link_with_token("activate", "abc");
        assert!(link.ends_with("/#/activate?token=abc"));
    }

    #[test]
    fn invalid_token_message_is_the_public_constant() {
        assert_eq!(ActivationError::InvalidToken.to_string(), INVALID_TOKEN);
    }
}
