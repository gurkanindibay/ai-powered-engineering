//! Writes of an approved accrual correction (STORY-07-11).
//!
//! The liability change, the replacement liability and the advance credit are
//! one transaction: either the whole correction is stored or none of it.

use chrono::{DateTime, Utc};
use deadpool_postgres::Pool;
use rust_decimal::Decimal;

use super::payment_repository::tx_credit_advance;
use super::person_advance_repository::{tx_hold_advance_for_person, tx_person_holds_role};
use super::{require_id, DbResult};
use crate::models::{AccrualCorrection, DuesLiability};

/// What an approved correction does to the database.
pub struct CorrectionWrite<'a> {
    pub site_id: &'a str,
    pub due_id: &'a str,
    pub unit_id: &'a str,
    /// `OWNER` or `TENANT`: whose advance balance receives `advance_credit`.
    pub debtor_type: &'a str,
    /// `true`: the liability is set to CANCELLED and its amounts stay as they were.
    pub cancel: bool,
    /// The owed and paid amounts after a credit note (ignored when `cancel`).
    pub principal: Decimal,
    pub penalty: Decimal,
    pub paid_principal: Decimal,
    pub paid_penalty: Decimal,
    pub advance_credit: Decimal,
    /// The liable person of the corrected liability, taken to be the one who paid it:
    /// when someone else paid on their behalf, the credit is still theirs. Once they
    /// have left the role, `advance_credit` is held in their name.
    pub payer_person_id: Option<i64>,
    /// Reference stored on the advance ledger entry (`KOR-<id>`).
    pub reference: &'a str,
    pub description: &'a str,
    /// The corrected liability or liabilities of a re-issue.
    pub replacements: &'a [DuesLiability],
    /// Canonical period key of the open posting month when replacements move out of a closed month.
    pub posting_period_key: Option<&'a str>,
    /// Canonical period key of the closed month being adjusted (`dues_liabilities.source_period`).
    pub source_period_key: Option<&'a str>,
    /// The correction being approved, with its decision and snapshot fields set.
    pub correction: &'a AccrualCorrection,
}

/// How an approval ended.
pub enum Approval {
    /// Applied. `replacements` are the new liability ids with their persisted accrual
    /// timestamps; `held_for_payer` says the advance credit went to the payer's hold.
    Applied {
        replacements: Vec<(i64, Option<DateTime<Utc>>)>,
        held_for_payer: bool,
    },
    /// Another approval or rejection won; nothing was changed.
    AlreadyDecided,
}

/// Rejects a pending correction. Returns `false` when it was no longer pending.
pub async fn reject_accrual_correction(
    pool: &Pool,
    correction: &AccrualCorrection,
) -> DbResult<bool> {
    let site = require_id("site", &correction.site_id)?;
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_tenant_tx(&mut client, site).await?;
    let changed = tx
        .execute(
            "UPDATE accrual_corrections
             SET status = 'REJECTED', decided_by = $2, decided_at = $3, decision_note = $4,
                 self_approved = $5
             WHERE id = $1 AND status = 'PENDING'",
            &[
                &correction.id,
                &correction.decided_by,
                &correction.decided_at,
                &correction.decision_note,
                &correction.self_approved,
            ],
        )
        .await?;
    tx.commit().await?;
    Ok(changed == 1)
}

