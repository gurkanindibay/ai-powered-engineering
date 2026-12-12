//! HTTP handlers for Y4/Y6 fiscal-year assembly decision capture.

use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};

use crate::authorization::{AuthzContext, SecurityError};
use crate::models::{
    FiscalYearAssemblyDecision, Permission, RecordFiscalYearAssemblyDecisionRequest,
};
use crate::services::finance_common::{Caller, FinanceError};
use crate::services::fiscal_year_assembly_service;
use crate::state::AppState;

type ApiError = (StatusCode, Json<serde_json::Value>);

pub enum AssemblyRequestError {
    Finance(FinanceError),
    Security(SecurityError),
}

impl IntoResponse for AssemblyRequestError {
    fn into_response(self) -> Response {
        match self {
            Self::Finance(error) => fail(error).into_response(),
            Self::Security(error) => error.into_response(),
        }
    }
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

pub async fn get_fiscal_year_assembly_decision(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
) -> Result<Json<Option<FiscalYearAssemblyDecision>>, ApiError> {
    let decision = fiscal_year_assembly_service::get_assembly_decision(
        &state,
        &ctx.claims.site_id,
        fiscal_year,
    )
    .await
    .map_err(fail)?;
    Ok(Json(decision))
}

pub async fn record_fiscal_year_assembly_decision(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
    Json(req): Json<RecordFiscalYearAssemblyDecisionRequest>,
) -> Result<Json<FiscalYearAssemblyDecision>, AssemblyRequestError> {
    if req.election.is_some() {
        ctx.require(Permission::RoleGrant, &ctx.claims.site_id)
            .map_err(AssemblyRequestError::Security)?;
        if !ctx.stepped_up {
            return Err(AssemblyRequestError::Security(SecurityError::StepUp));
        }
    }
    let decision = fiscal_year_assembly_service::record_assembly_decision(
        &state,
        &Caller::from_claims(&ctx.claims),
        fiscal_year,
        req,
        &ctx.request_id,
    )
    .await
    .map_err(AssemblyRequestError::Finance)?;
    Ok(Json(decision))
}
