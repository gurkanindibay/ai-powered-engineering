use std::sync::Mutex;
use std::time::{Duration, Instant};

use chrono::Utc;
use jsonwebtoken::{decode, decode_header, jwk::JwkSet, Algorithm, DecodingKey, Validation};
use serde::Deserialize;

use crate::auth;
use crate::models::{
    AuthProvider, AuthResponse, ChangePasswordRequest, GoogleLoginRequest, PasswordLoginRequest,
    Permission, RegisterUserRequest, Role, User, UserProfileResponse, UserSummary,
};
use crate::services::auth_store::AuthStore;
use crate::state::AppState;

/// Refusal of a password change whose current password does not match.
const WRONG_CURRENT_PASSWORD: &str = "Mevcut şifre yanlış.";
const INVALID_CREDENTIALS: &str = "Invalid email or password (kullanıcı adı veya şifre hatalı).";
const TEMPORARY_PASSWORD_EXPIRED: &str =
    "Geçici şifrenizin süresi doldu. Platform yöneticisinden yeni bir geçici şifre isteyin.";
const GOOGLE_JWKS_URL: &str = "https://www.googleapis.com/oauth2/v3/certs";
const GOOGLE_ISSUERS: [&str; 2] = ["accounts.google.com", "https://accounts.google.com"];

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum IdentityError {
    #[error("{0}")]
    Unauthorized(String),
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    InvalidInvitation(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Conflict(String),
    #[error("The unit has no active household; contact your site manager")]
    NoActiveHousehold,
    #[error("An account with this email address already exists")]
    AccountExists,
    #[error("{0}")]
    Forbidden(String),
    #[error("{0}")]
    Unavailable(String),
    #[error("{0}")]
    Internal(String),
}

type IdentityResult<T> = Result<T, IdentityError>;

pub struct AuthService {
    state: AppState,
}

/// Site and unit a unit-invite token grants.
struct InviteScope {
    site_id: String,
    unit_id: String,
}

impl AuthService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    async fn find_user_by_email(&self, email_norm: &str) -> IdentityResult<Option<User>> {
        crate::services::auth_store::auth_store(&self.state)
            .find_user_by_email(email_norm)
            .await
            .map_err(|_| IdentityError::Unavailable("Identity storage unavailable".to_string()))
    }

    /// Resolve a current unit from authoritative relationships.
    ///
    /// # Errors
    /// Propagates database failures instead of granting cached access.
    pub async fn resolve_unit_id(&self, user: &User) -> IdentityResult<Option<String>> {
        if !matches!(user.role, Role::HomeOwner | Role::HomeResident) {
            return Ok(None);
        }
        if self.state.db_pool().is_some() {
            let site =
                crate::db::require_id("site", &user.site_id).map_err(IdentityError::Invalid)?;
            if let Some(found) = crate::db::auth_repository::find_user_unit_id(
                self.state.db_pool(),
                site,
                user.person_id,
            )
            .await
            .map_err(IdentityError::Unavailable)?
            {
                return Ok(found);
            }
        }
        let inner = self.state.inner.read().await;
        let mut still_owing = None;
        for unit in inner
            .units
            .iter()
            .filter(|u| crate::authorization::same_site(&u.site_id, &user.site_id))
        {
            let current = unit.owner_user_id.as_deref() == Some(&user.id)
                || unit.tenant_user_id.as_deref() == Some(&user.id)
                || inner.unit_members.get(&unit.id).is_some_and(|members| {
                    members
                        .iter()
                        .any(|m| m.email.eq_ignore_ascii_case(&user.email))
                });
            if current {
                return Ok(Some(unit.id.clone()));
            }
            // A former resident whose charge is still open keeps the unit reachable.
            let owes = inner.dues.iter().any(|due| {
                crate::auth::same_id(&due.unit_id, &unit.id)
                    && due.liable_person_id == user.person_id
                    && due.status.is_collectable()
            });
            if owes && still_owing.is_none() {
                still_owing = Some(unit.id.clone());
            }
        }
        Ok(still_owing)
    }

    /// Users of a deleted or suspended site cannot sign in.
    async fn ensure_site_active(&self, user: &User) -> IdentityResult<()> {
        if user.role == Role::SaasAdmin || user.site_id.is_empty() {
            return Ok(());
        }
        if let Some(ref pool) = self.state.pool {
            if !crate::db::site_is_active(pool, &user.site_id)
                .await
                .map_err(|e| IdentityError::Unavailable(e.to_string()))?
            {
                return Err(IdentityError::Forbidden(
                    "This site is no longer active.".to_string(),
                ));
            }
        } else {
            let inner = self.state.inner.read().await;
            let active = inner
                .sites
                .iter()
                .any(|s| s.id == user.site_id && s.status == crate::models::SiteStatus::Active);
            if !active {
                return Err(IdentityError::Forbidden(
                    "This site is no longer active.".to_string(),
                ));
            }
        }
        Ok(())
    }

    async fn unit_is_historical(&self, user: &User, unit_id: Option<&str>) -> IdentityResult<bool> {
        let Some(id) = unit_id else {
            return Ok(false);
        };
        if self.state.db_pool().is_some() {
            let site =
                crate::db::require_id("site", &user.site_id).map_err(IdentityError::Invalid)?;
            let unit = crate::db::require_id("unit", id).map_err(IdentityError::Invalid)?;
            return crate::db::auth_repository::is_current_user_unit(
                self.state.db_pool(),
                site,
                user.person_id,
                unit,
            )
            .await
            .map(|current| current == Some(false))
            .map_err(IdentityError::Unavailable);
        }
        let inner = self.state.inner.read().await;
        let current = inner
            .units
            .iter()
            .find(|u| crate::auth::same_id(&u.id, id))
            .is_some_and(|unit| {
                crate::authorization::is_current_unit_holder_for(
                    &inner,
                    unit,
                    user.role,
                    &user.id,
                    &user.email,
                )
            });
        Ok(!current)
    }

    async fn auth_response(&self, user: &User) -> IdentityResult<AuthResponse> {
        // The response and the session describe the profile the session starts in.
        let primary = user;
        let user = &self.default_acting(primary).await?;
        let unit_id = match user.role {
            Role::HomeOwner | Role::HomeResident => self.resolve_unit_id(user).await?,
            _ => None,
        };
        let site_name = if user.site_id.is_empty() {
            None
        } else {
            let inner = self.state.inner.read().await;
            inner
                .sites
                .iter()
                .find(|s| crate::auth::same_id(&s.id, &user.site_id))
                .map(|s| s.name.clone())
        };
        let unit_is_historical = self.unit_is_historical(user, unit_id.as_deref()).await?;
        let credentials = crate::security::create(&self.state, primary, unit_id.as_deref())
            .await
            .map_err(|e| IdentityError::Unavailable(e.to_string()))?;
        let permissions = self.effective_permissions(user).await?;
        Ok(create_auth_response(
            user,
            site_name,
            unit_id.as_deref(),
            unit_is_historical,
            credentials,
            permissions,
        ))
    }

    /// Computes effective permissions for the acting profile.
    ///
    /// Returning an empty list when `limited_to_years` is `Some(_)` is deliberate:
    /// once a manager or auditor term ends (`ends_before <= today`), general
    /// role permissions are omitted so clients do not expose manager/auditor
    /// tabs, while `security::within_term` separately governs any retained
    /// fiscal-year or handover routes.
    async fn effective_permissions(&self, user: &User) -> IdentityResult<Vec<Permission>> {
        if !matches!(user.role, Role::SiteManager | Role::Auditor) || user.site_id.is_empty() {
            return Ok(Permission::permissions_for_role(user.role));
        }
        let terms = crate::services::management_term_service::terms_around(&self.state, user)
            .await
            .map_err(|e| IdentityError::Unavailable(e.to_string()))?;
        let limited = crate::services::management_term_service::limited_to_years(
            &self.state,
            &terms,
            &user.site_id,
            &user.id,
            user.role,
        )
        .await;
        if limited.is_some() {
            return Ok(Vec::new());
        }
        Ok(Permission::permissions_for_role(user.role))
    }

    async fn default_acting(&self, user: &User) -> IdentityResult<User> {
        use crate::services::profile_service as profiles;
        if user.role == Role::SaasAdmin {
            return Ok(user.clone());
        }
        let held = profiles::held_profiles(&self.state, user)
            .await
            .map_err(|e| IdentityError::Unavailable(e.to_string()))?;
        let profile = profiles::default_profile(user, &held)
            .ok_or_else(|| IdentityError::Forbidden(profiles::NO_ACCESS.to_string()))?;
        Ok(profiles::acting_as(user, profile))
    }

    /// Consumes a unit invite token: it must exist and be unexpired, and it is
    /// removed so that it cannot be replayed.
    async fn consume_invite_token(&self, raw_token: &str) -> IdentityResult<InviteScope> {
        let digest = auth::token_digest(raw_token);
        let token = digest.as_str();
        let mut inner = self.state.inner.write().await;
        let invite = inner
            .unit_invite_tokens
            .get(token)
            .cloned()
            .ok_or_else(|| {
                IdentityError::Invalid(
                    "Invitation token is invalid or has already been used.".to_string(),
                )
            })?;
        if invite.expires_at < Utc::now() {
            inner.unit_invite_tokens.remove(token);
            return Err(IdentityError::Invalid(
                "Invitation token has expired.".to_string(),
            ));
        }
        let site_id = inner
            .units
            .iter()
            .find(|u| auth::same_id(&u.id, &invite.unit_id))
            .map(|u| u.site_id.clone())
            .ok_or_else(|| {
                IdentityError::NotFound("The invited unit no longer exists.".to_string())
            })?;
        inner.unit_invite_tokens.remove(token);
        drop(inner);
        if let Some(ref pool) = self.state.pool {
            crate::db::delete_invitation_token(pool, token)
                .await
                .map_err(|e| IdentityError::Unavailable(e.to_string()))?;
        }
        Ok(InviteScope {
            site_id,
            unit_id: invite.unit_id,
        })
    }

    pub async fn authenticate_with_password(
        &self,
        request: PasswordLoginRequest,
    ) -> IdentityResult<AuthResponse> {
        if request.email.trim().is_empty() || request.password.is_empty() {
            return Err(IdentityError::Unauthorized(
                "Email and password are required.".to_string(),
            ));
        }
        let email_norm = crate::domain::email::NormalizedEmail::normalize(&request.email);
        let user = self
            .find_user_by_email(&email_norm)
            .await?
            .ok_or_else(|| IdentityError::Unauthorized(INVALID_CREDENTIALS.to_string()))?;

        let stored = user
            .password_hash
            .as_deref()
            .ok_or_else(|| IdentityError::Unauthorized(INVALID_CREDENTIALS.to_string()))?;
        // `auth::verify_password` returns `false` on malformed hashes (-> 401);
        // `Err` here signals a password worker pool failure rather than an external DB outage.
        if !auth::verify_password_async(request.password.clone(), stored.to_string())
            .await
            .map_err(IdentityError::Internal)?
        {
            return Err(IdentityError::Unauthorized(INVALID_CREDENTIALS.to_string()));
        }
        self.ensure_temporary_password_current(&user).await?;
        self.ensure_site_active(&user).await?;
        self.auth_response(&user).await
    }

    /// Refuses an expired temporary password. Call only after the password was
    /// verified, so the answer reveals nothing to anyone who does not know it.
    async fn ensure_temporary_password_current(&self, user: &User) -> IdentityResult<()> {
        if crate::security::temporary_password_expired(&self.state, user)
            .await
            .map_err(|e| IdentityError::Unavailable(e.to_string()))?
        {
            return Err(IdentityError::Unauthorized(
                TEMPORARY_PASSWORD_EXPIRED.to_string(),
            ));
        }
        Ok(())
    }

    /// Issues a session for a development quick-login user without checking a password.
    /// Exposed only through the `DevPublic`-gated `/api/v1/dev/login` route.
    pub async fn authenticate_dev_user(
        &self,
        email: &str,
    ) -> Result<AuthResponse, crate::error::AppError> {
        let email_norm = crate::domain::email::NormalizedEmail::normalize(email);
        if email_norm.is_empty() {
            return Err(crate::error::AppError::validation("Email is required."));
        }
        let user = self
            .find_user_by_email(&email_norm)
            .await
            .map_err(|e| crate::error::AppError::internal(e.to_string()))?
            .ok_or_else(|| crate::error::AppError::unauthorized(INVALID_CREDENTIALS))?;
        self.ensure_site_active(&user)
            .await
            .map_err(|e| crate::error::AppError::unauthorized(e.to_string()))?;
        self.auth_response(&user)
            .await
            .map_err(|e| crate::error::AppError::internal(e.to_string()))
    }

    /// Lists active users for the development quick-login panel on `/#/login`.
    pub async fn list_dev_users(
        &self,
    ) -> Result<Vec<crate::models::DevQuickUserItem>, crate::error::AppError> {
        match self.state.db_pool() {
            Some(pool) => crate::db::user_repository::list_dev_users(pool)
                .await
                .map_err(|e| crate::error::AppError::internal(e.to_string())),
            None => {
                let inner = self.state.inner.read().await;
                let now = self.state.now();
                let mut items: Vec<crate::models::DevQuickUserItem> = inner
                    .users
                    .iter()
                    .filter_map(|u| {
                        let site_name = if u.site_id.is_empty() {
                            String::new()
                        } else {
                            let site = inner.sites.iter().find(|s| s.id == u.site_id)?;
                            if site.status != crate::models::SiteStatus::Active {
                                return None;
                            }
                            let site_today = crate::domain::clock::local_date(&site.timezone, now);
                            if site.license_end_date < site_today {
                                return None;
                            }
                            site.name.clone()
                        };
                        Some(crate::models::DevQuickUserItem {
                            email: u.email.clone(),
                            full_name: u.full_name.clone(),
                            role: u.role.as_str().to_string(),
                            site_id: u.site_id.clone(),
                            site_name,
                        })
                    })
                    .collect();
                items.sort_by_key(|u| {
                    let is_ephemeral = u.email.starts_with("pm.manager.")
                        || u.email.ends_with(".e2e.test")
                        || u.email.ends_with("@sitepulse.test");
                    let role_rank = match u.role.as_str() {
                        "SAAS_ADMIN" => 0,
                        "SITE_MANAGER" => 1,
                        "HOME_OWNER" => 2,
                        "HOME_RESIDENT" => 3,
                        _ => 4,
                    };
                    (is_ephemeral, role_rank, u.email.clone())
                });
                items.truncate(20);
                Ok(items)
            }
        }
    }

    pub async fn authenticate_with_google(
        &self,
        request: GoogleLoginRequest,
    ) -> IdentityResult<AuthResponse> {
        if request.id_token.trim().is_empty() {
            return Err(IdentityError::Invalid(
                "Invalid Google ID Token.".to_string(),
            ));
        }
        let payload = verify_google_id_token(&request.id_token, &self.state.settings).await?;
        if !payload.email_verified {
            return Err(IdentityError::Invalid(
                "Google account email is not verified.".to_string(),
            ));
        }
        let email_norm = crate::domain::email::NormalizedEmail::normalize(&payload.email);

        if let Some(pool) = &self.state.pool {
            let id = crate::db::auth_repository::find_user_id_by_google_sub(pool, &payload.sub)
                .await
                .map_err(IdentityError::Unavailable)?;
            if let Some(id) = id {
                let user = crate::security::user(&self.state, &id)
                    .await
                    .map_err(|e| IdentityError::Unavailable(e.to_string()))?;
                self.ensure_site_active(&user).await?;
                return self.auth_response(&user).await;
            }
            if self.find_user_by_email(&email_norm).await?.is_some() {
                return Err(IdentityError::Conflict(
                    "Sign in with your existing method before linking a Google identity"
                        .to_string(),
                ));
            }
            let token = request
                .unit_invite_token
                .as_deref()
                .filter(|t| !t.trim().is_empty())
                .ok_or_else(|| {
                    IdentityError::Invalid("An invitation token is required".to_string())
                })?;
            let draft = User {
                id: String::new(),
                site_id: String::new(),
                full_name: payload.name,
                email: email_norm,
                phone: String::new(),
                password_hash: None,
                role: Role::HomeResident,
                must_change_password: false,
                auth_provider: AuthProvider::Google,
                google_sub: Some(payload.sub),
                avatar_url: Some(payload.picture),
                created_at: Utc::now(),
                person_id: None,
            };
            let (user, _) = self.register_invited_db(draft, token, None).await?;
            return self.auth_response(&user).await;
        }
        let existing = {
            let inner = self.state.inner.read().await;
            inner
                .users
                .iter()
                .position(|u| u.google_sub.as_deref() == Some(&payload.sub))
                .or_else(|| {
                    inner
                        .users
                        .iter()
                        .position(|u| crate::domain::email::same_email(&u.email, &email_norm))
                })
        };

        let user = if let Some(idx) = existing {
            let mut inner = self.state.inner.write().await;
            let u = &mut inner.users[idx];
            if let Some(ref linked) = u.google_sub {
                if linked != &payload.sub {
                    return Err(IdentityError::Conflict(
                        "This email is linked to a different Google account.".to_string(),
                    ));
                }
            }
            if u.google_sub.is_none() {
                return Err(IdentityError::Conflict(
                    "Sign in with your existing method before linking a Google identity."
                        .to_string(),
                ));
            }
            u.google_sub = Some(payload.sub.clone());
            if !payload.picture.is_empty() {
                u.avatar_url = Some(payload.picture.clone());
            }
            u.auth_provider = if u.password_hash.is_some() {
                AuthProvider::Hybrid
            } else {
                AuthProvider::Google
            };
            u.clone()
        } else {
            // A brand-new account must come through a unit invitation; otherwise
            // there is no tenant to place it in.
            let token = request
                .unit_invite_token
                .as_deref()
                .filter(|t| !t.trim().is_empty())
                .ok_or_else(|| {
                    IdentityError::Invalid(
                        "No account exists for this Google identity. Ask your site manager for an invitation link."
                            .to_string(),
                    )
                })?;
            let scope = self.consume_invite_token(token.trim()).await?;
            let next_user_id = {
                let inner = self.state.inner.read().await;
                let max_u = inner
                    .users
                    .iter()
                    .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
                    .max()
                    .unwrap_or(0);
                (max_u + 1).to_string()
            };
            let new_user = User {
                id: next_user_id,
                site_id: scope.site_id,
                full_name: payload.name.clone(),
                email: email_norm.clone(),
                phone: String::new(),
                password_hash: None,
                role: Role::HomeResident,
                must_change_password: false,
                auth_provider: AuthProvider::Google,
                google_sub: Some(payload.sub.clone()),
                avatar_url: Some(payload.picture.clone()),
                created_at: Utc::now(),
                person_id: None,
            };
            let mut inner = self.state.inner.write().await;
            inner.users.push(new_user.clone());
            attach_member(&mut inner, &scope.unit_id, &new_user);
            new_user
        };

        let mut user = user;
        self.ensure_site_active(&user).await?;
        if let Some(ref pool) = self.state.pool {
            crate::db::save_user(pool, &user).await.map_err(|e| {
                IdentityError::Unavailable(format!("Failed to persist user: {}", e))
            })?;
            if let Some(db_id) = crate::db::auth_repository::find_active_user_id_by_email(
                pool,
                &crate::domain::email::NormalizedEmail::normalize(&user.email),
            )
            .await
            {
                user.id = db_id.to_string();
            }
        }
        self.auth_response(&user).await
    }

    /// Self-service registration is only possible with a unit invitation token,
    /// which fixes the new account's site and unit.
    pub async fn register_with_password(
        &self,
        request: RegisterUserRequest,
    ) -> IdentityResult<AuthResponse> {
        if request.email.trim().is_empty()
            || request.password.is_empty()
            || request.full_name.trim().is_empty()
        {
            return Err(IdentityError::Invalid(
                "Full name, email, and password are required.".to_string(),
            ));
        }
        auth::validate_password_for_account(&request.password, &request.email, &request.full_name)
            .map_err(IdentityError::Invalid)?;
        let email_norm = crate::domain::email::NormalizedEmail::normalize(&request.email);
        if self.find_user_by_email(&email_norm).await?.is_some() {
            return Err(IdentityError::Conflict(
                "An account with this email address already exists (zaten mevcut).".to_string(),
            ));
        }
        let token = request
            .unit_invite_token
            .as_deref()
            .filter(|t| !t.trim().is_empty())
            .ok_or_else(|| {
                IdentityError::Invalid(
                    "An invitation token from your site manager is required to register."
                        .to_string(),
                )
            })?;
        if self.state.pool.is_some() {
            let draft = User {
                id: String::new(),
                site_id: String::new(),
                full_name: request.full_name.trim().to_string(),
                email: email_norm.clone(),
                phone: request.phone.clone().unwrap_or_default(),
                password_hash: Some(
                    auth::hash_password_async(request.password.clone())
                        .await
                        .map_err(IdentityError::Unavailable)?,
                ),
                role: Role::HomeResident,
                must_change_password: false,
                auth_provider: AuthProvider::Local,
                google_sub: None,
                avatar_url: None,
                created_at: Utc::now(),
                person_id: None,
            };
            let (user, _) = self.register_invited_db(draft, token, None).await?;
            return self.auth_response(&user).await;
        }
        let scope = self.consume_invite_token(token.trim()).await?;

        let next_user_id = {
            let inner = self.state.inner.read().await;
            let max_u = inner
                .users
                .iter()
                .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
                .max()
                .unwrap_or(0);
            (max_u + 1).to_string()
        };

        let mut new_user = User {
            id: next_user_id,
            site_id: scope.site_id,
            full_name: request.full_name.trim().to_string(),
            email: email_norm,
            phone: request.phone.unwrap_or_default(),
            password_hash: Some(
                auth::hash_password_async(request.password.clone())
                    .await
                    .map_err(IdentityError::Unavailable)?,
            ),
            role: Role::HomeResident,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: Utc::now(),
            person_id: None,
        };
        {
            let mut inner = self.state.inner.write().await;
            inner.users.push(new_user.clone());
            attach_member(&mut inner, &scope.unit_id, &new_user);
        }
        if let Some(ref pool) = self.state.pool {
            crate::db::save_user(pool, &new_user).await.map_err(|e| {
                IdentityError::Unavailable(format!("Failed to persist user: {}", e))
            })?;
            if let Some(db_id) = crate::db::auth_repository::find_active_user_id_by_email(
                pool,
                &crate::domain::email::NormalizedEmail::normalize(&new_user.email),
            )
            .await
            {
                new_user.id = db_id.to_string();
            }
        }
        self.auth_response(&new_user).await
    }

    /// Link a verified Google identity after request-level step-up.
    ///
    /// # Errors
    /// Rejects conflicting identity links, invalid tokens and unavailable storage.
    pub async fn link_google(&self, user_id: &str, id_token: &str) -> IdentityResult<AuthResponse> {
        let payload = verify_google_id_token(id_token, &self.state.settings).await?;
        if !payload.email_verified {
            return Err(IdentityError::Invalid(
                "Google identity is unverified".to_string(),
            ));
        }
        let mut user = crate::security::user(&self.state, user_id)
            .await
            .map_err(|e| IdentityError::Unavailable(e.to_string()))?;
        if user
            .google_sub
            .as_ref()
            .is_some_and(|sub| sub != &payload.sub)
        {
            return Err(IdentityError::Conflict(
                "Account is already linked".to_string(),
            ));
        }
        if let Some(client) = crate::db::security_connection(self.state.db_pool())
            .await
            .map_err(|e| IdentityError::Unavailable(e.to_string()))?
        {
            let id = crate::db::require_id("user", &user.id).map_err(IdentityError::Invalid)?;
            let linked = crate::db::auth_repository::link_google_sub(&client, id, &payload.sub)
                .await
                .map_err(IdentityError::Conflict)?;
            if !linked {
                return Err(IdentityError::Conflict(
                    "Google identity cannot be linked".to_string(),
                ));
            }
        } else {
            let mut inner = self.state.inner.write().await;
            if inner
                .users
                .iter()
                .any(|u| u.id != user.id && u.google_sub.as_deref() == Some(&payload.sub))
            {
                return Err(IdentityError::Conflict(
                    "Google identity cannot be linked".to_string(),
                ));
            }
            if let Some(u) = inner.users.iter_mut().find(|u| u.id == user.id) {
                u.google_sub = Some(payload.sub.clone());
                u.auth_provider = AuthProvider::Hybrid;
            }
        }
        user.google_sub = Some(payload.sub);
        user.auth_provider = AuthProvider::Hybrid;
        crate::security::revoke(&self.state, &user.id, None)
            .await
            .map_err(|e| IdentityError::Unavailable(e.to_string()))?;
        self.auth_response(&user).await
    }

    /// Consume a unit invitation and create its account/membership atomically.
    ///
    /// # Errors
    /// Rejects consumed/expired invitations, duplicate identities and storage failures.
    pub(crate) async fn register_invited_db(
        &self,
        mut user: User,
        raw_token: &str,
        selected: Option<crate::domain::household_relationship::HouseholdRelationship>,
    ) -> IdentityResult<(User, String)> {
        let pool = self.state.db_pool().ok_or_else(|| {
            IdentityError::Unavailable("Identity storage unavailable".to_string())
        })?;
        let digest = auth::token_digest(raw_token.trim());
        let accepted =
            crate::db::auth_repository::accept_unit_invite(pool, &digest, &user, selected)
                .await
                .map_err(|err| match err {
                    crate::db::auth_repository::AuthInviteDbError::Invalid(msg) => {
                        IdentityError::InvalidInvitation(msg)
                    }
                    crate::db::auth_repository::AuthInviteDbError::AccountExists => {
                        IdentityError::AccountExists
                    }
                    crate::db::auth_repository::AuthInviteDbError::NoActiveHousehold => {
                        IdentityError::NoActiveHousehold
                    }
                    crate::db::auth_repository::AuthInviteDbError::Conflict(msg) => {
                        IdentityError::Conflict(msg)
                    }
                    crate::db::auth_repository::AuthInviteDbError::Unavailable(msg) => {
                        IdentityError::Unavailable(msg)
                    }
                })?;
        user.id = accepted.user_id.to_string();
        user.site_id = accepted.site_id.to_string();
        user.person_id = Some(accepted.person_id);
        user.role = Role::HomeResident;
        let unit_id = accepted.unit_id.to_string();
        let mut inner = self.state.inner.write().await;
        inner.unit_invite_tokens.remove(&digest);
        inner.users.push(user.clone());
        attach_member(&mut inner, &unit_id, &user);
        Ok((user, unit_id))
    }

    pub async fn get_current_profile(
        &self,
        claims: &crate::auth::Claims,
    ) -> IdentityResult<UserProfileResponse> {
        let mut user = crate::security::user(&self.state, &claims.sub)
            .await
            .map_err(map_profile_security_error)?;
        // The account as the session's profile sees it.
        if user.role != Role::SaasAdmin {
            user.role = claims.role;
            user.site_id = claims.site_id.clone();
        }
        let unit_id = match user.role {
            Role::HomeOwner | Role::HomeResident => {
                self.resolve_unit_id(&user).await?.unwrap_or_default()
            }
            _ => String::new(),
        };
        let site_name = if user.site_id.is_empty() {
            None
        } else {
            let inner = self.state.inner.read().await;
            inner
                .sites
                .iter()
                .find(|s| crate::auth::same_id(&s.id, &user.site_id))
                .map(|s| s.name.clone())
        };
        let permissions = self.effective_permissions(&user).await?;
        let descriptions = permissions
            .iter()
            .map(|p| format!("{:?}: {}", p, p.description()))
            .collect();
        let unit_is_historical = self
            .unit_is_historical(
                &user,
                Some(&unit_id)
                    .filter(|id| !id.is_empty())
                    .map(String::as_str),
            )
            .await?;
        Ok(UserProfileResponse {
            id: user.id.clone(),
            full_name: user.full_name.clone(),
            email: user.email.clone(),
            phone: user.phone.clone(),
            role: user.role,
            site_id: user.site_id.clone(),
            site_name,
            unit_id,
            unit_is_historical,
            avatar_url: user.avatar_url.clone(),
            auth_provider: user.auth_provider,
            must_change_password: user.must_change_password,
            permissions,
            permission_descriptions: descriptions,
        })
    }

    pub async fn change_password(
        &self,
        request: ChangePasswordRequest,
    ) -> IdentityResult<AuthResponse> {
        if request.email.trim().is_empty()
            || request.current_password.is_empty()
            || request.new_password.is_empty()
        {
            return Err(IdentityError::Invalid(
                "Email, current password, and new password are required.".to_string(),
            ));
        }
        auth::validate_password_for_account(&request.new_password, &request.email, "")
            .map_err(IdentityError::Invalid)?;

        let email_norm = crate::domain::email::NormalizedEmail::normalize(&request.email);
        // The same message for "no such user" and "wrong password" avoids user enumeration.
        let user = self
            .find_user_by_email(&email_norm)
            .await?
            .ok_or_else(|| IdentityError::Unauthorized(INVALID_CREDENTIALS.to_string()))?;
        let stored = user
            .password_hash
            .as_deref()
            .ok_or_else(|| IdentityError::Unauthorized(INVALID_CREDENTIALS.to_string()))?;
        if !auth::verify_password_async(request.current_password.clone(), stored.to_string())
            .await
            .map_err(IdentityError::Internal)?
        {
            // The caller is signed in: a 401 would read as an expired session and
            // sign them out (#1873).
            return Err(IdentityError::Invalid(WRONG_CURRENT_PASSWORD.to_string()));
        }
        self.ensure_temporary_password_current(&user).await?;
        // Checked only after the current password, so the refusal cannot reveal a name.
        auth::validate_password_for_account(&request.new_password, &request.email, &user.full_name)
            .map_err(IdentityError::Invalid)?;
        if request.new_password == request.current_password {
            return Err(IdentityError::Invalid(
                "The new password must differ from the current one.".to_string(),
            ));
        }

        let new_hash = auth::hash_password_async(request.new_password.clone())
            .await
            .map_err(IdentityError::Unavailable)?;
        if let Some(ref pool) = self.state.pool {
            crate::db::auth_repository::update_password_by_email(pool, &email_norm, &new_hash)
                .await
                .map_err(IdentityError::Unavailable)?;
        }
        {
            let mut inner = self.state.inner.write().await;
            if let Some(u) = inner
                .users
                .iter_mut()
                .find(|u| crate::domain::email::same_email(&u.email, &email_norm))
            {
                u.password_hash = Some(new_hash.clone());
                u.must_change_password = false;
            }
        }
        crate::security::revoke(&self.state, &user.id, None)
            .await
            .map_err(|e| IdentityError::Unavailable(e.to_string()))?;
        let mut updated = user;
        updated.password_hash = Some(new_hash);
        updated.must_change_password = false;
        self.auth_response(&updated).await
    }
}

