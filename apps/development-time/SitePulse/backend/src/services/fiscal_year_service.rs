//! Fiscal year configuration and transition orchestration.

use chrono::{Datelike, NaiveDate};

use crate::{
    domain::billing_period::BillingPeriod,
    domain::fiscal_year::FiscalYearState,
    models::{DuesPeriodReopenRequest, FiscalYearSettings},
    services::finance_common::Caller,
    services::finance_common::{conflict, invalid, not_found, FinanceResult},
    state::{AppState, AppStateInner},
};

pub async fn period_reopen_target(
    state: &AppState,
    caller: &Caller,
    request: &DuesPeriodReopenRequest,
    approve: bool,
) -> FinanceResult<Option<(String, i32)>> {
    if !approve {
        return Ok(None);
    }
    let site_id = &caller.site_id;
    let inner = state.inner.read().await;
    let period = inner
        .dues_periods
        .iter()
        .find(|period| {
            crate::auth::same_id(&period.site_id, site_id)
                && crate::auth::same_id(&period.id, &request.period_id)
        })
        .ok_or_else(|| not_found("Billing period was not found"))?;
    let month = BillingPeriod::parse(&period.period_name)
        .map_err(|_| invalid("The billing period does not have a valid month key"))?;
    let site = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .ok_or_else(|| not_found("Site was not found"))?;
    let fiscal_year = sitepulse_domain::domain::FiscalYear::containing(
        month.first_day(),
        site.fiscal_year_start_month,
    )
    .ok_or_else(|| invalid("The site's fiscal year start month is invalid"))?;
    let record = inner
        .fiscal_years
        .iter()
        .find(|year| crate::auth::same_id(&year.site_id, site_id) && year.year == fiscal_year.year);
    if record.is_some_and(|year| year.state == FiscalYearState::Locked) {
        return Err(conflict("A locked fiscal year cannot be reopened"));
    }
    Ok(record.map(|year| (year.id.clone(), year.year)))
}

pub fn apply_period_reopen(
    inner: &mut AppStateInner,
    caller: &Caller,
    target: Option<&(String, i32)>,
) -> FinanceResult<()> {
    let Some((year_id, year_number)) = target else {
        return Ok(());
    };
    if let Some(year) = inner.fiscal_years.iter_mut().find(|year| {
        crate::auth::same_id(&year.site_id, &caller.site_id)
            && year.year == *year_number
            && year.id == *year_id
    }) {
        if matches!(
            year.state,
            FiscalYearState::Closed | FiscalYearState::Audited
        ) {
            year.state = year
                .state
                .transition(sitepulse_domain::domain::FiscalYearTransition::Y5Reopen)
                .map_err(|_| conflict("The fiscal year cannot be reopened"))?;
        }
        if year.state != FiscalYearState::Closing {
            year.snapshot_voided = true;
            year.audit_signature_voided = true;
        }
    }
    Ok(())
}

pub fn approve_billing_period_reopen(
    inner: &mut AppStateInner,
    caller: &Caller,
    request: &DuesPeriodReopenRequest,
    approve: bool,
    target: Option<&(String, i32)>,
) -> FinanceResult<()> {
    if !approve {
        return Ok(());
    }
    let period = inner
        .dues_periods
        .iter_mut()
        .find(|period| {
            crate::auth::same_id(&period.site_id, &caller.site_id)
                && crate::auth::same_id(&period.id, &request.period_id)
        })
        .ok_or_else(|| not_found("Billing period was not found"))?;
    period.status = period
        .status
        .transition(sitepulse_domain::domain::PeriodTransition::ApproveReopen)
        .map_err(|_| conflict("Only a closed period can be reopened"))?;
    apply_period_reopen(inner, caller, target)
}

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
