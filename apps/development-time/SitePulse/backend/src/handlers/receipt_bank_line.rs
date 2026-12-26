//! The bank statement line a receipt was issued from (#1755).

use chrono::NaiveDate;
use rust_decimal::Decimal;

use crate::models::{PaymentChannel, PaymentReceipt, ReconciliationMatch, ReconciliationStatus};

#[derive(Debug, serde::Serialize)]
pub struct ReceiptBankLine {
    pub date: NaiveDate,
    pub amount: Decimal,
    pub description: String,
    pub sender_name: Option<String>,
    pub sender_iban: Option<String>,
}

/// The approved queue line of the receipt's site and flat that carries its bank
/// reference. Lines whose reference is the receipt number are the ledger's own
/// digital receipt lines, not statement lines, and are skipped.
///
/// The line amount must equal the receipt total, so a statement line split
/// across or partly allocated to several receipts matches none of them. This is
/// intentional for now.
#[must_use]
pub fn find(queue: &[ReconciliationMatch], receipt: &PaymentReceipt) -> Option<ReceiptBankLine> {
    if !matches!(
        receipt.payment_channel,
        PaymentChannel::BankStatement
            | PaymentChannel::BankTransfer
            | PaymentChannel::Fast
            | PaymentChannel::VirtualIban
    ) {
        return None;
    }
    let reference = receipt.channel_reference.as_deref()?;
    queue
        .iter()
        .find(|m| {
            let txn = &m.transaction;
            crate::auth::same_id(&m.site_id, &receipt.site_id)
                && m.status == ReconciliationStatus::Approved
                && m.matched_unit_id
                    .as_deref()
                    .or(m.assigned_unit_id.as_deref())
                    .is_some_and(|unit| crate::auth::same_id(unit, &receipt.unit_id))
                && txn.amount == receipt.total_amount
                && txn.reference_no.as_deref() != Some(receipt.receipt_number.as_str())
                && (txn.reference_no.as_deref() == Some(reference)
                    || txn.transaction_id == reference)
        })
        .map(|m| ReceiptBankLine {
            date: m.transaction.date,
            amount: m.transaction.amount,
            description: m.transaction.description.clone(),
            sender_name: m.transaction.sender_name.clone(),
            sender_iban: m.transaction.sender_iban.clone(),
        })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::BankTransactionItem;

    fn line(reference: &str, transaction_id: &str) -> ReconciliationMatch {
        ReconciliationMatch {
            match_id: "MATCH-1".into(),
            site_id: "1".into(),
            transaction: BankTransactionItem {
                transaction_id: transaction_id.into(),
                date: NaiveDate::from_ymd_opt(2026, 11, 5).unwrap_or_default(),
                amount: Decimal::new(150_000, 2),
                currency: "TRY".into(),
                description: "HAVALE AYSE KAYA A-1".into(),
                sender_name: Some("AYSE KAYA".into()),
                sender_iban: None,
                reference_no: Some(reference.into()),
            },
            matched_unit_id: Some("7".into()),
            matched_block: None,
            matched_unit_number: None,
            matched_resident_name: None,
            confidence_score: 100,
            matched_due_id: None,
            outstanding_balance: None,
            amount_matches_balance: true,
            status: ReconciliationStatus::Approved,
            status_code: "APPROVED".into(),
            notes: None,
            assigned_unit_id: None,
            assigned_debtor_role: None,
        }
    }

    fn receipt(channel: &str) -> PaymentReceipt {
        serde_json::from_value(serde_json::json!({
            "id": 1, "site_id": "1", "unit_id": "7", "receipt_number": "TAH-2026-000001",
            "sequence_number": 1, "payer_name": "Ayşe Kaya", "payer_role": "OWNER",
            "total_amount": "1500.00", "payment_channel": channel,
            "channel_reference": "REF-1", "allocated_principal": "1500.00",
            "allocated_penalty": "0", "allocated_advance": "0",
            "is_rent_offset_eligible": false, "verification_hash": "h",
            "issued_at": "2026-11-05T09:00:00Z"
        }))
        .unwrap_or_else(|e| panic!("receipt fixture: {e}"))
    }

    // covers: SC-11-07-95
    #[test]
    fn finds_the_statement_line_by_reference() {
        let found = find(&[line("REF-1", "TXN-1")], &receipt("BANK_STATEMENT"));
        assert_eq!(
            found.map(|l| l.description),
            Some("HAVALE AYSE KAYA A-1".to_string())
        );
    }

    #[test]
    fn skips_digital_receipt_lines_and_cash() {
        let digital = line("TAH-2026-000001", "REF-1");
        assert!(find(&[digital], &receipt("BANK_STATEMENT")).is_none());
        assert!(find(&[line("REF-1", "TXN-1")], &receipt("CASH")).is_none());
    }
}
