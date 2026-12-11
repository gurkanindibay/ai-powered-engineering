//! Accountant and auditor account endpoints (#1056): a manager acts on their own
//! site, a SaaS admin on any site.

use axum::{
    extract::{Path, State},
    Json,
};

use crate::{
    authorization::AuthzContext,
    error::AppError,
    models::{
        DataAgreement, InvitationResponse, InviteProfessionalRequest, Permission,
        ProfessionalAccount, Role,
    },
    services::professional_service::{ProfessionalError, ProfessionalService, SiteActor},
    state::AppState,
};

fn refusal(error: ProfessionalError) -> AppError {
    match error {
        ProfessionalError::Invalid(message) => AppError::validation(message),
        ProfessionalError::NotFound(message) => AppError::not_found(message),
        ProfessionalError::Conflict(message) => AppError::conflict(message),
        ProfessionalError::Unavailable(message) => {
            tracing::error!(error = %message, "Accountant or auditor request failed");
            AppError::internal("The request could not be completed")
        }
    }
}

fn own_site(ctx: &AuthzContext, permission: Permission) -> Result<SiteActor, AppError> {
    ctx.require(permission, &ctx.claims.site_id)
        .map_err(|_| AppError::forbidden("Permission denied"))?;
    Ok(actor(ctx, &ctx.claims.site_id))
}

fn any_site(ctx: &AuthzContext, site_id: &str) -> Result<SiteActor, AppError> {
    if !ctx.claims.is_saas_admin() {
        return Err(AppError::forbidden("Permission denied"));
    }
    Ok(actor(ctx, site_id))
}

fn actor(ctx: &AuthzContext, site_id: &str) -> SiteActor {
    SiteActor {
        site_id: site_id.to_string(),
        user_id: ctx.claims.sub.clone(),
        label: format!("user:{} <{}>", ctx.claims.sub, ctx.claims.email),
        role: ctx.claims.role,
        request_id: ctx.request_id.clone(),
    }
}

fn parse_role(role: &str) -> Result<Role, AppError> {
    Role::parse(&role.to_uppercase()).map_err(AppError::validation)
}

async fn list(
    state: AppState,
    actor: SiteActor,
) -> Result<Json<Vec<ProfessionalAccount>>, AppError> {
    ProfessionalService::new(state)
        .list(&actor.site_id)
        .await
        .map(Json)
        .map_err(refusal)
}

async fn invite(
    state: AppState,
    actor: SiteActor,
    input: InviteProfessionalRequest,
) -> Result<Json<InvitationResponse>, AppError> {
    ProfessionalService::new(state)
        .invite(&actor, input)
        .await
        .map(Json)
        .map_err(refusal)
}

async fn resend(
    state: AppState,
    actor: SiteActor,
    user_id: &str,
    role: &str,
) -> Result<Json<InvitationResponse>, AppError> {
    ProfessionalService::new(state)
        .resend(&actor.site_id, user_id, parse_role(role)?)
        .await
        .map(Json)
        .map_err(refusal)
}

async fn remove(
    state: AppState,
    actor: SiteActor,
    user_id: &str,
    role: &str,
) -> Result<Json<serde_json::Value>, AppError> {
    ProfessionalService::new(state)
        .remove(&actor, user_id, parse_role(role)?)
        .await
        .map_err(refusal)?;
    Ok(Json(serde_json::json!({ "status": "SUCCESS" })))
}

async fn record(
    state: AppState,
    actor: SiteActor,
    user_id: &str,
    input: DataAgreement,
) -> Result<Json<serde_json::Value>, AppError> {
    ProfessionalService::new(state)
        .record_agreement(&actor, user_id, input)
        .await
        .map_err(refusal)?;
    Ok(Json(serde_json::json!({ "status": "SUCCESS" })))
}

pub async fn list_site_professionals(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Result<Json<Vec<ProfessionalAccount>>, AppError> {
    list(state, own_site(&ctx, Permission::SiteManage)?).await
}

pub async fn invite_site_professional(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<InviteProfessionalRequest>,
) -> Result<Json<InvitationResponse>, AppError> {
    invite(state, own_site(&ctx, Permission::RoleGrant)?, input).await
}

pub async fn resend_site_professional(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((user_id, role)): Path<(String, String)>,
) -> Result<Json<InvitationResponse>, AppError> {
    resend(
        state,
        own_site(&ctx, Permission::RoleGrant)?,
        &user_id,
        &role,
    )
    .await
}

pub async fn remove_site_professional(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((user_id, role)): Path<(String, String)>,
) -> Result<Json<serde_json::Value>, AppError> {
    remove(
        state,
        own_site(&ctx, Permission::RoleGrant)?,
        &user_id,
        &role,
    )
    .await
}

pub async fn record_site_agreement(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(user_id): Path<String>,
    Json(input): Json<DataAgreement>,
) -> Result<Json<serde_json::Value>, AppError> {
    record(
        state,
        own_site(&ctx, Permission::RoleGrant)?,
        &user_id,
        input,
    )
    .await
}

pub async fn saas_list_professionals(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(site_id): Path<String>,
) -> Result<Json<Vec<ProfessionalAccount>>, AppError> {
    list(state, any_site(&ctx, &site_id)?).await
}

pub async fn saas_invite_professional(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(site_id): Path<String>,
    Json(input): Json<InviteProfessionalRequest>,
) -> Result<Json<InvitationResponse>, AppError> {
    invite(state, any_site(&ctx, &site_id)?, input).await
}

pub async fn saas_resend_professional(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((site_id, user_id, role)): Path<(String, String, String)>,
) -> Result<Json<InvitationResponse>, AppError> {
    resend(state, any_site(&ctx, &site_id)?, &user_id, &role).await
}

pub async fn saas_remove_professional(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((site_id, user_id, role)): Path<(String, String, String)>,
) -> Result<Json<serde_json::Value>, AppError> {
    remove(state, any_site(&ctx, &site_id)?, &user_id, &role).await
}

pub async fn saas_record_agreement(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((site_id, user_id)): Path<(String, String)>,
    Json(input): Json<DataAgreement>,
) -> Result<Json<serde_json::Value>, AppError> {
    record(state, any_site(&ctx, &site_id)?, &user_id, input).await
}
