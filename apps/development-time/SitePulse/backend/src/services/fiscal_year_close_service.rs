//! Year close (Y2) and the year page read models (UX-9).

use std::collections::{BTreeMap, HashSet};

use chrono::NaiveDate;

use super::billing_period_service::{require_manager_or_accountant, BillingPeriodService};
use super::fiscal_year_service::authorize_fiscal_year_close;
use super::fiscal_year_snapshot::{year_figures, year_months};
use super::period_notification_service::{
    deliver_prepared_notifications, prepare_role_notifications, PeriodNotificationEvent,
    RoleNotificationPayload,
};
use crate::{
    db::{
        billing_period_repository::{lock_site_period_lifecycle, BillingActor},
        fiscal_year_close_repository::close_fiscal_year_in_transaction,
    },
    domain::{
        billing_period::BillingPeriod,
        fiscal_year::{FiscalYear, FiscalYearState},
    },
    models::{
        AcceptedYearWarning, CloseCheckStatus, CloseEvaluation, CloseFiscalYearRequest,
        DuesPeriodStatus, FiscalYearDetail, FiscalYearOverview, FiscalYearRecord,
        FiscalYearSnapshot, PaymentReassignment,
    },
    services::finance_common::{conflict, invalid, not_found, Caller, FinanceError, FinanceResult},
    state::{AppState, AppStateInner},
};
use sitepulse_domain::domain::{first_year_after_change, FiscalYearTransition, PeriodRefusalCode};

/// First and last day of a fiscal year: the stored record wins, otherwise the
/// site's start month decides (FY-7).
pub fn fiscal_window(
    inner: &AppStateInner,
    site_id: &str,
    year: i32,
) -> FinanceResult<(NaiveDate, NaiveDate)> {
    if let Some(record) = stored_year(inner, site_id, year) {
        return Ok((record.start_date, record.end_date));
    }
    let start_month = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .map_or(1, |site| site.fiscal_year_start_month);
    let fiscal_year =
        FiscalYear::new(year, start_month).ok_or_else(|| invalid("Invalid fiscal year"))?;
    Ok((fiscal_year.start, fiscal_year.end))
}

fn stored_year<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    year: i32,
) -> Option<&'a FiscalYearRecord> {
    inner
        .fiscal_years
        .iter()
        .find(|record| crate::auth::same_id(&record.site_id, site_id) && record.year == year)
}

fn latest_snapshot<'a>(
    inner: &'a AppStateInner,
    record: &FiscalYearRecord,
) -> Option<&'a FiscalYearSnapshot> {
    inner
        .fiscal_year_snapshots
        .iter()
        .filter(|snapshot| {
            crate::auth::same_id(&snapshot.site_id, &record.site_id)
                && snapshot.fiscal_year_id == record.id
        })
        .max_by_key(|snapshot| snapshot.snapshot_version)
}

fn overview(inner: &AppStateInner, record: &FiscalYearRecord) -> FiscalYearOverview {
    let months = year_months(inner, &record.site_id, record.start_date, record.end_date);
    let closed = months
        .iter()
        .filter(|month| {
            matches!(
                month.status,
                Some(DuesPeriodStatus::Closed | DuesPeriodStatus::Locked)
            )
        })
        .count();
    let snapshot_version = (!record.snapshot_voided)
        .then(|| latest_snapshot(inner, record).map(|snapshot| snapshot.snapshot_version))
        .flatten();
    let assembly_decision = inner
        .fiscal_year_assembly_decisions
        .iter()
        .filter(|decision| {
            crate::auth::same_id(&decision.site_id, &record.site_id)
                && decision.fiscal_year == record.year
        })
        .max_by_key(|decision| (decision.recorded_at, decision.decision_number))
        .cloned();
    let release_names = assembly_decision
        .as_ref()
        .into_iter()
        .flat_map(|decision| &decision.manager_releases)
        .filter_map(|release| {
            crate::auth::find_account(&inner.users, &release.manager_user_id)
                .filter(|user| !user.full_name.trim().is_empty())
                .map(|user| (release.manager_user_id.clone(), user.full_name.clone()))
        })
        .collect();
    FiscalYearOverview {
        release_names,
        fiscal_year: record.year,
        start_date: record.start_date,
        end_date: record.end_date,
        state: record.state,
        closed_month_count: u32::try_from(closed).unwrap_or(u32::MAX),
        month_count: u32::try_from(months.iter().filter(|m| !m.before_start).count())
            .unwrap_or(u32::MAX),
        months,
        snapshot_version,
        rejection_flag: record.rejection_flag,
        assembly_decision,
    }
}

