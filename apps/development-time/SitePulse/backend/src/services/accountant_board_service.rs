//! One row per site assigned to an accountant (UX-7): the month to close next,
//! its checklist, its deadlines, and what waits on the auditor or the year end.

use std::cmp::Reverse;
use std::collections::{BTreeSet, HashSet};

use chrono::{Datelike, NaiveDate};
use rust_decimal::Decimal;
use sitepulse_domain::domain::{parse_id_to_i64, FiscalYearState, PeriodReviewStatus};

use crate::authorization::same_site;
use crate::domain::billing_period::BillingPeriod;
use crate::models::{
    AccountantBoardRow, AccountantChecklistStatus, AdvanceExitSettlement, CloseCheckStatus,
    DuesPeriodStatus, Permission, Role, User, REQUEST_PENDING,
};
use crate::services::accountant_service::assigned_sites_for_user;
use crate::services::advance_exit_settlement_service::AdvanceExitSettlementService;
use crate::services::billing_period_service::{summary_for, BillingPeriodService};
use crate::services::dues_ledger;
use crate::services::finance_common::{
    is_open, same_actor, site_today_at, Caller, FinanceError, FinanceResult,
};
use crate::services::site_mode_service;
use crate::services::DuesCalculationService;
use crate::state::{AppState, AppStateInner};

pub struct AccountantBoardService<'a> {
    state: &'a AppState,
}

impl<'a> AccountantBoardService<'a> {
    pub fn new(state: &'a AppState) -> Self {
        Self { state }
    }

    /// Rows for the accountant's assigned sites in order of urgency: blocked,
    /// then the most overdue, then the largest open debt.
    ///
    /// # Errors
    /// Refuses every other role; reports unreadable assignments or checks.
    pub async fn board(&self, user: &User) -> FinanceResult<Vec<AccountantBoardRow>> {
        // An owner chosen as accountant too holds the role in a row (#1056).
        let holds_role = user.role == Role::Accountant
            || self
                .state
                .inner
                .read()
                .await
                .user_site_roles
                .iter()
                .any(|row| {
                    row.role == Role::Accountant && crate::auth::same_id(&row.user_id, &user.id)
                });
        if !holds_role {
            return Err(FinanceError::Forbidden(
                "Only an accountant has a board across sites".to_string(),
            ));
        }
        let sites = assigned_sites_for_user(self.state, user)
            .await
            .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
        let mut rows = Vec::with_capacity(sites.len());
        for site_id in sites {
            rows.push(self.row(&site_id, user).await?);
        }
        rows.sort_by(|a, b| urgency(a).cmp(&urgency(b)));
        Ok(rows)
    }

    async fn row(&self, site_id: &str, user: &User) -> FinanceResult<AccountantBoardRow> {
        let (mut row, open_month, close_is_a_task) = {
            let inner = self.state.inner.read().await;
            let (mut row, open_month) = site_row(&inner, site_id, self.state.now());
            add_figures(&inner, &mut row, self.state.now())?;
            // Offered exactly when the site screen offers it: an open month
            // (also a reopened one) whose close is a person's task. Read with
            // the figures.
            let close_is_a_task = inner.dues_periods.iter().any(|period| {
                row.period_id.as_deref() == Some(period.id.as_str()) && period.status.is_open()
            }) && site_mode_service::period_task_due(&inner, site_id);
            let actor = user.id.as_str();
            // Same permission gates as approval_queue_service, so the board and the
            // home waiting list cannot drift apart if role permissions change.
            let permissions = Permission::permissions_for_role(user.role);
            if permissions.contains(&Permission::AdjustmentApprove) {
                row.pending_corrections = u32::try_from(
                    inner
                        .finance
                        .corrections
                        .iter()
                        .filter(|c| {
                            crate::auth::same_id(&c.site_id, site_id)
                                && c.status == REQUEST_PENDING
                                && !same_actor(&c.requested_by, actor)
                        })
                        .count(),
                )
                .unwrap_or(u32::MAX);
            }
            if permissions.contains(&Permission::PaymentReassignmentApprove) {
                row.pending_payment_reassignments = u32::try_from(
                    inner
                        .finance
                        .payment_reassignments
                        .iter()
                        .filter(|r| {
                            crate::auth::same_id(&r.site_id, site_id)
                                && r.status == REQUEST_PENDING
                                && !same_actor(&r.requested_by, actor)
                        })
                        .count(),
                )
                .unwrap_or(u32::MAX);
            }
            (row, open_month, close_is_a_task)
        };
        if self.state.db_pool().is_some() {
            let caller = Caller {
                site_id: site_id.to_string(),
                user_id: user.id.clone(),
                email: user.email.clone(),
                role: Role::Accountant,
                unit_id: None,
            };
            match AdvanceExitSettlementService::new(self.state)
                .list_with_self_approval(&caller)
                .await
            {
                Ok((settlements, can_self_approve)) => {
                    row.pending_exit_settlements = Some(awaiting_decision_count(
                        &settlements,
                        &caller.actor(),
                        can_self_approve,
                    ));
                }
                // One site's queue must not take the whole board down: the count stays unknown.
                Err(error) => {
                    tracing::warn!(site_id, %error, "Exit settlement queue could not be counted");
                }
            }
        }
        let (Some(period_id), Some((month, today))) = (row.period_id.clone(), open_month) else {
            return Ok(row);
        };
        if month.last_day() >= today {
            row.checklist_status = AccountantChecklistStatus::InProgress;
            return Ok(row);
        }
        let evaluation = BillingPeriodService::new(self.state)
            .evaluate_close(site_id, &period_id)
            .await?;
        row.blocked_checks = evaluation
            .checks
            .iter()
            .filter(|check| check.status == CloseCheckStatus::Blocked)
            .map(|check| check.check_id.clone())
            .collect();
        row.warning_count = evaluation
            .checks
            .iter()
            .filter(|check| check.status == CloseCheckStatus::Warning)
            .map(|_| 1)
            .sum();
        row.checklist_status = if row.blocked_checks.is_empty() {
            AccountantChecklistStatus::Ready
        } else {
            AccountantChecklistStatus::Blocked
        };
        row.close_available =
            row.checklist_status == AccountantChecklistStatus::Ready && close_is_a_task;
        Ok(row)
    }
}

