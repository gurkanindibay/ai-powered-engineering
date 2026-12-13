//! Invite, list and remove a site's accountants and auditors (#1056).

use chrono::NaiveDate;

use crate::{
    authorization::SiteId,
    models::{
        DataAgreement, InvitationResponse, InviteProfessionalRequest, ModeActor,
        ProfessionalAccount, Role,
    },
    services::{
        account_activation_service::{AccountActivationService, ActivationPurpose},
        professional_store::{NewHolder, ProfessionalStore},
        site_mode_service,
    },
    state::AppState,
};

pub(crate) const SELF_AUDIT: &str = "A site manager cannot also be the auditor of the same site.";
pub(crate) const NOT_INVITABLE: &str = "This e-mail address cannot be invited.";
pub(crate) const OWN_ACCOUNT: &str = "You cannot invite your own account.";
const NOT_FOUND: &str = "This account does not hold that role on this site.";
pub(crate) const ALREADY_ACTIVE: &str = "This account is already active.";
const MAX_NAME: usize = 120;
const MAX_REFERENCE: usize = 200;

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum ProfessionalError {
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Conflict(String),
    /// Persistence failed; the message is logged, never shown.
    #[error("{0}")]
    Unavailable(String),
}

type Result<T> = std::result::Result<T, ProfessionalError>;

pub(crate) fn invalid(message: &str) -> ProfessionalError {
    ProfessionalError::Invalid(message.to_string())
}
pub(crate) fn conflict(message: &str) -> ProfessionalError {
    ProfessionalError::Conflict(message.to_string())
}
pub(crate) fn not_found() -> ProfessionalError {
    ProfessionalError::NotFound(NOT_FOUND.to_string())
}

/// Maps a persistence failure; the self-audit constraint is the caller's mistake.
pub(crate) fn storage(error: Box<dyn std::error::Error + Send + Sync>) -> ProfessionalError {
    let self_audit = error
        .downcast_ref::<tokio_postgres::Error>()
        .and_then(tokio_postgres::Error::as_db_error)
        .is_some_and(|db| {
            db.constraint() == Some(crate::db::professional_repository::SELF_AUDIT_CONSTRAINT)
        });
    if self_audit {
        conflict(SELF_AUDIT)
    } else {
        ProfessionalError::Unavailable(error.to_string())
    }
}

fn professional_role(role: Role) -> Result<Role> {
    match role {
        Role::Accountant | Role::Auditor => Ok(role),
        _ => Err(invalid("The role must be accountant or auditor.")),
    }
}

fn clean_agreement(input: DataAgreement, today: NaiveDate) -> Result<DataAgreement> {
    let reference = input.reference.trim().to_string();
    if reference.is_empty() || reference.chars().count() > MAX_REFERENCE {
        return Err(invalid(
            "Enter the reference of the signed data processing agreement.",
        ));
    }
    if input.signed_on > today {
        return Err(invalid("The agreement date cannot be in the future."));
    }
    Ok(DataAgreement {
        signed_on: input.signed_on,
        reference,
    })
}

/// Who is acting, and on which site.
#[derive(Debug, Clone)]
pub struct SiteActor {
    pub site_id: String,
    pub user_id: String,
    /// Written to the agreement as its recorder.
    pub label: String,
    /// Role and request of the caller, for the audit events the change causes.
    pub role: Role,
    pub request_id: String,
}

pub struct ProfessionalService {
    state: AppState,
}