fn stored_years(inner: &AppStateInner, site_id: &str) -> Vec<FiscalYearOverview> {
    inner
        .fiscal_years
        .iter()
        .filter(|record| crate::auth::same_id(&record.site_id, site_id))
        .map(|record| overview(inner, record))
        .collect()
}

fn newest_first(mut years: Vec<FiscalYearOverview>) -> Vec<FiscalYearOverview> {
    years.sort_by_key(|year| std::cmp::Reverse(year.fiscal_year));
    years
}

/// Overviews of the years that have billing periods but no stored record yet.
///
/// These years exist only in this response: the record built for each one is
/// never saved, and `GET /fiscal-years/{year}` refuses them until Y1 stores one.
fn running_years(inner: &AppStateInner, site_id: &str) -> Vec<FiscalYearOverview> {
    let start_month = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .map_or(1, |site| site.fiscal_year_start_month);
    let stored: Vec<_> = inner
        .fiscal_years
        .iter()
        .filter(|record| crate::auth::same_id(&record.site_id, site_id))
        .collect();
    let years: BTreeMap<i32, FiscalYear> = inner
        .dues_periods
        .iter()
        .filter(|period| crate::auth::same_id(&period.site_id, site_id))
        .filter_map(|period| BillingPeriod::parse(&period.period_name).ok())
        .map(|month| month.first_day())
        .filter(|day| {
            !stored
                .iter()
                .any(|record| record.start_date <= *day && *day <= record.end_date)
        })
        .filter_map(|day| FiscalYear::containing(day, start_month))
        .filter(|year| stored.iter().all(|record| record.year != year.year))
        .map(|year| (year.year, year))
        .collect();
    years
        .into_values()
        .map(|year| {
            let record = FiscalYearRecord {
                id: format!("{site_id}:{}", year.year),
                site_id: site_id.to_string(),
                year: year.year,
                start_month: year.start_month,
                start_date: year.start,
                end_date: year.end,
                state: FiscalYearState::Open,
                snapshot_voided: false,
                audit_signature_voided: false,
                rejection_flag: false,
            };
            overview(inner, &record)
        })
        .collect()
}

/// Every warning check needs its own written reason; nothing else may be accepted.
fn accepted_reasons(
    evaluation: &CloseEvaluation,
    accepted: &[AcceptedYearWarning],
) -> FinanceResult<Vec<AcceptedYearWarning>> {
    let blocked: Vec<&str> = evaluation
        .checks
        .iter()
        .filter(|check| check.status == CloseCheckStatus::Blocked)
        .map(|check| check.check_id.as_str())
        .collect();
    if !blocked.is_empty() {
        return Err(conflict(PeriodRefusalCode::Rc10.format_conflict(format!(
            "{} year close checks block the close: {}",
            blocked.len(),
            blocked.join(", ")
        ))));
    }
    let warnings: HashSet<&str> = evaluation
        .checks
        .iter()
        .filter(|check| check.status == CloseCheckStatus::Warning)
        .map(|check| check.check_id.as_str())
        .collect();
    let mut reasons = Vec::with_capacity(accepted.len());
    let mut seen = HashSet::new();
    for warning in accepted {
        let reason = warning.reason.trim();
        if reason.is_empty() {
            return Err(invalid("Every accepted warning needs a written reason"));
        }
        if !warnings.contains(warning.check_id.as_str()) || !seen.insert(&warning.check_id) {
            return Err(invalid(
                "A reason was given for a check that is not warning",
            ));
        }
        reasons.push(AcceptedYearWarning {
            check_id: warning.check_id.clone(),
            reason: reason.to_string(),
        });
    }
    if seen.len() != warnings.len() {
        return Err(conflict(PeriodRefusalCode::Rc10.format_conflict(
            "Every year close warning needs an accepted reason",
        )));
    }
    Ok(reasons)
}

