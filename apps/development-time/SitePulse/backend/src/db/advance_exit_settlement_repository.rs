//! PostgreSQL repository helpers for move-out advance exit settlements.

use chrono::{DateTime, Utc};
use deadpool_postgres::{Pool, Transaction};
use rust_decimal::Decimal;
use std::collections::HashMap;

use crate::models::AdvanceExitSettlement;

const APPROVED: &str = "APPROVED";
const REJECTED: &str = "REJECTED";

/// Repository errors for advance exit settlement persistence.
pub enum ExitSettlementDbError {
    Invalid(String),
    Forbidden(String),
    NotFound(String),
    Conflict(String),
    Unavailable(String),
}

fn db_unavailable<E: std::fmt::Display>(error: E) -> ExitSettlementDbError {
    ExitSettlementDbError::Unavailable(format!("Database operation failed: {}", error))
}

#[allow(clippy::too_many_arguments)]
pub async fn create_settlement_in_db(
    pool: &Pool,
    site: i64,
    unit: i64,
    beneficiary_person: i64,
    request_key: &str,
    kind: &str,
    source: &str,
    target: Option<&str>,
    amount: Decimal,
    beneficiary_name: &str,
    note: &Option<String>,
    requested_by: &str,
) -> Result<(AdvanceExitSettlement, bool), ExitSettlementDbError> {
    let mut client = pool.get().await.map_err(db_unavailable)?;
    let tx = client.transaction().await.map_err(db_unavailable)?;
    crate::db::tx_bind_tenant(&tx, site)
        .await
        .map_err(db_unavailable)?;
    ensure_unit(&tx, site, unit).await?;
    ensure_person(&tx, site, unit, beneficiary_person, source).await?;
    if let Some(existing) = find_by_request_key(&tx, site, request_key).await? {
        if matches_request(
            &existing,
            unit,
            request_key,
            kind,
            source,
            target,
            amount,
            beneficiary_name,
            Some(beneficiary_person),
            note,
        ) {
            tx.commit().await.map_err(db_unavailable)?;
            return Ok((existing, false));
        }
        return Err(ExitSettlementDbError::Conflict(
            "request_key was already used for a different settlement".into(),
        ));
    }
    lock_advance(&tx, unit, source).await?;
    // The advance-row lock serializes concurrent creates for this debtor.
    // Recheck after acquiring it so a matching retry returns the original row.
    if let Some(existing) = find_by_request_key(&tx, site, request_key).await? {
        if matches_request(
            &existing,
            unit,
            request_key,
            kind,
            source,
            target,
            amount,
            beneficiary_name,
            Some(beneficiary_person),
            note,
        ) {
            tx.commit().await.map_err(db_unavailable)?;
            return Ok((existing, false));
        }
        return Err(ExitSettlementDbError::Conflict(
            "request_key was already used for a different settlement".into(),
        ));
    }
    let exit_balance = outstanding_exit_balance(&tx, unit, beneficiary_person, source).await?;
    if exit_balance > Decimal::ZERO {
        return Err(ExitSettlementDbError::Conflict(format!(
            "Cannot request an exit settlement while the departing resident has ₺{:.2} in unpaid exit dues",
            exit_balance
        )));
    }
    let available = claimable_advance(&tx, unit, beneficiary_person, source, None).await?;
    if available < amount {
        return Err(ExitSettlementDbError::Conflict(format!(
            "Available {} advance after pending exit requests is ₺{:.2}; ₺{:.2} was requested",
            source, available, amount
        )));
    }
    let row = tx
        .query_opt(
            "INSERT INTO advance_exit_settlements
                (site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                 beneficiary_name, beneficiary_person_id, note, requested_by)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
             ON CONFLICT (site_id, request_key) DO NOTHING
             RETURNING id, site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                       beneficiary_name, beneficiary_person_id, note, requested_by,
                       status, decided_by, decided_at, decision_note,
                       payment_reference, created_at",
            &[
                &site,
                &unit,
                &request_key,
                &kind,
                &source,
                &target,
                &amount,
                &beneficiary_name,
                &beneficiary_person,
                note,
                &requested_by,
            ],
        )
        .await
        .map_err(db_unavailable)?;
    let row = match row {
        Some(row) => row,
        None => {
            let existing = find_by_request_key(&tx, site, request_key)
                .await?
                .ok_or_else(|| {
                    ExitSettlementDbError::Conflict(
                        "settlement request could not be created".into(),
                    )
                })?;
            if !matches_request(
                &existing,
                unit,
                request_key,
                kind,
                source,
                target,
                amount,
                beneficiary_name,
                Some(beneficiary_person),
                note,
            ) {
                return Err(ExitSettlementDbError::Conflict(
                    "request_key was already used for a different settlement".into(),
                ));
            }
            tx.commit().await.map_err(db_unavailable)?;
            return Ok((existing, false));
        }
    };
    tx.commit().await.map_err(db_unavailable)?;
    Ok((from_row(&row), true))
}

