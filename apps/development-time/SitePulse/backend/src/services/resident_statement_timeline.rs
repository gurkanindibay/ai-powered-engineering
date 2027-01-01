//! The month-by-month history of one statement section.

use chrono::{Datelike, NaiveDate};
use rust_decimal::Decimal;

use crate::models::{IndependentUnit, StatementDebtor, StatementPeriodEntry};
use crate::services::dues_ledger;
use crate::services::dues_periods::period_sort_key;
use crate::state::AppStateInner;

/// Every liability of one section, open or settled, oldest month first.
/// Unattributed liabilities belong to the current holder of the role.
pub(crate) fn period_timeline(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    section: &StatementDebtor,
    today: NaiveDate,
) -> Vec<StatementPeriodEntry> {
    let calc = crate::services::DuesCalculationService::new();
    let mut dues: Vec<_> = inner
        .dues
        .iter()
        .filter(|d| {
            crate::auth::same_id(&d.unit_id, &unit.id)
                && d.debtor_type.as_str() == section.debtor_type
                && match d.liable_person_id {
                    Some(person) => section.liable_person_id == Some(person),
                    None => !section.is_former,
                }
        })
        .map(|stored| {
            if stored.status.is_collectable() {
                calc.calculate_delay_penalty(stored.clone(), today)
            } else {
                stored.clone()
            }
        })
        .collect();
    // A capital installment is labelled by project, not by month: it sorts by
    // the month it is due, so the running balance follows time.
    dues.sort_by_key(|d| (timeline_month(&d.period, d.due_date), d.due_date));
    let mut running_balance = Decimal::ZERO;
    dues.into_iter()
        .map(|d| {
            let cancelled = d.status == crate::models::DebtStatus::Cancelled;
            let outstanding = if cancelled {
                Decimal::ZERO
            } else {
                money(dues_ledger::outstanding(&d))
            };
            running_balance += outstanding;
            StatementPeriodEntry {
                outstanding,
                running_balance: money(running_balance),
                paid: money(d.paid_principal + d.paid_penalty),
                principal_charged: money(d.principal_amount),
                penalty_charged: money(d.delay_penalty),
                expense_type: d.expense_type.as_str().to_string(),
                due_date: d.due_date,
                due_id: d.id,
                period: d.period,
                cancelled,
            }
        })
        .collect()
}

fn timeline_month(period: &str, due_date: NaiveDate) -> (i32, u32) {
    match period_sort_key(period) {
        (_, 0) => (due_date.year(), due_date.month()),
        key => key,
    }
}

/// Fixed two-decimal scale, so a ledger rebuilt from the database after a restart
/// serialises exactly like the one held in memory ("0.00", never "0").
pub(super) fn money(mut amount: Decimal) -> Decimal {
    amount.rescale(2);
    amount
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn installments_sort_in_the_month_they_are_due() {
        let due = NaiveDate::from_ymd_opt(2026, 11, 30).unwrap_or_default();
        let project = timeline_month("Facade: Taksit 1/3", due);
        assert!(project > timeline_month("Ekim 2026", due));
        assert_eq!(project, timeline_month("Kasım 2026", due));
    }

    #[test]
    fn money_always_serialises_with_two_decimals() {
        assert_eq!(money(Decimal::ZERO).to_string(), "0.00");
        assert_eq!(money(Decimal::new(15, 1)).to_string(), "1.50");
    }
}