/// Approves the correction and applies it, all in one transaction. The first
/// statement claims the correction (`PENDING` to `APPROVED`); a concurrent or
/// repeated approval finds no pending row and changes nothing, so the liability
/// change and the advance credit happen exactly once.
pub async fn apply_accrual_correction(
    pool: &Pool,
    write: &CorrectionWrite<'_>,
) -> DbResult<Approval> {
    let site = require_id("site", write.site_id)?;
    let due = require_id("dues liability", write.due_id)?;
    let unit = require_id("unit", write.unit_id)?;
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    super::tx_bind_tenant(&tx, site).await?;

    let c = write.correction;
    let claimed = tx
        .execute(
            r#"
            UPDATE accrual_corrections
            SET status = 'APPROVED', decided_by = $2, decided_at = $3, decision_note = $4,
                principal_before = $5, penalty_before = $6, paid_before = $7,
                penalty_reversed = $8, advance_credited = $9, self_approved = $10
            WHERE id = $1 AND status = 'PENDING'
            "#,
            &[
                &c.id,
                &c.decided_by,
                &c.decided_at,
                &c.decision_note,
                &c.principal_before,
                &c.penalty_before,
                &c.paid_before,
                &c.penalty_reversed,
                &c.advance_credited,
                &c.self_approved,
            ],
        )
        .await?;
    if claimed != 1 {
        return Ok(Approval::AlreadyDecided);
    }

    let changed = if write.cancel {
        tx.execute(
            "UPDATE dues_liabilities SET status = 'CANCELLED', version = version + 1
             WHERE id = $1 AND status <> 'CANCELLED'",
            &[&due],
        )
        .await?
    } else {
        let paid = write.paid_principal + write.paid_penalty;
        tx.execute(
            r#"
            UPDATE dues_liabilities
            SET principal_amount = $2::numeric,
                delay_penalty = $3::numeric,
                paid_principal = $4::numeric,
                paid_penalty = $5::numeric,
                paid_amount = $6::numeric,
                status = CASE
                    WHEN $4::numeric >= $2::numeric AND $5::numeric >= $3::numeric THEN 'PAID'
                    WHEN $6::numeric > 0 THEN 'PARTIALLY_PAID'
                    WHEN status = 'PAID' THEN 'PENDING'
                    ELSE status END,
                version = version + 1
            WHERE id = $1 AND status <> 'CANCELLED'
            "#,
            &[
                &due,
                &write.principal,
                &write.penalty,
                &write.paid_principal,
                &write.paid_penalty,
                &paid,
            ],
        )
        .await?
    };
    if changed != 1 {
        return Err(format!(
            "Liability {} was not corrected: it does not exist or is already cancelled",
            write.due_id
        )
        .into());
    }

    let mut held_for_payer = false;
    if write.advance_credit > Decimal::ZERO {
        tx_credit_advance(
            &tx,
            unit,
            write.debtor_type,
            "ADJUSTMENT_CREDIT",
            write.advance_credit,
            Some(write.reference),
            Some(write.description),
        )
        .await?;
        // The payer's money never passes to the role's next holder (#2254).
        if let Some(payer) = write.payer_person_id {
            if !tx_person_holds_role(&tx, unit, payer, write.debtor_type).await? {
                tx_hold_advance_for_person(
                    &tx,
                    unit,
                    payer,
                    write.debtor_type,
                    write.advance_credit,
                    write.reference,
                    write.description,
                )
                .await?;
                held_for_payer = true;
            }
        }
    }

    let mut replacements_applied = Vec::with_capacity(write.replacements.len());
    for (index, r) in write.replacements.iter().enumerate() {
        let explicit_share_person = write
            .correction
            .replacement_shares
            .get(index)
            .and_then(|share| share.liable_person_id);
        let mut liable_person: Option<i64> = explicit_share_person;
        if liable_person.is_none() {
            if r.debtor_type == crate::models::DebtorType::Owner {
                let row = tx
                    .query_opt("SELECT owner_person_id FROM units WHERE id = $1", &[&unit])
                    .await?;
                liable_person = row.and_then(|row| row.get(0)).or(r.liable_person_id);
            } else if r.debtor_type == crate::models::DebtorType::Tenant {
                liable_person = r.liable_person_id;
                if liable_person.is_none() {
                    let row = tx
                        .query_opt(
                            "SELECT liable_person_id FROM dues_liabilities WHERE id = $1",
                            &[&due],
                        )
                        .await?;
                    liable_person = row.and_then(|row| row.get(0));
                }
            } else {
                liable_person = r.liable_person_id;
            }
        }
        let now = crate::e2e_clock::now_utc();
        let row = match tx
            .query_one(
                r#"
                    INSERT INTO dues_liabilities
                        (unit_id, period, period_key, dues_period_id, source_period, principal_amount, due_date,
                         status, delay_penalty, debtor_type, expense_type, operating_budget_id,
                         penalty_accrued_through, effective_due_date, liable_person_id, created_at)
                    VALUES ($1, $2,
                            COALESCE($13::text, (SELECT period_key FROM dues_liabilities WHERE id = $7)),
                            CASE
                                WHEN $13::text IS NOT NULL THEN (
                                    SELECT id FROM dues_periods WHERE site_id = $14 AND period_key = $13 LIMIT 1
                                )
                                ELSE (SELECT dues_period_id FROM dues_liabilities WHERE id = $7)
                            END,
                            $15::text,
                            $3, $4, 'PENDING', $8, $5, $6,
                            (SELECT operating_budget_id FROM dues_liabilities WHERE id = $7),
                            $9, $10, $11,
                            COALESCE((SELECT created_at FROM dues_liabilities WHERE id = $7), $12))
                    RETURNING id, created_at
                    "#,
                // Preserve the source period, budget basis, and accrual timestamp for every replacement.
                &[
                    &unit,
                    &r.period,
                    &r.principal_amount,
                    &r.due_date,
                    &r.debtor_type,
                    &r.expense_type,
                    &due,
                    &r.delay_penalty,
                    &r.penalty_accrued_through,
                    &r.fee_due_date(),
                    &liable_person,
                    &now,
                    &write.posting_period_key,
                    &site,
                    &write.source_period_key,
                ],
            )
            .await
        {
            Ok(r) => r,
            Err(e) => {
                tracing::error!(
                    "INSERT INTO dues_liabilities failed: {}",
                    crate::db::describe_db_error(&e)
                );
                return Err(Box::new(e));
            }
        };
        let new_id: i64 = row.get(0);
        let created_at: Option<DateTime<Utc>> = row.get(1);
        if r.debtor_type == crate::models::DebtorType::Tenant {
            if let Err(e) = tx
                .execute(
                    r#"
                    INSERT INTO dues_liability_joint_owners
                        (site_id, due_id, owner_person_id, tenant_person_id, liable_from, liable_through)
                    SELECT site_id, $1, owner_person_id, COALESCE($3, tenant_person_id), liable_from, liable_through
                    FROM dues_liability_joint_owners
                    WHERE due_id = $2
                    ON CONFLICT (due_id, owner_person_id, liable_from, liable_through) DO NOTHING
                    "#,
                    &[&new_id, &due, &liable_person],
                )
                .await
            {
                tracing::error!("INSERT INTO dues_liability_joint_owners failed: {}", crate::db::describe_db_error(&e));
                return Err(Box::new(e));
            }
        }
        replacements_applied.push((new_id, created_at));
    }
    if let Some((id, _)) = replacements_applied.first() {
        // Stored as strings, like `AccrualCorrection::replacement_due_ids`, so a reload
        // (`load_all_from_db`) can read the column back.
        let id_strings: Vec<String> = replacements_applied
            .iter()
            .map(|(rep_id, _)| rep_id.to_string())
            .collect();
        let ids_json = serde_json::to_value(&id_strings)?;
        tx.execute(
            "UPDATE accrual_corrections SET replacement_due_id = $2, replacement_due_ids = $3 WHERE id = $1",
            &[&c.id, id, &ids_json],
        )
        .await?;
    }
    tx.commit().await?;
    Ok(Approval::Applied {
        replacements: replacements_applied,
        held_for_payer,
    })
}
