//! YC4: the reserve fund and every capital project agree with the ledger.

use rust_decimal::Decimal;

use crate::models::{CapitalProject, CapitalProjectStatus};
use crate::services::accounting_service::TieOutBalances;
use crate::state::AppStateInner;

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
            "Reserve fund: ledger balance is negative ({:.2})",
            balances.reserve_ledger
        ));
    }
    if balances.reserve_ledger != balances.reserve_register {
        differences.push(format!(
            "Reserve fund: ledger {:.2}, reserve entries {:.2}",
            balances.reserve_ledger, balances.reserve_register
        ));
    }
    let mut attributed = Decimal::ZERO;
    for project in projects
        .iter()
        .filter(|project| crate::auth::same_id(&project.site_id, site_id))
    {
        let disbursed: Decimal = inner
            .capital_disbursements
            .iter()
            .filter(|item| crate::auth::same_id(&item.project_id, &project.id))
            .map(|item| item.amount)
            .sum();
        attributed += disbursed;
        if project.status == CapitalProjectStatus::Cancelled {
            continue;
        }
        let collected = collected_on_dues(inner, site_id, &project.title);
        let recorded = project.collected_amount - project.disbursed_amount;
        let ledger = collected - disbursed;
        if project.collected_amount != collected || project.disbursed_amount != disbursed {
            differences.push(format!(
                "{}: record {recorded:.2} (collected {:.2}, paid out {:.2}), \
                 ledger {ledger:.2} (collected {collected:.2}, paid out {disbursed:.2})",
                project.title, project.collected_amount, project.disbursed_amount
            ));
        }
    }
    if balances.capital_expenditure != attributed {
        differences.push(format!(
            "Capital expenditure not assigned to a project: {:.2}",
            balances.capital_expenditure - attributed
        ));
    }
    differences
}

/// What the ledger collected on a project's installment dues. Accrual names them
/// "<project title>: Taksit n/m".
fn collected_on_dues(inner: &AppStateInner, site_id: &str, title: &str) -> Decimal {
    let prefix = format!("{title}: Taksit");
    let units: std::collections::HashSet<&str> = inner
        .units
        .iter()
        .filter(|unit| crate::auth::same_id(&unit.site_id, site_id))
        .map(|unit| unit.id.as_str())
        .collect();
    inner
        .dues
        .iter()
        .filter(|due| units.contains(due.unit_id.as_str()) && due.period.starts_with(&prefix))
        .map(|due| due.paid_principal + due.paid_penalty)
        .sum()
}
