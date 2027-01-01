//! HTTP handlers for the 8-part year-end pack PDF (FY-3) and final per-unit
//! year statements (FY-4).

use axum::{
    body::Bytes,
    extract::{Path, Query, State},
    http::{header, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use serde::Deserialize;

use crate::authorization::AuthzContext;
use crate::models::{FiscalYearUnitStatementView, ACCESS_EXPORT, ACCESS_VIEW};
use crate::services::finance_common::{Caller, FinanceError};
use crate::services::fiscal_year_pack_service;
use crate::services::kvkk_service::KvkkService;
use crate::services::receipt_document::{render_text_document, TextDocument};
use crate::state::AppState;

type ApiError = (StatusCode, Json<serde_json::Value>);

#[derive(Debug, Deserialize)]
pub struct YearEndPackQuery {
    pub version: Option<i32>,
}

fn caller(ctx: &AuthzContext) -> Caller {
    Caller::from_claims(&ctx.claims)
}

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

async fn log_access(
    state: &AppState,
    ctx: &AuthzContext,
    action: &str,
    resource: &str,
    unit_id: Option<&str>,
) -> Result<(), ApiError> {
    KvkkService::new(state)
        .log_access(&caller(ctx), action, resource, unit_id, None)
        .await
        .map(|_| ())
        .map_err(fail)
}

pub async fn fiscal_year_end_pack(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
    Query(query): Query<YearEndPackQuery>,
) -> Result<Response, ApiError> {
    let pack = fiscal_year_pack_service::year_end_pack(
        &state,
        &ctx.claims.site_id,
        fiscal_year,
        query.version,
    )
    .await
    .map_err(fail)?;
    log_access(&state, &ctx, ACCESS_EXPORT, "YEAR_END_PACK", None).await?;
    pdf(&pack.document, &pack.filename)
}

pub async fn fiscal_year_unit_statements(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
) -> Result<Json<Vec<FiscalYearUnitStatementView>>, ApiError> {
    let statements =
        fiscal_year_pack_service::unit_year_statements(&state, &ctx.claims.site_id, fiscal_year)
            .await
            .map_err(fail)?;
    log_access(&state, &ctx, ACCESS_VIEW, "YEAR_UNIT_STATEMENTS", None).await?;
    Ok(Json(statements))
}

pub async fn fiscal_year_unit_statement(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((fiscal_year, unit_id)): Path<(i32, String)>,
) -> Response {
    // Unit snapshots aggregate all occupants' liabilities. Only finance staff
    // may read them until a person-scoped annual snapshot is available.
    let view = match fiscal_year_pack_service::unit_year_statement(
        &state,
        &ctx.claims.site_id,
        fiscal_year,
        &unit_id,
    )
    .await
    {
        Ok(view) => view,
        Err(err) => return fail(err).into_response(),
    };
    if let Err(err) = log_access(
        &state,
        &ctx,
        ACCESS_VIEW,
        "YEAR_UNIT_STATEMENT",
        Some(&unit_id),
    )
    .await
    {
        return err.into_response();
    }
    Json(view).into_response()
}

pub async fn fiscal_year_unit_statements_pdf(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
) -> Response {
    let pack = match fiscal_year_pack_service::all_unit_statements_pdf(
        &state,
        &ctx.claims.site_id,
        fiscal_year,
    )
    .await
    {
        Ok(pack) => pack,
        Err(err) => return fail(err).into_response(),
    };
    if let Err(err) = log_access(&state, &ctx, ACCESS_EXPORT, "YEAR_UNIT_STATEMENTS", None).await {
        return err.into_response();
    }
    match pdf(&pack.document, &pack.filename) {
        Ok(res) => res,
        Err(err) => err.into_response(),
    }
}

pub async fn fiscal_year_unit_statement_pdf(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((fiscal_year, unit_id)): Path<(i32, String)>,
) -> Response {
    // Unit snapshots aggregate all occupants' liabilities. Only finance staff
    // may read them until a person-scoped annual snapshot is available.
    let pack = match fiscal_year_pack_service::unit_year_statement_pdf(
        &state,
        &ctx.claims.site_id,
        fiscal_year,
        &unit_id,
    )
    .await
    {
        Ok(pack) => pack,
        Err(err) => return fail(err).into_response(),
    };
    if let Err(err) = log_access(
        &state,
        &ctx,
        ACCESS_EXPORT,
        "YEAR_UNIT_STATEMENT",
        Some(&unit_id),
    )
    .await
    {
        return err.into_response();
    }
    match pdf(&pack.document, &pack.filename) {
        Ok(res) => res,
        Err(err) => err.into_response(),
    }
}
