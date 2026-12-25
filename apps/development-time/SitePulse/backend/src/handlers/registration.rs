//! Registration approval and invitation link route handlers.

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    Json,
};

use super::site_admin::SiteIdParam;
use crate::models::{
    ApprovalResultResponse, PendingRegistrationResponse, RegistrationDecisionResponse,
    SiteInvitationLinkResponse,
    SubmitSelfRegistrationRequest,
};
use crate::services::RegistrationApprovalService;
use crate::state::AppState;

pub async fn generate_registration_link(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Query(q): Query<SiteIdParam>,
) -> Result<Json<SiteInvitationLinkResponse>, crate::error::AppError> {
    let site_id = scope.pinned(q.site_id)?;
    let service = RegistrationApprovalService::new(state);
    Ok(Json(service.generate_invitation_link(&site_id).await?))
}

pub async fn check_invitation(
    State(state): State<AppState>,
    Json(payload): Json<crate::models::InvitationCheckRequest>,
) -> Result<Json<crate::models::InvitationCheckResponse>, crate::error::AppError> {
    let service = RegistrationApprovalService::new(state);
    Ok(Json(service.check_invitation(payload).await?))
}

pub async fn submit_self_registration(
    Path(slug): Path<String>,
    State(state): State<AppState>,
    Json(payload): Json<SubmitSelfRegistrationRequest>,
) -> Result<(StatusCode, Json<PendingRegistrationResponse>), crate::error::AppError> {
    let service = RegistrationApprovalService::new(state);
    let res = service.submit_self_registration(&slug, payload).await?;
    Ok((StatusCode::CREATED, Json(res)))
}

pub async fn get_pending_registrations(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Query(q): Query<SiteIdParam>,
) -> Result<Json<Vec<PendingRegistrationResponse>>, crate::tenancy::TenantDenied> {
    let site_id = scope.pinned(q.site_id)?;
    let service = RegistrationApprovalService::new(state);
    Ok(Json(service.get_pending_registrations(&site_id).await))
}

/// Approved and rejected requests, with who decided, when and why.
pub async fn get_registration_history(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Query(q): Query<SiteIdParam>,
) -> Result<Json<Vec<RegistrationDecisionResponse>>, crate::tenancy::TenantDenied> {
    let site_id = scope.pinned(q.site_id)?;
    let service = RegistrationApprovalService::new(state);
    Ok(Json(service.get_registration_history(&site_id).await))
}

/// Optional body of the approval route.
#[derive(Debug, Default, serde::Deserialize)]
pub struct ApproveRegistrationRequest {
    /// An existing person card to link instead of creating one.
    #[serde(default)]
    pub person_id: Option<i64>,
    /// The date a tenant moves in; today when omitted. Never in the future.
    #[serde(default)]
    pub effective_date: Option<chrono::NaiveDate>,
}

const MAX_APPROVAL_BODY_BYTES: usize = 4096;

pub async fn approve_registration(
    Path(request_id): Path<String>,
    State(state): State<AppState>,
    ctx: crate::authorization::AuthzContext,
    body: axum::body::Bytes,
) -> Result<Json<ApprovalResultResponse>, crate::authorization::SecurityError> {
    if body.len() > MAX_APPROVAL_BODY_BYTES {
        return Err(crate::authorization::SecurityError::BadRequest);
    }
    // The body is optional: `{"person_id": n}` links the request to an existing card,
    // `effective_date` backdates a tenant's move-in.
    let request = if body.is_empty() {
        ApproveRegistrationRequest::default()
    } else {
        serde_json::from_slice::<ApproveRegistrationRequest>(&body)
            .map_err(|_| crate::authorization::SecurityError::BadRequest)?
    };
    // tenant-scope: checked in RegistrationApprovalService::approve_registration
    // (ctx.require on the caller's site; SQL filters request_id AND site_id).
    RegistrationApprovalService::new(state)
        .approve_registration_with(&ctx, &request_id, request.person_id, request.effective_date)
        .await
        .map(Json)
}

/// Optional body of the rejection route.
#[derive(Debug, serde::Deserialize)]
pub struct RejectRegistrationRequest {
    /// Why the manager rejected the request (optional, at most 500 characters).
    #[serde(default)]
    pub reason: Option<String>,
}

/// Longest accepted rejection reason, in characters (matches the column width).
pub const MAX_REJECTION_REASON_CHARS: usize = 500;

/// Trims the reason; blank means "none given", over-long is a bad request.
pub fn normalize_rejection_reason(
    reason: Option<String>,
) -> Result<Option<String>, crate::authorization::SecurityError> {
    let Some(reason) = reason else {
        return Ok(None);
    };
    let trimmed = reason.trim();
    if trimmed.chars().count() > MAX_REJECTION_REASON_CHARS {
        return Err(crate::authorization::SecurityError::BadRequest);
    }
    Ok((!trimmed.is_empty()).then(|| trimmed.to_string()))
}

pub async fn reject_registration(
    Path(request_id): Path<String>,
    State(state): State<AppState>,
    ctx: crate::authorization::AuthzContext,
    body: axum::body::Bytes,
) -> Result<Json<PendingRegistrationResponse>, crate::authorization::SecurityError> {
    if body.len() > MAX_APPROVAL_BODY_BYTES {
        return Err(crate::authorization::SecurityError::BadRequest);
    }
    // The body is optional: `{"reason": "..."}` records why the request was rejected.
    let reason = if body.is_empty() {
        None
    } else {
        normalize_rejection_reason(
            serde_json::from_slice::<RejectRegistrationRequest>(&body)
                .map_err(|_| crate::authorization::SecurityError::BadRequest)?
                .reason,
        )?
    };
    // tenant-scope: checked in RegistrationApprovalService::reject_registration
    // (ctx.require on the caller's site; SQL filters request_id AND site_id).
    RegistrationApprovalService::new(state)
        .reject_registration(&ctx, &request_id, reason.as_deref())
        .await
        .map(Json)
}

#[cfg(test)]
mod tests {
    use super::{normalize_rejection_reason, MAX_REJECTION_REASON_CHARS};

    #[test]
    fn rejection_reason_is_trimmed_and_blank_means_none() {
        assert_eq!(normalize_rejection_reason(None).unwrap(), None);
        assert_eq!(
            normalize_rejection_reason(Some("   ".into())).unwrap(),
            None
        );
        assert_eq!(
            normalize_rejection_reason(Some("  Unit not found  ".into())).unwrap(),
            Some("Unit not found".to_string())
        );
    }

    #[test]
    fn rejection_reason_longer_than_the_column_is_a_bad_request() {
        let at_limit = "a".repeat(MAX_REJECTION_REASON_CHARS);
        assert!(normalize_rejection_reason(Some(at_limit))
            .unwrap()
            .is_some());
        let too_long = "a".repeat(MAX_REJECTION_REASON_CHARS + 1);
        assert!(normalize_rejection_reason(Some(too_long)).is_err());
    }
}
