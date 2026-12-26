//! Late fee of opening debts (SPEC-010 OB-9): the entered fee is kept, and new fee
//! accrues from the opening date.

use chrono::NaiveDate;
use rust_decimal::Decimal;

use crate::models::DuesLiability;

/// Opening debts by liability id: the entered late fee and the opening date.
pub(super) type OpeningFees = std::collections::HashMap<String, (Decimal, NaiveDate)>;

pub(super) fn opening_fees(inner: &crate::state::AppStateInner, site_id: &str) -> OpeningFees {
    crate::services::opening_balance_service::confirmed_opening(inner, site_id)
        .into_iter()
        .flat_map(|o| {
            o.debts()
                .into_iter()
                .map(|(due, (_, late_fee))| (due.to_string(), (late_fee, o.opening_date)))
        })
        .collect()
}

/// The day rows of a re-evaluated liability: an opening debt accrues from the opening date.
pub(super) fn rewritten_rows(
    site_id: &str,
    due: &DuesLiability,
    payments: &[(NaiveDate, Decimal)],
    after: NaiveDate,
    openings: &OpeningFees,
) -> Vec<crate::models::LateFeeAccrual> {
    let mut basis = due.clone();
    if let Some((_, start)) = openings.get(&due.id) {
        basis.effective_due_date = Some(*start);
    }
    crate::services::late_fee_service::rewritten_accruals(
        site_id,
        &basis,
        payments,
        after,
        due.penalty_accrued_through.unwrap_or(after),
    )
}

pub(super) fn fee_through(
    calc: &crate::services::DuesCalculationService,
    due: &DuesLiability,
    opening: Option<(Decimal, NaiveDate)>,
    through: NaiveDate,
    payments: &[(NaiveDate, Decimal)],
) -> Decimal {
    let (kept, start) = opening.unwrap_or((Decimal::ZERO, due.fee_due_date()));
    kept + calc.penalty_through_with_grace(
        due.principal_amount,
        start,
        through,
        payments,
        due.grace_days,
    )
}
