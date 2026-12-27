//! Ledger debit/credit application and claimable advance queries for exit settlements.

use std::collections::HashMap;

use deadpool_postgres::Transaction;
use rust_decimal::Decimal;

use crate::models::AdvanceExitSettlement;

use super::{db_unavailable, ExitSettlementDbError};

pub(super) async fn lock_advance(
    tx: &Transaction<'_>,
    unit: i64,
    debtor: &str,
) -> Result<(), ExitSettlementDbError> {
    tx.execute(
        "INSERT INTO advance_balances (unit_id, debtor_type, balance)
         VALUES ($1, $2, 0) ON CONFLICT (unit_id, debtor_type) DO NOTHING",
        &[&unit, &debtor],
    )
    .await
    .map_err(db_unavailable)?;
    tx.query_one(
        "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = $2 FOR UPDATE",
        &[&unit, &debtor],
    )
    .await
    .map_err(db_unavailable)?;
    Ok(())
}

pub(super) async fn apply_settlement(
    tx: &Transaction<'_>,
    site: i64,
    settlement: &AdvanceExitSettlement,
    actor: &str,
    payment_reference: Option<&str>,
) -> Result<(), ExitSettlementDbError> {
    let unit = crate::db::require_id("unit", &settlement.unit_id)
        .map_err(ExitSettlementDbError::Invalid)?;
    let source = settlement.source_debtor.as_str();
    let target = settlement.target_debtor.as_deref();
    let mut debtors = vec![source];
    if let Some(target) = target {
        debtors.push(target);
    }
    debtors.sort_unstable();
    debtors.dedup();
    for debtor in debtors {
        lock_advance(tx, unit, debtor).await?;
    }
    let beneficiary_person = settlement
        .beneficiary_person_id
        .as_deref()
        .ok_or_else(|| {
            ExitSettlementDbError::Invalid(
                "beneficiary_person_id is required for an exit settlement".into(),
            )
        })
        .and_then(|id| {
            crate::db::require_id("person", id).map_err(ExitSettlementDbError::Invalid)
        })?;
    let available =
        claimable_advance(tx, unit, beneficiary_person, source, Some(settlement.id)).await?;
    if available < settlement.amount {
        return Err(ExitSettlementDbError::Conflict(format!(
            "The {} advance has ₺{:.2} available after other pending exit requests",
            source, available
        )));
    }
    let held: Decimal = tx
        .query_opt(
            "SELECT balance FROM person_advance_holds
              WHERE unit_id = $1 AND person_id = $2 AND debtor_type = $3 FOR UPDATE",
            &[&unit, &beneficiary_person, &source],
        )
        .await
        .map_err(db_unavailable)?
        .map(|row| row.get(0))
        .unwrap_or(Decimal::ZERO);
    let from_hold = held.min(settlement.amount);
    if from_hold > Decimal::ZERO {
        let updated = tx
            .execute(
                "UPDATE person_advance_holds
                    SET balance = balance - $4, updated_at = CURRENT_TIMESTAMP
                  WHERE unit_id = $1 AND person_id = $2 AND debtor_type = $3 AND balance >= $4",
                &[&unit, &beneficiary_person, &source, &from_hold],
            )
            .await
            .map_err(db_unavailable)?;
        if updated != 1 {
            return Err(ExitSettlementDbError::Conflict(format!(
                "The {} advance hold no longer has ₺{:.2} available",
                source, from_hold
            )));
        }
    }
    let from_unit = settlement.amount - from_hold;
    if from_unit > Decimal::ZERO {
        let source_updated = tx
            .execute(
                "UPDATE advance_balances SET balance = balance - $3
                  WHERE unit_id = $1 AND debtor_type = $2 AND balance >= $3",
                &[&unit, &source, &from_unit],
            )
            .await
            .map_err(db_unavailable)?;
        if source_updated != 1 {
            return Err(ExitSettlementDbError::Conflict(format!(
                "The {} advance no longer has ₺{:.2} available",
                source, from_unit
            )));
        }
    }
    let reference_id = format!("EXIT-SETTLEMENT-{}", settlement.id);
    let beneficiary_note = format!(" for {}", settlement.beneficiary_name);
    if let Some(target) = target {
        tx.execute(
            "UPDATE advance_balances SET balance = balance + $3
              WHERE unit_id = $1 AND debtor_type = $2",
            &[&unit, &target, &settlement.amount],
        )
        .await
        .map_err(db_unavailable)?;
        if from_hold > Decimal::ZERO {
            insert_ledger_entry(
                tx,
                unit,
                source,
                Some(beneficiary_person),
                "EXIT_TRANSFER_DEBIT",
                from_hold,
                &reference_id,
                &format!("Approved move-out advance transfer{}", beneficiary_note),
            )
            .await?;
        }
        if from_unit > Decimal::ZERO {
            insert_ledger_entry(
                tx,
                unit,
                source,
                None,
                "EXIT_TRANSFER_DEBIT",
                from_unit,
                &reference_id,
                &format!("Approved move-out advance transfer{}", beneficiary_note),
            )
            .await?;
        }
        insert_ledger_entry(
            tx,
            unit,
            target,
            None,
            "EXIT_TRANSFER_CREDIT",
            settlement.amount,
            &reference_id,
            &format!("Approved move-out advance transfer{}", beneficiary_note),
        )
        .await?;
    } else {
        let payment_reference = payment_reference.ok_or_else(|| {
            ExitSettlementDbError::Invalid(
                "payment_reference is required to approve a payout".into(),
            )
        })?;
        tx.execute(
            "INSERT INTO advance_exit_disbursements
                (site_id, settlement_id, unit_id, debtor_type, amount, beneficiary_name,
                 beneficiary_person_id, payment_reference, recorded_by)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)",
            &[
                &site,
                &settlement.id,
                &unit,
                &source,
                &settlement.amount,
                &settlement.beneficiary_name,
                &settlement
                    .beneficiary_person_id
                    .as_deref()
                    .map(|id| {
                        crate::db::require_id("person", id).map_err(ExitSettlementDbError::Invalid)
                    })
                    .transpose()?,
                &payment_reference,
                &actor,
            ],
        )
        .await
        .map_err(db_unavailable)?;
        if from_hold > Decimal::ZERO {
            insert_ledger_entry(
                tx,
                unit,
                source,
                Some(beneficiary_person),
                "EXIT_PAYOUT_DEBIT",
                from_hold,
                &reference_id,
                &format!(
                    "Payout for {}: {}",
                    settlement.beneficiary_name, payment_reference
                ),
            )
            .await?;
        }
        if from_unit > Decimal::ZERO {
            insert_ledger_entry(
                tx,
                unit,
                source,
                None,
                "EXIT_PAYOUT_DEBIT",
                from_unit,
                &reference_id,
                &format!(
                    "Payout for {}: {}",
                    settlement.beneficiary_name, payment_reference
                ),
            )
            .await?;
        }
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
async fn insert_ledger_entry(
    tx: &Transaction<'_>,
    unit: i64,
    debtor: &str,
    person: Option<i64>,
    entry_type: &str,
    amount: Decimal,
    reference_id: &str,
    description: &str,
) -> Result<(), ExitSettlementDbError> {
    tx.execute(
        "INSERT INTO advance_ledger_entries
            (unit_id, debtor_type, person_id, entry_type, amount, reference_id, description)
         VALUES ($1, $2, $3, $4, $5, $6, $7)",
        &[
            &unit,
            &debtor,
            &person,
            &entry_type,
            &amount,
            &reference_id,
            &description,
        ],
    )
    .await
    .map_err(db_unavailable)?;
    Ok(())
}

pub(super) async fn claimable_advance(
    tx: &Transaction<'_>,
    unit: i64,
    person: i64,
    debtor: &str,
    exclude_settlement: Option<i64>,
) -> Result<Decimal, ExitSettlementDbError> {
    let holds: Vec<(i64, Decimal)> = tx
        .query(
            "SELECT person_id, balance FROM person_advance_holds
              WHERE unit_id = $1 AND debtor_type = $2",
            &[&unit, &debtor],
        )
        .await
        .map_err(db_unavailable)?
        .iter()
        .map(|row| (row.get(0), row.get(1)))
        .collect();

    let holds_role: bool = tx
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
            &[&unit, &person, &debtor],
        )
        .await
        .map_err(db_unavailable)?
        .get(0);
    let bucket_accessible = holds_role || !debtor.eq_ignore_ascii_case("OWNER");

    let pending_rows = tx
        .query(
            "SELECT beneficiary_person_id, amount FROM advance_exit_settlements
              WHERE unit_id = $1 AND source_debtor = $2 AND status = 'PENDING'
                AND ($3::bigint IS NULL OR id <> $3)",
            &[&unit, &debtor, &exclude_settlement],
        )
        .await
        .map_err(db_unavailable)?;
    let mut remaining_holds: HashMap<i64, Decimal> = holds.iter().copied().collect();
    let mut bucket_committed = Decimal::ZERO;
    for row in pending_rows {
        let beneficiary: Option<i64> = row.get(0);
        let amount: Decimal = row.get(1);
        let from_hold = beneficiary
            .and_then(|id| remaining_holds.get_mut(&id))
            .map(|balance| {
                let from_hold = (*balance).min(amount);
                *balance -= from_hold;
                from_hold
            })
            .unwrap_or(Decimal::ZERO);
        bucket_committed += amount - from_hold;
    }

    let held_available = remaining_holds
        .get(&person)
        .copied()
        .unwrap_or(Decimal::ZERO)
        .max(Decimal::ZERO);
    if !bucket_accessible {
        return Ok(held_available);
    }
    let bucket: Decimal = tx
        .query_opt(
            "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = $2",
            &[&unit, &debtor],
        )
        .await
        .map_err(db_unavailable)?
        .map(|row| row.get(0))
        .unwrap_or(Decimal::ZERO);
    Ok(held_available + (bucket - bucket_committed).max(Decimal::ZERO))
}