pub async fn list_settlements_in_db(
    pool: &Pool,
    site: i64,
) -> Result<Vec<AdvanceExitSettlement>, ExitSettlementDbError> {
    let mut client = pool.get().await.map_err(db_unavailable)?;
    let tx = client.transaction().await.map_err(db_unavailable)?;
    crate::db::tx_bind_tenant(&tx, site)
        .await
        .map_err(db_unavailable)?;
    let rows = tx
        .query(
            "SELECT id, site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                    beneficiary_name, beneficiary_person_id, note, requested_by,
                    status, decided_by, decided_at, decision_note,
                    payment_reference, created_at
               FROM advance_exit_settlements
              WHERE site_id = $1
              ORDER BY created_at DESC, id DESC",
            &[&site],
        )
        .await
        .map_err(db_unavailable)?;
    tx.commit().await.map_err(db_unavailable)?;
    Ok(rows.iter().map(from_row).collect())
}

#[allow(clippy::too_many_arguments)]
pub async fn decide_settlement_in_db<F>(
    pool: &Pool,
    site: i64,
    settlement_id: i64,
    approve: bool,
    reference: Option<&str>,
    decision_note: Option<String>,
    actor: &str,
    validate_decision: F,
) -> Result<AdvanceExitSettlement, ExitSettlementDbError>
where
    F: FnOnce(&AdvanceExitSettlement) -> Result<(), ExitSettlementDbError>,
{
    let mut client = pool.get().await.map_err(db_unavailable)?;
    let tx = client.transaction().await.map_err(db_unavailable)?;
    crate::db::tx_bind_tenant(&tx, site)
        .await
        .map_err(db_unavailable)?;
    let row = tx
        .query_opt(
            "SELECT id, site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                    beneficiary_name, beneficiary_person_id, note, requested_by,
                    status, decided_by, decided_at, decision_note,
                    payment_reference, created_at
               FROM advance_exit_settlements WHERE site_id = $1 AND id = $2 FOR UPDATE",
            &[&site, &settlement_id],
        )
        .await
        .map_err(db_unavailable)?
        .ok_or_else(|| {
            ExitSettlementDbError::NotFound(format!(
                "Advance exit settlement {} not found",
                settlement_id
            ))
        })?;
    let mut settlement = from_row(&row);
    validate_decision(&settlement)?;
    if approve {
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
        let unit = crate::db::require_id("unit", &settlement.unit_id)
            .map_err(ExitSettlementDbError::Invalid)?;
        let exit_balance =
            outstanding_exit_balance(&tx, unit, beneficiary_person, &settlement.source_debtor)
                .await?;
        if exit_balance > Decimal::ZERO {
            return Err(ExitSettlementDbError::Conflict(format!(
                "Cannot approve an exit settlement while the departing resident has ₺{:.2} in unpaid exit dues",
                exit_balance
            )));
        }
        apply_settlement(&tx, site, &settlement, actor, reference).await?;
        settlement.status = APPROVED.to_string();
    } else {
        settlement.status = REJECTED.to_string();
    }
    settlement.decided_by = Some(actor.to_string());
    settlement.decided_at = Some(Utc::now());
    settlement.decision_note = decision_note;
    settlement.payment_reference = reference.map(str::to_string);
    let updated = tx
        .query_one(
            "UPDATE advance_exit_settlements
                SET status = $3, decided_by = $4, decided_at = $5, decision_note = $6,
                    payment_reference = $7
              WHERE site_id = $1 AND id = $2
              RETURNING id, site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                        beneficiary_name, beneficiary_person_id, note, requested_by,
                        status, decided_by, decided_at, decision_note,
                        payment_reference, created_at",
            &[
                &site,
                &settlement_id,
                &settlement.status,
                &settlement.decided_by,
                &settlement.decided_at,
                &settlement.decision_note,
                &settlement.payment_reference,
            ],
        )
        .await
        .map_err(db_unavailable)?;
    tx.commit().await.map_err(db_unavailable)?;
    Ok(from_row(&updated))
}

async fn find_by_request_key(
    tx: &Transaction<'_>,
    site: i64,
    request_key: &str,
) -> Result<Option<AdvanceExitSettlement>, ExitSettlementDbError> {
    tx.query_opt(
        "SELECT id, site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                beneficiary_name, beneficiary_person_id, note, requested_by, status,
                decided_by, decided_at, decision_note, payment_reference, created_at
           FROM advance_exit_settlements WHERE site_id = $1 AND request_key = $2",
        &[&site, &request_key],
    )
    .await
    .map(|row| row.as_ref().map(from_row))
    .map_err(db_unavailable)
}