impl ProfessionalService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    fn store(&self) -> ProfessionalStore {
        ProfessionalStore::new(&self.state)
    }

    async fn site(&self, site_id: &str) -> Result<i64> {
        let id = SiteId::parse(site_id)
            .map_err(|_| invalid("Unknown site."))?
            .as_i64();
        if self.store().site_is_active(site_id, id).await? {
            Ok(id)
        } else {
            Err(ProfessionalError::NotFound("Unknown site.".to_string()))
        }
    }

    async fn today(&self, site_id: &str) -> NaiveDate {
        crate::services::finance_common::site_today(&*self.state.inner.read().await, site_id)
    }

    /// The site mode follows who has an accountant (SM-1).
    async fn follow_accountant(&self, actor: &SiteActor) {
        let mode_actor = ModeActor::user(&actor.user_id, actor.role.as_str(), &actor.request_id);
        site_mode_service::after_accountant_change(&self.state, &actor.site_id, mode_actor).await;
    }

    /// The site's accountants and auditors.
    ///
    /// # Errors
    /// Unknown site or unreadable storage.
    pub async fn list(&self, site_id: &str) -> Result<Vec<ProfessionalAccount>> {
        let site = self.site(site_id).await?;
        self.store().list(site_id, site).await
    }

    /// Give the person at `email` the role on the actor's site and tell them.
    /// The answer does not say whether an account already existed.
    ///
    /// # Errors
    /// Invalid input, self-audit, or unreadable storage.
    pub async fn invite(
        &self,
        actor: &SiteActor,
        request: InviteProfessionalRequest,
    ) -> Result<InvitationResponse> {
        let site = self.site(&actor.site_id).await?;
        let role = professional_role(request.role)?;
        let email = crate::domain::email::NormalizedEmail::parse(&request.email)
            .map_err(|_| invalid("Enter a valid e-mail address."))?
            .into_string();
        let name = request.full_name.trim().to_string();
        if name.is_empty() || name.chars().count() > MAX_NAME {
            return Err(invalid("Enter the person's full name."));
        }
        let agreement = match (role, request.agreement) {
            (Role::Accountant, Some(input)) => {
                Some(clean_agreement(input, self.today(&actor.site_id).await)?)
            }
            (_, None) => None,
            _ => {
                return Err(invalid(
                    "Only an accountant has a data processing agreement.",
                ))
            }
        };

        let holder = NewHolder {
            site,
            email: &email,
            name: &name,
            role,
            agreement,
        };
        let granted = self.store().grant(actor, holder).await?;

        let delivery_service = AccountActivationService::new(self.state.clone());
        let reference = format!("user-{}", granted.user_id);
        let delivery = match &granted.token {
            Some(token) => {
                delivery_service
                    .deliver(
                        &reference,
                        &granted.name,
                        &email,
                        ActivationPurpose::Activate,
                        token,
                    )
                    .await
                    .status
            }
            None => {
                delivery_service
                    .notify_access_granted(&reference, &granted.name, &email)
                    .await
            }
        };
        tracing::info!(site_id = %site, user_id = %granted.user_id, role = role.as_str(), "PROFESSIONAL_INVITED");
        self.follow_accountant(actor).await;
        Ok(InvitationResponse {
            status: "INVITED".to_string(),
            delivery,
        })
    }

    /// Send a new activation link to a holder who never set a password.
    ///
    /// # Errors
    /// The account does not hold the role, is already active, or storage failed.
    pub async fn resend(
        &self,
        site_id: &str,
        user_id: &str,
        role: Role,
    ) -> Result<InvitationResponse> {
        let site = self.site(site_id).await?;
        let role = professional_role(role)?;
        let (name, email, token) = self.store().reissue(site_id, site, user_id, role).await?;
        let delivery = AccountActivationService::new(self.state.clone())
            .deliver(
                &format!("user-{user_id}"),
                &name,
                &email,
                ActivationPurpose::Activate,
                &token,
            )
            .await
            .status;
        Ok(InvitationResponse {
            status: "INVITED".to_string(),
            delivery,
        })
    }

    /// End the role on this site, including its open sessions. History stays.
    ///
    /// # Errors
    /// The account does not hold the role, or storage failed.
    pub async fn remove(&self, actor: &SiteActor, user_id: &str, role: Role) -> Result<()> {
        let site = self.site(&actor.site_id).await?;
        let role = professional_role(role)?;
        self.store().revoke(actor, site, user_id, role).await?;
        tracing::info!(site_id = %site, user_id = %user_id, role = role.as_str(), "PROFESSIONAL_REMOVED");
        self.follow_accountant(actor).await;
        Ok(())
    }

    /// Record the signed data processing agreement that opens an accountant's access.
    ///
    /// # Errors
    /// The account is not an accountant of the site, bad input, or storage failure.
    pub async fn record_agreement(
        &self,
        actor: &SiteActor,
        user_id: &str,
        input: DataAgreement,
    ) -> Result<()> {
        let site = self.site(&actor.site_id).await?;
        let agreement = clean_agreement(input, self.today(&actor.site_id).await)?;
        self.store()
            .record_agreement(actor, site, user_id, &agreement)
            .await?;
        tracing::info!(site_id = %site, user_id = %user_id, "ACCOUNTANT_AGREEMENT_RECORDED");
        self.follow_accountant(actor).await;
        Ok(())
    }
}
