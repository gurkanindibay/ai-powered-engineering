//! Elected management terms (#1007), for the caller's own site.

use axum::{
    extract::{Path, State},
    Json,
};

use crate::{
    authorization::AuthzContext,
    error::AppError,
    models::{
        AccountableTerm, AssemblyScheduleSettings, CompleteHandoverRequest,
        ElectionOptionsResponse, ManagementTermSettings, ManagementTermsResponse,
        RecordElectionRequest,
    },
    services::{
        finance_common::Caller, management_handover_service as handovers,
        management_term_service as terms,
    },
    state::AppState,
};

pub async fn get_management_terms(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Result<Json<ManagementTermsResponse>, AppError> {
    Ok(Json(terms::describe(&state, &ctx.claims.site_id).await?))
}

pub async fn get_election_options(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<ElectionOptionsResponse> {
    Json(terms::election_options(&state, &ctx.claims.site_id).await)
}

pub async fn record_election(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<RecordElectionRequest>,
) -> Result<Json<ManagementTermsResponse>, AppError> {
    let caller = Caller::from_claims(&ctx.claims);
    Ok(Json(terms::record_election(&state, &caller, input).await?))
}

pub async fn complete_handover(
    State(state): State<AppState>,
    ctx: AuthzContext,
    input: Option<Json<CompleteHandoverRequest>>,
) -> Result<Json<ManagementTermsResponse>, AppError> {
    if !ctx.stepped_up {
        return Err(crate::authorization::SecurityError::StepUp.into());
    }
    let caller = Caller::from_claims(&ctx.claims);
    let target_user_id = input.and_then(|Json(body)| body.target_user_id);
    Ok(Json(
        handovers::complete_handover(&state, &caller, target_user_id).await?,
    ))
}

pub async fn update_management_term_settings(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<ManagementTermSettings>,
) -> Result<Json<ManagementTermsResponse>, AppError> {
    terms::set_term_years(&state, &ctx.claims.site_id, input.term_years).await?;
    Ok(Json(terms::describe(&state, &ctx.claims.site_id).await?))
}

pub async fn update_assembly_schedule(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<AssemblyScheduleSettings>,
) -> Result<Json<ManagementTermsResponse>, AppError> {
    terms::set_assembly_schedule(&state, &ctx.claims.site_id, input).await?;
    Ok(Json(terms::describe(&state, &ctx.claims.site_id).await?))
}

pub async fn fiscal_year_management(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(fiscal_year): Path<i32>,
) -> Result<Json<Vec<AccountableTerm>>, AppError> {
    Ok(Json(
        terms::accountable(&state, &ctx.claims.site_id, fiscal_year).await?,
    ))
}
