use chrono::Utc;
use rand::{distr::Alphanumeric, RngExt};

use crate::db::registration_repository::RegistrationDbError;
use crate::domain::text::registration_block_code;
use crate::models::{
    ApprovalResultResponse, AuthProvider, InvitationCheckRequest, InvitationCheckResponse,
    PendingRegistrationResponse, RegistrationDecisionResponse, RegistrationStatus, Role,
    SiteInvitationLinkResponse, SiteInviteTokenRecord, SubmitSelfRegistrationRequest, User,
};
use crate::state::AppState;

/// Errors produced during self-registration submission.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum RegistrationError {
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    InvalidInvitation(String),
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    PendingDuplicate(String),
    #[error("{0}")]
    Unavailable(String),
}

const INVALID_UNIT_MESSAGE: &str =
    "Enter a block and flat number that identify one existing flat at this site.";
const DUPLICATE_PENDING_MESSAGE: &str =
    "A pending registration for this email and flat already exists.";

fn resolve_memory_unit(
    inner: &crate::state::AppStateInner,
    site: &str,
    block: &str,
    number: i32,
) -> Option<usize> {
    let code = registration_block_code(block);
    let mut matching = inner.units.iter().enumerate().filter(|(_, unit)| {
        crate::authorization::same_site(&unit.site_id, site)
            && unit.unit_number == number
            && registration_block_code(&inner.block_label(&unit.block_id)) == code
    });
    match (matching.next(), matching.next()) {
        (Some((index, _)), None) => Some(index),
        _ => None,
    }
}

pub struct RegistrationApprovalService {
    state: AppState,
}