#[allow(clippy::too_many_arguments)]
fn matches_request(
    existing: &AdvanceExitSettlement,
    unit: i64,
    request_key: &str,
    kind: &str,
    source: &str,
    target: Option<&str>,
    amount: Decimal,
    beneficiary_name: &str,
    beneficiary_person: Option<i64>,
    note: &Option<String>,
) -> bool {
    crate::db::parse_id_to_i64(&existing.unit_id) == Some(unit)
        && existing.request_key == request_key
        && existing.kind == kind
        && existing.source_debtor == source
        && existing.target_debtor.as_deref() == target
        && existing.amount == amount
        && existing.beneficiary_name == beneficiary_name
        && existing.beneficiary_person_id.as_deref()
            == beneficiary_person.map(|id| id.to_string()).as_deref()
        && existing.note == *note
}

async fn ensure_unit(
    tx: &Transaction<'_>,
    site: i64,
    unit: i64,
) -> Result<(), ExitSettlementDbError> {
    let exists: bool = tx
        .query_one(
            "SELECT EXISTS(SELECT 1 FROM units WHERE id = $1 AND site_id = $2)",
            &[&unit, &site],
        )
        .await
        .map_err(db_unavailable)?
        .get(0);
    if exists {
        Ok(())
    } else {
        Err(ExitSettlementDbError::NotFound(
            "Unit not found in this site".into(),
        ))
    }
}

async fn ensure_person(
    tx: &Transaction<'_>,
    site: i64,
    unit: i64,
    person: i64,
    source_debtor: &str,
) -> Result<(), ExitSettlementDbError> {
    let exists: bool = tx
        .query_one(
            "SELECT EXISTS (
                SELECT 1 FROM persons p
                 WHERE p.id = $1 AND p.site_id = $2
                   AND (
                     ($4 = 'TENANT' AND EXISTS (
                         SELECT 1 FROM unit_occupancies o
                          WHERE o.unit_id = $3 AND o.person_id = p.id AND o.occupancy_type = 'TENANT'
                     )) OR
                     ($4 = 'OWNER' AND (
                         EXISTS (SELECT 1 FROM unit_ownerships o WHERE o.unit_id = $3 AND o.person_id = p.id) OR
                         EXISTS (SELECT 1 FROM unit_occupancies o WHERE o.unit_id = $3 AND o.person_id = p.id AND o.occupancy_type = 'OWNER')
                     ))
                   )
            )",
            &[&person, &site, &unit, &source_debtor],
        )
        .await
        .map_err(db_unavailable)?
        .get(0);
    if exists {
        Ok(())
    } else {
        Err(ExitSettlementDbError::NotFound(
            "Beneficiary person not found in this site".into(),
        ))
    }
}

async fn outstanding_exit_balance(
    tx: &Transaction<'_>,
    unit: i64,
    person: i64,
    source_debtor: &str,
) -> Result<Decimal, ExitSettlementDbError> {
    let balance: Decimal = tx
        .query_one(
            "SELECT COALESCE(SUM(GREATEST(d.principal_amount + d.delay_penalty - d.paid_amount, 0)), 0)::NUMERIC(15,2)
               FROM unit_occupancies o
               JOIN dues_liabilities d ON d.unit_id = o.unit_id
              WHERE o.unit_id = $1 AND o.person_id = $2
                AND o.occupancy_type = $3 AND NOT o.is_active
                AND d.status NOT IN ('PAID', 'CANCELLED')
                AND ($3 = 'OWNER' OR d.expense_type <> 'CAPITAL_DUES')
                AND (d.liable_person_id = o.person_id OR d.occupancy_id = o.id
                     OR (d.liable_person_id IS NULL AND d.occupancy_id IS NULL
                         AND d.debtor_type = $3 AND d.due_date >= o.start_date
                         AND d.due_date <= o.end_date))",
            &[&unit, &person, &source_debtor],
        )
        .await
        .map_err(db_unavailable)?
        .get(0);
    Ok(balance.max(Decimal::ZERO))
}

async fn lock_advance(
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

async fn apply_settlement(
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

async fn claimable_advance(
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

fn from_row(row: &tokio_postgres::Row) -> AdvanceExitSettlement {
    AdvanceExitSettlement {
        id: row.get(0),
        site_id: row.get::<_, i64>(1).to_string(),
        unit_id: row.get::<_, i64>(2).to_string(),
        request_key: row.get(3),
        kind: row.get(4),
        source_debtor: row.get(5),
        target_debtor: row.get(6),
        amount: row.get(7),
        beneficiary_name: row.get(8),
        beneficiary_person_id: row
            .get::<_, Option<i64>>(9)
            .map(|person_id| person_id.to_string()),
        note: row.get(10),
        requested_by: row.get(11),
        status: row.get(12),
        decided_by: row.get(13),
        decided_at: row.get::<_, Option<DateTime<Utc>>>(14),
        decision_note: row.get(15),
        payment_reference: row.get(16),
        created_at: row.get(17),
    }
}
