//! Unit co-resident invitation and household members route handlers.

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    Json,
};

use super::site_admin::{person_error, SiteIdParam};
use crate::authorization::AuthzContext;
use crate::error::AppError;
use crate::models::ACCESS_VIEW;
use crate::models::{
    DebtorType, HomeResidentResponse, RegisterHomeResidentRequest, UnitInviteLinkResponse,
    UnitMemberDto,
};
use crate::services::finance_common::Caller;
use crate::services::home_resident_invitation_service::InvitationError;
use crate::services::kvkk_service::KvkkService;
use crate::services::{HomeResidentInvitationService, SiteAdminService};
use crate::state::AppState;

#[derive(Debug, serde::Deserialize)]
pub struct UpdateUnitMemberRequest {
    pub full_name: String,
    pub phone: String,
    pub email: String,
    #[serde(default)]
    pub relationship: Option<String>,
}

pub async fn generate_unit_invite_link(
    Path(unit_id): Path<String>,
    State(state): State<AppState>,
) -> Result<Json<UnitInviteLinkResponse>, crate::authorization::SecurityError> {
    HomeResidentInvitationService::new(state)
        .generate_unit_invite_link(&unit_id, None)
        .await
        .map(Json)
        .map_err(|error| match error {
            InvitationError::NotFound(_) => crate::authorization::SecurityError::NotFound,
            InvitationError::Conflict(_) | InvitationError::NoActiveHousehold => {
                crate::authorization::SecurityError::Conflict
            }
            _ => crate::authorization::SecurityError::Unavailable,
        })
}

pub async fn register_home_resident(
    State(state): State<AppState>,
    Json(payload): Json<RegisterHomeResidentRequest>,
) -> Result<(StatusCode, Json<HomeResidentResponse>), AppError> {
    let service = HomeResidentInvitationService::new(state);
    let res = service.register_home_resident(payload).await?;
    Ok((StatusCode::CREATED, Json(res)))
}

pub async fn get_unit_members(
    Path(unit_id): Path<String>,
    State(state): State<AppState>,
) -> Json<Vec<UnitMemberDto>> {
    let service = HomeResidentInvitationService::new(state);
    Json(service.get_unit_members(&unit_id).await)
}

/// The current tenant of the caller's own flat: name and move-in date only.
/// The route policy limits it to the flat's owner; each read is access-logged.
pub async fn get_unit_tenant(
    State(state): State<AppState>,
    ctx: AuthzContext,
    scope: crate::tenancy::TenantScope,
    Path(unit_id): Path<String>,
) -> Result<Json<crate::models::UnitTenantResponse>, AppError> {
    let site_id = scope.pinned(None)?;
    let history = SiteAdminService::new(state.clone())
        .get_unit_occupancy_history(&site_id, &unit_id)
        .await
        .map_err(person_error)?;
    let tenant = history
        .into_iter()
        .find(|item| item.is_active && item.role == DebtorType::Tenant)
        .map(|item| {
            Ok::<_, chrono::ParseError>(crate::models::UnitTenantSummary {
                move_in_date: item.start_date.parse()?,
                full_name: item.person_name,
            })
        })
        .transpose()
        .map_err(|e| AppError::internal(crate::error::sanitized("Internal error", &e)))?;
    KvkkService::new(&state)
        .log_access(
            &Caller::from_claims(&ctx.claims),
            ACCESS_VIEW,
            "UNIT_TENANT",
            Some(&unit_id),
            None,
        )
        .await
        .map_err(|e| AppError::internal(crate::error::sanitized("Internal error", &e)))?;
    Ok(Json(crate::models::UnitTenantResponse { tenant }))
}

pub async fn add_unit_member(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path(unit_id): Path<String>,
    Query(q): Query<SiteIdParam>,
    Json(payload): Json<crate::models::AddUnitMemberRequest>,
) -> Result<(StatusCode, Json<UnitMemberDto>), AppError> {
    let site_id = scope.pinned(q.site_id)?;
    let relationship = payload
        .relationship
        .clone()
        .unwrap_or_else(|| "OTHER".to_string());
    add_unit_member_by_ref(&state, &site_id, &unit_id, &payload.person, &relationship).await
}

pub async fn delete_unit_member(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path((unit_id, resident_id)): Path<(String, String)>,
    Query(q): Query<SiteIdParam>,
) -> Result<StatusCode, AppError> {
    let site_id = scope.pinned(q.site_id)?;
    let service = SiteAdminService::new(state);
    service
        .delete_unit_member(&site_id, &unit_id, &resident_id)
        .await
        .map(|_| StatusCode::NO_CONTENT)
        .map_err(person_error)
}

pub async fn update_unit_member(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path((unit_id, resident_id)): Path<(String, String)>,
    Query(q): Query<SiteIdParam>,
    Json(payload): Json<UpdateUnitMemberRequest>,
) -> Result<StatusCode, AppError> {
    let site_id = scope.pinned(q.site_id)?;
    let service = SiteAdminService::new(state);
    let relationship = payload.relationship.unwrap_or_else(|| "OTHER".to_string());
    service
        .update_unit_member(
            &site_id,
            &unit_id,
            &resident_id,
            &payload.full_name,
            &payload.phone,
            &payload.email,
            &relationship,
        )
        .await
        .map(|_| StatusCode::OK)
        .map_err(person_error)
}

/// Adds a household member by person reference; the card is resolved in the same
/// transaction as the membership.
async fn add_unit_member_by_ref(
    state: &AppState,
    site_id: &str,
    unit_id: &str,
    person: &crate::models::PersonRef,
    relationship: &str,
) -> Result<(StatusCode, Json<UnitMemberDto>), AppError> {
    use crate::services::person_service::{AddUnitMemberError, PersonService};
    let code =
        crate::domain::household_relationship::HouseholdRelationship::from_input(relationship)
            .ok_or_else(|| {
                AppError::validation(crate::domain::household_relationship::UNKNOWN_RELATIONSHIP)
            })?
            .as_str();
    let member = PersonService::new(state)
        .add_unit_member_ref(site_id, unit_id, person, code)
        .await
        .map_err(|error| match error {
            AddUnitMemberError::DatabaseRequired => {
                AppError::unavailable("Person records need the database")
            }
            AddUnitMemberError::UnitNotFound(_) => AppError::not_found("Unit not found"),
            AddUnitMemberError::Person(person_error) => {
                super::site_admin::person_api_error(person_error)
            }
            AddUnitMemberError::NoCurrentOccupant => {
                AppError::conflict("The unit has no current household to join")
            }
            AddUnitMemberError::Storage(detail) => {
                tracing::error!(error = %detail, "Household member storage failure");
                AppError::unavailable("Household storage unavailable")
            }
        })?;
    Ok((StatusCode::CREATED, Json(member)))
}
