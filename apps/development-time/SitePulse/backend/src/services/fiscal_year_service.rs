//! Fiscal year configuration and transition orchestration.

use sitepulse_domain::domain::{plan_start_month_change, ExistingFiscalYear, StartMonthChange};

use crate::{
    domain::billing_period::BillingPeriod,
    domain::fiscal_year::FiscalYearState,
    models::{DuesPeriodReopenRequest, FiscalYearRecord, FiscalYearSettings},
    services::finance_common::{conflict, invalid, not_found, Caller, FinanceResult},
    state::{AppState, AppStateInner},
};

/// RC-8: a period in a locked fiscal year cannot be reopened. Returns the
/// stored year that holds the period, if any.
pub fn reopenable_year_of<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    period_name: &str,
) -> FinanceResult<Option<&'a FiscalYearRecord>> {
    let month = BillingPeriod::parse(period_name)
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
    Ok(record)
}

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
    let record = reopenable_year_of(&inner, site_id, &period.period_name)?;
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
                let year_num = year.year;
                super::period_notification_service::dispatch_role_notifications(
                    inner,
                    &caller.site_id,
                    super::period_notification_service::PeriodNotificationEvent::YearReopened,
                    super::period_notification_service::RoleNotificationPayload {
                        reference_key: &year_num.to_string(),
                        subject: &format!("{} yeniden açıldı", year_num),
                        body: "Dönem yeniden açıldığı için mali yıl yeniden açıldı (Y5).",
                        actor_override: None,
                        now: chrono::Utc::now(),
                    },
                );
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
    let site_years: Vec<usize> = inner
        .fiscal_years
        .iter()
        .enumerate()
        .filter(|(_, year)| crate::auth::same_id(&year.site_id, site_id))
        .map(|(index, _)| index)
        .collect();
    let existing: Vec<ExistingFiscalYear> = site_years
        .iter()
        .map(|&index| {
            let year = &inner.fiscal_years[index];
            ExistingFiscalYear {
                year: year.year,
                start_month: year.start_month,
                start: year.start_date,
                end: year.end_date,
                state: Some(year.state),
            }
        })
        .collect();
    let has_billing_activity = inner
        .dues_periods
        .iter()
        .any(|period| crate::auth::same_id(&period.site_id, site_id));
    let change = plan_start_month_change(
        current_month,
        current_effective_start,
        local_date,
        &existing,
        has_billing_activity,
    )
    .map_err(|error| conflict(error.to_string()))?;
    let mut y1_start = None;
    if let StartMonthChange::EndsYear {
        year: fiscal_year,
        stored,
    } = change
    {
        let matching = stored.map(|index| site_years[index]);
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
    site.fiscal_year_start_effective_on =
        matches!(change, StartMonthChange::EndsYear { .. }).then_some(local_date);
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
