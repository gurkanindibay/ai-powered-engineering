//! Year page and year close wizard endpoints (UX-9, Y2).

use axum::{
    extract::{Path, Query, State},
    Json,
};

use crate::authorization::AuthzContext;
use crate::error::AppError;
use crate::models::{
    CloseFiscalYearRequest, FiscalYearDetail, FiscalYearOverview, FiscalYearSnapshot,
};
use crate::services::finance_common::{Caller, FinanceError};
use crate::services::fiscal_year_close_service::FiscalYearCloseService;
use crate::state::AppState;

fn refusal(error: FinanceError, site_id: &str) -> AppError {
    match error {
        FinanceError::Invalid(message) => AppError::validation(message),
        FinanceError::NotFound(message) => AppError::not_found(message),
        FinanceError::Conflict(message) => AppError::conflict(message),
        FinanceError::Forbidden(message) | FinanceError::StepUp(message) => {
            AppError::forbidden(message)
        }
        FinanceError::Unavailable(message) => {
            tracing::error!(error = %message, site_id, "Fiscal year request failed");
            AppError::internal("The fiscal year request could not be completed")
        }
    }
}

#[derive(Debug, Default, serde::Deserialize)]
pub struct FiscalYearListQuery {
    /// Also return the running years, which have no stored record yet (UX-3).
    #[serde(default)]
    pub include_open: bool,
}

pub async fn list_fiscal_years(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(query): Query<FiscalYearListQuery>,
) -> Json<Vec<FiscalYearOverview>> {
    let service = FiscalYearCloseService::new(&state);
    Json(if query.include_open {
        service.timeline(&ctx.claims.site_id).await
    } else {
        service.list(&ctx.claims.site_id).await
    })
}

pub async fn get_fiscal_year(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(year): Path<i32>,
) -> Result<Json<FiscalYearDetail>, AppError> {
    FiscalYearCloseService::new(&state)
        .detail(&ctx.claims.site_id, year)
        .await
        .map(Json)
        .map_err(|error| refusal(error, &ctx.claims.site_id))
}

pub async fn start_fiscal_year_close(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(year): Path<i32>,
) -> Result<Json<FiscalYearOverview>, AppError> {
    FiscalYearCloseService::new(&state)
        .start_closing(&Caller::from_claims(&ctx.claims), year, &ctx.request_id)
        .await
        .map(Json)
        .map_err(|error| refusal(error, &ctx.claims.site_id))
}

pub async fn preview_fiscal_year_close(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(year): Path<i32>,
) -> Result<Json<FiscalYearSnapshot>, AppError> {
    FiscalYearCloseService::new(&state)
        .preview(&Caller::from_claims(&ctx.claims), year)
        .await
        .map(Json)
        .map_err(|error| refusal(error, &ctx.claims.site_id))
}

pub async fn close_fiscal_year(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(year): Path<i32>,
    body: Option<Json<CloseFiscalYearRequest>>,
) -> Result<Json<FiscalYearSnapshot>, AppError> {
    let request = body.map(|Json(value)| value).unwrap_or_default();
    FiscalYearCloseService::new(&state)
        .close(
            &Caller::from_claims(&ctx.claims),
            year,
            &request,
            &ctx.request_id,
        )
        .await
        .map(Json)
        .map_err(|error| refusal(error, &ctx.claims.site_id))
}
