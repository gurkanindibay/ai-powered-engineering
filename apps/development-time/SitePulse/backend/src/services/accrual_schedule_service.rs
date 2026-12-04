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
