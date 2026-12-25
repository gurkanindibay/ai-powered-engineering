//! Writes of a project edit or cancellation (#1736) and the due links (#1734).

use std::collections::HashMap;

use chrono::{DateTime, Utc};
use deadpool_postgres::{GenericClient, Pool};

use super::{capital_db_error, CapitalProjectDbError};
use crate::models::{CapitalProject, CapitalProjectInstallment, CapitalProjectStatus};

/// Writes an edited project and replaces its open installments in one
/// transaction. Refused when the number of accrued installments changed since
/// the edit was planned.
pub async fn update_project_in_db(
    pool: Option<&Pool>,
    project: &CapitalProject,
    open_installments: &[CapitalProjectInstallment],
    accrued_count: i64,
    total_count: i32,
) -> Result<(), CapitalProjectDbError> {
    const OP: &str = "update";
    // Without PostgreSQL the caller's in-memory store is the only one.
    let Some(pool) = pool else {
        return Ok(());
    };
    let site_num = crate::db::require_id("site", &project.site_id)
        .map_err(CapitalProjectDbError::Invalid)?;
    let project_id = crate::db::require_id("capital project", &project.id)
        .map_err(CapitalProjectDbError::Invalid)?;
    let mut client = pool.get().await.map_err(|e| capital_db_error(OP, &e))?;
    let tx = client
        .transaction()
        .await
        .map_err(|e| capital_db_error(OP, &e))?;
    crate::db::tx_bind_tenant(&tx, site_num)
        .await
        .map_err(|e| capital_db_error(OP, &e))?;
    let status: CapitalProjectStatus = tx
        .query_one(
            "SELECT status FROM capital_projects WHERE id = $1 AND site_id = $2 FOR UPDATE",
            &[&project_id, &site_num],
        )
        .await
        .map_err(|e| capital_db_error(OP, &e))?
        .get("status");
    let accrued: i64 = tx
        .query_one(
            "SELECT COUNT(*) FROM capital_project_installments WHERE project_id = $1 AND is_accrued",
            &[&project_id],
        )
        .await
        .map_err(|e| capital_db_error(OP, &e))?
        .get(0);
    if status == CapitalProjectStatus::Cancelled || accrued != accrued_count {
        return Err(CapitalProjectDbError::Conflict(
            "Proje bu sırada değişti; sayfayı yenileyip tekrar deneyin.".to_string(),
        ));
    }
    tx.execute(
        "UPDATE capital_projects SET title = $2, category = $3, description = $4,
             total_budget = $5, allocation_basis = $6, target_start_date = $7,
             target_completion_date = $8, contractor_name = $9, contractor_tax_no = $10,
             contractor_iban = $11, contract_amount = $12, decision_reference = $13
         WHERE id = $1",
        &[
            &project_id,
            &project.title,
            &project.category,
            &project.description,
            &project.total_budget,
            &project.allocation_basis,
            &project.target_start_date,
            &project.target_completion_date,
            &project.contractor_name,
            &project.contractor_tax_no,
            &project.contractor_iban,
            &project.contract_amount,
            &project.decision_reference,
        ],
    )
    .await
    .map_err(|e| capital_db_error(OP, &e))?;
    tx.execute(
        "DELETE FROM capital_project_installments WHERE project_id = $1 AND NOT is_accrued",
        &[&project_id],
    )
    .await
    .map_err(|e| capital_db_error(OP, &e))?;
    for item in open_installments {
        tx.execute(
            "INSERT INTO capital_project_installments (
                 project_id, installment_number, total_installments, due_date,
                 installment_budget, percentage, is_accrued, created_at)
             VALUES ($1, $2, $3, $4, $5, $6, FALSE, $7)",
            &[
                &project_id,
                &item.installment_number,
                &total_count,
                &item.due_date,
                &item.installment_budget,
                &item.percentage,
                &item.created_at,
            ],
        )
        .await
        .map_err(|e| capital_db_error(OP, &e))?;
    }
    tx.execute(
        "UPDATE capital_project_installments SET total_installments = $2 WHERE project_id = $1",
        &[&project_id, &total_count],
    )
    .await
    .map_err(|e| capital_db_error(OP, &e))?;
    tx.commit().await.map_err(|e| capital_db_error(OP, &e))
}

/// Cancels a project that has no live liability and no contractor payment.
/// Returns `false` without PostgreSQL: the caller then checks its own store.
pub async fn cancel_project_in_db(
    pool: Option<&Pool>,
    project: &CapitalProject,
    reason: &str,
    now: DateTime<Utc>,
) -> Result<bool, CapitalProjectDbError> {
    const OP: &str = "cancellation";
    let Some(pool) = pool else {
        return Ok(false);
    };
    let site_num = crate::db::require_id("site", &project.site_id)
        .map_err(CapitalProjectDbError::Invalid)?;
    let project_id = crate::db::require_id("capital project", &project.id)
        .map_err(CapitalProjectDbError::Invalid)?;
    let mut client = pool.get().await.map_err(|e| capital_db_error(OP, &e))?;
    let tx = client
        .transaction()
        .await
        .map_err(|e| capital_db_error(OP, &e))?;
    crate::db::tx_bind_tenant(&tx, site_num)
        .await
        .map_err(|e| capital_db_error(OP, &e))?;
    tx.query_one(
        "SELECT id FROM capital_projects WHERE id = $1 AND site_id = $2 FOR UPDATE",
        &[&project_id, &site_num],
    )
    .await
    .map_err(|e| capital_db_error(OP, &e))?;
    let row = tx
        .query_one(
            "SELECT EXISTS (SELECT 1 FROM dues_liabilities
                            WHERE capital_project_id = $1 AND status <> 'CANCELLED') AS billed,
                    EXISTS (SELECT 1 FROM capital_contractor_disbursements
                            WHERE project_id = $1) AS spent",
            &[&project_id],
        )
        .await
        .map_err(|e| capital_db_error(OP, &e))?;
    if let Some(message) = cancel_blocker(row.get("billed"), row.get("spent")) {
        return Err(CapitalProjectDbError::Conflict(message.to_string()));
    }
    tx.execute(
        "UPDATE capital_projects SET status = 'CANCELLED', cancel_reason = $2, cancelled_at = $3
         WHERE id = $1",
        &[&project_id, &reason, &now],
    )
    .await
    .map_err(|e| capital_db_error(OP, &e))?;
    tx.commit().await.map_err(|e| capital_db_error(OP, &e))?;
    Ok(true)
}

/// Why a project cannot be cancelled: money already billed or paid out has to
/// be reversed first.
pub fn cancel_blocker(billed: bool, spent: bool) -> Option<&'static str> {
    if spent {
        Some("Müteahhide hakediş ödenmiş bir proje iptal edilemez.")
    } else if billed {
        Some("Tahakkuk etmiş borçlar önce iptal düzeltmesiyle (ters kayıt) geri alınmalıdır.")
    } else {
        None
    }
}

/// `(due id, project id)` of every accrued capital due, for the boot snapshot.
pub async fn load_due_links(
    client: &impl GenericClient,
) -> Result<HashMap<String, String>, tokio_postgres::Error> {
    let rows = client
        .query(
            "SELECT id::text, capital_project_id::text FROM dues_liabilities
             WHERE capital_project_id IS NOT NULL",
            &[],
        )
        .await?;
    Ok(rows.iter().map(|r| (r.get(0), r.get(1))).collect())
}