/// Re-exported for callers that previously used the service-level helper.
pub fn hash_password(password: &str) -> IdentityResult<String> {
    auth::hash_password(password).map_err(IdentityError::Invalid)
}

fn attach_member(inner: &mut crate::state::AppStateInner, unit_id: &str, user: &User) {
    inner
        .unit_members
        .entry(unit_id.to_string())
        .or_default()
        .push(crate::models::UnitMemberDto {
            resident_id: user.id.clone(),
            full_name: user.full_name.clone(),
            relationship: "OTHER".to_string(),
            phone: user.phone.clone(),
            email: user.email.clone(),
            is_owner: false,
            occupancy_id: None,
            person_id: user.person_id,
            resident_user_id: None,
        });
}

fn create_auth_response(
    user: &User,
    site_name: Option<String>,
    unit_id: Option<&str>,
    unit_is_historical: bool,
    credentials: crate::security::Credentials,
    permissions: Vec<Permission>,
) -> AuthResponse {
    let summary = UserSummary {
        id: user.id.clone(),
        // Accounts without a linked person (e.g. a seeded admin) have no name yet.
        full_name: if user.full_name.trim().is_empty() {
            user.email.clone()
        } else {
            user.full_name.clone()
        },
        email: user.email.clone(),
        phone: user.phone.clone(),
        role: user.role,
        site_id: user.site_id.clone(),
        site_name,
        unit_id: unit_id.unwrap_or_default().to_string(),
        unit_is_historical,
        avatar_url: user.avatar_url.clone(),
        auth_provider: user.auth_provider,
        must_change_password: user.must_change_password,
        permissions,
    };
    AuthResponse {
        refresh_token: credentials.refresh_token,
        access_token: credentials.access_token,
        token_type: "Bearer".to_string(),
        expires_in: auth::TOKEN_TTL_SECONDS,
        user: summary,
    }
}

