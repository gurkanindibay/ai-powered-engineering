//! Fiscal year configuration and transition orchestration.

use chrono::{Datelike, NaiveDate};

use crate::{domain::fiscal_year::FiscalYearState, models::FiscalYearSettings, state::AppState};

pub fn transition(
    state: FiscalYearState,
    command: sitepulse_domain::domain::FiscalYearTransition,
) -> Result<FiscalYearState, sitepulse_domain::domain::FiscalYearTransitionError> {
    state.transition(command)
}

pub async fn save_settings(
    state: &AppState,
    site_id: &str,
    settings: FiscalYearSettings,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    settings.validate()?;
    let (timezone, current_month, has_any_year, has_active_year) = {
        let inner = state.inner.read().await;
        let site = inner
            .sites
            .iter()
            .find(|site| crate::auth::same_id(&site.id, site_id))
            .ok_or_else(|| format!("Site {} not found", site_id))?;
        let years: Vec<_> = inner
            .fiscal_years
            .iter()
            .filter(|year| crate::auth::same_id(&year.site_id, site_id))
            .collect();
        (
            site.timezone.clone(),
            site.fiscal_year_start_month,
            !years.is_empty(),
            years
                .iter()
                .any(|year| matches!(year.state, FiscalYearState::Open | FiscalYearState::Closing)),
        )
    };
    if current_month == settings.start_month {
        return Ok(());
    }
    let local_date = state.clock.today_in(&timezone);
    if has_active_year {
        return Err("Fiscal year start month cannot change while a year is OPEN or CLOSING".into());
    }
    if has_any_year && (local_date.day() != 1 || local_date.month() != u32::from(current_month)) {
        return Err("Fiscal year start month can change only at a fiscal year boundary".into());
    }
    crate::db::fiscal_year_repository::FiscalYearRepository::for_pool(state.pool.as_ref())
        .save_settings(site_id, settings, local_date)
        .await?;
    let mut inner = state.inner.write().await;
    let current_start_month = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .map(|site| site.fiscal_year_start_month)
        .ok_or_else(|| format!("Site {} not found", site_id))?;
    let years: Vec<_> = inner
        .fiscal_years
        .iter()
        .filter(|year| crate::auth::same_id(&year.site_id, site_id))
        .collect();
    if years
        .iter()
        .any(|year| matches!(year.state, FiscalYearState::Open | FiscalYearState::Closing))
    {
        return Err("Fiscal year start month cannot change while a year is OPEN or CLOSING".into());
    }
    if !years.is_empty()
        && (local_date.day() != 1 || local_date.month() != u32::from(current_start_month))
    {
        return Err("Fiscal year start month can change only at a fiscal year boundary".into());
    }
    let site = inner
        .sites
        .iter_mut()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .ok_or_else(|| format!("Site {} not found", site_id))?;
    site.fiscal_year_start_month = settings.start_month;
    site.fiscal_year_start_effective_on = has_any_year.then_some(local_date);
    Ok(())
}

pub fn year_for_date(
    date: NaiveDate,
    start_month: u8,
) -> Option<sitepulse_domain::domain::FiscalYear> {
    sitepulse_domain::domain::FiscalYear::containing(date, start_month)
}