fn urgency(row: &AccountantBoardRow) -> (bool, Reverse<i64>, Reverse<Decimal>, &str) {
    (
        row.checklist_status != AccountantChecklistStatus::Blocked,
        Reverse(row.days_overdue),
        Reverse(row.outstanding),
        &row.site_name,
    )
}

/// A unit id as `same_id` compares it: by number, else by its text.
fn id_key(id: &str) -> (Option<i64>, &str) {
    let number = parse_id_to_i64(id);
    (number, if number.is_some() { "" } else { id })
}

/// Adds the site's open debt and the figures of the month to close next.
fn add_figures(
    inner: &AppStateInner,
    row: &mut AccountantBoardRow,
    now: chrono::DateTime<chrono::Utc>,
) -> FinanceResult<()> {
    let units: HashSet<(Option<i64>, &str)> = inner
        .units
        .iter()
        .filter(|unit| same_site(&unit.site_id, &row.site_id))
        .map(|unit| id_key(&unit.id))
        .collect();
    let mut owing = BTreeSet::new();
    // The late fee is evaluated up to today, as on the manager's home: the
    // stored fee lags until the daily job runs (#2112).
    let calc = DuesCalculationService::new();
    let today = site_today_at(inner, &row.site_id, now);
    let mut open_by_month = std::collections::BTreeMap::new();
    for due in &inner.dues {
        if !is_open(due) || !units.contains(&id_key(&due.unit_id)) {
            continue;
        }
        let open = dues_ledger::outstanding(&calc.calculate_delay_penalty(due.clone(), today));
        if open > Decimal::ZERO {
            row.outstanding += open;
            owing.insert(due.unit_id.as_str());
            *open_by_month
                .entry(due.period.clone())
                .or_insert(Decimal::ZERO) += open;
        }
    }
    row.open_by_month = open_by_month;
    // The same figure as the manager's home: money held for a former owner or
    // tenant is still advance the site holds (#2082).
    row.advance_balance = inner
        .units
        .iter()
        .filter(|unit| same_site(&unit.site_id, &row.site_id))
        .map(|unit| inner.advance_total(&unit.id) + inner.held_advance_total(&unit.id))
        .sum();
    row.units_in_debt = u32::try_from(owing.len()).unwrap_or(u32::MAX);
    if let Some(period_id) = row.period_id.as_deref() {
        let month = summary_for(inner, &row.site_id, period_id)?;
        row.month_accrued = Some(month.accrued);
        row.month_collected = Some(month.collected);
        row.month_outstanding = Some(month.outstanding);
    }
    Ok(())
}

/// Pending requests this actor may decide: their own count only when self-approval applies.
pub fn awaiting_decision_count(
    settlements: &[AdvanceExitSettlement],
    actor: &str,
    can_self_approve: bool,
) -> u32 {
    let count = settlements
        .iter()
        .filter(|item| {
            item.status == REQUEST_PENDING
                && (can_self_approve || !same_actor(&item.requested_by, actor))
        })
        .count();
    u32::try_from(count).unwrap_or(u32::MAX)
}

