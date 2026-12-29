//! A resident's own year-end statement (#1813), read only from the frozen year
//! snapshot: the rows of the signed-in person on one unit, never the unit total,
//! which holds other occupants' debts.

use std::collections::BTreeMap;

use crate::models::{FiscalYearSnapshot, FiscalYearSnapshotStatus, ResidentYearStatement};
use crate::services::fiscal_year_pack_service::effective_snapshot_status;
use crate::services::receipt_document::{try_amount, DocSection, TextDocument};
use crate::state::AppStateInner;

/// The person's lines on `unit_id`, newest year first.
pub fn statements(
    inner: &AppStateInner,
    site_id: &str,
    unit_id: &str,
    person_id: Option<i64>,
) -> Vec<ResidentYearStatement> {
    let Some(person_id) = person_id else {
        return Vec::new();
    };
    // The latest snapshot of each year that a reopen has not voided.
    let mut latest = BTreeMap::<i32, (&FiscalYearSnapshot, FiscalYearSnapshotStatus)>::new();
    for snapshot in inner
        .fiscal_year_snapshots
        .iter()
        .filter(|s| crate::auth::same_id(&s.site_id, site_id))
    {
        let status = effective_snapshot_status(inner, snapshot);
        if status == FiscalYearSnapshotStatus::Voided {
            continue;
        }
        let entry = latest
            .entry(snapshot.fiscal_year)
            .or_insert((snapshot, status));
        if snapshot.snapshot_version > entry.0.snapshot_version {
            *entry = (snapshot, status);
        }
    }
    latest
        .into_values()
        .rev()
        .flat_map(|(snapshot, status)| {
            snapshot
                .person_balances
                .iter()
                .filter(move |row| {
                    row.person_id == person_id && crate::auth::same_id(&row.unit_id, unit_id)
                })
                .map(move |row| ResidentYearStatement {
                    fiscal_year: snapshot.fiscal_year,
                    period_start: snapshot.start_date,
                    period_end: snapshot.end_date,
                    snapshot_version: snapshot.snapshot_version,
                    is_final: status == FiscalYearSnapshotStatus::Final,
                    debtor_type: row.debtor_type.clone(),
                    unit_label: row.unit_label.clone(),
                    opening_balance: row.opening_balance,
                    charges: row.charges,
                    late_fees: row.late_fees,
                    adjustments: row.adjustments,
                    paid: row.paid,
                    closing_balance: row.closing_balance,
                    advance_balance: row.advance_balance,
                })
        })
        .collect()
}

/// The printable statement of one year; `rows` are that year's lines.
pub fn document(rows: &[ResidentYearStatement], issuer: String) -> Option<TextDocument> {
    let first = rows.first()?;
    let sections = rows
        .iter()
        .map(|row| {
            let mut summary_rows = vec![
                ("Devreden bakiye", row.opening_balance),
                ("Tahakkuk", row.charges),
                ("Gecikme tazminatı", row.late_fees),
                ("Ödenen", row.paid),
                ("Yıl sonu bakiyesi", row.closing_balance),
            ];
            if !row.adjustments.is_zero() {
                summary_rows.insert(3, ("Düzeltme", row.adjustments));
            }
            if !row.advance_balance.is_zero() {
                summary_rows.push(("Avans bakiyesi", row.advance_balance));
            }
            DocSection {
                heading: Some(
                    if row.debtor_type == "TENANT" {
                        "Kiracı"
                    } else {
                        "Kat maliki"
                    }
                    .to_string(),
                ),
                rows: summary_rows
                    .into_iter()
                    .map(|(label, amount)| (label.to_string(), try_amount(amount)))
                    .collect(),
                ..DocSection::default()
            }
        })
        .collect();
    Some(TextDocument {
        issuer,
        issuer_lines: vec![
            format!("Daire: {}", first.unit_label),
            format!(
                "Dönem: {} - {}",
                first.period_start.format("%d.%m.%Y"),
                first.period_end.format("%d.%m.%Y")
            ),
        ],
        title: format!("{} Yıllık Hesap Ekstresi", first.fiscal_year),
        sections,
        footer: if first.is_final {
            "Kesinleşmiş yıl sonu rakamlarıdır.".to_string()
        } else {
            "Taslaktır; genel kurul onayına kadar değişebilir.".to_string()
        },
    })
}
