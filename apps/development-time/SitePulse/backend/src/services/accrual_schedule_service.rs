//! Site accrual schedule persistence and in-memory synchronization.

use crate::domain::accrual_schedule::AccrualSchedule;
use crate::state::AppState;

pub async fn save_site_schedule(
    state: &AppState,
    site_id: &str,
    schedule: &AccrualSchedule,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    if let Some(ref pool) = state.pool {
        crate::db::save_site_accrual_schedule(pool, site_id, schedule).await?;
    }
    state
        .inner
        .write()
        .await
        .site_accrual_schedules
        .insert(site_id.to_string(), *schedule);
    Ok(())
}

pub async fn save_billing_period_close_policy(
    state: &AppState,
    site_id: &str,
    policy: &crate::models::BillingPeriodClosePolicy,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    if let Some(pool) = state.pool.as_ref() {
        crate::db::save_site_billing_period_close_policy(pool, site_id, policy).await?;
    }
    let mut inner = state.inner.write().await;
    let site = inner
        .sites
        .iter_mut()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .ok_or_else(|| format!("Site {} not found", site_id))?;
    site.auto_close_enabled = policy.auto_close_enabled;
    site.auto_close_day = policy.auto_close_day;
    site.max_open_periods = policy.max_open_periods;
    if let Some(interval) = policy.auditor_review_interval_months {
        inner
            .auditor_review_intervals
            .insert(site_id.to_string(), interval);
    }
    crate::services::site_mode_service::mark_auto_close_chosen(&mut inner, site_id);
    Ok(())
}