/// Everything of a row that needs no close evaluation, with the open month and
/// the site's local date when there is a month to evaluate.
fn site_row(
    inner: &AppStateInner,
    site_id: &str,
    now: chrono::DateTime<chrono::Utc>,
) -> (AccountantBoardRow, Option<(BillingPeriod, NaiveDate)>) {
    let site = inner.sites.iter().find(|site| same_site(&site.id, site_id));
    let timezone = site.map_or("UTC", |site| site.timezone.as_str());
    let today = crate::domain::clock::local_date(timezone, now);
    let periods = inner
        .dues_periods
        .iter()
        .filter(|period| same_site(&period.site_id, site_id));
    let open = periods
        .clone()
        .filter(|period| period.status.is_open())
        .filter_map(|period| {
            BillingPeriod::parse(&period.period_name)
                .ok()
                .map(|month| (month, period))
        })
        .min_by_key(|(month, _)| month.first_day());

    let close_day = u32::from(site.map_or(10, |site| site.auto_close_day));
    let deadline = open.and_then(|(month, _)| close_deadline(month, close_day));
    let auto_close_date = match (site, open, deadline) {
        (Some(site), Some((month, _)), Some(deadline))
            if crate::services::site_mode_service::auto_close_enabled_in(inner, site)
                && month.first_day()
                    >= crate::domain::accrual_schedule::previous_period(
                        BillingPeriod::of_date(today),
                    )
                    .first_day() =>
        {
            Some(deadline)
        }
        _ => None,
    };

    let closed_awaiting_review = periods.clone().any(|period| {
        matches!(
            period.status,
            DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
        ) && matches!(
            period.review_status,
            PeriodReviewStatus::AwaitingReview | PeriodReviewStatus::FindingResolved
        )
    });
    let mut finding_periods: Vec<(NaiveDate, String)> = periods
        .clone()
        .filter(|period| {
            matches!(
                period.status,
                DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
            ) && period.review_status == PeriodReviewStatus::FindingRaised
        })
        .filter_map(|period| {
            BillingPeriod::parse(&period.period_name)
                .ok()
                .map(|month| (month.first_day(), period.period_name.clone()))
        })
        .collect();
    finding_periods.sort();
    let years = inner
        .fiscal_years
        .iter()
        .filter(|year| same_site(&year.site_id, site_id));
    let year_awaiting_signature = years
        .clone()
        .any(|year| year.state == FiscalYearState::Closed);
    let year_end_due = years
        .filter(|year| match year.state {
            FiscalYearState::Closing => true,
            FiscalYearState::Open => year.end_date < today,
            _ => false,
        })
        .map(|year| year.year)
        .min();

    let mut waiting: Vec<(NaiveDate, String)> = periods
        .clone()
        .filter(|period| period.status.is_open())
        .filter_map(|period| {
            BillingPeriod::parse(&period.period_name)
                .ok()
                .filter(|month| month.last_day() < today)
                .map(|month| (month.first_day(), period.period_name.clone()))
        })
        .collect();
    waiting.sort();

    let row = AccountantBoardRow {
        site_id: site_id.to_string(),
        site_name: site.map_or_else(|| site_id.to_string(), |site| site.name.clone()),
        period_id: open.map(|(_, period)| period.id.clone()),
        period_name: open.map(|(_, period)| period.period_name.clone()),
        checklist_status: AccountantChecklistStatus::UpToDate,
        blocked_checks: Vec::new(),
        warning_count: 0,
        auto_close_date,
        days_overdue: deadline.map_or(0, |deadline| (today - deadline).num_days().max(0)),
        waiting_for_auditor: has_auditor(inner, site_id)
            && (closed_awaiting_review || year_awaiting_signature),
        open_findings: finding_periods.into_iter().map(|(_, name)| name).collect(),
        year_end_due,
        outstanding: Decimal::ZERO,
        units_in_debt: 0,
        month_accrued: None,
        month_collected: None,
        month_outstanding: None,
        advance_balance: Decimal::ZERO,
        months_awaiting_close: u32::try_from(waiting.len()).unwrap_or(u32::MAX),
        waiting_periods: waiting.into_iter().map(|(_, name)| name).collect(),
        close_due_date: deadline,
        close_available: false,
        pending_exit_settlements: None,
        pending_corrections: 0,
        pending_payment_reassignments: 0,
        open_by_month: std::collections::BTreeMap::new(),
    };
    (row, open.map(|(month, _)| (month, today)))
}

/// The close day in the month after `month`.
pub(crate) fn close_deadline(month: BillingPeriod, close_day: u32) -> Option<NaiveDate> {
    let next = month.last_day().succ_opt()?;
    NaiveDate::from_ymd_opt(next.year(), next.month(), close_day.clamp(1, 28))
}

fn has_auditor(inner: &AppStateInner, site_id: &str) -> bool {
    !crate::services::profile_service::auditor_accounts(inner, site_id).is_empty()
}
