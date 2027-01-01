//! The printable account statement (#1772).

use chrono::{NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::models::{ResidentStatement, StatementReceipt};
use sitepulse_backend::services::receipt_document::render_text_document;
use sitepulse_backend::services::resident_statement::{cap_receipts, RECEIPT_LIMIT};
use sitepulse_backend::services::resident_statement_pdf::{document, issuer_name};

fn statement(owed: Decimal) -> ResidentStatement {
    let debtor = serde_json::from_value(serde_json::json!({
        "debtor_type": "OWNER", "name": "Ayşe Yılmaz",
        "current_due": "0", "overdue_1_30_days": "0", "overdue_31_60_days": "0",
        "overdue_61_90_days": "0", "overdue_90_plus_days": "0",
        "principal_outstanding": owed, "penalty_outstanding": "0",
        "total_outstanding": owed, "advance_balance": "0", "open_items": []
    }))
    .unwrap();
    ResidentStatement {
        unit_id: "1".into(),
        unit_label: "A-1".into(),
        block: Some("A Blok".into()),
        unit_number: Some(1),
        as_of: NaiveDate::from_ymd_opt(2026, 10, 10).unwrap(),
        debtors: vec![debtor],
        receipts: vec![StatementReceipt {
            receipt_number: "TAH-2026-000002".into(),
            receipt_type: "COLLECTION".into(),
            issued_at: Utc.with_ymd_and_hms(2026, 10, 10, 7, 0, 0).unwrap(),
            payer_role: "OWNER".into(),
            payment_channel: "CASH".into(),
            total_amount: Decimal::from(1500),
            reversed: false,
            advance_change: Decimal::ZERO,
            periods: vec!["2026-10".into()],
        }],
        advance_payouts: Vec::new(),
        receipts_truncated: false,
        corrections: Vec::new(),
        advance_credits: Vec::new(),
        pending_changes: Vec::new(),
        pending_total_after: None,
    }
}

// covers: SC-11-05-98
#[test]
fn a_settled_flat_states_no_debt_and_names_the_month_paid() {
    let doc = document(&statement(Decimal::ZERO), "Güneş Sitesi".into());

    assert_eq!(
        doc.sections[0].paragraphs,
        ["Bu tarih itibarıyla açık borç bulunmamaktadır."]
    );
    let table = doc.sections[1].table.as_ref().unwrap();
    assert_eq!(table.rows[0][2], "Ekim 2026");
    assert!(render_text_document(&doc).unwrap().starts_with(b"%PDF"));
}

#[test]
fn a_flat_with_debt_is_never_stated_as_clear() {
    let doc = document(&statement(Decimal::from(1500)), "Güneş Sitesi".into());

    assert!(doc.sections[0].paragraphs.is_empty());
}

// covers: SC-11-05-98
#[test]
fn the_cut_off_note_appears_only_when_receipts_were_left_out() {
    let mut exact: Vec<usize> = (0..RECEIPT_LIMIT).collect();
    assert!(!cap_receipts(&mut exact));
    let mut over: Vec<usize> = (0..=RECEIPT_LIMIT).collect();
    assert!(cap_receipts(&mut over));
    assert_eq!(over.len(), RECEIPT_LIMIT);

    let mut full = statement(Decimal::ZERO);
    full.receipts = vec![full.receipts[0].clone(); RECEIPT_LIMIT];
    let doc = document(&full, "Güneş Sitesi".into());
    assert!(doc.sections[1].paragraphs.is_empty());

    full.receipts_truncated = true;
    let doc = document(&full, "Güneş Sitesi".into());
    assert_eq!(doc.sections[1].paragraphs, ["Son 50 makbuz listelenir."]);
}

// covers: SC-11-05-98
#[test]
fn an_unknown_site_is_still_named_on_the_statement() {
    assert_eq!(issuer_name(None, "s-1"), "Site Yönetimi");
    assert_eq!(issuer_name(Some(" ".into()), "s-1"), "Site Yönetimi");
    assert_eq!(
        issuer_name(Some("Güneş Sitesi".into()), "s-1"),
        "Güneş Sitesi"
    );
}
