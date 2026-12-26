//! Opening balances of a site that joins mid-year (SPEC-010, #1739).

use axum::{extract::State, Json};

use crate::authorization::AuthzContext;
use crate::error::AppError;
use crate::models::{CorrectOpeningRequest, OpeningBalanceView, SaveOpeningRequest};
use crate::services::finance_common::{Caller, FinanceError};
use crate::services::opening_balance_service::OpeningBalanceService;
use crate::services::opening_correction;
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
            tracing::error!(error = %message, site_id, "Opening balance request failed");
            AppError::internal("The opening balance request could not be completed")
        }
    }
}

pub async fn get_opening_balances(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<OpeningBalanceView> {
    Json(
        OpeningBalanceService::new(&state)
            .get(&ctx.claims.site_id)
            .await,
    )
}

pub async fn save_opening_balances(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(request): Json<SaveOpeningRequest>,
) -> Result<Json<OpeningBalanceView>, AppError> {
    OpeningBalanceService::new(&state)
        .save_draft(&Caller::from_claims(&ctx.claims), request)
        .await
        .map(Json)
        .map_err(|error| refusal(error, &ctx.claims.site_id))
}

pub async fn correct_opening_balances(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(request): Json<CorrectOpeningRequest>,
) -> Result<Json<OpeningBalanceView>, AppError> {
    opening_correction::correct(&state, &Caller::from_claims(&ctx.claims), request)
        .await
        .map(Json)
        .map_err(|error| refusal(error, &ctx.claims.site_id))
}

pub async fn confirm_opening_balances(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Result<Json<OpeningBalanceView>, AppError> {
    OpeningBalanceService::new(&state)
        .confirm(&Caller::from_claims(&ctx.claims))
        .await
        .map(Json)
        .map_err(|error| refusal(error, &ctx.claims.site_id))
}
