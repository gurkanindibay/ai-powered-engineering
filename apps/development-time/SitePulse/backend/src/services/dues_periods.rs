//! Ordering of dues period labels ("Kasım 2026").

use crate::models::DuesLiability;
use chrono::Datelike;
use rust_decimal::Decimal;
use std::collections::HashMap;

pub(crate) fn period_sort_key(period: &str) -> (i32, u32) {
    let parts: Vec<&str> = period.split_whitespace().collect();
    if parts.len() == 2 {
        let month_idx = match parts[0].to_lowercase().as_str() {
            "ocak" => 1,
            "şubat" | "subat" => 2,
            "mart" => 3,
            "nisan" => 4,
            "mayıs" | "mayis" => 5,
            "haziran" => 6,
            "temmuz" => 7,
            "ağustos" | "agustos" => 8,
            "eylül" | "eylul" => 9,
            "ekim" => 10,
            "kasım" | "kasim" => 11,
            "aralık" | "aralik" => 12,
            _ => 0,
        };
        let year = parts[1].parse::<i32>().unwrap_or(0);
        (year, month_idx)
    } else {
        (0, 0)
    }
}

/// Debt each unit still owes for periods before the selected one. A period label that is not
/// "Month Year" is placed by its due date.
pub(crate) fn older_debt_by_unit<'a>(
    dues: &'a [DuesLiability],
    selected_period: &str,
) -> HashMap<&'a str, Decimal> {
    let selected = period_sort_key(selected_period);
    let mut totals: HashMap<&str, Decimal> = HashMap::new();
    for due in dues.iter().filter(|d| d.status.is_collectable()) {
        let key = match period_sort_key(&due.period) {
            (0, 0) => (due.due_date.year(), due.due_date.month()),
            key => key,
        };
        if key < selected {
            *totals.entry(due.unit_id.as_str()).or_default() += due.total_amount;
        }
    }
    totals
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::DebtStatus;

    #[test]
    fn older_debt_sums_only_collectable_dues_from_earlier_periods() {
        let due = |unit: &str, period: &str, total: i64, status: DebtStatus| {
            let mut due: DuesLiability = serde_json::from_value(serde_json::json!({
                "id": period, "unit_id": unit, "period": period,
                "principal_amount": "0", "delay_penalty": "0", "total_amount": "0",
                "due_date": "2026-06-10", "status": "PENDING",
            }))
            .expect("due fixture");
            due.total_amount = Decimal::from(total);
            due.status = status;
            due
        };
        let dues = [
            due("u1", "Haziran 2026", 1850, DebtStatus::Overdue),
            due("u1", "Devir bakiyesi", 100, DebtStatus::Pending),
            due("u1", "Kasım 2026", 1500, DebtStatus::Overdue),
            due("u1", "Aralık 2026", 1500, DebtStatus::Pending),
            due("u1", "Mayıs 2026", 900, DebtStatus::Paid),
            due("u1", "Nisan 2026", 900, DebtStatus::Cancelled),
            due("u2", "Haziran 2026", 700, DebtStatus::Overdue),
        ];
        assert_eq!(
            older_debt_by_unit(&dues, "Kasım 2026")
                .get("u1")
                .copied()
                .unwrap_or_default(),
            Decimal::from(1950)
        );
    }
}
