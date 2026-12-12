//! STORY-07-10: the caller's site reads and changes its accrual schedule. The site comes from
//! the token, never from the request.

use axum::{extract::State, Json};

use crate::authorization::AuthzContext;
use crate::domain::accrual_schedule::AccrualSchedule;
use crate::error::AppError;
use crate::state::AppState;

pub async fn get_billing_period_close_policy(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Result<Json<crate::models::BillingPeriodClosePolicy>, AppError> {
    let inner = state.inner.read().await;
    let site = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, &ctx.claims.site_id))
        .ok_or_else(|| AppError::not_found("Site was not found"))?;
    Ok(Json(crate::models::BillingPeriodClosePolicy {
        auto_close_enabled: crate::services::site_mode_service::auto_close_enabled_in(&inner, site),
        auto_close_day: site.auto_close_day,
        max_open_periods: site.max_open_periods,
        auditor_review_interval_months: Some(
            *inner
                .auditor_review_intervals
                .get(&site.id)
                .unwrap_or(&crate::models::DEFAULT_AUDITOR_REVIEW_INTERVAL_MONTHS),
        ),
    }))
}

pub async fn update_billing_period_close_policy(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(policy): Json<crate::models::BillingPeriodClosePolicy>,
) -> Result<Json<crate::models::BillingPeriodClosePolicy>, AppError> {
    policy.validate().map_err(AppError::validation)?;
    crate::services::accrual_schedule_service::save_billing_period_close_policy(
        &state,
        &ctx.claims.site_id,
        &policy,
    )
    .await
    .map_err(|error| {
        tracing::error!(error = %error, site_id = %ctx.claims.site_id, "Billing period close policy could not be saved");
        AppError::internal("Billing period close policy could not be saved")
    })?;
    Ok(Json(policy))
}

pub async fn get_fiscal_year_settings(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Result<Json<crate::models::FiscalYearSettings>, AppError> {
    let inner = state.inner.read().await;
    let site = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, &ctx.claims.site_id))
        .ok_or_else(|| AppError::not_found("Site was not found"))?;
    Ok(Json(crate::models::FiscalYearSettings {
        start_month: site.fiscal_year_start_month,
        effective_on: site.fiscal_year_start_effective_on,
    }))
}

pub async fn update_fiscal_year_settings(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(settings): Json<crate::models::FiscalYearSettings>,
) -> Result<Json<crate::models::FiscalYearSettings>, AppError> {
    settings.validate().map_err(AppError::validation)?;
    crate::services::fiscal_year_service::save_settings(&state, &ctx.claims.site_id, settings)
        .await
        .map_err(|error| {
            use sitepulse_domain::domain::FinanceError;
            match error {
                FinanceError::Invalid(message) => AppError::validation(message),
                FinanceError::NotFound(message) => AppError::not_found(message),
                FinanceError::Conflict(message) => AppError::conflict(message),
                FinanceError::Forbidden(message) | FinanceError::StepUp(message) => {
                    AppError::forbidden(message)
                }
                FinanceError::Unavailable(message) => {
                    tracing::error!(error = %message, site_id = %ctx.claims.site_id, "Fiscal year settings could not be saved");
                    AppError::internal("Fiscal year settings could not be saved")
                }
            }
        })?;
    let inner = state.inner.read().await;
    let site = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, &ctx.claims.site_id))
        .ok_or_else(|| AppError::not_found("Site was not found"))?;
    Ok(Json(crate::models::FiscalYearSettings {
        start_month: site.fiscal_year_start_month,
        effective_on: site.fiscal_year_start_effective_on,
    }))
}

pub async fn get_accrual_schedule(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<AccrualSchedule> {
    let inner = state.inner.read().await;
    Json(
        inner
            .site_accrual_schedules
            .get(&ctx.claims.site_id)
            .copied()
            .unwrap_or_default(),
    )
}

/// Changes the schedule. It applies to periods accrued afterwards; liabilities already
/// accrued keep their due date and grace period.
pub async fn update_accrual_schedule(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(schedule): Json<AccrualSchedule>,
) -> Result<Json<AccrualSchedule>, AppError> {
    schedule.validate().map_err(AppError::validation)?;
    let site_id = ctx.claims.site_id.clone();
    if let Err(e) =
        crate::services::accrual_schedule_service::save_site_schedule(&state, &site_id, &schedule)
            .await
    {
        tracing::error!(error = %e, site_id = %site_id, "Accrual schedule could not be saved");
        return Err(AppError::internal("Accrual schedule could not be saved"));
    }
    Ok(Json(schedule))
}
