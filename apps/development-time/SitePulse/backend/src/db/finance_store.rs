//! Boot loader for the SPEC-009 aggregate book.

use deadpool_postgres::{Pool, Transaction};

use super::finance_records as rec;
use super::DbResult;
use crate::finance_book::FinanceBook;

/// Loads every SPEC-009 table at boot.
pub async fn load_finance_book(pool: &Pool) -> DbResult<FinanceBook> {
    // tenant-guard: platform — startup load of all SPEC-009 tables.
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_read(&mut client).await?;
    let book = load_finance_book_in_transaction(&tx).await?;
    tx.commit().await?;
    Ok(book)
}

/// Load the finance read model using the caller's transaction and tenant scope.
/// The caller controls snapshot isolation and commits or rolls back the transaction.
pub async fn load_finance_book_in_transaction(tx: &Transaction<'_>) -> DbResult<FinanceBook> {
    let c = &**tx;
    let mut book = FinanceBook {
        privacy_notices: rec::load_all(c).await?,
        privacy_acknowledgements: rec::load_all(c).await?,
        consents: rec::load_all(c).await?,
        access_log: rec::load_all(c).await?,
        retention_policies: rec::load_all(c).await?,
        leases: rec::load_all(c).await?,
        notifications: rec::load_all(c).await?,
        dunning_policies: rec::load_all(c).await?,
        dunning_actions: rec::load_all(c).await?,
        virman_requests: rec::load_all(c).await?,
        disputes: rec::load_all(c).await?,
        issue_reports: rec::load_all(c).await?,
        promises: rec::load_all(c).await?,
        payment_methods: rec::load_all(c).await?,
        mandates: rec::load_all(c).await?,
        autopay_attempts: rec::load_all(c).await?,
        vendors: rec::load_all(c).await?,
        approval_policies: rec::load_all(c).await?,
        expenses: rec::load_all(c).await?,
        expense_payments: rec::load_all(c).await?,
        journal_entries: rec::load_all(c).await?,
        journal_lines: rec::load_all(c).await?,
        cases: rec::load_all(c).await?,
        case_events: rec::load_all(c).await?,
        bank_feeds: rec::load_all(c).await?,
        bank_reconciliations: rec::load_all(c).await?,
        plans: rec::load_all(c).await?,
        plan_installments: rec::load_all(c).await?,
        adjustments: rec::load_all(c).await?,
        corrections: rec::load_all(c).await?,
        payment_reassignments: super::payment_reassignment_repository::load_all(c).await?,
        late_fee_accruals: rec::load_all(c).await?,
        heat_periods: rec::load_all(c).await?,
        heat_readings: rec::load_all(c).await?,
        heat_shares: rec::load_all(c).await?,
        unit_floor_areas: rec::load_all(c).await?,
        meetings: rec::load_all(c).await?,
        agenda_items: rec::load_all(c).await?,
        attendance: rec::load_all(c).await?,
        votes: rec::load_all(c).await?,
        decisions: rec::load_all(c).await?,
        companies: rec::load_all(c).await?,
        company_sites: rec::load_all(c).await?,
        company_members: rec::load_all(c).await?,
        fee_invoices: rec::load_all(c).await?,
        ..FinanceBook::default()
    };
    book.exit_payouts =
        super::advance_exit_settlement_repository::load_approved_payouts(tx).await?;
    book.budget_transitions = rec::load_site_budget_transitions(c)
        .await?
        .into_iter()
        .collect();
    book.intent_options = rec::load_intent_options(c)
        .await?
        .into_iter()
        .map(|(id, n, save)| (id, (n, save)))
        .collect();
    book.budget_decisions = c
        .query(
            "SELECT id, assembly_decision_id FROM operating_budgets WHERE assembly_decision_id IS NOT NULL",
            &[],
        )
        .await?
        .iter()
        .map(|r| (r.get::<_, i64>(0).to_string(), r.get::<_, i64>(1)))
        .collect();
    Ok(book)
}
