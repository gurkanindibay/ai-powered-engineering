//! SaaS multi-tenancy route handlers.

use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use serde_json::json;

use crate::error::AppError;
use crate::models::{
    RegisterSiteRequest, SaasGlobalStatsDto, SaasSiteSummaryDto, SiteAdminPasswordResetResponse,
    SiteRegistrationResponse, UpdateSiteRequest,
};
use crate::services::SaasTenantService;
use crate::state::AppState;

pub async fn register_site(
    State(state): State<AppState>,
    Json(payload): Json<RegisterSiteRequest>,
) -> Result<(StatusCode, Json<SiteRegistrationResponse>), AppError> {
    let service = SaasTenantService::new(state);
    let res = service.register_site(payload).await?;
    Ok((StatusCode::CREATED, Json(res)))
}

pub async fn get_all_sites(State(state): State<AppState>) -> Json<Vec<SaasSiteSummaryDto>> {
    let service = SaasTenantService::new(state);
    Json(service.get_all_sites().await)
}

pub async fn get_saas_stats(State(state): State<AppState>) -> Json<SaasGlobalStatsDto> {
    let service = SaasTenantService::new(state);
    Json(service.get_global_stats().await)
}

pub async fn delete_site(
    Path(site_id): Path<String>,
    State(state): State<AppState>,
) -> Result<impl IntoResponse, AppError> {
    let service = SaasTenantService::new(state);
    service.delete_site(&site_id).await?;
    Ok((
        StatusCode::OK,
        Json(json!({
            "success": true,
            "message": format!("Site '{}' successfully deleted", site_id)
        })),
    ))
}

pub async fn update_site(
    Path(site_id): Path<String>,
    State(state): State<AppState>,
    Json(payload): Json<UpdateSiteRequest>,
) -> Result<(StatusCode, Json<SaasSiteSummaryDto>), AppError> {
    let service = SaasTenantService::new(state);
    let res = service.update_site(&site_id, payload).await?;
    Ok((StatusCode::OK, Json(res)))
}

pub async fn reset_site_admin_password(
    Path(site_id): Path<String>,
    State(state): State<AppState>,
) -> Result<(StatusCode, Json<SiteAdminPasswordResetResponse>), AppError> {
    let service = SaasTenantService::new(state);
    let res = service.reset_site_admin_password(&site_id).await?;
    Ok((StatusCode::OK, Json(res)))
}
