//! Advance money that follows a person, not the unit role (V52 holds).
//!
//! `advance_balances` is one bucket per unit and role, so money in it can be
//! spent on whoever holds the role next. Once the payer has left the role, their
//! money is moved to their `person_advance_holds` row, and is released back into
//! the bucket only inside the transaction that spends it on their own dues.
//!
//! The ledger entry types are the ones the V52 integrity view already sums: a
//! hold grows by `TITLE_TRANSFER_HOLD` and shrinks by `ADJUSTMENT_DEBIT`.

use deadpool_postgres::Transaction;
use rust_decimal::Decimal;

use super::payment_repository::tx_credit_advance;
use super::DbResult;

/// Whether the person still owns (`OWNER`) or rents (`TENANT`) the unit.
pub async fn tx_person_holds_role(
    tx: &Transaction<'_>,
    unit_id: i64,
    person_id: i64,
    debtor_type: &str,
) -> DbResult<bool> {
    let row = tx
        .query_one(
            "SELECT (EXISTS (SELECT 1 FROM units u
                              WHERE u.id = $1
                                AND (($3 = 'OWNER' AND u.owner_person_id = $2)
                                  OR ($3 = 'TENANT' AND u.tenant_person_id = $2))))
                 OR EXISTS (SELECT 1 FROM unit_ownerships o
                             WHERE o.unit_id = $1 AND o.person_id = $2
                               AND o.is_active AND $3 = 'OWNER')
                 OR EXISTS (SELECT 1 FROM unit_occupancies o
                             WHERE o.unit_id = $1 AND o.person_id = $2
                               AND o.is_active AND o.occupancy_type = $3)",
            &[&unit_id, &person_id, &debtor_type],
        )
        .await?;
    Ok(row.get(0))
}

/// Moves `amount` of the unit's role bucket to the person's hold.
pub async fn tx_hold_advance_for_person(
    tx: &Transaction<'_>,
    unit_id: i64,
    person_id: i64,
    debtor_type: &str,
    amount: Decimal,
    reference: &str,
    description: &str,
) -> DbResult<()> {
    let debited = tx
        .execute(
            "UPDATE advance_balances SET balance = balance - $3, updated_at = CURRENT_TIMESTAMP
              WHERE unit_id = $1 AND debtor_type = $2 AND balance >= $3",
            &[&unit_id, &debtor_type, &amount],
        )
        .await?;
    if debited != 1 {
        return Err(format!("The {debtor_type} advance no longer covers {amount:.2}").into());
    }
    tx.execute(
        "INSERT INTO person_advance_holds
             (site_id, unit_id, person_id, debtor_type, balance, updated_at)
         SELECT site_id, id, $2, $3, $4, CURRENT_TIMESTAMP FROM units WHERE id = $1
         ON CONFLICT (unit_id, person_id, debtor_type) DO UPDATE SET
             balance = person_advance_holds.balance + EXCLUDED.balance,
             updated_at = CURRENT_TIMESTAMP",
        &[&unit_id, &person_id, &debtor_type, &amount],
    )
    .await?;
    tx.execute(
        "INSERT INTO advance_ledger_entries
             (unit_id, debtor_type, person_id, entry_type, amount, reference_id, description)
         VALUES ($1, $2, $3, 'TITLE_TRANSFER_HOLD', $4, $5, $6)",
        &[
            &unit_id,
            &debtor_type,
            &person_id,
            &amount,
            &reference,
            &description,
        ],
    )
    .await?;
    tx.execute(
        "INSERT INTO advance_ledger_entries
             (unit_id, debtor_type, entry_type, amount, reference_id, description)
         VALUES ($1, $2, 'TITLE_TRANSFER_DEBIT', $3, $4, $5)",
        &[&unit_id, &debtor_type, &amount, &reference, &description],
    )
    .await?;
    Ok(())
}

/// Moves `amount` of the person's hold back into the role bucket. The caller must
/// spend it in the same transaction, on that person's own dues.
pub async fn tx_release_held_advance(
    tx: &Transaction<'_>,
    unit_id: i64,
    person_id: i64,
    debtor_type: &str,
    amount: Decimal,
    reference: &str,
    description: &str,
) -> DbResult<()> {
    let released = tx
        .execute(
            "UPDATE person_advance_holds
                SET balance = balance - $4, updated_at = CURRENT_TIMESTAMP
              WHERE unit_id = $1 AND person_id = $2 AND debtor_type = $3 AND balance >= $4",
            &[&unit_id, &person_id, &debtor_type, &amount],
        )
        .await?;
    if released != 1 {
        return Err(format!("The {debtor_type} advance hold no longer covers {amount:.2}").into());
    }
    tx.execute(
        "INSERT INTO advance_ledger_entries
             (unit_id, debtor_type, person_id, entry_type, amount, reference_id, description)
         VALUES ($1, $2, $3, 'ADJUSTMENT_DEBIT', $4, $5, $6)",
        &[
            &unit_id,
            &debtor_type,
            &person_id,
            &amount,
            &reference,
            &description,
        ],
    )
    .await?;
    tx_credit_advance(
        tx,
        unit_id,
        debtor_type,
        "ADJUSTMENT_CREDIT",
        amount,
        Some(reference),
        Some(description),
    )
    .await?;
    Ok(())
}

/// Held balance of one person, locked for this transaction.
pub async fn tx_lock_held_advance(
    tx: &Transaction<'_>,
    unit_id: i64,
    person_id: i64,
    debtor_type: &str,
) -> DbResult<Decimal> {
    Ok(tx
        .query_opt(
            "SELECT balance FROM person_advance_holds
              WHERE unit_id = $1 AND person_id = $2 AND debtor_type = $3 FOR UPDATE",
            &[&unit_id, &person_id, &debtor_type],
        )
        .await?
        .map_or(Decimal::ZERO, |row| row.get(0)))
}
