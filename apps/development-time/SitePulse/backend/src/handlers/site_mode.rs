//! Simple or standard site mode (#1001), for the caller's own site.

use axum::{extract::State, Json};
use sitepulse_domain::domain::FinanceError;

use crate::{
    error::AppError,
    models::{ModeActor, Permission, SiteModeResponse, UpdateSiteModeRequest},
    state::AppState,
};

use crate::authorization::AuthzContext;
use crate::services::site_mode_service;

fn actor(ctx: &AuthzContext) -> ModeActor {
    ModeActor::user(&ctx.claims.sub, ctx.claims.role.as_str(), &ctx.request_id)
}

fn failure(error: &FinanceError) -> AppError {
    tracing::error!(error = %error, "Site mode request failed");
    AppError::internal("The site mode could not be read or saved")
}

fn for_caller(ctx: &AuthzContext, response: SiteModeResponse) -> SiteModeResponse {
    SiteModeResponse {
        can_switch: ctx
            .require(Permission::SiteManage, &ctx.claims.site_id)
            .is_ok(),
        ..response
    }
}

pub async fn get_site_mode(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Result<Json<SiteModeResponse>, AppError> {
    site_mode_service::describe(&state, &ctx.claims.site_id, &ctx.request_id)
        .await
        .map(|response| Json(for_caller(&ctx, response)))
        .map_err(|e| failure(&e))
}

pub async fn update_site_mode(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<UpdateSiteModeRequest>,
) -> Result<Json<SiteModeResponse>, AppError> {
    site_mode_service::switch(&state, &ctx.claims.site_id, input.mode, &actor(&ctx))
        .await
        .map(|response| Json(for_caller(&ctx, response)))
        .map_err(|e| failure(&e))
}