fn build_snapshot(
    inner: &AppStateInner,
    record: &FiscalYearRecord,
    closed_by: String,
    closed_at: chrono::DateTime<chrono::Utc>,
    accepted_warnings: Vec<AcceptedYearWarning>,
    reassignments: &[PaymentReassignment],
) -> FiscalYearSnapshot {
    let figures = year_figures(inner, &record.site_id, record.start_date, record.end_date);
    let version = latest_snapshot(inner, record).map_or(1, |s| s.snapshot_version + 1);
    FiscalYearSnapshot {
        site_id: record.site_id.clone(),
        fiscal_year_id: record.id.clone(),
        fiscal_year: record.year,
        snapshot_version: version,
        start_date: record.start_date,
        end_date: record.end_date,
        total_income: figures.total_income,
        total_expense: figures.total_expense,
        income: figures.income,
        expense: figures.expense,
        units: figures.units,
        unassigned_receivables: figures.unassigned_receivables,
        opening_balances: figures.opening_balances,
        debtors: figures.debtors,
        reserve_balance: figures.reserve_balance,
        projects: figures.projects,
        months: year_months(inner, &record.site_id, record.start_date, record.end_date),
        audit_report: Some(super::fiscal_year_pack_service::build_audit_report(
            inner,
            &record.site_id,
            record.start_date,
            record.end_date,
            record.state,
            record.audit_signature_voided,
            &accepted_warnings,
        )),
        accepted_warnings,
        closed_by,
        closed_at,
        snapshot_status: crate::models::FiscalYearSnapshotStatus::Draft,
        finalized_by: None,
        finalized_at: None,
        adjustments_and_reopens: super::fiscal_year_pack_service::build_governance_events(
            inner,
            &record.site_id,
            record.start_date,
            record.end_date,
            reassignments,
        ),
        next_year_budget: super::fiscal_year_pack_service::build_next_year_budget(
            inner,
            &record.site_id,
            record.year,
        ),
        person_balances: super::fiscal_year_snapshot::person_balances(
            inner,
            &record.site_id,
            record.start_date,
            record.end_date,
        ),
        manager_figures: super::fiscal_year_pack_service::build_manager_figures(
            inner,
            &record.site_id,
            record.start_date,
            record.end_date,
        ),
    }
}

pub struct FiscalYearCloseService<'a> {
    state: &'a AppState,
}

impl<'a> FiscalYearCloseService<'a> {
    pub fn new(state: &'a AppState) -> Self {
        Self { state }
    }

    /// The site's fiscal years, newest first.
    pub async fn list(&self, site_id: &str) -> Vec<FiscalYearOverview> {
        let inner = self.state.inner.read().await;
        newest_first(stored_years(&inner, site_id))
    }

    /// UX-3 / FY-6: [`Self::list`] plus the running years, which have no stored
    /// record until Y1, newest first.
    pub async fn timeline(&self, site_id: &str) -> Vec<FiscalYearOverview> {
        // One guard, so a Y1 record created meanwhile cannot drop its year.
        let inner = self.state.inner.read().await;
        let mut years = stored_years(&inner, site_id);
        years.extend(running_years(&inner, site_id));
        newest_first(years)
    }

    pub async fn detail(&self, site_id: &str, year: i32) -> FinanceResult<FiscalYearDetail> {
        let inner = self.state.inner.read().await;
        let record = stored_year(&inner, site_id, year)
            .ok_or_else(|| not_found("Fiscal year was not found"))?;
        let overview = overview(&inner, record);
        let snapshot = overview
            .snapshot_version
            .and_then(|_| latest_snapshot(&inner, record).cloned());
        Ok(FiscalYearDetail { overview, snapshot })
    }

