//! Accountant board endpoint (UX-7).

use axum::{extract::State, Extension, Json};

use crate::auth::Claims;
use crate::error::AppError;
use crate::models::AccountantBoardRow;
use crate::services::accountant_board_service::AccountantBoardService;
use crate::services::finance_common::FinanceError;
use crate::state::AppState;

fn refusal(error: FinanceError) -> AppError {
    match error {
        FinanceError::Invalid(message) => AppError::validation(message),
        FinanceError::NotFound(message) => AppError::not_found(message),
        FinanceError::Conflict(message) => AppError::conflict(message),
        FinanceError::Forbidden(message) | FinanceError::StepUp(message) => {
            AppError::forbidden(message)
        }
        FinanceError::Unavailable(message) => {
            tracing::error!(error = %message, "Accountant board request failed");
            AppError::internal("The accountant board could not be loaded")
        }
    }
}

/// One row per site assigned to the signed-in accountant.
pub async fn get_accountant_board(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<Vec<AccountantBoardRow>>, AppError> {
    if claims.role != crate::models::Role::Accountant {
        return Err(AppError::forbidden(
            "Only an accountant has a board across sites",
        ));
    }
    let user = crate::security::user(&state, &claims.sub)
        .await
        .map_err(|error| {
            tracing::warn!(error = %error, "Accountant board caller could not be loaded");
            AppError::forbidden("The signed-in user could not be loaded")
        })?;
    AccountantBoardService::new(&state)
        .board(&user)
        .await
        .map(Json)
        .map_err(refusal)
}
