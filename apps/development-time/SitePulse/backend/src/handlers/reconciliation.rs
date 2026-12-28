//! Bank statements, reconciliation queue, sender IBANs, bank accounts and the signed bank webhook.

use super::*;
use crate::services::reconciliation_store::ReconciliationStore;

// 8. Bank Statement Ingestion & Automated Reconciliation Handlers (STORY-07-02)

/// The debtors (owner, tenant) that currently have an open charge on the unit.
pub(crate) fn open_debtor_types(
    inner: &crate::state::AppStateInner,
    unit_id: &str,
) -> Vec<DebtorType> {
    open_debtor_types_for_dues(&inner.dues, unit_id)
}

fn open_debtor_types_for_dues(
    dues: &[crate::models::DuesLiability],
    unit_id: &str,
) -> Vec<DebtorType> {
    let mut debtors: Vec<DebtorType> = Vec::new();
    for due in dues.iter().filter(|d| {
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

/// True for legacy positional MT940 IDs generated before content-based IDs
/// (`TXN-MT940-001`, `TXN-MT940-002`, ...).
pub(crate) fn is_legacy_mt940_id(id: &str) -> bool {
    id.strip_prefix("TXN-MT940-")
        .is_some_and(|rest| !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()))
}

/// Content key `(date, normalized_amount, normalized_description)` used to match
/// legacy positional `TXN-MT940-nnn` rows against re-uploaded lines carrying
/// content-based `AUTO-*` IDs.
pub(crate) fn legacy_mt940_line_key(
    txn: &crate::models::BankTransactionItem,
) -> (chrono::NaiveDate, rust_decimal::Decimal, String) {
    let normalized_desc = txn
        .description
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ");
    (txn.date, txn.amount.normalize(), normalized_desc)
}

mod confirm_support;
mod debt_quote;
mod duplicate_check;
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