#[derive(Debug, Deserialize)]
struct GoogleTokenPayload {
    sub: String,
    email: String,
    #[serde(default)]
    email_verified: bool,
    #[serde(default)]
    name: String,
    #[serde(default)]
    picture: String,
}

async fn google_jwks(force: bool) -> IdentityResult<JwkSet> {
    static CACHE: Mutex<Option<(Instant, JwkSet)>> = Mutex::new(None);
    if let Some((at, set)) = CACHE
        .lock()
        .map_err(|_| IdentityError::Unavailable("Google key cache unavailable".to_string()))?
        .as_ref()
    {
        if !force && at.elapsed() < Duration::from_secs(3600) {
            return Ok(set.clone());
        }
    }
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(5))
        .build()
        .map_err(|_| {
            IdentityError::Unavailable("Google identity provider unavailable".to_string())
        })?;
    let set: JwkSet = client
        .get(GOOGLE_JWKS_URL)
        .send()
        .await
        .map_err(|e| {
            IdentityError::Unavailable(format!("Could not fetch Google signing keys: {}", e))
        })?
        .error_for_status()
        .map_err(|_| {
            IdentityError::Unavailable("Google identity provider unavailable".to_string())
        })?
        .json()
        .await
        .map_err(|_| IdentityError::Invalid("Invalid Google signing keys".to_string()))?;
    *CACHE
        .lock()
        .map_err(|_| IdentityError::Unavailable("Google key cache unavailable".to_string()))? =
        Some((Instant::now(), set.clone()));
    Ok(set)
}

