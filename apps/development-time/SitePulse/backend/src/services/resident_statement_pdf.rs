//! The account statement as a document (#1772): proof of the open balance and
//! the receipts of a flat in one file, built from the statement the caller reads
//! on screen so both always agree.

use rust_decimal::Decimal;

use crate::domain::billing_period::BillingPeriod;
use crate::models::{ResidentStatement, StatementDebtor, StatementReceipt};
use crate::services::receipt_document::{try_amount, DocSection, DocTable, TextDocument};
use crate::services::resident_statement::RECEIPT_LIMIT;

/// Printed as the issuer when the site's name cannot be resolved.
const UNKNOWN_SITE_LABEL: &str = "Site Yönetimi";

/// The issuer line of the statement; never blank.
pub fn issuer_name(site_name: Option<String>, site_id: &str) -> String {
    site_name
        .filter(|name| !name.trim().is_empty())
        .unwrap_or_else(|| {
            tracing::warn!(site_id, "statement PDF: site name not found");
            UNKNOWN_SITE_LABEL.to_string()
        })
}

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
        if statement.receipts_truncated {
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
        footer: "Yasal gecikme tazminatı belge tarihine kadar işletilmiştir (KMK m.20)."
            .to_string(),
    }
}