impl RegistrationApprovalService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    pub async fn generate_invitation_link(
        &self,
        site_id: &str,
    ) -> Result<SiteInvitationLinkResponse, RegistrationError> {
        let (site_name, slug) = {
            let inner = self.state.inner.read().await;
            let site = inner.sites.iter().find(|s| s.id == site_id);
            let site_name = site
                .map(|s| s.name.clone())
                .unwrap_or_else(|| format!("Site {}", site_id));
            let slug = site
                .map(|s| s.slug.clone())
                .unwrap_or_else(|| crate::services::to_slug(site_id));
            (site_name, slug)
        };

        let token_part: String = rand::rng()
            .sample_iter(&Alphanumeric)
            .take(24)
            .map(char::from)
            .collect();
        let token = format!("SP-INV-{}", token_part);
        let join_url = self
            .state
            .settings
            .app_link_with_token(&format!("join/{slug}"), &token);
        let expires_at = crate::e2e_clock::now_utc() + chrono::Days::new(7);
        let digest = crate::auth::token_digest(&token);

        crate::db::registration_repository::save_site_invitation_token(
            self.state.db_pool(),
            &digest,
            site_id,
            expires_at,
        )
        .await
        .map_err(|e| RegistrationError::Unavailable(e.to_string()))?;

        let mut inner = self.state.inner.write().await;
        let now = crate::e2e_clock::now_utc();
        inner
            .site_invite_tokens
            .retain(|_, record| record.expires_at > now);
        inner.site_invite_tokens.insert(
            digest.clone(),
            SiteInviteTokenRecord {
                token_digest: digest,
                site_id: site_id.to_string(),
                expires_at,
            },
        );

        Ok(SiteInvitationLinkResponse {
            site_id: site_id.to_string(),
            site_name,
            slug,
            token,
            join_url,
            expires_at,
        })
    }

    /// Returns the id of the site a live site-wide invitation belongs to,
    /// without counting a use of it.
    pub(crate) async fn validate_site_token(
        &self,
        slug: &str,
        token: &str,
    ) -> Result<String, RegistrationError> {
        let digest = crate::auth::token_digest(token.trim());
        let (site_id, memory_token_expiry) = {
            let inner = self.state.inner.read().await;
            let site_id = inner
                .sites
                .iter()
                .find(|s| s.slug == slug)
                .map(|s| s.id.clone())
                .ok_or_else(|| {
                    RegistrationError::InvalidInvitation(
                        "Invitation token is invalid or has expired.".to_string(),
                    )
                })?;
            let memory_token_expiry = inner
                .site_invite_tokens
                .get(&digest)
                .filter(|record| crate::auth::same_id(&record.site_id, &site_id))
                .map(|record| record.expires_at);
            (site_id, memory_token_expiry)
        };

        let db_lookup = crate::db::registration_repository::find_site_invitation_token(
            self.state.db_pool(),
            &digest,
            &site_id,
        )
        .await
        .map_err(|e| RegistrationError::Unavailable(e.to_string()))?;

        let (expires_at, revoked_at) = match db_lookup {
            Some(found) => found.map(|r| (r.expires_at, r.revoked_at)),
            None => memory_token_expiry.map(|e| (e, None)),
        }
        .ok_or_else(|| {
            RegistrationError::InvalidInvitation(
                "Invitation token is invalid or has expired.".to_string(),
            )
        })?;

        if revoked_at.is_some() {
            return Err(RegistrationError::InvalidInvitation(
                "Invitation token has been revoked.".to_string(),
            ));
        }

        if expires_at <= crate::e2e_clock::now_utc() {
            self.state
                .inner
                .write()
                .await
                .site_invite_tokens
                .remove(&digest);
            return Err(RegistrationError::InvalidInvitation(
                "Invitation token has expired.".to_string(),
            ));
        }

        Ok(site_id)
    }

    /// Tells an applicant, before the form is filled in, whether the link still
    /// works and which site (and flat) it is for. Nothing is consumed.
    pub async fn check_invitation(
        &self,
        request: InvitationCheckRequest,
    ) -> Result<InvitationCheckResponse, RegistrationError> {
        let invalid = || {
            RegistrationError::InvalidInvitation(
                "Invitation token is invalid or has expired.".to_string(),
            )
        };
        if request.token.trim().is_empty() {
            return Err(invalid());
        }
        let (site_id, unit_id) = if request.unit_invite {
            let digest = crate::auth::token_digest(request.token.trim());
            let unit_id = match self.state.db_pool() {
                Some(pool) => crate::db::auth_repository::find_live_unit_invite(pool, &digest)
                    .await
                    .map_err(|e| RegistrationError::Unavailable(e.to_string()))?
                    .map(|id| id.to_string()),
                // The same conditions as `find_live_unit_invite`; a deleted
                // unit is simply absent from the in-memory list.
                None => {
                    let inner = self.state.inner.read().await;
                    inner
                        .unit_invite_tokens
                        .get(&digest)
                        .filter(|invite| invite.expires_at > chrono::Utc::now())
                        .filter(|invite| {
                            inner
                                .units
                                .iter()
                                .find(|unit| crate::auth::same_id(&unit.id, &invite.unit_id))
                                .and_then(|unit| {
                                    inner
                                        .sites
                                        .iter()
                                        .find(|site| crate::auth::same_id(&site.id, &unit.site_id))
                                })
                                .is_some_and(|site| {
                                    site.status == crate::models::SiteStatus::Active
                                })
                        })
                        .map(|invite| invite.unit_id.clone())
                }
            }
            .ok_or_else(invalid)?;
            let site_id = self
                .state
                .inner
                .read()
                .await
                .units
                .iter()
                .find(|unit| crate::auth::same_id(&unit.id, &unit_id))
                .map(|unit| unit.site_id.clone())
                .ok_or_else(invalid)?;
            (site_id, Some(unit_id))
        } else {
            let site_id = self
                .validate_site_token(&request.site_slug, &request.token)
                .await?;
            (site_id, None)
        };

        let inner = self.state.inner.read().await;
        let site_name = inner
            .sites
            .iter()
            .find(|site| crate::auth::same_id(&site.id, &site_id))
            .map(|site| site.name.clone())
            .ok_or_else(invalid)?;
        let unit_label = unit_id.and_then(|unit_id| {
            inner
                .units
                .iter()
                .find(|unit| crate::auth::same_id(&unit.id, &unit_id))
                .map(|unit| {
                    format!(
                        "{} D:{}",
                        inner.block_label(&unit.block_id),
                        unit.unit_number
                    )
                })
        });
        Ok(InvitationCheckResponse {
            site_name,
            unit_label,
        })
    }

    pub async fn submit_self_registration(
        &self,
        slug: &str,
        request: SubmitSelfRegistrationRequest,
    ) -> Result<PendingRegistrationResponse, RegistrationError> {
        if request.token.trim().is_empty() {
            return Err(RegistrationError::Invalid(
                "Invitation token is required.".to_string(),
            ));
        }
        if request.full_name.trim().is_empty() {
            return Err(RegistrationError::Invalid(
                "Full name cannot be empty".to_string(),
            ));
        }
        if request.email.trim().is_empty() {
            return Err(RegistrationError::Invalid(
                "Email cannot be empty".to_string(),
            ));
        }
        if request.block.trim().is_empty() {
            return Err(RegistrationError::Invalid(
                "Block cannot be empty".to_string(),
            ));
        }

        let site_id = self.validate_site_token(slug, &request.token).await?;
        let digest = crate::auth::token_digest(request.token.trim());

        let _submission_guard = self.state.registration_submit_lock.lock().await;
        let inner = self.state.inner.read().await;
        let email_norm = crate::domain::email::NormalizedEmail::normalize(&request.email);

        if inner
            .users
            .iter()
            .any(|u| !u.is_person_card() && crate::domain::email::same_email(&u.email, &email_norm))
        {
            return Err(RegistrationError::Conflict(format!(
                "An account with this email address already exists (zaten mevcut): {}",
                request.email
            )));
        }

        let block_code = registration_block_code(&request.block);
        if inner.pending_registrations.iter().any(|r| {
            r.status == RegistrationStatus::Pending
                && crate::authorization::same_site(&r.site_id, &site_id)
                && r.unit_no == request.unit_no
                && registration_block_code(&r.block) == block_code
                && crate::domain::email::same_email(&r.email, &email_norm)
        }) {
            return Err(RegistrationError::PendingDuplicate(
                DUPLICATE_PENDING_MESSAGE.to_owned(),
            ));
        }

        let max_req = inner
            .pending_registrations
            .iter()
            .filter_map(|r| crate::db::parse_id_to_i64(&r.request_id))
            .max()
            .unwrap_or(0);
        let request_id = (max_req + 1).to_string();

        let item = PendingRegistrationResponse {
            request_id: request_id.clone(),
            site_id,
            block: request.block,
            unit_no: request.unit_no,
            floor: request.floor,
            full_name: request.full_name,
            email: email_norm,
            phone: request.phone,
            is_resident: request.is_resident,
            status: RegistrationStatus::Pending,
            submitted_at: Utc::now(),
        };
        if self.state.db_pool().is_none()
            && resolve_memory_unit(&inner, &item.site_id, &item.block, item.unit_no).is_none()
        {
            return Err(RegistrationError::Invalid(INVALID_UNIT_MESSAGE.to_owned()));
        }
        drop(inner);

        if let Some(pool) = self.state.db_pool() {
            crate::db::registration_repository::save_invited_registration(pool, &item, &digest)
                .await
                .map_err(|error| match error {
                    RegistrationDbError::InvalidUnit => {
                        RegistrationError::Invalid(INVALID_UNIT_MESSAGE.to_owned())
                    }
                    RegistrationDbError::Conflict => {
                        RegistrationError::PendingDuplicate(DUPLICATE_PENDING_MESSAGE.to_owned())
                    }
                    RegistrationDbError::NotFound => RegistrationError::InvalidInvitation(
                        "Invitation token is invalid or has expired.".to_owned(),
                    ),
                    _ => RegistrationError::Unavailable(
                        "Registration could not be saved.".to_owned(),
                    ),
                })?;
        }
        self.state
            .inner
            .write()
            .await
            .pending_registrations
            .push(item.clone());

        Ok(item)
    }

    /// Approved and rejected requests of the site. Without a database only the
    /// status is known, so the decider and date stay empty.
    pub async fn get_registration_history(
        &self,
        site_id: &str,
    ) -> Vec<RegistrationDecisionResponse> {
        if let Some(site_num) = crate::db::parse_id_to_i64(site_id).filter(|id| *id > 0) {
            if let Some(list) =
                crate::db::registration_repository::fetch_registration_history_in_db(
                    self.state.db_pool(),
                    site_num,
                )
                .await
            {
                return list;
            }
        }

        let inner = self.state.inner.read().await;
        inner
            .pending_registrations
            .iter()
            .filter(|r| {
                crate::authorization::same_site(&r.site_id, site_id)
                    && r.status != RegistrationStatus::Pending
            })
            .map(|r| RegistrationDecisionResponse {
                request_id: r.request_id.clone(),
                block: r.block.clone(),
                unit_no: r.unit_no,
                full_name: r.full_name.clone(),
                is_resident: r.is_resident,
                status: r.status,
                submitted_at: r.submitted_at,
                decided_at: None,
                decided_by_name: None,
                rejection_reason: None,
            })
            .collect()
    }

    pub async fn get_pending_registrations(
        &self,
        site_id: &str,
    ) -> Vec<PendingRegistrationResponse> {
        if let Some(ref pool) = self.state.pool {
            if let Some(site_num) = crate::db::parse_id_to_i64(site_id).filter(|id| *id > 0) {
                if let Some(list) =
                    crate::db::registration_repository::fetch_pending_registrations_in_db(
                        pool, site_num,
                    )
                    .await
                {
                    return list;
                }
            }
        }

        let inner = self.state.inner.read().await;
        let mut list: Vec<_> = inner
            .pending_registrations
            .iter()
            .filter(|r| r.site_id == site_id && r.status == RegistrationStatus::Pending)
            .cloned()
            .collect();
        list.sort_by_key(|r| std::cmp::Reverse(r.submitted_at));
        list
    }

    /// Perform scoped registration review atomically.
    ///
    /// # Errors
    /// Rejects unauthorized scope, processed requests and unavailable storage.
    pub async fn approve_registration(
        &self,
        ctx: &crate::authorization::AuthzContext,
        request_id: &str,
    ) -> Result<ApprovalResultResponse, crate::authorization::SecurityError> {
        self.approve_registration_with(ctx, request_id, None, None)
            .await
    }

    /// Approves a request, optionally linking it to an existing person card of the
    /// site instead of creating one.
    pub async fn approve_registration_with(
        &self,
        ctx: &crate::authorization::AuthzContext,
        request_id: &str,
        person_id: Option<i64>,
        effective_date: Option<chrono::NaiveDate>,
    ) -> Result<ApprovalResultResponse, crate::authorization::SecurityError> {
        use crate::authorization::SecurityError;
        ctx.require(
            crate::models::Permission::ResidentApprove,
            &ctx.claims.site_id,
        )?;
        let today = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::site_today(&inner, &ctx.claims.site_id)
        };
        let effective_date = effective_date.unwrap_or(today);
        if effective_date > today {
            return Err(SecurityError::BadRequest);
        }
        let password = generate_resident_temporary_password();
        let hash = crate::auth::hash_password_async(password.clone())
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        if let Some(site) = self
            .state
            .db_pool()
            .map(|_| crate::db::require_id("site", &ctx.claims.site_id))
            .transpose()
            .map_err(|_| SecurityError::BadRequest)?
        {
            if let Some(outcome) = crate::db::registration_repository::approve_registration_in_db(
                self.state.db_pool(),
                site,
                request_id,
                person_id,
                &hash,
                crate::db::registration_repository::ApprovalDates {
                    effective_date,
                    today,
                },
                crate::db::require_id("user", &ctx.claims.sub).ok(),
            )
            .await
            .map_err(map_registration_db_error)?
            {
                // The new login, its person and the unit's occupancy exist only in
                // the database so far. A resident signing in against the stale read
                // model would be taken for the owner and shown the owner's debt.
                if let Err(e) = self.state.reload_from_db().await {
                    tracing::error!(error = %e, "Read model refresh failed after registration approval");
                    if let Some(item) = self
                        .state
                        .inner
                        .write()
                        .await
                        .pending_registrations
                        .iter_mut()
                        .find(|r| r.request_id == request_id)
                    {
                        item.status = RegistrationStatus::Approved;
                    }
                }
                return Ok(ApprovalResultResponse {
                    request_id: request_id.to_string(),
                    site_id: site.to_string(),
                    status: RegistrationStatus::Approved,
                    unit_id: outcome.unit_id.to_string(),
                    email: outcome.email,
                    temporary_password: password,
                    approved_at: Utc::now(),
                });
            }
        }
        // Demonstration storage applies the entire transition while holding one lock.
        let mut inner = self.state.inner.write().await;
        let index = inner
            .pending_registrations
            .iter()
            .position(|r| {
                r.request_id == request_id
                    && crate::authorization::same_site(&r.site_id, &ctx.claims.site_id)
            })
            .ok_or(SecurityError::NotFound)?;
        let req = inner.pending_registrations[index].clone();
        if req.status != RegistrationStatus::Pending {
            return Err(SecurityError::Conflict);
        }
        let role = if req.is_resident {
            Role::HomeResident
        } else {
            Role::HomeOwner
        };
        let id = uuid::Uuid::new_v4().to_string();
        let unit_index = resolve_memory_unit(&inner, &req.site_id, &req.block, req.unit_no)
            .ok_or(SecurityError::RegistrationInvalidUnit)?;
        let unit_id = inner.units[unit_index].id.clone();
        inner.users.push(User {
            id: id.clone(),
            site_id: req.site_id.clone(),
            full_name: req.full_name.clone(),
            email: req.email.clone(),
            phone: req.phone.clone(),
            password_hash: Some(hash),
            role,
            must_change_password: true,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: Utc::now(),
            person_id: None,
        });
        let unit = &mut inner.units[unit_index];
        if req.is_resident {
            unit.tenant_user_id = Some(id);
        } else {
            unit.owner_user_id = Some(id);
        }
        inner.pending_registrations[index].status = RegistrationStatus::Approved;
        Ok(ApprovalResultResponse {
            request_id: request_id.to_string(),
            site_id: req.site_id,
            status: RegistrationStatus::Approved,
            unit_id,
            email: req.email,
            temporary_password: password,
            approved_at: Utc::now(),
        })
    }

    /// Perform scoped registration review atomically.
    ///
    /// # Errors
    /// Rejects unauthorized scope, processed requests and unavailable storage.
    pub async fn reject_registration(
        &self,
        ctx: &crate::authorization::AuthzContext,
        request_id: &str,
        reason: Option<&str>,
    ) -> Result<PendingRegistrationResponse, crate::authorization::SecurityError> {
        use crate::authorization::SecurityError;
        ctx.require(
            crate::models::Permission::ResidentApprove,
            &ctx.claims.site_id,
        )?;
        if let Some(site) = self
            .state
            .db_pool()
            .map(|_| crate::db::require_id("site", &ctx.claims.site_id))
            .transpose()
            .map_err(|_| SecurityError::BadRequest)?
        {
            if let Some(result) = crate::db::registration_repository::reject_registration_in_db(
                self.state.db_pool(),
                site,
                request_id,
                reason,
                crate::db::require_id("user", &ctx.claims.sub).ok(),
            )
            .await
            .map_err(map_registration_db_error)?
            {
                if let Some(r) = self
                    .state
                    .inner
                    .write()
                    .await
                    .pending_registrations
                    .iter_mut()
                    .find(|r| r.request_id == request_id)
                {
                    r.status = RegistrationStatus::Rejected;
                }
                return Ok(result);
            }
        }
        let mut inner = self.state.inner.write().await;
        let req = inner
            .pending_registrations
            .iter_mut()
            .find(|r| {
                r.request_id == request_id
                    && crate::authorization::same_site(&r.site_id, &ctx.claims.site_id)
            })
            .ok_or(SecurityError::NotFound)?;
        if req.status != RegistrationStatus::Pending {
            return Err(SecurityError::Conflict);
        }
        req.status = RegistrationStatus::Rejected;
        Ok(req.clone())
    }
}

fn generate_resident_temporary_password() -> String {
    crate::auth::generate_scoped_temporary_password(
        crate::auth::TemporaryPasswordScope::ResidentApproval,
    )
}

fn map_registration_db_error(
    err: crate::db::registration_repository::RegistrationDbError,
) -> crate::authorization::SecurityError {
    use crate::authorization::SecurityError;
    match err {
        RegistrationDbError::NotFound => SecurityError::NotFound,
        RegistrationDbError::Conflict => SecurityError::Conflict,
        RegistrationDbError::PersonNameMismatch => SecurityError::RegistrationPersonNameMismatch,
        RegistrationDbError::InvalidUnit => SecurityError::RegistrationInvalidUnit,
        RegistrationDbError::OwnerRequired => SecurityError::RegistrationOwnerRequired,
        RegistrationDbError::BeforeVacancy { date, vacant_since } => {
            SecurityError::RegistrationBeforeVacancy(
                crate::domain::unit_state::TransitionError::BeforeVacancy { date, vacant_since },
            )
        }
        RegistrationDbError::Unavailable => SecurityError::Unavailable,
    }
}
