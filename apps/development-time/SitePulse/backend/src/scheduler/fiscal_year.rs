use chrono::{NaiveDate, Utc};
use sitepulse_domain::domain::{first_year_after_change, FiscalYear, FiscalYearState};

use super::site_local_date;
use crate::domain::billing_period::BillingPeriod;
use crate::state::{AppState, AppStateInner};

/// How many ended years without a stored row the catch-up looks back.
const CATCH_UP_YEARS: i32 = 5;

/// The ended fiscal years of a site that still wait for Y1 on `local_date`.
///
/// Every stored year that ended and is `OPEN` is due, including one a Y5 reopen
/// returned to `OPEN`. An ended year without a row is due on the day after it
/// ends, and later only when the site billed a month of it, so a site never
/// gets a closing year from before it used SitePulse.
fn due_years(
    inner: &AppStateInner,
    site_id: &str,
    start_month: u8,
    effective_start: Option<NaiveDate>,
    local_date: NaiveDate,
) -> Vec<FiscalYear> {
    let stored: Vec<_> = inner
        .fiscal_years
        .iter()
        .filter(|record| crate::auth::same_id(&record.site_id, site_id))
        .collect();
    let mut due: Vec<FiscalYear> = stored
        .iter()
        .filter(|record| record.state == FiscalYearState::Open && record.end_date < local_date)
        .map(|record| FiscalYear {
            year: record.year,
            start_month: record.start_month,
            start: record.start_date,
            end: record.end_date,
        })
        .collect();
    let Some(current) = FiscalYear::containing(local_date, start_month) else {
        return due;
    };
    for back in 1..=CATCH_UP_YEARS {
        let Some(year) =
            FiscalYear::new_with_effective_start(current.year - back, start_month, effective_start)
        else {
            continue;
        };
        let has_row = stored.iter().any(|record| {
            record.year == year.year
                || (record.start_date <= year.end && record.end_date >= year.start)
        });
        if has_row || year.end >= local_date {
            continue;
        }
        let months = FiscalYear::months_between(year.start, year.end);
        let billed = inner.dues_periods.iter().any(|period| {
            crate::auth::same_id(&period.site_id, site_id)
                && BillingPeriod::parse(&period.period_name)
                    .is_ok_and(|month| months.contains(&month))
        });
        if billed || year.y1_due_on() == Some(local_date) {
            due.push(year);
        }
    }
    due
}

async fn scope_fiscal_year_scheduler<F, T>(job: F) -> T
where
    F: std::future::Future<Output = T>,
{
    // `dues-scheduler` is restricted by `sp_audit_domain_change()` to dues/advance tables,
    // while fiscal-year start clears `sites.fiscal_year_start_effective_on` and records
    // `FISCAL_YEAR_CLOSING_STARTED` under the `scheduler` service actor.
    if crate::audit::current_context()
        .is_some_and(|c| c.actor_kind == "SERVICE" && c.actor_id.as_deref() == Some("scheduler"))
    {
        return job.await;
    }
    crate::audit::CONTEXT
        .scope(crate::audit::AuditContext::service("scheduler"), job)
        .await
}

/// Starts Y1 for every ended fiscal year that is still `OPEN`, so a day on which
/// the scheduler did not run is caught up later. A unique `(site_id, fiscal_year)`
/// row makes the minute scheduler idempotent.
pub async fn run_fiscal_year_start(state: &AppState, now: chrono::DateTime<Utc>) -> usize {
    scope_fiscal_year_scheduler(run_fiscal_year_start_inner(state, now)).await
}

