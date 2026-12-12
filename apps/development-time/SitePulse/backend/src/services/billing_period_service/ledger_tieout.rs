//! YC4: the reserve fund and every capital project agree with the ledger.

use std::collections::{BTreeMap, HashSet};

use rust_decimal::Decimal;

use crate::models::{CapitalProject, CapitalProjectStatus, DebtStatus, ExpenseType};
use crate::services::accounting_service::TieOutBalances;
use crate::services::receipt_document::try_amount;
use crate::state::AppStateInner;

/// Projects sharing a title share their installment dues' name, so they are
/// compared together.
#[derive(Default)]
struct TitleTotals {
    active: bool,
    collected: Decimal,
    disbursed: Decimal,
    paid_out: Decimal,
    missing_from_ledger: Decimal,
}

/// Every difference between the records and the ledger, each one named.
pub(super) fn ledger_differences(
    inner: &AppStateInner,
    projects: &[CapitalProject],
    site_id: &str,
    balances: &TieOutBalances,
) -> Vec<String> {
    let mut differences = Vec::new();
    if balances.reserve_ledger < Decimal::ZERO {
        differences.push(format!(
            "Yedek akçe: defter bakiyesi eksi ({})",
            try_amount(balances.reserve_ledger)
        ));
    }
    if balances.reserve_ledger != balances.reserve_register {
        differences.push(format!(
            "Yedek akçe: defter {}, yedek akçe kayıtları {}",
            try_amount(balances.reserve_ledger),
            try_amount(balances.reserve_register)
        ));
    }
    let mut unmatched = balances.disbursement_postings.clone();
    let mut matched = Decimal::ZERO;
    let mut titles = BTreeMap::<&str, TitleTotals>::new();
    for project in projects
        .iter()
        .filter(|project| crate::auth::same_id(&project.site_id, site_id))
    {
        let totals = titles.entry(project.title.as_str()).or_default();
        totals.active |= project.status != CapitalProjectStatus::Cancelled;
        totals.collected += project.collected_amount;
        totals.disbursed += project.disbursed_amount;
        for item in inner
            .capital_disbursements
            .iter()
            .filter(|item| crate::auth::same_id(&item.project_id, &project.id))
        {
            totals.paid_out += item.amount;
            let reference = item.invoice_number.as_ref().unwrap_or(&item.id);
            match unmatched
                .iter()
                .position(|(posted, amount)| posted == reference && *amount == item.amount)
            {
                Some(index) => {
                    unmatched.swap_remove(index);
                    matched += item.amount;
                }
                None => totals.missing_from_ledger += item.amount,
            }
        }
    }
    for (title, totals) in &titles {
        if totals.missing_from_ledger > Decimal::ZERO {
            differences.push(format!(
                "Deftere işlenmemiş yüklenici ödemesi ({title}): {}",
                try_amount(totals.missing_from_ledger)
            ));
        }
        if !totals.active {
            continue;
        }
        let collected = collected_on_dues(inner, site_id, title);
        if totals.collected != collected || totals.disbursed != totals.paid_out {
            differences.push(format!(
                "{title}: kayıtta tahsilat {}, ödeme {}; defterde tahsilat {}, ödeme {}",
                try_amount(totals.collected),
                try_amount(totals.disbursed),
                try_amount(collected),
                try_amount(totals.paid_out)
            ));
        }
    }
    if balances.capital_expenditure != matched {
        differences.push(format!(
            "Bir projeye bağlı olmayan demirbaş gideri: {}",
            try_amount(balances.capital_expenditure - matched)
        ));
    }
    differences
}

/// What was paid on a project's installment dues, which the ledger posts as
/// receipts and advance offsets. Accrual names them "<project title>: Taksit n/m".
fn collected_on_dues(inner: &AppStateInner, site_id: &str, title: &str) -> Decimal {
    let prefix = format!("{title}: Taksit");
    let units: HashSet<&str> = inner
        .units
        .iter()
        .filter(|unit| crate::auth::same_id(&unit.site_id, site_id))
        .map(|unit| unit.id.as_str())
        .collect();
    inner
        .dues
        .iter()
        .filter(|due| {
            due.status != DebtStatus::Cancelled
                && due.expense_type == ExpenseType::CapitalDues
                && units.contains(due.unit_id.as_str())
                && due.period.starts_with(&prefix)
        })
        .map(|due| due.paid_principal + due.paid_penalty)
        .sum()
}
