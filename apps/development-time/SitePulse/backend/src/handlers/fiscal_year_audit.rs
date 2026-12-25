//! HTTP handlers for Y3 audit report signature and RL-5 audit board settings.

use axum::{
    body::Bytes,
    extract::{Path, State},
    http::{header, StatusCode},
    response::{IntoResponse, Response},
    Json,
};

use crate::authorization::AuthzContext;
use crate::models::{
    AuditBoardSettings, FiscalYearAuditReportView, SignAuditReportRequest, ACCESS_EXPORT,
    ACCESS_VIEW,
};
use crate::services::finance_common::{Caller, FinanceError};
use crate::services::fiscal_year_audit_service;
use crate::services::kvkk_service::KvkkService;
use crate::services::receipt_document::{render_text_document, TextDocument};
use crate::state::AppState;

type ApiError = (StatusCode, Json<serde_json::Value>);

fn fail(e: FinanceError) -> ApiError {
    let status = match e {
        FinanceError::NotFound(_) => StatusCode::NOT_FOUND,
        FinanceError::Invalid(_) => StatusCode::BAD_REQUEST,
        FinanceError::Conflict(_) => StatusCode::CONFLICT,
        FinanceError::Forbidden(_) | FinanceError::StepUp(_) => StatusCode::FORBIDDEN,
        FinanceError::Unavailable(_) => StatusCode::SERVICE_UNAVAILABLE,
    };
    (
        status,
        Json(serde_json::json!({ "status": "ERROR", "message": e.to_string() })),
    )
}

fn pdf(doc: &TextDocument, filename: &str) -> Result<Response, ApiError> {
    let bytes =
        render_text_document(doc).map_err(|e| fail(FinanceError::Unavailable(e.to_string())))?;
    let disposition = format!("attachment; filename=\"{filename}.pdf\"");
    Ok((
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, "application/pdf".to_string()),
            (header::CONTENT_DISPOSITION, disposition),
        ],
        Bytes::from(bytes),
    )
        .into_response())
}

pub async fn get_fiscal_year_audit_report(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
) -> Result<Json<FiscalYearAuditReportView>, ApiError> {
    let report =
        fiscal_year_audit_service::get_audit_report(&state, &ctx.claims.site_id, fiscal_year)
            .await
            .map_err(fail)?;
    KvkkService::new(&state)
        .log_access(
            &Caller::from_claims(&ctx.claims),
            ACCESS_VIEW,
            "YEAR_AUDIT_REPORT",
            None,
            None,
        )
        .await
        .map_err(fail)?;
    Ok(Json(
        fiscal_year_audit_service::audit_report_view(&state, report).await,
    ))
}

pub async fn sign_fiscal_year_audit_report(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
    Json(req): Json<SignAuditReportRequest>,
) -> Result<Json<FiscalYearAuditReportView>, ApiError> {
    let report = fiscal_year_audit_service::sign_audit_report(
        &state,
        &Caller::from_claims(&ctx.claims),
        fiscal_year,
        req,
        &ctx.request_id,
    )
    .await
    .map_err(fail)?;
    Ok(Json(
        fiscal_year_audit_service::audit_report_view(&state, report).await,
    ))
}

pub async fn fiscal_year_audit_report_pdf(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
) -> Result<Response, ApiError> {
    let pack =
        fiscal_year_audit_service::audit_report_pdf(&state, &ctx.claims.site_id, fiscal_year)
            .await
            .map_err(fail)?;
    KvkkService::new(&state)
        .log_access(
            &Caller::from_claims(&ctx.claims),
            ACCESS_EXPORT,
            "YEAR_AUDIT_REPORT",
            None,
            None,
        )
        .await
        .map_err(fail)?;
    pdf(&pack.document, &pack.filename)
}

pub async fn update_audit_board_settings(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(settings): Json<AuditBoardSettings>,
) -> Result<Json<AuditBoardSettings>, ApiError> {
    let saved = fiscal_year_audit_service::save_audit_board_settings(
        &state,
        &Caller::from_claims(&ctx.claims),
        settings,
        &ctx.request_id,
    )
    .await
    .map_err(fail)?;
    Ok(Json(saved))
}
