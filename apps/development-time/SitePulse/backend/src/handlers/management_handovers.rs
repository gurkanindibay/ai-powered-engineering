//! Handover of a management term and its acknowledgements (#1010).

use axum::{
    extract::{Path, State},
    Json,
};

use crate::{
    authorization::AuthzContext,
    error::AppError,
    models::{ManagementHandoverView, ManagementHandoversResponse},
    services::{finance_common::Caller, management_handover_service as handovers},
    state::AppState,
};

pub async fn list_management_handovers(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Result<Json<ManagementHandoversResponse>, AppError> {
    let caller = Caller::from_claims(&ctx.claims);
    Ok(Json(handovers::list(&state, &caller).await?))
}

pub async fn acknowledge_management_handover(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(handover_id): Path<i64>,
) -> Result<Json<ManagementHandoverView>, AppError> {
    let caller = Caller::from_claims(&ctx.claims);
    Ok(Json(
        handovers::acknowledge(&state, &caller, handover_id).await?,
    ))
}
