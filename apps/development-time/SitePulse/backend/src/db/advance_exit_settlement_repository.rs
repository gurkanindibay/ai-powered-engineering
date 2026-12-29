//! PostgreSQL repository helpers for move-out advance exit settlements.

use chrono::{DateTime, Utc};
use deadpool_postgres::{Pool, Transaction};
use rust_decimal::Decimal;

use crate::models::AdvanceExitSettlement;

mod ledger;
use ledger::{apply_settlement, claimable_advance, lock_advance};

const APPROVED: &str = "APPROVED";
const REJECTED: &str = "REJECTED";

/// Repository errors for advance exit settlement persistence.
pub enum ExitSettlementDbError {
    Invalid(String),
    Forbidden(String),
    StepUp(String),
    NotFound(String),
    Conflict(String),
    Unavailable(String),
}

/// Caller identity and step-up state for evaluating a four-eyes decision.
pub struct ExitSettlementDecisionActor<'a> {
    pub actor: &'a str,
    pub user_id: &'a str,
    pub role: crate::models::Role,
    pub stepped_up: bool,
    pub now: DateTime<Utc>,
}

pub(super) fn db_unavailable<E: std::fmt::Display>(error: E) -> ExitSettlementDbError {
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
                       payment_reference, created_at, self_approved",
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
                    payment_reference, created_at, self_approved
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
    actor: ExitSettlementDecisionActor<'_>,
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
                    payment_reference, created_at, self_approved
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
    if settlement.status != "PENDING" {
        return Err(ExitSettlementDbError::Conflict(format!(
            "Advance exit settlement {} is already {}",
            settlement.id, settlement.status
        )));
    }
    // `chk_advance_exit_four_eyes` (`decided_by <> requested_by`) only compares
    // full `user:<id> <email>` strings as a DB backstop; the app layer enforces
    // identity by user ID via `same_actor` so email changes cannot bypass it.
    let is_requester =
        sitepulse_domain::domain::self_approval::same_actor(&settlement.requested_by, actor.actor);
    // Rejecting (`!approve`) skips four-eyes and step-up so the requester can
    // withdraw their own pending settlement and release the advance reservation
    // (matching `self_approval::authorize_four_eyes_approval` and `payment_reassignments`).
    let self_approved = if !is_requester || !approve {
        false
    } else if crate::db::parse_id_to_i64(actor.user_id).is_none() {
        return Err(ExitSettlementDbError::Forbidden(
            sitepulse_domain::domain::self_approval::FourEyesApprovalError::FourEyesRequired
                .to_string(),
        ));
    } else {
        crate::db::payment_reassignment_repository::tx_authorize_four_eyes(
            &tx,
            site,
            actor.user_id,
            actor.role,
            is_requester,
            approve,
            actor.stepped_up,
            actor.now,
        )
        .await
        .map_err(db_unavailable)?
        .map_err(|err| match err {
            sitepulse_domain::domain::self_approval::FourEyesApprovalError::StepUpRequired => {
                ExitSettlementDbError::StepUp(err.to_string())
            }
            sitepulse_domain::domain::self_approval::FourEyesApprovalError::FourEyesRequired => {
                ExitSettlementDbError::Forbidden(err.to_string())
            }
        })?
    };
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
        apply_settlement(&tx, site, &settlement, actor.actor, reference).await?;
        settlement.status = APPROVED.to_string();
    } else {
        settlement.status = REJECTED.to_string();
    }
    settlement.decided_by = Some(actor.actor.to_string());
    settlement.decided_at = Some(Utc::now());
    settlement.decision_note = decision_note;
    settlement.payment_reference = reference.map(str::to_string);
    settlement.self_approved = self_approved;
    let updated = tx
        .query_one(
            "UPDATE advance_exit_settlements
                SET status = $3, decided_by = $4, decided_at = $5, decision_note = $6,
                    payment_reference = $7, self_approved = $8
              WHERE site_id = $1 AND id = $2
              RETURNING id, site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                        beneficiary_name, beneficiary_person_id, note, requested_by,
                        status, decided_by, decided_at, decision_note,
                        payment_reference, created_at, self_approved",
            &[
                &site,
                &settlement_id,
                &settlement.status,
                &settlement.decided_by,
                &settlement.decided_at,
                &settlement.decision_note,
                &settlement.payment_reference,
                &settlement.self_approved,
            ],
        )
        .await
        .map_err(db_unavailable)?;
    tx.commit().await.map_err(db_unavailable)?;
    Ok(from_row(&updated))
}

/// Every paid-out exit refund, for the finance book.
pub(super) async fn load_approved_payouts(
    tx: &Transaction<'_>,
) -> Result<Vec<AdvanceExitSettlement>, tokio_postgres::Error> {
    let rows = tx
        .query(
            "SELECT id, site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                    beneficiary_name, beneficiary_person_id, note, requested_by, status,
                    decided_by, decided_at, decision_note, payment_reference, created_at,
                    self_approved
               FROM advance_exit_settlements
              WHERE status = 'APPROVED' AND kind = 'PAYOUT'
              ORDER BY id",
            &[],
        )
        .await?;
    Ok(rows.iter().map(from_row).collect())
}

async fn find_by_request_key(
    tx: &Transaction<'_>,
    site: i64,
    request_key: &str,
) -> Result<Option<AdvanceExitSettlement>, ExitSettlementDbError> {
    tx.query_opt(
        "SELECT id, site_id, unit_id, request_key, kind, source_debtor, target_debtor, amount,
                beneficiary_name, beneficiary_person_id, note, requested_by, status,
                decided_by, decided_at, decision_note, payment_reference, created_at,
                self_approved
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

fn from_row(row: &tokio_postgres::Row) -> AdvanceExitSettlement {
    AdvanceExitSettlement {
        id: row.get(0),
        site_id: row.get::<_, i64>(1).to_string(),
        unit_id: row.get::<_, i64>(2).to_string(),
        unit_label: String::new(),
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
        self_approved: row.get(18),
    }
}
