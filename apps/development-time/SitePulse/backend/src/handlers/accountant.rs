//! Accountant site assignments and per-case contact access handlers (RL-1, RL-4).

use axum::{
    extract::{Path, State},
    Json,
};
use serde::Deserialize;

use crate::{
    authorization::{AuthzContext, SecurityError},
    error::AppError,
    models::{AccountantContactGrant, ModeActor},
    services::{accountant_service, finance_common::Caller, site_mode_service},
    state::AppState,
};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SiteAccountantAssignmentRequest {
    pub user_id: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SaasAccountantAssignmentRequest {
    pub user_id: String,
    pub site_id: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct GrantAccountantContactAccessRequest {
    pub accountant_id: String,
    #[serde(default = "default_grant_hours")]
    pub duration_hours: i64,
    pub reason: String,
}

fn default_grant_hours() -> i64 {
    24
}

/// The site mode follows who has an accountant (SM-1).
async fn follow_accountant(state: &AppState, ctx: &AuthzContext, site_id: &str) {
    let actor = ModeActor::user(&ctx.claims.sub, ctx.claims.role.as_str(), &ctx.request_id);
    site_mode_service::after_accountant_change(state, site_id, actor).await;
}

/// Assigns an accountant to the caller's site (RL-1).
pub async fn assign_site_accountant(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<SiteAccountantAssignmentRequest>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    ctx.require(crate::models::Permission::RoleGrant, &ctx.claims.site_id)?;
    accountant_service::assign_accountant_site(&state, &input.user_id, &ctx.claims.site_id).await?;
    follow_accountant(&state, &ctx, &ctx.claims.site_id).await;
    Ok(Json(serde_json::json!({ "status": "SUCCESS" })))
}

/// Removes an accountant assignment from the caller's site (RL-1).
pub async fn unassign_site_accountant(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(user_id): Path<String>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    ctx.require(crate::models::Permission::RoleGrant, &ctx.claims.site_id)?;
    accountant_service::unassign_accountant_site(&state, &user_id, &ctx.claims.site_id).await?;
    follow_accountant(&state, &ctx, &ctx.claims.site_id).await;
    Ok(Json(serde_json::json!({ "status": "SUCCESS" })))
}

/// Assigns an accountant to any active site as SaaS admin (RL-1).
pub async fn saas_assign_accountant(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<SaasAccountantAssignmentRequest>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    if !ctx.claims.is_saas_admin() {
        return Err(SecurityError::Forbidden);
    }
    accountant_service::assign_accountant_site(&state, &input.user_id, &input.site_id).await?;
    follow_accountant(&state, &ctx, &input.site_id).await;
    Ok(Json(serde_json::json!({ "status": "SUCCESS" })))
}

/// Unassigns an accountant from a site as SaaS admin (RL-1).
pub async fn saas_unassign_accountant(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<SaasAccountantAssignmentRequest>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    if !ctx.claims.is_saas_admin() {
        return Err(SecurityError::Forbidden);
    }
    accountant_service::unassign_accountant_site(&state, &input.user_id, &input.site_id).await?;
    follow_accountant(&state, &ctx, &input.site_id).await;
    Ok(Json(serde_json::json!({ "status": "SUCCESS" })))
}

/// Grants time-limited, per-case contact data access to an accountant (RL-4).
pub async fn grant_accountant_contact_access(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(case_id): Path<i64>,
    Json(input): Json<GrantAccountantContactAccessRequest>,
) -> Result<Json<AccountantContactGrant>, AppError> {
    let caller = Caller::from_claims(&ctx.claims);
    let grant = accountant_service::grant_case_contact_access(
        &state,
        &caller,
        case_id,
        &input.accountant_id,
        input.duration_hours,
        &input.reason,
    )
    .await?;
    Ok(Json(grant))
}

/// Revokes an accountant's per-case contact data grant (RL-4).
pub async fn revoke_accountant_contact_access(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((case_id, grant_id)): Path<(i64, String)>,
) -> Result<Json<serde_json::Value>, AppError> {
    let caller = Caller::from_claims(&ctx.claims);
    accountant_service::revoke_case_contact_access(&state, &caller, case_id, &grant_id).await?;
    Ok(Json(serde_json::json!({ "status": "SUCCESS" })))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ContactAccessRequestInput {
    pub site_id: String,
    #[serde(default)]
    pub unit_id: Option<String>,
    pub reason: String,
}

/// Lets an assigned accountant send an in-app contact access request to the
/// site manager (UX10-11 / J-ACC-10).
pub async fn request_accountant_contact_access(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<ContactAccessRequestInput>,
) -> Result<Json<serde_json::Value>, AppError> {
    let caller = Caller::from_claims(&ctx.claims);
    let notified = accountant_service::request_contact_access(
        &state,
        &caller,
        &input.site_id,
        input.unit_id.as_deref(),
        &input.reason,
    )
    .await?;
    Ok(Json(serde_json::json!({
        "status": "SENT",
        "notified_managers": notified,
    })))
}
