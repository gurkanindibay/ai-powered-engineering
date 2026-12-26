//! The account statement as a document (#1772): proof of the open balance and
//! the receipts of a flat in one file, built from the statement the caller reads
//! on screen so both always agree.

use rust_decimal::Decimal;

use crate::domain::billing_period::BillingPeriod;
use crate::models::{ResidentStatement, StatementDebtor, StatementReceipt};
use crate::services::receipt_document::{try_amount, DocSection, DocTable, TextDocument};

/// The statement lists this many receipts at most.
const RECEIPT_LIMIT: usize = 50;

fn month_label(period: &str) -> String {
    BillingPeriod::parse(period)
        .map(|month| month.label())
        .unwrap_or_else(|_| period.to_string())
}

fn debtor_section(debtor: &StatementDebtor) -> DocSection {
    let tenant = debtor.debtor_type == "TENANT";
    let role = match (debtor.is_former, tenant) {
        (true, true) => "Önceki kiracı",
        (true, false) => "Önceki malik",
        (false, true) => "Kiracı",
        (false, false) => "Kat maliki",
    };
    let mut rows = vec![
        (
            "Anapara".to_string(),
            try_amount(debtor.principal_outstanding),
        ),
        (
            "Gecikme tazminatı".to_string(),
            try_amount(debtor.penalty_outstanding),
        ),
        (
            "Toplam borç".to_string(),
            try_amount(debtor.total_outstanding),
        ),
    ];
    if debtor.advance_balance > Decimal::ZERO {
        rows.push((
            "Avans bakiyesi".to_string(),
            try_amount(debtor.advance_balance),
        ));
    }
    if debtor.jointly_liable_total > Decimal::ZERO {
        rows.push((
            "Kiracı borcunda müşterek sorumluluk".to_string(),
            try_amount(debtor.jointly_liable_total),
        ));
    }
    let paragraphs = if debtor.total_outstanding <= Decimal::ZERO
        && debtor.jointly_liable_total <= Decimal::ZERO
    {
        vec!["Bu tarih itibarıyla açık borç bulunmamaktadır.".to_string()]
    } else {
        Vec::new()
    };
    let table = (!debtor.open_items.is_empty()).then(|| DocTable {
        headers: ["Ay", "Tür", "Vade", "Açık tutar"]
            .map(String::from)
            .to_vec(),
        rows: debtor
            .open_items
            .iter()
            .map(|item| {
                vec![
                    month_label(&item.period),
                    if item.expense_type == "CAPITAL_DUES" {
                        "Demirbaş".to_string()
                    } else {
                        "Aidat".to_string()
                    },
                    item.due_date.format("%d.%m.%Y").to_string(),
                    try_amount(item.total_outstanding),
                ]
            })
            .collect(),
    });
    DocSection {
        heading: Some(format!("{} · {role}", debtor.name)),
        rows,
        paragraphs,
        table,
    }
}

fn receipt_row(receipt: &StatementReceipt) -> Vec<String> {
    let months = receipt
        .periods
        .iter()
        .map(|period| month_label(period))
        .collect::<Vec<_>>()
        .join(", ");
    let kind = if receipt.receipt_type == "REVERSAL" {
        "İptal / iade"
    } else if receipt.reversed {
        "İptal edildi"
    } else {
        "Tahsilat"
    };
    vec![
        receipt.receipt_number.clone(),
        receipt.issued_at.format("%d.%m.%Y").to_string(),
        if months.is_empty() {
            "Avans".to_string()
        } else {
            months
        },
        kind.to_string(),
        try_amount(receipt.total_amount),
    ]
}

/// Builds the printable statement of one flat.
pub fn document(statement: &ResidentStatement, site_name: String) -> TextDocument {
    let mut sections: Vec<DocSection> = statement.debtors.iter().map(debtor_section).collect();
    let mut receipts = DocSection {
        heading: Some("Makbuzlar".to_string()),
        ..DocSection::default()
    };
    if statement.receipts.is_empty() {
        receipts.paragraphs.push("Henüz makbuz yok.".to_string());
    } else {
        if statement.receipts.len() >= RECEIPT_LIMIT {
            receipts
                .paragraphs
                .push(format!("Son {RECEIPT_LIMIT} makbuz listelenir."));
        }
        receipts.table = Some(DocTable {
            headers: ["Makbuz", "Tarih", "Ödenen ay", "Durum", "Tutar"]
                .map(String::from)
                .to_vec(),
            rows: statement.receipts.iter().map(receipt_row).collect(),
        });
    }
    sections.push(receipts);
    TextDocument {
        issuer: site_name,
        issuer_lines: vec![
            format!("Daire: {}", statement.unit_label),
            format!("Tarih: {}", statement.as_of.format("%d.%m.%Y")),
        ],
        title: "Hesap Ekstresi".to_string(),
        sections,
        footer: "Gecikme tazminatı belge tarihine kadar işletilmiştir (KMK 20).".to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::services::receipt_document::render_text_document;
    use chrono::{NaiveDate, TimeZone, Utc};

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
            corrections: Vec::new(),
        }
    }

    #[test]
    // covers: SC-11-05-96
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
}
