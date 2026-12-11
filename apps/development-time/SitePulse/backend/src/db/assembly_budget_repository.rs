//! Writes of the budget an assembly record adopts (TM-11), inside the
//! fiscal-year decision's transaction.

use deadpool_postgres::Transaction;
use rust_decimal::Decimal;

use super::budget_repository::update_budget_headers_in_tx;
use super::payment_repository::tx_credit_advance;
use super::{require_id, DbResult};
use crate::models::{AdjustmentCharge, AdjustmentCredit, AdoptionPlan};

/// The stored ids of a saved plan, in plan order.
pub struct SavedAdoption {
    pub charge_ids: Vec<String>,
    pub correction_ids: Vec<i64>,
}

/// Stores the whole plan in `tx`, which must be bound to `site`.
///
/// # Errors
/// Fails, leaving the transaction to be rolled back, when a row cannot be
/// written or a liability changed since the plan was made.
pub async fn save_adoption_in_tx(
    tx: &Transaction<'_>,
    site: i64,
    plan: &AdoptionPlan,
) -> DbResult<SavedAdoption> {
    update_budget_headers_in_tx(tx, site, &plan.budgets).await?;
    let budget = require_id("operating budget", &plan.budget_id)?;
    let mut charge_ids = Vec::with_capacity(plan.charges.len());
    for charge in &plan.charges {
        charge_ids.push(insert_charge(tx, site, budget, charge).await?.to_string());
    }
    for (due_id, amount) in &plan.top_ups {
        top_up(tx, due_id, *amount).await?;
    }
    let mut correction_ids = Vec::with_capacity(plan.credits.len());
    for credit in &plan.credits {
        correction_ids.push(insert_credit(tx, site, credit).await?);
    }
    Ok(SavedAdoption {
        charge_ids,
        correction_ids,
    })
}

async fn insert_charge(
    tx: &Transaction<'_>,
    site: i64,
    budget: i64,
    charge: &AdjustmentCharge,
) -> DbResult<i64> {
    let due = &charge.due;
    let unit = require_id("unit", &due.unit_id)?;
    let adjusts = require_id("dues liability", &charge.adjusts_due_id)?;
    let key = crate::domain::billing_period::BillingPeriod::parse(&due.period)
        .map_err(|error| format!("invalid posting period {}: {error}", due.period))?
        .key();
    let grace_days = i32::try_from(due.grace_days)
        .map_err(|_| format!("grace days {} are out of range", due.grace_days))?;
    let id: i64 = tx
        .query_one(
            r#"
            INSERT INTO dues_liabilities
                (unit_id, period, period_key, dues_period_id, principal_amount, due_date, status,
                 delay_penalty, debtor_type, expense_type, grace_days, source_period,
                 effective_due_date, liable_person_id, operating_budget_id, created_at)
            VALUES ($1, $2, $3,
                    (SELECT id FROM dues_periods WHERE site_id = $4 AND period_key = $3),
                    $5, $6, 'PENDING', 0, $7, $8, $9, $10, $11, $12, $13, $14)
            RETURNING id
            "#,
            &[
                &unit,
                &due.period,
                &key,
                &site,
                &due.principal_amount,
                &due.due_date,
                &due.debtor_type,
                &due.expense_type,
                &grace_days,
                &charge.source_period_key,
                &due.effective_due_date,
                &due.liable_person_id,
                &budget,
                &crate::e2e_clock::now_utc(),
            ],
        )
        .await?
        .get(0);
    tx.execute(
        r#"
        INSERT INTO dues_liability_joint_owners
            (site_id, due_id, owner_person_id, tenant_person_id, liable_from, liable_through)
        SELECT site_id, $1, owner_person_id, COALESCE($3, tenant_person_id), liable_from, liable_through
        FROM dues_liability_joint_owners
        WHERE due_id = $2
        ON CONFLICT (due_id, owner_person_id, liable_from, liable_through) DO NOTHING
        "#,
        &[&id, &adjusts, &due.liable_person_id],
    )
    .await?;
    Ok(id)
}

async fn top_up(tx: &Transaction<'_>, due_id: &str, amount: Decimal) -> DbResult<()> {
    let due = require_id("dues liability", due_id)?;
    let changed = tx
        .execute(
            r#"
            UPDATE dues_liabilities
            SET principal_amount = principal_amount + $2::numeric,
                status = CASE WHEN status = 'PAID' THEN 'PARTIALLY_PAID' ELSE status END,
                version = version + 1
            WHERE id = $1 AND status <> 'CANCELLED'
            "#,
            &[&due, &amount],
        )
        .await?;
    if changed != 1 {
        return Err(format!("liability {due_id} could not be adjusted").into());
    }
    Ok(())
}

/// Records an approved credit note and applies it, refusing when the liability
/// changed since the plan read it (a concurrent payment).
async fn insert_credit(
    tx: &Transaction<'_>,
    site: i64,
    credit: &AdjustmentCredit,
) -> DbResult<i64> {
    let c = &credit.correction;
    let plan = &credit.plan;
    let due = require_id("dues liability", &c.due_id)?;
    let unit = require_id("unit", &c.unit_id)?;
    let id: i64 = tx
        .query_one(
            r#"
            INSERT INTO accrual_corrections
                (site_id, unit_id, due_id, period, debtor_type, kind, amount, reason,
                 requested_by, requested_at, status, decided_by, decided_at,
                 principal_before, penalty_before, paid_before, penalty_reversed, advance_credited)
            VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)
            RETURNING id
            "#,
            &[
                &site,
                &unit,
                &due,
                &c.period,
                &c.debtor_type,
                &c.kind,
                &c.amount,
                &c.reason,
                &c.requested_by,
                &c.requested_at,
                &c.status,
                &c.decided_by,
                &c.decided_at,
                &c.principal_before,
                &c.penalty_before,
                &c.paid_before,
                &c.penalty_reversed,
                &c.advance_credited,
            ],
        )
        .await?
        .get(0);
    let paid = plan.paid_principal + plan.paid_penalty;
    let changed = tx
        .execute(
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
                    ELSE status END,
                version = version + 1
            WHERE id = $1 AND status <> 'CANCELLED'
              AND principal_amount = $7::numeric AND paid_principal = $8::numeric
              AND paid_penalty = $9::numeric
            "#,
            &[
                &due,
                &plan.principal,
                &plan.penalty,
                &plan.paid_principal,
                &plan.paid_penalty,
                &paid,
                &credit.before.principal_amount,
                &credit.before.paid_principal,
                &credit.before.paid_penalty,
            ],
        )
        .await?;
    if changed != 1 {
        return Err(format!(
            "liability {} changed while the budget was adopted; retry the decision",
            c.due_id
        )
        .into());
    }
    if plan.advance_credit > Decimal::ZERO {
        let reference = format!("KOR-{id}");
        tx_credit_advance(
            tx,
            unit,
            &c.debtor_type,
            "ADJUSTMENT_CREDIT",
            plan.advance_credit,
            Some(&reference),
            Some(&c.reason),
        )
        .await?;
    }
    Ok(id)
}
