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
    period_reopen_target_for_period(state, caller, &request.period_id).await
}

pub async fn period_reopen_target_for_period(
    state: &AppState,
    caller: &Caller,
    period_id: &str,
) -> FinanceResult<Option<(String, i32)>> {
    let site_id = &caller.site_id;
    let inner = state.inner.read().await;
    let period = inner
        .dues_periods
        .iter()
        .find(|period| {
            crate::auth::same_id(&period.site_id, site_id)
                && crate::auth::same_id(&period.id, period_id)
        })
        .ok_or_else(|| not_found("Billing period was not found"))?;
    let record = reopenable_year_of(&inner, site_id, &period.period_name)?;
    Ok(record.map(|year| (year.id.clone(), year.year)))
}

pub fn apply_period_reopen(
    inner: &mut AppStateInner,
    caller: &Caller,
    target: Option<&(String, i32)>,
    reopen_request_id: &str,
    today: chrono::NaiveDate,
) -> FinanceResult<
    Vec<(
        crate::services::notification_service::Recipient,
        crate::services::notification_service::Message,
    )>,
> {
    let Some((year_id, year_number)) = target else {
        return Ok(Vec::new());
    };
    let mut planned = Vec::new();
    let mut reopened_year: Option<i32> = None;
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
                year.rejection_flag = false;
                reopened_year = Some(year.year);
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
    if let Some(year_num) = reopened_year {
        for snapshot in inner.fiscal_year_snapshots.iter_mut().filter(|snapshot| {
            crate::auth::same_id(&snapshot.site_id, &caller.site_id)
                && snapshot.fiscal_year == year_num
                && snapshot.snapshot_status != crate::models::FiscalYearSnapshotStatus::Voided
        }) {
            snapshot.snapshot_status = crate::models::FiscalYearSnapshotStatus::Voided;
        }
        for report in inner.fiscal_year_audit_reports.iter_mut().filter(|report| {
            crate::auth::same_id(&report.site_id, &caller.site_id)
                && report.fiscal_year == year_num
                && report.status != "VOIDED"
        }) {
            report.status = "VOIDED".to_string();
        }
        let ref_key = format!("{}:{}", year_num, reopen_request_id);
        planned.extend(
            super::period_notification_service::prepare_role_notifications(
                inner,
                &caller.site_id,
                super::period_notification_service::PeriodNotificationEvent::YearReopened,
                super::period_notification_service::RoleNotificationPayload {
                    today,
                    reference_key: &ref_key,
                    subject: &format!("{} yeniden açıldı", year_num),
                    body: "Dönem yeniden açıldığı için mali yıl yeniden açıldı (Y5).",
                    requester_ref: None,
                    closer_ref: None,
                },
            ),
        );
    }
    Ok(planned)
}

pub fn approve_billing_period_reopen(
    inner: &mut AppStateInner,
    caller: &Caller,
    request: &DuesPeriodReopenRequest,
    approve: bool,
    target: Option<&(String, i32)>,
    today: chrono::NaiveDate,
) -> FinanceResult<
    Vec<(
        crate::services::notification_service::Recipient,
        crate::services::notification_service::Message,
    )>,
> {
    if !approve {
        return Ok(Vec::new());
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
    // One request may cover later closed months too (RO-1, RC-7).
    for additional_id in &request.additional_period_ids {
        let later = inner
            .dues_periods
            .iter_mut()
            .find(|period| {
                crate::auth::same_id(&period.site_id, &caller.site_id)
                    && crate::auth::same_id(&period.id, additional_id)
            })
            .ok_or_else(|| not_found("Billing period was not found"))?;
        later.status = later
            .status
            .transition(sitepulse_domain::domain::PeriodTransition::ApproveReopen)
            .map_err(|_| conflict("Only a closed period can be reopened"))?;
    }
    // RL-5: a reopened month starts a new review round, matching the cleared
    // `dues_periods.review_votes` in the same transaction.
    for period_id in std::iter::once(&request.period_id).chain(request.additional_period_ids.iter())
    {
        inner.dues_period_review_votes.retain(|vote| {
            !(crate::auth::same_id(&vote.site_id, &caller.site_id)
                && crate::auth::same_id(&vote.period_id, period_id))
        });
    }
    apply_period_reopen(inner, caller, target, &request.id, today)
}

/// Enforces CL-3 / PM-1 for closing a fiscal year: accountant closes, manager is fallback.
/// Used by the year close (Y2).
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
        let today = crate::services::management_term_service::today_for(state, &inner, site_id);
        let y1_planned = apply_y1_start_notifications(&mut inner, site_id, saved.y1_start, today);
        drop(inner);
        super::period_notification_service::deliver_prepared_notifications(state, y1_planned).await;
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
        settings.start_month,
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
    let today = crate::services::management_term_service::today_for(state, &inner, site_id);
    let y1_planned = apply_y1_start_notifications(&mut inner, site_id, y1_start, today);
    drop(inner);
    super::period_notification_service::deliver_prepared_notifications(state, y1_planned).await;
    Ok(())
}

fn apply_y1_start_notifications(
    inner: &mut AppStateInner,
    site_id: &str,
    y1_start: Option<crate::db::fiscal_year_repository::FiscalYearStart>,
    today: chrono::NaiveDate,
) -> Vec<(
    crate::services::notification_service::Recipient,
    crate::services::notification_service::Message,
)> {
    let Some(start) = y1_start else {
        return Vec::new();
    };
    let year_num = start.year.year;
    upsert_y1_record(inner, site_id, start);
    super::period_notification_service::prepare_role_notifications(
        inner,
        site_id,
        super::period_notification_service::PeriodNotificationEvent::YearClosingStarted,
        super::period_notification_service::RoleNotificationPayload {
            today,
            reference_key: &year_num.to_string(),
            subject: &format!("{} mali yılı kapanış sürecine girdi", year_num),
            body: "Mali yıl başlangıç ayı güncellendi ve kapanış süreci başlatıldı (Y1).",
            requester_ref: None,
            closer_ref: None,
        },
    )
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