/// Verifies a Google ID token's RS256 signature against Google's published keys
/// and checks issuer, audience (`GOOGLE_CLIENT_ID`) and expiry.
async fn verify_google_id_token(
    id_token: &str,
    settings: &crate::state::AppSettings,
) -> IdentityResult<GoogleTokenPayload> {
    if let Some(rest) = id_token.strip_prefix("mock-google-token:") {
        if !(!settings.production && settings.allow_mock_google_tokens) {
            return Err(IdentityError::Invalid(
                "Invalid Google ID Token.".to_string(),
            ));
        }
        let parts: Vec<&str> = rest.split(':').collect();
        return match (parts.first(), parts.get(1)) {
            (Some(sub), Some(email)) if !sub.is_empty() && email.contains('@') => {
                Ok(GoogleTokenPayload {
                    sub: sub.to_string(),
                    email: email.to_string(),
                    email_verified: true,
                    name: parts.get(2).unwrap_or(&"Google User").to_string(),
                    picture: String::new(),
                })
            }
            _ => Err(IdentityError::Invalid(
                "Invalid Google ID Token.".to_string(),
            )),
        };
    }

    let client_id = settings
        .google_client_id
        .as_ref()
        .filter(|s| !s.is_empty())
        .cloned()
        .ok_or_else(|| {
            IdentityError::Unavailable(
                "Google sign-in is not configured on this server.".to_string(),
            )
        })?;
    let header = decode_header(id_token)
        .map_err(|_| IdentityError::Invalid("Invalid Google ID Token.".to_string()))?;
    let kid = header
        .kid
        .ok_or_else(|| IdentityError::Invalid("Invalid Google ID Token.".to_string()))?;
    let mut jwks = google_jwks(false).await?;
    if jwks.find(&kid).is_none() {
        jwks = google_jwks(true).await?;
    }
    let jwk = jwks
        .find(&kid)
        .ok_or_else(|| IdentityError::Invalid("Invalid Google ID Token.".to_string()))?;
    let key = DecodingKey::from_jwk(jwk)
        .map_err(|_| IdentityError::Invalid("Invalid Google signing key.".to_string()))?;
    let mut validation = Validation::new(Algorithm::RS256);
    validation.set_audience(&[client_id]);
    validation.set_issuer(&GOOGLE_ISSUERS);
    decode::<GoogleTokenPayload>(id_token, &key, &validation)
        .map(|d| d.claims)
        .map_err(|e| IdentityError::Invalid(format!("Invalid Google ID Token: {}", e)))
}

