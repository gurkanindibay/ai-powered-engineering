use chrono::{Datelike, NaiveDate, Utc};

use super::site_local_date;
use crate::state::AppState;

/// Starts Y1 for sites whose configured fiscal year ended at today's local boundary.
/// A unique `(site_id, fiscal_year)` row makes the minute scheduler idempotent.
pub async fn run_fiscal_year_start(state: &AppState, now: chrono::DateTime<Utc>) -> usize {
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
    for (site_id, timezone, start_month, effective_start) in sites {
        let local_date = site_local_date(&timezone, now);
        if local_date.day() != 1 || local_date.month() != u32::from(start_month) {
            continue;
        }
        let fiscal_year_number = if start_month == 1 {
            let Some(year) = local_date.year().checked_sub(1) else {
                continue;
            };
            year
        } else {
            local_date.year()
        };
        let Some(year) = sitepulse_domain::domain::FiscalYear::new_with_effective_start(
            fiscal_year_number,
            start_month,
            effective_start,
        ) else {
            continue;
        };
        if year.y1_due_on() != Some(local_date) {
            continue;
        }
        if state.db_pool().is_none() {
            let inner = state.inner.read().await;
            if inner.fiscal_years.iter().any(|existing| {
                crate::auth::same_id(&existing.site_id, &site_id)
                    && existing.year == year.year
                    && existing.state != sitepulse_domain::domain::FiscalYearState::Open
            }) {
                continue;
            }
        }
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
                    site.fiscal_year_start_effective_on = None;
                }
                started += 1;
            }
        }
    }
    started
}
