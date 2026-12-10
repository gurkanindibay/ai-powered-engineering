//! Fiscal year configuration and transition orchestration.

use chrono::Datelike;

use crate::{
    domain::billing_period::BillingPeriod,
    domain::fiscal_year::FiscalYearState,
    models::{DuesPeriodReopenRequest, FiscalYearSettings},
    services::finance_common::{conflict, invalid, not_found, Caller, FinanceResult},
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
    let record = inner.fiscal_years.iter().find(|year| {
        crate::auth::same_id(&year.site_id, site_id)
            && month.first_day() >= year.start_date
            && month.first_day() <= year.end_date
    });
    if record.is_some_and(|year| year.state == FiscalYearState::Locked) {
        return Err(conflict(
            sitepulse_domain::domain::PeriodRefusalCode::Rc8
                .format_conflict("A locked fiscal year cannot be reopened"),
        ));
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
        match year.state {
            FiscalYearState::Closed | FiscalYearState::Audited => {
                year.state = year
                    .state
                    .transition(sitepulse_domain::domain::FiscalYearTransition::Y5Reopen)
                    .map_err(|_| conflict("The fiscal year cannot be reopened"))?;
                year.snapshot_voided = true;
                year.audit_signature_voided = true;
            }
            FiscalYearState::Open | FiscalYearState::Closing => {}
            FiscalYearState::Locked => {
                return Err(conflict(
                    sitepulse_domain::domain::PeriodRefusalCode::Rc8
                        .format_conflict("A locked fiscal year cannot be reopened"),
                ));
            }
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

/// Enforces CL-3 / PM-1 for closing a fiscal year: accountant closes, manager is fallback.
pub async fn authorize_fiscal_year_close(
    state: &AppState,
    caller: &crate::services::finance_common::Caller,
) -> FinanceResult<()> {
    crate::services::billing_period_service::require_close_authority(state, caller).await
}

pub async fn save_settings(
    state: &AppState,
    site_id: &str,
    settings: FiscalYearSettings,
) -> FinanceResult<()> {
    settings.validate().map_err(invalid)?;
    let timezone = {
        let inner = state.inner.read().await;
        inner
            .sites
            .iter()
            .find(|site| crate::auth::same_id(&site.id, site_id))
            .map(|site| site.timezone.clone())
            .ok_or_else(|| not_found(format!("Site {} not found", site_id)))?
    };
    let local_date = state.clock.today_in(&timezone);
    let repository =
        crate::db::fiscal_year_repository::FiscalYearRepository::for_pool(state.db_pool());
    if state.db_pool().is_some() {
        let saved = repository
            .save_settings(site_id, settings, local_date)
            .await?;
        let mut inner = state.inner.write().await;
        let site = inner
            .sites
            .iter_mut()
            .find(|site| crate::auth::same_id(&site.id, site_id))
            .ok_or_else(|| not_found("Site was not found"))?;
        site.fiscal_year_start_month = settings.start_month;
        site.fiscal_year_start_effective_on = saved.effective_on;
        if let Some(start) = saved.y1_start {
            upsert_y1_record(&mut inner, site_id, start);
        }
        return Ok(());
    }

    let mut inner = state.inner.write().await;
    let site = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .ok_or_else(|| not_found("Site was not found"))?;
    let current_month = site.fiscal_year_start_month;
    let current_effective_start = site.fiscal_year_start_effective_on;
    if current_month == settings.start_month {
        return Ok(());
    }
    let has_years = inner
        .fiscal_years
        .iter()
        .any(|year| crate::auth::same_id(&year.site_id, site_id));
    let has_billing_activity = inner
        .dues_periods
        .iter()
        .any(|period| crate::auth::same_id(&period.site_id, site_id));
    let fiscal_year_is_in_use = has_years || has_billing_activity;
    let mut y1_start = None;
    if fiscal_year_is_in_use {
        if local_date.day() != 1 || local_date.month() != u32::from(current_month) {
            return Err(conflict(
                "Fiscal year start month can change only at a fiscal year boundary",
            ));
        }
        let previous_day = local_date
            .pred_opt()
            .ok_or_else(|| invalid("The fiscal year boundary date is invalid"))?;
        let fiscal_year =
            sitepulse_domain::domain::FiscalYear::containing(previous_day, current_month)
                .and_then(|year| {
                    sitepulse_domain::domain::FiscalYear::new_with_effective_start(
                        year.year,
                        current_month,
                        current_effective_start,
                    )
                })
                .filter(|year| year.y1_due_on() == Some(local_date))
                .ok_or_else(|| conflict("The fiscal year ending today cannot be transitioned"))?;
        let matching = inner.fiscal_years.iter().position(|year| {
            crate::auth::same_id(&year.site_id, site_id)
                && year.year == fiscal_year.year
                && year.start_month == current_month
                && year.start_date == fiscal_year.start
                && year.end_date == fiscal_year.end
        });
        let has_other_active = inner.fiscal_years.iter().any(|year| {
            crate::auth::same_id(&year.site_id, site_id)
                && matches!(year.state, FiscalYearState::Open | FiscalYearState::Closing)
                && matching.is_none_or(|index| inner.fiscal_years[index].year != year.year)
        });
        if has_other_active {
            return Err(conflict(
                "Fiscal year start month cannot change while another year is OPEN or CLOSING",
            ));
        }
        match matching {
            Some(index) if inner.fiscal_years[index].state == FiscalYearState::Open => {
                inner.fiscal_years[index].state = FiscalYearState::Open
                    .transition(sitepulse_domain::domain::FiscalYearTransition::Y1StartClosing)
                    .map_err(|_| conflict("The fiscal year cannot start closing"))?;
                y1_start = Some(crate::db::fiscal_year_repository::FiscalYearStart {
                    id: inner.fiscal_years[index].id.clone(),
                    year: fiscal_year,
                });
            }
            Some(index) if inner.fiscal_years[index].state == FiscalYearState::Closing => {
                y1_start = Some(crate::db::fiscal_year_repository::FiscalYearStart {
                    id: inner.fiscal_years[index].id.clone(),
                    year: fiscal_year,
                });
            }
            Some(_) => {}
            None => {
                let id = format!("{}:{}", site_id, fiscal_year.year);
                inner.fiscal_years.push(crate::models::FiscalYearRecord {
                    id: id.clone(),
                    site_id: site_id.to_string(),
                    year: fiscal_year.year,
                    start_month: fiscal_year.start_month,
                    start_date: fiscal_year.start,
                    end_date: fiscal_year.end,
                    state: FiscalYearState::Closing,
                    snapshot_voided: false,
                    audit_signature_voided: false,
                    rejection_flag: false,
                });
                y1_start = Some(crate::db::fiscal_year_repository::FiscalYearStart {
                    id,
                    year: fiscal_year,
                });
            }
        }
    }
    let site = inner
        .sites
        .iter_mut()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .ok_or_else(|| not_found("Site was not found"))?;
    site.fiscal_year_start_month = settings.start_month;
    site.fiscal_year_start_effective_on = fiscal_year_is_in_use.then_some(local_date);
    if let Some(start) = y1_start {
        upsert_y1_record(&mut inner, site_id, start);
    }
    Ok(())
}

fn upsert_y1_record(
    inner: &mut AppStateInner,
    site_id: &str,
    started: crate::db::fiscal_year_repository::FiscalYearStart,
) {
    if let Some(record) = inner.fiscal_years.iter_mut().find(|record| {
        crate::auth::same_id(&record.site_id, site_id) && record.year == started.year.year
    }) {
        record.id = started.id;
        record.state = FiscalYearState::Closing;
        return;
    }
    inner.fiscal_years.push(crate::models::FiscalYearRecord {
        id: started.id,
        site_id: site_id.to_string(),
        year: started.year.year,
        start_month: started.year.start_month,
        start_date: started.year.start,
        end_date: started.year.end,
        state: FiscalYearState::Closing,
        snapshot_voided: false,
        audit_signature_voided: false,
        rejection_flag: false,
    });
}