    /// Y1 on request: moves an ended `OPEN` year (including a billed year that
    /// has no stored row yet) to `CLOSING` without waiting for the scheduler.
    /// The accountant starts it; the manager is the fallback (CL-3, PM-1).
    pub async fn start_closing(
        &self,
        caller: &Caller,
        year: i32,
        request_id: &str,
    ) -> FinanceResult<FiscalYearOverview> {
        authorize_fiscal_year_close(self.state, caller).await?;
        let (fiscal_year, needs_start) = {
            let inner = self.state.inner.read().await;
            let timezone = super::finance_common::site_timezone(&inner, &caller.site_id);
            let today = self.state.today_in(&timezone);
            if let Some(record) = stored_year(&inner, &caller.site_id, year) {
                let window = FiscalYear {
                    year: record.year,
                    start_month: record.start_month,
                    start: record.start_date,
                    end: record.end_date,
                };
                match record.state {
                    FiscalYearState::Closing => (window, false),
                    FiscalYearState::Open => {
                        if record.end_date >= today {
                            return Err(conflict("The fiscal year has not ended yet"));
                        }
                        (window, true)
                    }
                    _ => return Err(conflict("Only an open fiscal year can start closing")),
                }
            } else {
                let (start_month, effective_start) = inner
                    .sites
                    .iter()
                    .find(|site| crate::auth::same_id(&site.id, &caller.site_id))
                    .map_or((1, None), |site| {
                        (
                            site.fiscal_year_start_month,
                            site.fiscal_year_start_effective_on,
                        )
                    });
                let effective_start = match effective_start {
                    Some(effective)
                        if inner.fiscal_years.iter().any(|record| {
                            crate::auth::same_id(&record.site_id, &caller.site_id)
                                && first_year_after_change(start_month, effective)
                                    .is_some_and(|first| first.year == record.year)
                        }) =>
                    {
                        None
                    }
                    other => other,
                };
                let window =
                    FiscalYear::new_with_effective_start(year, start_month, effective_start)
                        .ok_or_else(|| invalid("Invalid fiscal year"))?;
                if inner.fiscal_years.iter().any(|record| {
                    crate::auth::same_id(&record.site_id, &caller.site_id)
                        && record.start_date <= window.end
                        && record.end_date >= window.start
                }) {
                    return Err(conflict("The fiscal year overlaps an existing fiscal year"));
                }
                let months = FiscalYear::months_between(window.start, window.end);
                let billed = inner.dues_periods.iter().any(|period| {
                    crate::auth::same_id(&period.site_id, &caller.site_id)
                        && BillingPeriod::parse(&period.period_name)
                            .is_ok_and(|month| months.contains(&month))
                });
                if !billed {
                    return Err(not_found("Fiscal year was not found"));
                }
                if window.end >= today {
                    return Err(conflict("The fiscal year has not ended yet"));
                }
                (window, true)
            }
        };
        if needs_start {
            let repository = crate::db::fiscal_year_repository::FiscalYearRepository::for_pool(
                self.state.db_pool(),
            );
            let persisted = repository
                .start_closing_as(
                    &caller.site_id,
                    fiscal_year,
                    request_id,
                    "USER",
                    &caller.user_id,
                    caller.role.as_str(),
                )
                .await
                .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
            let Some(persisted) = persisted else {
                // Another request or the scheduler may have started it meanwhile.
                if self.state.db_pool().is_some() {
                    self.state
                        .reload_from_db()
                        .await
                        .map_err(FinanceError::Unavailable)?;
                    let inner = self.state.inner.read().await;
                    if let Some(record) = stored_year(&inner, &caller.site_id, year) {
                        if record.state == FiscalYearState::Closing {
                            return Ok(overview(&inner, record));
                        }
                    }
                }
                return Err(conflict("The fiscal year can no longer start closing"));
            };
            let mut inner = self.state.inner.write().await;
            if let Some(existing) = inner.fiscal_years.iter_mut().find(|record| {
                crate::auth::same_id(&record.site_id, &caller.site_id)
                    && record.year == persisted.year.year
            }) {
                existing.id = persisted.id.clone();
                existing.start_month = persisted.year.start_month;
                existing.start_date = persisted.year.start;
                existing.end_date = persisted.year.end;
                existing.state = FiscalYearState::Closing;
            } else {
                inner.fiscal_years.push(FiscalYearRecord {
                    id: persisted.id.clone(),
                    site_id: caller.site_id.clone(),
                    year: persisted.year.year,
                    start_month: persisted.year.start_month,
                    start_date: persisted.year.start,
                    end_date: persisted.year.end,
                    state: FiscalYearState::Closing,
                    snapshot_voided: false,
                    audit_signature_voided: false,
                    rejection_flag: false,
                });
            }
            if let Some(site) = inner
                .sites
                .iter_mut()
                .find(|site| crate::auth::same_id(&site.id, &caller.site_id))
            {
                if site
                    .fiscal_year_start_effective_on
                    .is_some_and(|effective| effective <= persisted.year.end)
                {
                    site.fiscal_year_start_effective_on = None;
                }
            }
        }
        let inner = self.state.inner.read().await;
        let record = stored_year(&inner, &caller.site_id, year)
            .ok_or_else(|| not_found("Fiscal year was not found"))?;
        Ok(overview(&inner, record))
    }

    /// What Y2 would freeze if the year were closed now; nothing is stored.
    pub async fn preview(&self, caller: &Caller, year: i32) -> FinanceResult<FiscalYearSnapshot> {
        require_manager_or_accountant(caller)?;
        let inner =
            super::fiscal_year_snapshot::fiscal_read_view(self.state, &caller.site_id).await?;
        let record = stored_year(&inner, &caller.site_id, year)
            .ok_or_else(|| not_found("Fiscal year was not found"))?;
        Ok(build_snapshot(
            &inner,
            record,
            caller.actor(),
            self.state.now(),
            Vec::new(),
            &inner.finance.payment_reassignments,
        ))
    }

