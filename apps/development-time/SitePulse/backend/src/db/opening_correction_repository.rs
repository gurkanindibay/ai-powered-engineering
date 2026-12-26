//! Persistence of corrections to confirmed opening balances (SPEC-010 OB-12, #1739).

use chrono::NaiveDate;
use deadpool_postgres::{GenericClient, Pool, Transaction};
use sitepulse_domain::domain::{FinanceError, FinanceResult};

use super::opening_balance_repository::{
    insert_liability, liable_person, load_openings, lock_site, opening_liability, post_credit,
    refused, require_unit, storage,
};
use super::{audit_in_tx, base::require_id, tenant_guard::begin_tenant_tx};
use crate::models::*;
use crate::services::opening_correction::{corrected_liability, debt_line, Planned};

/// What a correction wrote, for the in-memory mirror.
pub struct StoredCorrection {
    pub correction: OpeningCorrection,
    /// The changed or new liability of a debt correction.
    pub due: Option<DuesLiability>,
    pub owners: Vec<JointLiabilityOwner>,
}

pub(super) async fn load_corrections<C: GenericClient>(
    client: &C,
    site: Option<i64>,
    openings: &mut [SiteOpening],
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let rows = client
        .query(
            "SELECT site_id, id, target, unit_id, debtor_type, liable_person_id, period_key,
                    due_date, due_id, old_amount, old_late_fee, new_amount, new_late_fee,
                    effective_date, reason, created_by, created_at
               FROM site_opening_corrections
              WHERE $1::bigint IS NULL OR site_id = $1 ORDER BY id",
            &[&site],
        )
        .await?;
    for row in rows {
        let site_id = row.get::<_, i64>(0).to_string();
        let Some(opening) = openings.iter_mut().find(|o| o.site_id == site_id) else {
            continue;
        };
        let name = row.get::<_, String>(2);
        let target = OpeningTarget::parse(&name)
            .ok_or_else(|| format!("Unknown opening correction target '{name}'"))?;
        opening.corrections.push(OpeningCorrection {
            id: row.get(1),
            target,
            unit_id: row.get::<_, Option<i64>>(3).map(|id| id.to_string()),
            debtor_type: row.get(4),
            liable_person_id: row.get(5),
            period_key: row.get(6),
            due_date: row.get(7),
            due_id: row.get::<_, Option<i64>>(8).map(|id| id.to_string()),
            old_amount: row.get(9),
            old_late_fee: row.get(10),
            new_amount: row.get(11),
            new_late_fee: row.get(12),
            effective_date: row.get(13),
            reason: row.get(14),
            created_by: row.get(15),
            created_at: row.get(16),
        });
    }
    Ok(())
}

/// Changes an existing debt's liability, refusing to go below what is paid.
async fn change_liability(
    tx: &Transaction<'_>,
    correction: &OpeningCorrection,
    due_id: i64,
    mut due: DuesLiability,
) -> FinanceResult<DuesLiability> {
    let row = tx
        .query_opt(
            "SELECT principal_amount, delay_penalty, paid_principal, paid_penalty
               FROM dues_liabilities WHERE id=$1 AND status <> 'CANCELLED' FOR UPDATE",
            &[&due_id],
        )
        .await
        .map_err(storage)?
        .ok_or_else(|| refused("The debt was already removed"))?;
    due.principal_amount = row.get(0);
    due.delay_penalty = row.get(1);
    due.paid_principal = row.get(2);
    due.paid_penalty = row.get(3);
    let due = corrected_liability(due, correction)?;
    let status = match due.status {
        DebtStatus::Pending => "PENDING",
        DebtStatus::Overdue => "OVERDUE",
        DebtStatus::Paid => "PAID",
        DebtStatus::Cancelled => "CANCELLED",
    };
    tx.execute(
        "UPDATE dues_liabilities SET principal_amount=$2, delay_penalty=$3, status=$4::text
          WHERE id=$1",
        &[
            &due_id,
            &due.principal_amount,
            &due.delay_penalty,
            &status,
        ],
    )
    .await
    .map_err(storage)?;
    Ok(due)
}

