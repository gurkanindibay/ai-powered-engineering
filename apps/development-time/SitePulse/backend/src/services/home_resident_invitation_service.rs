use chrono::Utc;
use rand::{distr::Alphanumeric, RngExt};

use crate::domain::household_relationship::HouseholdRelationship;
use crate::models::{
    AuthProvider, HomeResidentResponse, RegisterHomeResidentRequest, Role, UnitInviteLinkResponse,
    UnitMemberDto, User,
};
use crate::state::AppState;

/// Errors produced while generating or redeeming a co-resident invitation.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum InvitationError {
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    InvalidInvitation(String),
    #[error("{0}")]
    Conflict(String),
    #[error("The unit has no active household; contact your site manager")]
    NoActiveHousehold,
    #[error("An account with this email address already exists")]
    AccountExists,
    #[error("{0}")]
    Unavailable(String),
}

pub struct HomeResidentInvitationService {
    state: AppState,
}

impl HomeResidentInvitationService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    pub async fn generate_unit_invite_link(
        &self,
        unit_id: &str,
        relationship: Option<String>,
    ) -> Result<UnitInviteLinkResponse, InvitationError> {
        let inner = self.state.inner.read().await;
        let unit = inner
            .units
            .iter()
            .find(|unit| unit.id == unit_id)
            .ok_or_else(|| InvitationError::NotFound("Unit not found".to_string()))?;
        let (site_name, site_slug) = inner
            .sites
            .iter()
            .find(|site| site.id == unit.site_id)
            .map(|site| (site.name.clone(), site.slug.clone()))
            .ok_or_else(|| InvitationError::NotFound("Unit site not found".to_string()))?;
        let building = inner.block_label(&unit.block_id);
        let unit_number = unit.unit_number.to_string();

        let site_id = unit.site_id.clone();
        drop(inner);
        let active = crate::services::occupancy_service::OccupancyService::new(self.state.clone())
            .has_active_household(&site_id, unit_id)
            .await
            .map_err(|_| InvitationError::Unavailable("Household state unavailable".to_string()))?;
        if !active {
            return Err(InvitationError::NoActiveHousehold);
        }

        let token_part: String = rand::rng()
            .sample_iter(&Alphanumeric)
            .take(24)
            .map(char::from)
            .collect();
        let token = format!("SP-HANE-{}", token_part);
        let invite_url = self
            .state
            .settings
            .app_link_with_token(&format!("join/{site_slug}/units/{unit_id}"), &token);
        let expires_at = Utc::now() + chrono::Days::new(7);

        // F5: invitations carry a code; free text from older clients becomes OTHER.
        let rel = crate::domain::household_relationship::HouseholdRelationship::from_input(
            relationship.as_deref().unwrap_or(""),
        )
        .unwrap_or(crate::domain::household_relationship::HouseholdRelationship::Other)
        .as_str()
        .to_string();
        let security_notice = format!(
            "Bu link sadece {} D:{} yetkisi tanımlar. Başka daire bilgilerine veya yönetim fonksiyonlarına erişemez.",
            building, unit_number
        );

        let response = UnitInviteLinkResponse {
            invite_url,
            token: token.clone(),
            site_name,
            unit_id: unit_id.to_string(),
            building,
            unit_number,
            relationship: rel,
            expires_at,
            security_notice,
        };

        // Only a digest of the token is kept, in memory and in PostgreSQL.
        let mut stored = response.clone();
        stored.token = crate::auth::token_digest(&token);
        stored.invite_url = String::new();
        if let Some(ref pool) = self.state.pool {
            crate::db::save_invitation_token(pool, &stored)
                .await
                .map_err(|_| {
                    InvitationError::Unavailable("Invitation storage unavailable".to_string())
                })?;
        }
        self.state
            .inner
            .write()
            .await
            .unit_invite_tokens
            .insert(stored.token.clone(), stored);
        Ok(response)
    }

    pub async fn register_home_resident(
        &self,
        request: RegisterHomeResidentRequest,
    ) -> Result<HomeResidentResponse, InvitationError> {
        if request.token.trim().is_empty() {
            return Err(InvitationError::Invalid(
                "Invitation token is required".to_string(),
            ));
        }
        if request.full_name.trim().is_empty() {
            return Err(InvitationError::Invalid(
                "Full name is required".to_string(),
            ));
        }
        if request.email.trim().is_empty() {
            return Err(InvitationError::Invalid("Email is required".to_string()));
        }

        let selected = request
            .relationship
            .as_deref()
            .map(|value| {
                HouseholdRelationship::from_input(value).ok_or_else(|| {
                    InvitationError::Invalid("Invalid household relationship".to_string())
                })
            })
            .transpose()?;
        if self.state.pool.is_some() {
            let password = generate_temporary_password();
            let draft = User {
                id: String::new(),
                site_id: String::new(),
                full_name: request.full_name.clone(),
                email: crate::domain::email::NormalizedEmail::normalize(&request.email),
                phone: request.phone.clone().unwrap_or_default(),
                password_hash: Some(
                    crate::auth::hash_password_async(password.clone())
                        .await
                        .map_err(InvitationError::Unavailable)?,
                ),
                role: Role::HomeResident,
                must_change_password: true,
                auth_provider: AuthProvider::Local,
                google_sub: None,
                avatar_url: None,
                created_at: Utc::now(),
                person_id: None,
            };
            let (user, unit) = crate::services::AuthService::new(self.state.clone())
                .register_invited_db(draft, &request.token, selected)
                .await
                .map_err(|error| {
                    use crate::services::auth_service::IdentityError;
                    match error {
                        IdentityError::InvalidInvitation(msg) => {
                            InvitationError::InvalidInvitation(msg)
                        }
                        IdentityError::AccountExists => InvitationError::AccountExists,
                        IdentityError::NoActiveHousehold => InvitationError::NoActiveHousehold,
                        IdentityError::Conflict(msg) => InvitationError::Conflict(msg),
                        IdentityError::Invalid(msg) => InvitationError::Invalid(msg),
                        _ => {
                            InvitationError::Unavailable("Unable to register resident".to_string())
                        }
                    }
                })?;
            return Ok(HomeResidentResponse {
                resident_id: user.id,
                full_name: user.full_name,
                email: user.email,
                phone: request.phone,
                unit_id: unit.clone(),
                role: "HOME_RESIDENT".to_string(),
                temporary_password: password,
                permission_scope: format!("UNIT_ONLY ({})", unit),
                created_at: Utc::now(),
            });
        }
        let mut inner = self.state.inner.write().await;
        let email_norm = crate::domain::email::NormalizedEmail::normalize(&request.email);

        if inner
            .users
            .iter()
            .any(|u| !u.is_person_card() && crate::domain::email::same_email(&u.email, &email_norm))
        {
            return Err(InvitationError::AccountExists);
        }

        let digest = crate::auth::token_digest(request.token.trim());
        let token_info = inner
            .unit_invite_tokens
            .get(&digest)
            .cloned()
            .ok_or_else(|| {
                InvitationError::InvalidInvitation(
                    "Invitation token is invalid or has already been used.".to_string(),
                )
            })?;
        if token_info.expires_at < Utc::now() {
            inner.unit_invite_tokens.remove(&digest);
            return Err(InvitationError::InvalidInvitation(
                "Invitation token has expired.".to_string(),
            ));
        }
        let unit_id = token_info.unit_id.clone();
        let site_id = inner
            .units
            .iter()
            .find(|u| crate::auth::same_id(&u.id, &unit_id))
            .map(|u| u.site_id.clone())
            .ok_or_else(|| {
                InvitationError::NotFound("The invited unit no longer exists.".to_string())
            })?;
        let has_household = inner.unit_occupancies.get(&unit_id).is_some_and(|rows| {
            rows.iter()
                .any(|row| row.is_active && row.end_date.is_none())
        });
        if !has_household {
            return Err(InvitationError::NoActiveHousehold);
        }
        inner.unit_invite_tokens.remove(&digest);
        let relationship = selected
            .or_else(|| HouseholdRelationship::from_input(&token_info.relationship))
            .unwrap_or(HouseholdRelationship::Other)
            .as_str()
            .to_string();

        let max_user = inner
            .users
            .iter()
            .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
            .max()
            .unwrap_or(0);
        let resident_id = (max_user + 1).to_string();
        let temp_pass = generate_temporary_password();

        let resident_user = User {
            id: resident_id.clone(),
            site_id: site_id.clone(),
            full_name: request.full_name.clone(),
            email: email_norm.clone(),
            phone: request.phone.clone().unwrap_or_else(|| "-".to_string()),
            password_hash: Some(
                crate::auth::hash_password_async(temp_pass.clone())
                    .await
                    .map_err(InvitationError::Unavailable)?,
            ),
            role: Role::HomeResident,
            must_change_password: true,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: Utc::now(),
            person_id: None,
        };
        inner.users.push(resident_user.clone());

        let member_dto = UnitMemberDto {
            resident_id: resident_id.clone(),
            full_name: request.full_name.clone(),
            relationship,
            phone: request.phone.clone().unwrap_or_else(|| "-".to_string()),
            email: email_norm.clone(),
            is_owner: false,
            occupancy_id: None,
            person_id: None,
            resident_user_id: None,
        };

        inner
            .unit_members
            .entry(unit_id.clone())
            .or_default()
            .push(member_dto.clone());

        drop(inner);

        let mut final_resident_id = resident_id.clone();
        if let Some(ref pool) = self.state.pool {
            crate::db::delete_invitation_token(pool, &digest)
                .await
                .map_err(|e| InvitationError::Unavailable(e.to_string()))?;
            crate::db::save_user(pool, &resident_user)
                .await
                .map_err(|e| {
                    InvitationError::Unavailable(format!("Failed to persist resident: {}", e))
                })?;
            if let Some(db_id) = crate::db::find_active_user_id_by_email(pool, &email_norm).await {
                final_resident_id = db_id.to_string();
            }
            crate::db::save_unit_member(
                pool,
                &site_id,
                &unit_id,
                &member_dto.full_name,
                &member_dto.relationship,
                &member_dto.phone,
                &member_dto.email,
            )
            .await
            .map_err(|e| {
                InvitationError::Unavailable(format!("Failed to persist household member: {}", e))
            })?;
        }

        Ok(HomeResidentResponse {
            resident_id: final_resident_id,
            full_name: request.full_name,
            email: email_norm,
            phone: request.phone,
            unit_id: unit_id.clone(),
            role: "HOME_RESIDENT".to_string(),
            temporary_password: temp_pass,
            permission_scope: format!("UNIT_ONLY ({})", unit_id),
            created_at: Utc::now(),
        })
    }

    pub async fn get_unit_members(&self, unit_id: &str) -> Vec<UnitMemberDto> {
        if let Some(ref pool) = self.state.pool {
            let numeric_unit_id = crate::domain::parse_id_to_i64(unit_id).unwrap_or(0);
            if let Some(members) = crate::db::list_active_unit_members(pool, numeric_unit_id).await
            {
                return members;
            }
        }

        let inner = self.state.inner.read().await;
        inner.unit_members.get(unit_id).cloned().unwrap_or_default()
    }
}

fn generate_temporary_password() -> String {
    crate::auth::generate_scoped_temporary_password(
        crate::auth::TemporaryPasswordScope::HomeResident,
    )
}