    /// Y2: `CLOSING` → `CLOSED` once YC1–YC4 pass and YC5–YC6 warnings have reasons.
    /// The assigned accountant closes; the manager is the fallback (CL-3).
    pub async fn close(
        &self,
        caller: &Caller,
        year: i32,
        request: &CloseFiscalYearRequest,
        request_id: &str,
    ) -> FinanceResult<FiscalYearSnapshot> {
        authorize_fiscal_year_close(self.state, caller).await?;
        let unavailable =
            |error: &dyn std::fmt::Display| FinanceError::Unavailable(error.to_string());
        let mut client = match self.state.db_pool() {
            Some(pool) => Some(pool.get().await.map_err(|e| unavailable(&e))?),
            None => None,
        };
        // The site lifecycle lock keeps every month as checked until the commit.
        let tx = match client.as_mut() {
            Some(client) => {
                let tx = client.transaction().await.map_err(|e| unavailable(&e))?;
                let site = crate::db::base::require_id("site", &caller.site_id)
                    .map_err(|e| invalid(e.to_string()))?;
                crate::db::tenant_guard::tx_bind_tenant(&tx, site)
                    .await
                    .map_err(|e| unavailable(&e))?;
                lock_site_period_lifecycle(&tx, site)
                    .await
                    .map_err(|e| unavailable(&e))?;
                self.state
                    .reload_from_db()
                    .await
                    .map_err(FinanceError::Unavailable)?;
                Some(tx)
            }
            None => None,
        };
        let evaluation = BillingPeriodService::new(self.state)
            .evaluate_year_close(&caller.site_id, year)
            .await?;
        let (closed_state, snapshot) = {
            let inner =
                super::fiscal_year_snapshot::fiscal_read_view(self.state, &caller.site_id).await?;
            let record = stored_year(&inner, &caller.site_id, year)
                .ok_or_else(|| not_found("Fiscal year was not found"))?;
            let closed_state = record
                .state
                .transition(FiscalYearTransition::Y2Close)
                .map_err(|_| conflict("Only a year that is closing can be closed"))?;
            let reasons = accepted_reasons(&evaluation, &request.accepted_warnings)?;
            let snapshot = build_snapshot(
                &inner,
                record,
                caller.actor(),
                self.state.now(),
                reasons,
                &inner.finance.payment_reassignments,
            );
            (closed_state, snapshot)
        };
        if let Some(tx) = tx {
            let actor_display = caller.actor();
            close_fiscal_year_in_transaction(
                &tx,
                BillingActor {
                    actor_kind: "USER",
                    site_id: &caller.site_id,
                    user_id: &caller.user_id,
                    role_str: caller.role.as_str(),
                    actor_display: &actor_display,
                },
                &snapshot,
                closed_state,
                request_id,
            )
            .await?;
            tx.commit().await.map_err(|e| unavailable(&e))?;
        }
        let planned = self.apply(&snapshot, closed_state).await?;
        deliver_prepared_notifications(self.state, planned).await;
        tracing::info!(
            site_id = %caller.site_id,
            fiscal_year = year,
            snapshot_version = snapshot.snapshot_version,
            request_id,
            "Fiscal year closed"
        );
        Ok(snapshot)
    }

    async fn apply(
        &self,
        snapshot: &FiscalYearSnapshot,
        closed_state: FiscalYearState,
    ) -> FinanceResult<
        Vec<(
            super::notification_service::Recipient,
            super::notification_service::Message,
        )>,
    > {
        let mut inner = self.state.inner.write().await;
        let record = inner
            .fiscal_years
            .iter_mut()
            .find(|record| {
                crate::auth::same_id(&record.site_id, &snapshot.site_id)
                    && record.id == snapshot.fiscal_year_id
            })
            .ok_or_else(|| not_found("Fiscal year was not found"))?;
        // Without a database the write lock is the only guard against a second close.
        if self.state.db_pool().is_none() && record.state != FiscalYearState::Closing {
            return Err(conflict(
                "The fiscal year is no longer waiting to be closed",
            ));
        }
        record.state = closed_state;
        record.snapshot_voided = false;
        inner.fiscal_year_snapshots.push(snapshot.clone());
        let year = snapshot.fiscal_year;
        Ok(prepare_role_notifications(
            &inner,
            &snapshot.site_id,
            PeriodNotificationEvent::YearClosed,
            RoleNotificationPayload {
                today: crate::services::management_term_service::today_for(
                    self.state,
                    &inner,
                    &snapshot.site_id,
                ),
                reference_key: &format!("{year}:v{}", snapshot.snapshot_version),
                subject: &format!("{year} hesapları denetime hazır"),
                body: "Mali yıl kapatıldı ve yıl sonu özeti denetim için hazırlandı.",
                requester_ref: None,
                closer_ref: None,
            },
        ))
    }
}