/// Writes one correction and its effect in one transaction. `plan` runs on the
/// opening as locked, so two corrections never start from the same figure.
/// `None` without a database, where the caller applies it in memory.
pub async fn correct(
    pool: Option<&Pool>,
    site_id: &str,
    current_due: Option<DuesLiability>,
    plan: impl FnOnce(&SiteOpening) -> FinanceResult<Planned> + Send,
) -> FinanceResult<Option<StoredCorrection>> {
    let Some(pool) = pool else {
        return Ok(None);
    };
    let site = require_id("site", site_id).map_err(FinanceError::Invalid)?;
    let mut client = pool.get().await.map_err(storage)?;
    let tx = begin_tenant_tx(&mut client, site).await.map_err(storage)?;
    if !lock_site(&tx, site).await?.1 {
        return Err(refused("Confirm the opening balances first"));
    }
    let opening = load_openings(&tx, Some(site))
        .await
        .map_err(storage)?
        .pop()
        .ok_or_else(|| FinanceError::NotFound("Opening balances were not found".into()))?;
    let Planned { mut correction } = plan(&opening)?;
    let date: NaiveDate = opening.opening_date;
    let mut due = None;
    let mut owners = Vec::new();
    let unit = correction
        .unit_id
        .as_deref()
        .map(|unit| require_id("unit", unit).map_err(FinanceError::Invalid))
        .transpose()?;
    let mut due_id = correction
        .due_id
        .as_deref()
        .map(|id| require_id("debt", id).map_err(FinanceError::Invalid))
        .transpose()?;
    if let (Some(unit), Some(debtor)) = (unit, correction.debtor_type) {
        require_unit(&tx, site, unit).await?;
        match (correction.target, due_id) {
            (OpeningTarget::Debt, Some(id)) => {
                let current = current_due
                    .ok_or_else(|| FinanceError::NotFound(format!("Debt {id} not found")))?;
                due = Some(change_liability(&tx, &correction, id, current).await?);
            }
            (OpeningTarget::Debt, None) => {
                let person =
                    liable_person(&tx, unit, debtor, correction.liable_person_id).await?;
                correction.liable_person_id = Some(person);
                let line = debt_line(&correction)?;
                let (id, joint) = insert_liability(&tx, site, unit, &line, date).await?;
                due_id = Some(id);
                correction.due_id = Some(id.to_string());
                due = Some(opening_liability(id.to_string(), &line, date));
                owners = joint;
            }
            (OpeningTarget::Credit, _) => {
                let person =
                    liable_person(&tx, unit, debtor, correction.liable_person_id).await?;
                correction.liable_person_id = Some(person);
                let delta = correction.new_amount - correction.old_amount;
                post_credit(&tx, unit, debtor, person, delta, "Devir alacağı düzeltmesi").await?;
            }
            _ => {}
        }
    }
    let debtor = correction.debtor_type.map(|d| d.as_str());
    let row = tx
        .query_one(
            "INSERT INTO site_opening_corrections (site_id, target, unit_id, debtor_type,
                 liable_person_id, period_key, due_date, due_id, old_amount, old_late_fee,
                 new_amount, new_late_fee, effective_date, reason, created_by, created_at)
             VALUES ($1,$2::text,$3,$4::text,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)
             RETURNING id",
            &[
                &site,
                &correction.target.as_str(),
                &unit,
                &debtor,
                &correction.liable_person_id,
                &correction.period_key,
                &correction.due_date,
                &due_id,
                &correction.old_amount,
                &correction.old_late_fee,
                &correction.new_amount,
                &correction.new_late_fee,
                &correction.effective_date,
                &correction.reason,
                &correction.created_by,
                &correction.created_at,
            ],
        )
        .await
        .map_err(storage)?;
    correction.id = row.get(0);
    let changes = serde_json::json!({
        "target": correction.target,
        "old_amount": correction.old_amount,
        "old_late_fee": correction.old_late_fee,
        "new_amount": correction.new_amount,
        "new_late_fee": correction.new_late_fee,
        "effective_date": correction.effective_date,
        "reason": correction.reason,
    });
    audit_in_tx::insert(
        &tx,
        audit_in_tx::SuccessAudit {
            site_id: site,
            actor_id: &correction.created_by,
            action: "OPENING_BALANCE_CORRECTED",
            resource_type: "SITE_OPENING",
            resource_id: site,
            changes: &changes,
        },
    )
    .await
    .map_err(storage)?;
    tx.commit().await.map_err(storage)?;
    Ok(Some(StoredCorrection {
        correction,
        due,
        owners,
    }))
}
