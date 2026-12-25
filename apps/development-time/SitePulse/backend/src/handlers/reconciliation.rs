//! Bank statements, reconciliation queue, sender IBANs, bank accounts and the signed bank webhook.

use super::*;
use crate::services::reconciliation_store::ReconciliationStore;

// 8. Bank Statement Ingestion & Automated Reconciliation Handlers (STORY-07-02)

/// The debtors (owner, tenant) that currently have an open charge on the unit.
pub(crate) fn open_debtor_types(
    inner: &crate::state::AppStateInner,
    unit_id: &str,
) -> Vec<DebtorType> {
    let mut debtors: Vec<DebtorType> = Vec::new();
    for due in inner.dues.iter().filter(|d| {
        crate::auth::same_id(&d.unit_id, unit_id) && crate::services::finance_common::is_open(d)
    }) {
        if !debtors.contains(&due.debtor_type) {
            debtors.push(due.debtor_type);
        }
    }
    debtors
}

/// True when the sender name points at the unit's tenant or owner.
fn payer_identified(
    inner: &crate::state::AppStateInner,
    unit: &crate::models::IndependentUnit,
    sender_name: Option<&str>,
) -> bool {
    let Some(sender) = sender_name.map(str::trim).filter(|s| !s.is_empty()) else {
        return false;
    };
    let folded = crate::services::dues_ledger::fold_turkish(sender);
    [&unit.tenant_user_id, &unit.owner_user_id]
        .into_iter()
        .filter_map(|uid| uid.as_ref())
        .filter_map(|id| inner.users.iter().find(|u| &u.id == id))
        .any(|u| {
            let name = crate::services::dues_ledger::fold_turkish(&u.full_name);
            folded.contains(&name) || name.contains(&folded)
        })
}

mod confirm_support;
mod debt_quote;
mod match_actions;
mod payer_matching;
mod payer_preview;
mod sender_accounts;
#[cfg(test)]
mod stage_queue_tests;
mod statement_parser;
mod webhook_http;
mod webhook_process;
pub use confirm_support::*;
pub use debt_quote::*;
pub use match_actions::*;
pub(crate) use payer_matching::*;
pub use payer_preview::*;
pub use sender_accounts::*;
pub use statement_parser::*;
pub use webhook_http::*;
pub use webhook_process::*;