fn map_profile_security_error(err: crate::authorization::SecurityError) -> IdentityError {
    use crate::authorization::SecurityError;
    match err {
        SecurityError::Unavailable => IdentityError::Unavailable(err.to_string()),
        SecurityError::Forbidden | SecurityError::PasswordChange | SecurityError::StepUp => {
            IdentityError::Forbidden(err.to_string())
        }
        _ => IdentityError::NotFound(err.to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::authorization::SecurityError;
    use axum::http::StatusCode;
    use axum::response::IntoResponse;

    #[test]
    fn profile_lookup_preserves_storage_unavailability() {
        assert!(matches!(
            map_profile_security_error(SecurityError::Unavailable),
            IdentityError::Unavailable(_)
        ));
        assert!(matches!(
            map_profile_security_error(SecurityError::Unauthenticated),
            IdentityError::NotFound(_)
        ));
    }

    #[test]
    fn identity_internal_and_unavailable_map_to_distinct_statuses() {
        let internal =
            crate::error::AppError::from(IdentityError::Internal("worker panicked".into()))
                .into_response();
        assert_eq!(internal.status(), StatusCode::INTERNAL_SERVER_ERROR);

        let unavailable =
            crate::error::AppError::from(IdentityError::Unavailable("pool offline".into()))
                .into_response();
        assert_eq!(unavailable.status(), StatusCode::SERVICE_UNAVAILABLE);
    }
}
