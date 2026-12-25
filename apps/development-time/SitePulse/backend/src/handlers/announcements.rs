//! Site announcements: publishing, and the manager's list, edit and withdraw.

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde::Deserialize;

use super::payments_phase3::{api_error, caller, fail, ok, ApiResult};
use crate::authorization::AuthzContext;
use crate::models::SiteAnnouncementList;
use crate::services::announcement_service::{validate_announcement, AnnouncementService};
use crate::services::finance_common::Caller;
use crate::services::notification_service::NotificationService;
use crate::state::AppState;
use crate::tenancy::{TenantDenied, TenantScope};

#[derive(Debug, Deserialize)]
pub struct CreateAnnouncementRequest {
    pub site_id: String,
    pub title: String,
    pub body: String,
}

#[derive(Debug, Deserialize)]
pub struct AnnouncementSiteQuery {
    pub site_id: Option<String>,
}

/// The caller acting on the site the request names, once the scope allows it.
pub(super) fn acting_on(
    scope: TenantScope,
    ctx: &AuthzContext,
    site_id: Option<String>,
) -> Result<Caller, TenantDenied> {
    let mut actor = caller(ctx);
    actor.site_id = scope.pinned(site_id)?;
    Ok(actor)
}

pub async fn create_announcement(
    State(state): State<AppState>,
    scope: TenantScope,
    ctx: AuthzContext,
    Json(req): Json<CreateAnnouncementRequest>,
) -> Response {
    let actor = match acting_on(scope, &ctx, Some(req.site_id)) {
        Ok(actor) => actor,
        Err(denied) => return denied.json().into_response(),
    };
    if let Err(error) = validate_announcement(&req.title, &req.body) {
        return api_error(StatusCode::BAD_REQUEST, error.to_string()).into_response();
    }
    match NotificationService::new(&state)
        .broadcast(
            &actor,
            "NOTICE_BOARD",
            "ANNOUNCEMENT",
            &req.title,
            &req.body,
        )
        .await
    {
        Ok(notification) => (StatusCode::CREATED, Json(notification)).into_response(),
        Err(error) => fail(error).into_response(),
    }
}

/// The published (not withdrawn) announcements of the manager's site.
pub async fn list_announcements(
    State(state): State<AppState>,
    scope: TenantScope,
    ctx: AuthzContext,
    Query(q): Query<AnnouncementSiteQuery>,
) -> Response {
    let actor = match acting_on(scope, &ctx, q.site_id) {
        Ok(actor) => actor,
        Err(denied) => return denied.json().into_response(),
    };
    Json::<SiteAnnouncementList>(
        AnnouncementService::new(&state)
            .site_announcements(&actor.site_id)
            .await,
    )
    .into_response()
}

pub async fn update_announcement(
    State(state): State<AppState>,
    scope: TenantScope,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<CreateAnnouncementRequest>,
) -> Response {
    let actor = match acting_on(scope, &ctx, Some(req.site_id)) {
        Ok(actor) => actor,
        Err(denied) => return denied.json().into_response(),
    };
    let result: ApiResult<()> = ok(AnnouncementService::new(&state)
        .edit(&actor, id, &req.title, &req.body)
        .await);
    result.into_response()
}

pub async fn withdraw_announcement(
    State(state): State<AppState>,
    scope: TenantScope,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Query(q): Query<AnnouncementSiteQuery>,
) -> Response {
    let actor = match acting_on(scope, &ctx, q.site_id) {
        Ok(actor) => actor,
        Err(denied) => return denied.json().into_response(),
    };
    let result: ApiResult<()> = ok(AnnouncementService::new(&state).withdraw(&actor, id).await);
    result.into_response()
}
