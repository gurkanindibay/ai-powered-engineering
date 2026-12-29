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
    services::finance_common::local_date,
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
pub(super) fn as_of<'a>(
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
        } else {
            DebtStatus::Overdue
        };
    Cow::Owned(live)
}

/// The approved adjustments of `due`; a cancelled debt carries only the
/// correction that cancelled it.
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
            && is_partial(c) != cancelled
    }) {
        let day = c
            .decided_at
            .map_or_else(today, |at| local_date(inner, site_id, at));
        let (principal, fee) = if cancelled {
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
    if cancelled {
        return total;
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
