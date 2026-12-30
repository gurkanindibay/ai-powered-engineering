//! A person's share of the waivers, write-offs and corrections on one debt,
//! split the way the books post them, so a resident's year statement shows the
//! same accrual, late fee and correction lines as the staff statement (#2147).

use std::borrow::Cow;

use chrono::NaiveDate;
use rust_decimal::Decimal;

use crate::{
    models::{
        AccrualCorrection, DebtStatus, DuesLiability, ADJUSTMENT_PENALTY_REEVALUATION,
        ADJUSTMENT_PENALTY_WAIVER, ADJUSTMENT_WRITE_OFF, CORRECTION_CREDIT_NOTE,
        CORRECTION_RESPONSIBILITY_TRANSFER, REQUEST_APPROVED,
    },
    services::{accounting_service::accrual_date, finance_common::local_date},
    state::AppStateInner,
};

/// What approved adjustments took off one debt.
#[derive(Default)]
pub(super) struct DueAdjustments {
    /// Principal the debt accrued beyond what it holds now.
    pub principal: Decimal,
    /// Late fee the debt accrued beyond what it holds now.
    pub fee: Decimal,
    /// Both of the above that were decided before the year.
    pub before_year: Decimal,
    /// Both of the above that were decided within the year.
    pub in_year: Decimal,
}

impl DueAdjustments {
    fn add(
        &mut self,
        principal: Decimal,
        fee: Decimal,
        day: NaiveDate,
        start: NaiveDate,
        end: NaiveDate,
    ) {
        self.principal += principal;
        self.fee += fee;
        if day < start {
            self.before_year += principal + fee;
        } else if day <= end {
            self.in_year += principal + fee;
        }
    }
}

fn is_partial(correction: &AccrualCorrection) -> bool {
    correction.kind == CORRECTION_CREDIT_NOTE
        || (correction.kind == CORRECTION_RESPONSIBILITY_TRANSFER
            && correction.amount < correction.principal_before.unwrap_or_default())
}

/// `due` as it stood on `end`: a cancellation decided later is not yet in
/// effect, so the debt still counts, with what was paid on it (#2165).
pub(crate) fn as_of<'a>(
    inner: &AppStateInner,
    site_id: &str,
    due: &'a DuesLiability,
    end: NaiveDate,
) -> Cow<'a, DuesLiability> {
    let cancelled_later = due.status == DebtStatus::Cancelled
        && inner.finance.corrections.iter().any(|c| {
            c.status == REQUEST_APPROVED
                && crate::auth::same_id(&c.due_id, &due.id)
                && !is_partial(c)
                && c.decided_at
                    .is_some_and(|at| local_date(inner, site_id, at) > end)
        });
    if !cancelled_later {
        return Cow::Borrowed(due);
    }
    let mut live = due.clone();
    live.status =
        if live.paid_principal + live.paid_penalty >= live.principal_amount + live.delay_penalty {
            DebtStatus::Paid
        } else if live.due_date < end {
            DebtStatus::Overdue
        } else {
            DebtStatus::Pending
        };
    Cow::Owned(live)
}

/// The debts accrued by `end` as they stood then, cancelled ones first so the
/// money they returned is in the advance pool before offsets draw on it.
pub(super) fn accrued_by<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    end: NaiveDate,
) -> Vec<Cow<'a, DuesLiability>> {
    let mut dues: Vec<_> = inner
        .dues
        .iter()
        .filter(|due| accrual_date(due) <= end)
        .map(|due| as_of(inner, site_id, due, end))
        .collect();
    dues.sort_by_key(|due| due.status != DebtStatus::Cancelled);
    dues
}

/// The approved adjustments of `due`; a cancelled debt also carries the
/// correction that cancelled it, on top of what was taken off before.
pub(super) fn of_due(
    inner: &AppStateInner,
    site_id: &str,
    due: &DuesLiability,
    start: NaiveDate,
    end: NaiveDate,
) -> DueAdjustments {
    let today = || crate::services::finance_common::site_today(inner, site_id);
    let cancelled = due.status == crate::models::DebtStatus::Cancelled;
    let mut total = DueAdjustments::default();
    for c in inner.finance.corrections.iter().filter(|c| {
        c.status == REQUEST_APPROVED
            && crate::auth::same_id(&c.due_id, &due.id)
            && (cancelled || is_partial(c))
    }) {
        let day = c
            .decided_at
            .map_or_else(today, |at| local_date(inner, site_id, at));
        let (principal, fee) = if !is_partial(c) {
            (c.principal_before, c.penalty_before)
        } else {
            (Some(c.amount), c.penalty_reversed)
        };
        total.add(
            principal.unwrap_or_default(),
            fee.unwrap_or_default(),
            day,
            start,
            end,
        );
    }
    for a in inner
        .finance
        .adjustments
        .iter()
        .filter(|a| a.status == REQUEST_APPROVED && a.due_id == due.id)
    {
        let day = a.booked_on.unwrap_or_else(|| {
            a.decided_at
                .map_or_else(today, |at| local_date(inner, site_id, at))
        });
        let (principal, fee) = match a.kind.as_str() {
            ADJUSTMENT_WRITE_OFF => (a.amount, Decimal::ZERO),
            ADJUSTMENT_PENALTY_WAIVER | ADJUSTMENT_PENALTY_REEVALUATION => {
                (Decimal::ZERO, a.amount)
            }
            _ => continue,
        };
        total.add(principal, fee, day, start, end);
    }
    total
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_debt_cancelled_after_the_day_is_overdue_only_once_its_due_date_passed() {
        let end = NaiveDate::from_ymd_opt(2026, 12, 31).unwrap();
        let mut inner = AppStateInner::default();
        inner.finance.corrections.push(
            serde_json::from_value(serde_json::json!({
                "id": 1, "site_id": "s-1", "unit_id": "u-1", "due_id": "due-1",
                "period": "2026-12", "debtor_type": "OWNER", "kind": "CANCEL",
                "amount": "50.00", "reason": "Billing error", "requested_by": "manager",
                "requested_at": "2027-01-10T09:00:00Z", "status": REQUEST_APPROVED,
                "decided_at": "2027-01-10T10:00:00Z", "principal_before": "50.00",
            }))
            .unwrap(),
        );
        let mut due: DuesLiability = serde_json::from_value(serde_json::json!({
            "id": "due-1", "unit_id": "u-1", "unit_block": "A", "unit_number": 1,
            "period": "2026-12", "expense_type": "OPERATIONAL_DUES",
            "principal_amount": "50.00", "delay_penalty": "0.00", "total_amount": "0.00",
            "paid_principal": "0.00", "paid_penalty": "0.00", "debtor_type": "OWNER",
            "due_date": "2027-01-15", "status": "CANCELLED",
        }))
        .unwrap();
        let status = |due: &DuesLiability| as_of(&inner, "s-1", due, end).status;

        assert_eq!(status(&due), DebtStatus::Pending);
        due.due_date = NaiveDate::from_ymd_opt(2026, 12, 15).unwrap();
        assert_eq!(status(&due), DebtStatus::Overdue);
    }
}
