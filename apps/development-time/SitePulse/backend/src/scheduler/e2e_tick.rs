use chrono::NaiveDate;

use super::run_periodic_accrual_for_all_sites;
use crate::state::AppState;

/// Summary of the scheduled jobs completed by one deterministic E2E clock tick.
#[derive(Debug, Clone, Default, serde::Serialize)]
pub struct E2eTickReport {
    pub date: NaiveDate,
    pub accrued_sites: usize,
    pub accrued_liabilities: usize,
    pub late_fee_liabilities: usize,
    pub aging_rows: usize,
    pub reminders_sent: usize,
    pub years_started: usize,
}

/// Runs date-driven scheduled jobs once using the enabled E2E clock.
///
/// Timer workers are not spawned while E2E mode is active, so the test runner
/// controls precisely when accrual, late fees, aging and reminders execute.
pub async fn run_e2e_tick(
    state: &AppState,
) -> Result<E2eTickReport, crate::e2e_clock::E2eClockError> {
    let clock = state
        .e2e_clock
        .as_ref()
        .ok_or(crate::e2e_clock::E2eClockError::Disabled)?;
    let _tick_guard = clock.begin_tick()?;
    let now = clock.now()?;
    let date = crate::domain::clock::local_date(&crate::models::default_site_timezone(), now);
    let enabled = state.inner.read().await.auto_scheduler_enabled;
    let mut report = E2eTickReport {
        date,
        ..E2eTickReport::default()
    };

    if enabled {
        let (sites, liabilities) = crate::audit::CONTEXT
            .scope(
                crate::audit::AuditContext::service("dues-scheduler"),
                run_periodic_accrual_for_all_sites(state, now),
            )
            .await;
        report.accrued_sites = sites;
        report.accrued_liabilities = liabilities;
        report.late_fee_liabilities = crate::audit::CONTEXT
            .scope(
                crate::audit::AuditContext::service("dues-scheduler"),
                crate::services::late_fee_service::LateFeeService::new(state).run_all_at(now),
            )
            .await;
        report.reminders_sent = match crate::audit::CONTEXT
            .scope(
                crate::audit::AuditContext::service("collections-worker"),
                crate::services::budget_compliance_service::BudgetComplianceService::new(state)
                    .remind_interim_deadlines_at(now),
            )
            .await
        {
            Ok(sent) => sent,
            Err(error) => {
                tracing::error!("[Scheduler] E2E interim budget reminders failed: {}", error);
                0
            }
        };
    }

    report.years_started = crate::scheduler::run_fiscal_year_start(state, now).await;

    report.aging_rows = crate::audit::CONTEXT
        .scope(
            crate::audit::AuditContext::service("debt-aging-worker"),
            crate::services::PaymentTrackingService::new(state.clone())
                .snapshot_debt_aging_at(None, now),
        )
        .await
        .map_err(|error| crate::e2e_clock::E2eClockError::Scheduler(error.to_string()))?;

    Ok(report)
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::{TimeZone, Utc};

    #[tokio::test]
    async fn when_run_e2e_tick_at_late_evening_utc_then_report_date_is_next_day_in_istanbul() {
        let evening = Utc
            .with_ymd_and_hms(2026, 11, 30, 22, 30, 0)
            .single()
            .expect("valid instant");
        let clock = std::sync::Arc::new(crate::e2e_clock::E2eClock::new(
            chrono::NaiveDate::from_ymd_opt(2026, 11, 30).unwrap(),
        ));
        clock.set_instant(evening).expect("set instant");
        let mut state = AppState::new();
        state.e2e_clock = Some(clock);
        state.inner.write().await.auto_scheduler_enabled = false;

        let report = run_e2e_tick(&state).await.expect("tick succeeds");
        assert_eq!(
            report.date,
            chrono::NaiveDate::from_ymd_opt(2026, 12, 1).unwrap()
        );
        assert_ne!(report.date, evening.date_naive());
    }
}