async fn run_fiscal_year_start_inner(state: &AppState, now: chrono::DateTime<Utc>) -> usize {
    let sites: Vec<(String, String, u8, Option<NaiveDate>)> = {
        let inner = state.inner.read().await;
        inner
            .sites
            .iter()
            .filter(|site| site.status == crate::models::SiteStatus::Active)
            .map(|site| {
                (
                    site.id.clone(),
                    site.timezone.clone(),
                    site.fiscal_year_start_month,
                    site.fiscal_year_start_effective_on,
                )
            })
            .collect()
    };
    let repository =
        crate::db::fiscal_year_repository::FiscalYearRepository::for_pool(state.pool.as_ref());
    let mut started = 0;
    let mut due = Vec::new();
    let mut stale_effective = Vec::new();
    {
        let inner = state.inner.read().await;
        for (site_id, timezone, start_month, effective_start) in sites {
            let local_date = site_local_date(&timezone, now);
            let effective_start = match effective_start {
                Some(effective)
                    if inner.fiscal_years.iter().any(|record| {
                        crate::auth::same_id(&record.site_id, &site_id)
                            && first_year_after_change(start_month, effective)
                                .is_some_and(|first| first.year == record.year)
                    }) =>
                {
                    stale_effective.push(site_id.clone());
                    None
                }
                other => other,
            };
            for year in due_years(&inner, &site_id, start_month, effective_start, local_date) {
                due.push((site_id.clone(), year));
            }
        }
    }
    for site_id in stale_effective {
        match repository.clear_effective_on(&site_id).await {
            Ok(()) => {
                let mut inner = state.inner.write().await;
                if let Some(site) = inner
                    .sites
                    .iter_mut()
                    .find(|site| crate::auth::same_id(&site.id, &site_id))
                {
                    site.fiscal_year_start_effective_on = None;
                }
                tracing::warn!(
                    site_id,
                    "cleared a fiscal year effective start that no stored year can consume"
                );
            }
            Err(error) => {
                tracing::error!(site_id, error = %error, "could not clear a stale fiscal year effective start");
            }
        }
    }
    for (site_id, year) in due {
        let request_id = uuid::Uuid::new_v4().to_string();
        let persisted = match repository.start_closing(&site_id, year, &request_id).await {
            Ok(started) => started,
            Err(error) => {
                tracing::error!(site_id, fiscal_year = year.year, error = %error, "Y1 fiscal year transition failed");
                continue;
            }
        };
        if let Some(persisted_year) = persisted {
            let mut inner = state.inner.write().await;
            let changed = if let Some(existing) = inner.fiscal_years.iter_mut().find(|existing| {
                crate::auth::same_id(&existing.site_id, &site_id)
                    && existing.year == persisted_year.year.year
            }) {
                let changed = existing.state != sitepulse_domain::domain::FiscalYearState::Closing;
                existing.id = persisted_year.id.clone();
                existing.start_month = persisted_year.year.start_month;
                existing.start_date = persisted_year.year.start;
                existing.end_date = persisted_year.year.end;
                existing.state = sitepulse_domain::domain::FiscalYearState::Closing;
                changed
            } else {
                inner.fiscal_years.push(crate::models::FiscalYearRecord {
                    id: persisted_year.id,
                    site_id: site_id.clone(),
                    year: persisted_year.year.year,
                    start_month: persisted_year.year.start_month,
                    start_date: persisted_year.year.start,
                    end_date: persisted_year.year.end,
                    state: sitepulse_domain::domain::FiscalYearState::Closing,
                    snapshot_voided: false,
                    audit_signature_voided: false,
                    rejection_flag: false,
                });
                true
            };
            if changed {
                if let Some(site) = inner
                    .sites
                    .iter_mut()
                    .find(|site| crate::auth::same_id(&site.id, &site_id))
                {
                    if site
                        .fiscal_year_start_effective_on
                        .is_some_and(|effective| effective <= persisted_year.year.end)
                    {
                        site.fiscal_year_start_effective_on = None;
                    }
                }
                started += 1;
            }
        }
    }
    started
}

#[cfg(test)]
mod tests {
    use super::scope_fiscal_year_scheduler;
    use crate::audit::{current_context, AuditContext, CONTEXT};

    #[tokio::test]
    async fn fiscal_year_scheduler_overrides_dues_scheduler_context() {
        let ctx = CONTEXT
            .scope(
                AuditContext::service("dues-scheduler"),
                scope_fiscal_year_scheduler(async { current_context() }),
            )
            .await;
        assert_eq!(ctx.as_ref().map(|c| c.actor_kind.as_str()), Some("SERVICE"));
        assert_eq!(
            ctx.as_ref().and_then(|c| c.actor_id.as_deref()),
            Some("scheduler")
        );
    }
}
