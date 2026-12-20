use chrono::{NaiveDate, Utc};
use std::time::Duration;

use crate::state::AppState;

/// Sites whose local calendar day differs from the day their job last ran, with
/// that local day. Each site rolls over at its own midnight, not at UTC midnight.
pub fn sites_due_today(
    sites: &[(String, String)],
    now: chrono::DateTime<Utc>,
    last_run: &std::collections::HashMap<String, NaiveDate>,
) -> Vec<(String, NaiveDate)> {
    sites
        .iter()
        .map(|(id, tz)| (id.clone(), crate::domain::clock::local_date(tz, now)))
        .filter(|(id, day)| last_run.get(id) != Some(day))
        .collect()
}

async fn site_timezones(state: &AppState) -> Vec<(String, String)> {
    let inner = state.inner.read().await;
    inner
        .sites
        .iter()
        .map(|s| (s.id.clone(), s.timezone.clone()))
        .collect()
}

/// Daily debt aging snapshot worker (O-8, regulatory report F17): once per
/// site-local calendar day it writes the site's aging report to
/// `debt_aging_snapshots`, so collection trends survive restarts.
pub async fn start_debt_aging_snapshot_worker(state: AppState) {
    let mut ticker = tokio::time::interval(Duration::from_secs(3600));
    let mut last_run: std::collections::HashMap<String, NaiveDate> = Default::default();
    loop {
        ticker.tick().await;
        if state.pool.is_none() {
            continue;
        }
        let sites = site_timezones(&state).await;
        for (site, day) in sites_due_today(&sites, Utc::now(), &last_run) {
            match crate::services::PaymentTrackingService::new(state.clone())
                .snapshot_debt_aging(Some(&site))
                .await
            {
                Ok(rows) => {
                    last_run.insert(site.clone(), day);
                    tracing::info!(
                        "[Scheduler] Debt aging snapshot for site {} on {}: {} rows",
                        site,
                        day,
                        rows
                    );
                }
                Err(e) => tracing::error!(
                    "[Scheduler] Debt aging snapshot failed for site {}: {}",
                    site,
                    e
                ),
            }
        }
    }
}

/// SPEC-009 daily collections worker: once per site-local calendar day it closes
/// or breaks payment plans, charges autopay mandates, runs each site's dunning
/// schedule and reminds managers of interim budget deadlines. Each step is
/// idempotent, so a pass triggered by one site's new day repeats nothing for the
/// others. Requires `auto_scheduler_enabled`.
pub async fn start_collections_worker(state: AppState) {
    let mut ticker = tokio::time::interval(Duration::from_secs(3600));
    let mut last_run: std::collections::HashMap<String, NaiveDate> = Default::default();
    loop {
        ticker.tick().await;
        let enabled = state.inner.read().await.auto_scheduler_enabled;
        if !enabled {
            continue;
        }
        let sites = site_timezones(&state).await;
        let due = sites_due_today(&sites, Utc::now(), &last_run);
        if due.is_empty() {
            continue;
        }
        let (plans, autopay, dunning, reminders) = run_daily_collections(&state).await;
        last_run.extend(due);
        tracing::info!(
            "[Scheduler] Daily collections: {} plans closed, {} autopay charges, {} dunning steps, {} budget reminders",
            plans,
            autopay,
            dunning,
            reminders
        );
    }
}

/// One pass of the daily collections jobs over every site (also used by tests).
pub async fn run_daily_collections(state: &AppState) -> (usize, usize, usize, usize) {
    use crate::services::{
        autopay_service::AutopayService, budget_compliance_service::BudgetComplianceService,
        dunning_service::DunningService, plan_service::PlanService,
    };
    let sites: Vec<String> = state
        .inner
        .read()
        .await
        .sites
        .iter()
        .map(|s| s.id.clone())
        .collect();
    let (mut plans, mut charges) = (0, 0);
    for site in &sites {
        match PlanService::new(state).run(site, None).await {
            Ok(r) => plans += r.completed.len() + r.broken.len(),
            Err(e) => tracing::error!("[Scheduler] Plans for site {}: {}", site, e),
        }
        match AutopayService::new(state).run(site, None).await {
            Ok(r) => charges += r.charged,
            Err(e) => tracing::warn!("[Scheduler] Autopay for site {}: {}", site, e),
        }
    }
    // STORY-07-13: persist the day's late fee first, so dunning and the ledger see it.
    let late_fees = crate::services::late_fee_service::LateFeeService::new(state)
        .run_all()
        .await;
    if late_fees > 0 {
        tracing::info!("[Scheduler] Late fees accrued on {} liabilities", late_fees);
    }
    // STORY-10-02: accrue capital installments whose maturity has arrived.
    let capital =
        crate::services::capital_project_service::CapitalProjectService::new(state.clone())
            .accrue_due_installments()
            .await;
    if capital > 0 {
        tracing::info!("[Scheduler] Capital installments accrued: {}", capital);
    }
    let dunning = DunningService::new(state).run_all().await;
    let reminders = match BudgetComplianceService::new(state)
        .remind_interim_deadlines()
        .await
    {
        Ok(n) => n,
        Err(e) => {
            tracing::error!("[Scheduler] Interim budget reminders: {}", e);
            0
        }
    };
    (plans, charges, dunning, reminders)
}
