//! Breakdown of the 120 receivable balance for the closing pack.

use rust_decimal::Decimal;

use crate::models::DuesPeriodSnapshot;
use crate::services::receipt_document::try_amount;

/// Splits the 120 receivable balance into opening balance and this month's
/// movements so the reconciliation difference can be traced.
pub(super) fn receivable_breakdown(
    snapshot: &DuesPeriodSnapshot,
    closing_balance: Decimal,
) -> Vec<(String, String)> {
    let mut opening = Decimal::ZERO;
    let mut accrual = Decimal::ZERO;
    let mut penalty = Decimal::ZERO;
    let mut receipts = Decimal::ZERO;
    let mut reductions = Decimal::ZERO;
    let mut other = Decimal::ZERO;
    let mut movement = Decimal::ZERO;
    for entry in &snapshot.journal_entries {
        let net: Decimal = entry
            .lines
            .iter()
            .filter(|line| line.account_code == "120")
            .map(|line| line.debit - line.credit)
            .sum();
        if net == Decimal::ZERO {
            continue;
        }
        movement += net;
        match entry.source.as_str() {
            "OPENING" | "OPENING_CORRECTION" => opening += net,
            "ACCRUAL" => accrual += net,
            "PENALTY" => penalty += net,
            "RECEIPT" | "REVERSAL" => receipts += net,
            "WAIVER" | "WRITE_OFF" | "CANCELLATION" | "CREDIT_NOTE" | "ADVANCE_USE" => {
                reductions += net
            }
            _ => other += net,
        }
    }
    let mut rows = vec![
        (
            "120 açılış (önceki dönemler)".into(),
            try_amount(closing_balance - movement + opening),
        ),
        ("Bu ay 120 tahakkuku".into(), try_amount(accrual)),
        ("Bu ay 120 gecikmesi".into(), try_amount(penalty)),
        ("Bu ay 120 tahsilatı".into(), try_amount(receipts)),
        (
            "Bu ay 120 af/iptal/avans mahsubu".into(),
            try_amount(reductions),
        ),
    ];
    if other != Decimal::ZERO {
        rows.push(("Diğer 120 hareketi".into(), try_amount(other)));
    }
    rows
}
