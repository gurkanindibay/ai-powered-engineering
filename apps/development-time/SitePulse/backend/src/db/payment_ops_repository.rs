//! Shared SQL helpers for dues late-fee mutations and payment-tracking transactions.

use deadpool_postgres::Transaction;
use rust_decimal::Decimal;

use super::base::DbResult;
use crate::models::DuesLiability;

/// Conditionally persists accrued late-fee penalty if neither `paid_principal`
/// nor `delay_penalty` changed since `before`.
pub async fn tx_update_due_delay_penalty_checked(
    tx: &Transaction<'_>,
    due_id: i64,
    due: &DuesLiability,
    before: &DuesLiability,
) -> DbResult<bool> {
    let changed = tx
        .execute(
            "UPDATE dues_liabilities
             SET delay_penalty = $2, penalty_accrued_through = $3, status = $4, version = version + 1
             WHERE id = $1 AND paid_principal = $5 AND delay_penalty = $6",
            &[
                &due_id,
                &due.delay_penalty,
                &due.penalty_accrued_through,
                &"OVERDUE",
                &before.paid_principal,
                &before.delay_penalty,
            ],
        )
        .await?;
    Ok(changed == 1)
}

/// Loads the status of a single liability scoped to `unit_id`.
pub async fn tx_due_status_by_id(
    tx: &Transaction<'_>,
    due_id: i64,
    unit_id: i64,
) -> Result<Option<String>, tokio_postgres::Error> {
    let row = tx
        .query_opt(
            "SELECT status FROM dues_liabilities WHERE id = $1 AND unit_id = $2",
            &[&due_id, &unit_id],
        )
        .await?;
    Ok(row.map(|r| r.get("status")))
}

/// Loads all statuses for `(unit_id, period)`.
pub async fn tx_due_statuses_by_period(
    tx: &Transaction<'_>,
    unit_id: i64,
    period: &str,
) -> Result<Vec<String>, tokio_postgres::Error> {
    let rows = tx
        .query(
            "SELECT status FROM dues_liabilities WHERE unit_id = $1 AND period = $2",
            &[&unit_id, &period],
        )
        .await?;
    Ok(rows.into_iter().map(|r| r.get("status")).collect())
}

/// Sums advance amounts currently reserved by pending exit settlements for `(site_id, unit_id, debtor)`.
pub async fn tx_pending_exit_advance_reserved(
    tx: &Transaction<'_>,
    site_id: i64,
    unit_id: i64,
    debtor: &str,
) -> Result<Decimal, tokio_postgres::Error> {
    let row = tx
        .query_one(
            "SELECT COALESCE(SUM(amount), 0)::NUMERIC(15,2)
               FROM advance_exit_settlements
              WHERE site_id = $1 AND unit_id = $2 AND source_debtor = $3
                AND status = 'PENDING'",
            &[&site_id, &unit_id, &debtor],
        )
        .await?;
    Ok(row.get(0))
}
