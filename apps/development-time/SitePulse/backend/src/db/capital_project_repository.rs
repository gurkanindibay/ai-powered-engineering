//! PostgreSQL repository helpers for capital projects, installments, and contractor disbursements.

use chrono::{DateTime, NaiveDate, Utc};
use std::collections::HashMap;

use deadpool_postgres::{GenericClient, Pool};
use rust_decimal::Decimal;
use tokio_postgres::Row;
use tracing::warn;

use crate::models::{
    AllocationBasis, CapitalContractorDisbursement, CapitalProject, CapitalProjectCategory,
    CapitalProjectInstallment, CapitalProjectStatus, CreateCapitalProjectRequest, DebtStatus,
    DebtorType, DisbursementMethod, DuesLiability, ExpenseType, RecordDisbursementRequest,
};

pub const CANCELLED_MESSAGE: &str = "İptal edilmiş demirbaş projesinde işlem yapılamaz.";

mod lifecycle;
pub use lifecycle::{
    cancel_blocker, cancel_project_in_db, edit_revision, load_due_links, update_project_in_db,
    STALE_EDIT_MESSAGE,
};

/// Repository-level error mapping cleanly to `CapitalProjectError`.
pub enum CapitalProjectDbError {
    Invalid(String),
    NotFound(String),
    Conflict(String),
    InsufficientFundBalance { available: Decimal },
    Unavailable(String),
}

fn capital_db_error(
    operation: &str,
    error: &(dyn std::error::Error + Send + Sync + 'static),
) -> CapitalProjectDbError {
    let detail = crate::db::describe_db_error(error);
    tracing::error!(
        operation,
        error = %detail,
        "Capital project persistence failed"
    );
    CapitalProjectDbError::Unavailable(format!("Capital project {operation} failed"))
}

const PROJECT_QUERY: &str = r#"
            SELECT
                cp.id, cp.site_id, cp.title, cp.category, cp.description, cp.total_budget,
                cp.allocation_basis, cp.target_start_date, cp.target_completion_date,
                cp.contractor_name, cp.contractor_tax_no, cp.contractor_iban,
                cp.contract_amount, cp.status, cp.created_at, cp.created_by,
                cp.decision_reference, cp.cancel_reason,
                COALESCE((
                    SELECT SUM(paid_amount) FROM dues_liabilities
                    WHERE capital_project_id = cp.id AND status <> 'CANCELLED'
                ), 0.00) as collected_amount,
                COALESCE((
                    SELECT SUM(amount) FROM capital_contractor_disbursements
                    WHERE project_id = cp.id
                ), 0.00) as disbursed_amount,
                (SELECT COUNT(*) FROM capital_project_installments WHERE project_id = cp.id) as installments_count
            FROM capital_projects cp
            WHERE $1::bigint IS NULL OR cp.site_id = $1
            ORDER BY cp.created_at DESC
            "#;

const DISBURSEMENT_COLUMNS: &str = "id, project_id, milestone_name, invoice_number, amount, \
    disbursement_date, recipient_name, recipient_iban, payment_reference, disbursement_method, \
    notes, created_at, authorized_by";

fn project_from_row(r: &Row) -> CapitalProject {
    let id_num: i64 = r.get("id");
    let collected: Decimal = r.get("collected_amount");
    let disbursed: Decimal = r.get("disbursed_amount");
    let installments: i64 = r.get("installments_count");
    CapitalProject {
        id: id_num.to_string(),
        site_id: r.get::<_, i64>("site_id").to_string(),
        title: r.get("title"),
        category: r.get("category"),
        description: r.get("description"),
        total_budget: r.get("total_budget"),
        allocation_basis: r.get("allocation_basis"),
        target_start_date: r.get("target_start_date"),
        target_completion_date: r.get("target_completion_date"),
        contractor_name: r.get("contractor_name"),
        contractor_tax_no: r.get("contractor_tax_no"),
        contractor_iban: r.get("contractor_iban"),
        contract_amount: r.get("contract_amount"),
        status: r.get("status"),
        collected_amount: collected,
        disbursed_amount: disbursed,
        remaining_fund_balance: collected - disbursed,
        total_units_count: 12,
        installments_count: installments,
        created_at: r.get("created_at"),
        created_by: r
            .get::<_, Option<i64>>("created_by")
            .map(|id| id.to_string()),
        decision_reference: r.get("decision_reference"),
        cancel_reason: r.get("cancel_reason"),
    }
}

fn disbursement_from_row(r: &Row) -> CapitalContractorDisbursement {
    let id_num: i64 = r.get("id");
    let project_id: i64 = r.get("project_id");
    CapitalContractorDisbursement {
        id: id_num.to_string(),
        project_id: project_id.to_string(),
        milestone_name: r.get("milestone_name"),
        invoice_number: r.get("invoice_number"),
        amount: r.get("amount"),
        disbursement_date: r.get("disbursement_date"),
        recipient_name: r.get("recipient_name"),
        recipient_iban: r.get("recipient_iban"),
        payment_reference: r.get("payment_reference"),
        disbursement_method: r.get("disbursement_method"),
        notes: r.get("notes"),
        created_at: r.get("created_at"),
        authorized_by: r
            .get::<_, Option<i64>>("authorized_by")
            .map(|id| id.to_string()),
    }
}

/// Every project of one site (or of all sites), reporting query errors.
pub async fn load_projects(
    client: &impl GenericClient,
    site_id: Option<i64>,
) -> Result<Vec<CapitalProject>, tokio_postgres::Error> {
    let rows = client.query(PROJECT_QUERY, &[&site_id]).await?;
    Ok(rows.iter().map(project_from_row).collect())
}

/// Every contractor disbursement, for the boot snapshot.
pub async fn load_disbursements(
    client: &impl GenericClient,
) -> Result<Vec<CapitalContractorDisbursement>, tokio_postgres::Error> {
    let query =
        format!("SELECT {DISBURSEMENT_COLUMNS} FROM capital_contractor_disbursements ORDER BY id");
    let rows = client.query(&query, &[]).await?;
    Ok(rows.iter().map(disbursement_from_row).collect())
}

#[allow(clippy::too_many_arguments)]
pub async fn insert_project_in_db(
    pool: &Pool,
    site_num: i64,
    req: &CreateCapitalProjectRequest,
    category: CapitalProjectCategory,
    allocation_basis: AllocationBasis,
    target_start_date: NaiveDate,
    now: DateTime<Utc>,
    actor_id: Option<i64>,
) -> Result<Option<(String, Option<String>)>, CapitalProjectDbError> {
    let Ok(mut conn) = pool.get().await else {
        return Ok(None);
    };
    let Ok(client) = crate::db::begin_tenant_tx(&mut conn, site_num).await else {
        return Ok(None);
    };
    let row_res = client
        .query_one(
            r#"
            INSERT INTO capital_projects (
                site_id, title, category, description, total_budget, allocation_basis,
                target_start_date, target_completion_date, contractor_name,
                contractor_tax_no, contractor_iban, contract_amount, status, created_at, created_by
            )
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, 'ACTIVE', $13,
                    (SELECT id FROM users WHERE id = $14::bigint AND site_id = $1))
            RETURNING id, created_by
            "#,
            &[
                &site_num,
                &req.title,
                &category,
                &req.description,
                &req.total_budget,
                &allocation_basis,
                &target_start_date,
                &req.target_completion_date,
                &req.contractor_name,
                &req.contractor_tax_no,
                &req.contractor_iban,
                &req.contract_amount,
                &now,
                &actor_id,
            ],
        )
        .await;
    match row_res {
        Ok(row) => {
            let id_num: i64 = row.get("id");
            // The DB value is authoritative: the INSERT nulls an actor outside the site.
            let created_by = row
                .get::<_, Option<i64>>("created_by")
                .map(|id| id.to_string());
            client
                .commit()
                .await
                .map_err(|e| CapitalProjectDbError::Unavailable(e.to_string()))?;
            Ok(Some((id_num.to_string(), created_by)))
        }
        Err(e) => {
            warn!(
                "PostgreSQL error inserting capital_project: {}. Falling back to memory.",
                e
            );
            Ok(None)
        }
    }
}

#[allow(clippy::too_many_arguments)]
pub async fn upsert_installment_in_db(
    pool: &Pool,
    site_id: &str,
    project_id_str: &str,
    installment_number: i32,
    total_count: i32,
    due_date: NaiveDate,
    installment_budget: Decimal,
    pct: Decimal,
    now: DateTime<Utc>,
) -> Result<Option<String>, CapitalProjectDbError> {
    let (Ok(mut conn), Some(p_id)) = (pool.get().await, crate::db::parse_id_to_i64(project_id_str))
    else {
        return Ok(None);
    };
    let Some(site_num) = crate::db::parse_id_to_i64(site_id) else {
        return Ok(None);
    };
    let Ok(client) = crate::db::begin_tenant_tx(&mut conn, site_num).await else {
        return Ok(None);
    };
    let row_res = client
        .query_one(
            r#"
            INSERT INTO capital_project_installments (
                project_id, installment_number, total_installments,
                due_date, installment_budget, percentage, is_accrued, created_at
            )
            VALUES ($1, $2, $3, $4, $5, $6, FALSE, $7)
            ON CONFLICT (project_id, installment_number) DO UPDATE SET total_installments = EXCLUDED.total_installments
            RETURNING id
            "#,
            &[
                &p_id,
                &installment_number,
                &total_count,
                &due_date,
                &installment_budget,
                &pct,
                &now,
            ],
        )
        .await;
    if let Ok(row) = row_res {
        let id_val: i64 = row.get("id");
        client
            .commit()
            .await
            .map_err(|e| CapitalProjectDbError::Unavailable(e.to_string()))?;
        return Ok(Some(id_val.to_string()));
    }
    Ok(None)
}

pub async fn list_projects_in_db(pool: &Pool, site_id: &str) -> Vec<CapitalProject> {
    let mut projects = Vec::new();
    let Ok(mut conn) = pool.get().await else {
        return projects;
    };
    let site_opt = crate::db::parse_id_to_i64(site_id);
    let tx_res = match site_opt {
        Some(site_num) if site_num > 0 => crate::db::begin_tenant_read(&mut conn, site_num).await,
        _ => {
            // tenant-guard: platform — empty site_id lists across all sites.
            crate::db::begin_platform_read(&mut conn).await
        }
    };
    let Ok(client) = tx_res else {
        return projects;
    };
    let Ok(rows) = client.query(PROJECT_QUERY, &[&site_opt]).await else {
        return projects;
    };
    projects.extend(rows.iter().map(project_from_row));
    projects
}

pub async fn list_installments_in_db(
    pool: &Pool,
    project_id: &str,
) -> Vec<CapitalProjectInstallment> {
    // tenant-guard: platform — project_id already verified by handler scope.
    let (Ok(mut conn), Some(p_id)) = (pool.get().await, crate::db::parse_id_to_i64(project_id))
    else {
        return Vec::new();
    };
    let Ok(client) = crate::db::begin_platform_read(&mut conn).await else {
        return Vec::new();
    };
    load_installments(&client, p_id).await.unwrap_or_default()
}

/// The installment schedule of one project, in installment order.
async fn load_installments(
    client: &impl GenericClient,
    project_id: i64,
) -> Result<Vec<CapitalProjectInstallment>, tokio_postgres::Error> {
    let rows = client
        .query(
            r#"
            SELECT id, project_id, installment_number, total_installments,
                   due_date, installment_budget, percentage, is_accrued, accrued_at, created_at
            FROM capital_project_installments
            WHERE project_id = $1
            ORDER BY installment_number ASC
            "#,
            &[&project_id],
        )
        .await?;
    Ok(rows
        .iter()
        .map(|r| {
            let id_num: i64 = r.get("id");
            let p_id_num: i64 = r.get("project_id");
            CapitalProjectInstallment {
                id: id_num.to_string(),
                project_id: p_id_num.to_string(),
                installment_number: r.get("installment_number"),
                total_installments: r.get("total_installments"),
                due_date: r.get("due_date"),
                installment_budget: r.get("installment_budget"),
                percentage: r.get("percentage"),
                is_accrued: r.get("is_accrued"),
                accrued_at: r.get("accrued_at"),
                created_at: r.get("created_at"),
            }
        })
        .collect())
}

#[allow(clippy::too_many_arguments)]
pub async fn accrue_installment_in_db<F>(
    pool: &Pool,
    site_num: i64,
    project_id: i64,
    installment_id: i64,
    installment_number: i32,
    due_date: NaiveDate,
    period_name: &str,
    now: DateTime<Utc>,
    apportion: F,
) -> Result<(Vec<DuesLiability>, i64), CapitalProjectDbError>
where
    F: FnOnce(&[i32]) -> Result<Vec<Decimal>, String>,
{
    let mut client = pool
        .get()
        .await
        .map_err(|e| capital_db_error("connection acquisition", &e))?;
    let tx = client
        .transaction()
        .await
        .map_err(|e| capital_db_error("transaction start", &e))?;
    crate::db::tx_bind_tenant(&tx, site_num)
        .await
        .map_err(|e| capital_db_error("tenant binding", &e))?;
    let status: Option<CapitalProjectStatus> = tx
        .query_opt(
            "SELECT status FROM capital_projects WHERE id = $1 AND site_id = $2 FOR UPDATE",
            &[&project_id, &site_num],
        )
        .await
        .map_err(|e| capital_db_error("project lock", &e))?
        .map(|row| row.get("status"));
    if status == Some(CapitalProjectStatus::Cancelled) {
        return Err(CapitalProjectDbError::Conflict(
            CANCELLED_MESSAGE.to_string(),
        ));
    }
    // Serialize concurrent accruals (manual trigger vs. scheduler): the row lock
    // makes the second caller see `is_accrued` and refuse instead of duplicating.
    let already_accrued: Option<bool> = tx
        .query_opt(
            "SELECT is_accrued FROM capital_project_installments \
             WHERE project_id = $1 AND installment_number = $2 FOR UPDATE",
            &[&project_id, &installment_number],
        )
        .await
        .map_err(|e| capital_db_error("installment lock", &e))?
        .map(|row| row.get("is_accrued"));
    if already_accrued == Some(true) {
        return Err(CapitalProjectDbError::Conflict(format!(
            "{}. taksit daha önce tahakkuk ettirilmiş. Mükerrer tahakkuk engellendi.",
            installment_number
        )));
    }
    let db_units = tx
        .query(
            "SELECT id, land_share FROM units WHERE site_id = $1 AND deleted_at IS NULL ORDER BY id",
            &[&site_num],
        )
        .await
        .map_err(|e| capital_db_error("site unit lookup", &e))?;
    if db_units.is_empty() {
        return Err(CapitalProjectDbError::Invalid(
            "Sitede kayıtlı bağımsız bölüm (daire) bulunamadı.".to_string(),
        ));
    }
    let charged_units_count = db_units.len() as i64;
    let db_land_shares: Vec<i32> = db_units.iter().map(|row| row.get("land_share")).collect();
    let db_shares = apportion(&db_land_shares).map_err(CapitalProjectDbError::Invalid)?;
    let mut persisted_dues = Vec::with_capacity(db_units.len());
    for (row, share) in db_units.iter().zip(db_shares) {
        let u_id: i64 = row.get("id");
        // The owner on record at accrual owes the installment, unless an
        // approved seller-pays override names the seller (STORY-08-05).
        let seller = crate::db::sale_clearance_repository::approved_seller_for_unit(&tx, u_id)
            .await
            .map_err(|e| capital_db_error("seller lookup", &e))?;
        let due_row = tx
            .query_one(
                r#"
                INSERT INTO dues_liabilities (
                    unit_id, period, debtor_type, expense_type,
                    principal_amount, due_date, status, delay_penalty,
                    paid_amount, capital_project_id, installment_number,
                    capital_project_installment_id, created_at, liable_person_id
                )
                VALUES (
                    $1, $2, 'OWNER', 'CAPITAL_DUES', $3, $4, 'PENDING', 0.00, 0.00,
                    $5, $6, $7, $8, COALESCE($9::bigint,
                        (SELECT owner_person_id FROM units WHERE id = $1))
                )
                RETURNING id, liable_person_id
                "#,
                &[
                    &u_id,
                    &period_name,
                    &share,
                    &due_date,
                    &project_id,
                    &installment_number,
                    &installment_id,
                    &now,
                    &seller,
                ],
            )
            .await
            .map_err(|e| capital_db_error("liability insertion", &e))?;
        let due_id: i64 = due_row.get("id");
        let liable_person_id: Option<i64> = due_row.get("liable_person_id");
        persisted_dues.push(DuesLiability {
            id: due_id.to_string(),
            unit_id: u_id.to_string(),
            period: period_name.to_string(),
            principal_amount: share,
            delay_penalty: Decimal::ZERO,
            total_amount: share,
            due_date,
            status: DebtStatus::Pending,
            paid_principal: Decimal::ZERO,
            paid_penalty: Decimal::ZERO,
            debtor_type: DebtorType::Owner,
            expense_type: ExpenseType::CapitalDues,
            penalty_accrued_through: None,
            grace_days: 0,
            effective_due_date: None,
            liable_person_id,
        });
    }
    tx.execute(
        "UPDATE capital_project_installments SET is_accrued = TRUE, accrued_at = $1 WHERE project_id = $2 AND installment_number = $3",
        &[&now, &project_id, &installment_number],
    )
    .await
    .map_err(|e| capital_db_error("installment update", &e))?;
    tx.commit()
        .await
        .map_err(|e| capital_db_error("transaction commit", &e))?;
    Ok((persisted_dues, charged_units_count))
}

#[allow(clippy::too_many_arguments)]
pub async fn record_disbursement_in_db(
    pool: &Pool,
    site_num: i64,
    project_id: i64,
    req: &RecordDisbursementRequest,
    disbursement_date: NaiveDate,
    disbursement_method: DisbursementMethod,
    now: DateTime<Utc>,
    actor_id: Option<i64>,
) -> Result<(String, Option<String>), CapitalProjectDbError> {
    let mut client = pool
        .get()
        .await
        .map_err(|e| CapitalProjectDbError::Unavailable(format!("Database unavailable: {}", e)))?;
    let tx = client
        .transaction()
        .await
        .map_err(|e| CapitalProjectDbError::Unavailable(format!("Database unavailable: {}", e)))?;
    crate::db::tx_bind_tenant(&tx, site_num)
        .await
        .map_err(|e| {
            CapitalProjectDbError::Unavailable(format!("Could not bind project tenant: {}", e))
        })?;
    let project = tx
        .query_opt(
            "SELECT id, status FROM capital_projects WHERE id = $1 AND site_id = $2 FOR UPDATE",
            &[&project_id, &site_num],
        )
        .await
        .map_err(|e| {
            CapitalProjectDbError::Unavailable(format!("Could not load capital project: {}", e))
        })?
        .ok_or_else(|| {
            CapitalProjectDbError::NotFound("Demirbaş projesi bulunamadı.".to_string())
        })?;
    let locked_project_id: i64 = project.get("id");
    if project.get::<_, CapitalProjectStatus>("status") == CapitalProjectStatus::Cancelled {
        return Err(CapitalProjectDbError::Conflict(
            CANCELLED_MESSAGE.to_string(),
        ));
    }
    let balances = tx
        .query_one(
            r#"
            SELECT
                COALESCE((SELECT SUM(paid_amount) FROM dues_liabilities
                          WHERE capital_project_id = $1 AND status <> 'CANCELLED'), 0.00) AS collected,
                COALESCE((SELECT SUM(amount) FROM capital_contractor_disbursements
                          WHERE project_id = $1), 0.00) AS disbursed
            "#,
            &[&locked_project_id],
        )
        .await
        .map_err(|e| {
            CapitalProjectDbError::Unavailable(format!(
                "Could not read project fund balance: {}",
                e
            ))
        })?;
    let collected: Decimal = balances.get("collected");
    let disbursed: Decimal = balances.get("disbursed");
    if disbursed + req.amount > collected {
        let available = (collected - disbursed).max(Decimal::ZERO);
        return Err(CapitalProjectDbError::InsufficientFundBalance { available });
    }
    // person-scope: site — the authorizing actor must belong to the project's site
    let row = tx
        .query_one(
            r#"
            INSERT INTO capital_contractor_disbursements (
                project_id, milestone_name, invoice_number, amount,
                disbursement_date, recipient_name, recipient_iban,
                payment_reference, disbursement_method, notes, created_at, authorized_by
            )
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11,
                    (SELECT id FROM users WHERE id = $12::bigint
                       AND site_id = (SELECT site_id FROM capital_projects WHERE id = $1)))
            RETURNING id, authorized_by
            "#,
            &[
                &locked_project_id,
                &req.milestone_name,
                &req.invoice_number,
                &req.amount,
                &disbursement_date,
                &req.recipient_name,
                &req.recipient_iban,
                &req.payment_reference,
                &disbursement_method,
                &req.notes,
                &now,
                &actor_id,
            ],
        )
        .await
        .map_err(|e| {
            CapitalProjectDbError::Unavailable(format!(
                "Could not record capital disbursement: {}",
                e
            ))
        })?;
    let dis_id = row.get::<_, i64>("id").to_string();
    // The DB value is authoritative: the INSERT nulls an actor outside the project's site.
    let authorized_by = row
        .get::<_, Option<i64>>("authorized_by")
        .map(|id| id.to_string());
    tx.commit().await.map_err(|e| {
        CapitalProjectDbError::Unavailable(format!("Could not commit capital disbursement: {}", e))
    })?;
    Ok((dis_id, authorized_by))
}

/// Aggregated billed, paid, and previous-owner amounts for one unit in a
/// capital project.
#[derive(Debug, Clone, Default)]
pub struct UnitCapitalTotals {
    pub total_accrued: Decimal,
    pub total_paid: Decimal,
    pub previous_owner_name: Option<String>,
    pub previous_owner_share: Decimal,
    pub previous_owner_paid: Decimal,
}

/// Folds the project's linked in-memory dues for one unit into [`UnitCapitalTotals`],
/// attributing charges with a different `liable_person_id` to the previous owner.
/// When multiple distinct former owners exist, `previous_owner_name` is `None`.
pub fn fold_unit_capital_totals(
    dues: &[crate::models::DuesLiability],
    users: &[crate::models::User],
    unit_id: &str,
    current_owner_person_id: Option<i64>,
) -> UnitCapitalTotals {
    let mut prev_ids = std::collections::HashSet::new();
    let mut acc = UnitCapitalTotals::default();
    for d in dues.iter().filter(|d| {
        d.unit_id == unit_id
            && d.expense_type == crate::models::ExpenseType::CapitalDues
            && d.status != crate::models::DebtStatus::Cancelled
    }) {
        acc.total_accrued += d.principal_amount;
        acc.total_paid += d.paid_principal;
        if let Some(pid) = d.liable_person_id {
            if current_owner_person_id != Some(pid) {
                acc.previous_owner_share += d.principal_amount;
                acc.previous_owner_paid += d.paid_principal;
                prev_ids.insert(pid);
            }
        }
    }
    if prev_ids.len() == 1 {
        if let Some(pid) = prev_ids.into_iter().next() {
            let pid_str = pid.to_string();
            acc.previous_owner_name = users
                .iter()
                .find(|u| u.person_id == Some(pid) || u.id == pid_str)
                .map(|u| u.full_name.clone());
        }
    }
    acc
}

/// Billed and paid amounts of every unit for one project, matched by the
/// project link like the project's collected total, so both always agree.
/// Also reports the portion still assigned to a previous owner (after a title
/// transfer). `None` without PostgreSQL, where dues carry no project link.
pub async fn linked_unit_totals(
    pool: Option<&Pool>,
    site_id: Option<i64>,
    project_id: Option<i64>,
) -> Result<Option<HashMap<String, UnitCapitalTotals>>, CapitalProjectDbError> {
    const OP: &str = "unit totals";
    let Some(pool) = pool else {
        return Ok(None);
    };
    let (Some(site_id), Some(project_id)) = (site_id, project_id) else {
        return Err(CapitalProjectDbError::Invalid(
            "Geçersiz proje kimliği.".to_string(),
        ));
    };
    let mut client = pool.get().await.map_err(|e| capital_db_error(OP, &e))?;
    let tx = crate::db::begin_tenant_read(&mut client, site_id)
        .await
        .map_err(|e| capital_db_error(OP, &e))?;
    // person-scope: site
    let rows = tx
        .query(
            "SELECT d.unit_id::text,
                    SUM(d.principal_amount),
                    SUM(d.paid_principal),
                    COALESCE(SUM(CASE
                        WHEN d.liable_person_id IS NOT NULL
                             AND (u.owner_person_id IS NULL OR d.liable_person_id <> u.owner_person_id)
                        THEN d.principal_amount
                        ELSE 0
                    END), 0),
                    COALESCE(SUM(CASE
                        WHEN d.liable_person_id IS NOT NULL
                             AND (u.owner_person_id IS NULL OR d.liable_person_id <> u.owner_person_id)
                        THEN d.paid_principal
                        ELSE 0
                    END), 0),
                    CASE
                        WHEN COUNT(DISTINCT CASE
                            WHEN d.liable_person_id IS NOT NULL
                                 AND (u.owner_person_id IS NULL OR d.liable_person_id <> u.owner_person_id)
                            THEN d.liable_person_id
                            ELSE NULL
                        END) = 1
                        THEN MAX(CASE
                            WHEN d.liable_person_id IS NOT NULL
                                 AND (u.owner_person_id IS NULL OR d.liable_person_id <> u.owner_person_id)
                            THEN p.full_name
                            ELSE NULL
                        END)
                        ELSE NULL
                    END
             FROM dues_liabilities d
             JOIN units u ON u.id = d.unit_id
             LEFT JOIN persons p ON p.id = d.liable_person_id
             WHERE d.capital_project_id = $1 AND d.status <> 'CANCELLED'
             GROUP BY d.unit_id",
            &[&project_id],
        )
        .await
        .map_err(|e| capital_db_error(OP, &e))?;
    Ok(Some(
        rows.iter()
            .map(|r| {
                (
                    r.get(0),
                    UnitCapitalTotals {
                        total_accrued: r.get(1),
                        total_paid: r.get(2),
                        previous_owner_share: r.get(3),
                        previous_owner_paid: r.get(4),
                        previous_owner_name: r.get(5),
                    },
                )
            })
            .collect(),
    ))
}

/// Empty without PostgreSQL.
pub async fn list_disbursements_in_db(
    pool: Option<&Pool>,
    project_id: &str,
) -> Vec<CapitalContractorDisbursement> {
    let mut list = Vec::new();
    let Some(pool) = pool else {
        return list;
    };
    // tenant-guard: platform — project_id already verified by handler scope.
    let (Ok(mut conn), Some(p_id)) = (pool.get().await, crate::db::parse_id_to_i64(project_id))
    else {
        return list;
    };
    let Ok(client) = crate::db::begin_platform_read(&mut conn).await else {
        return list;
    };
    let Ok(rows) = client
        .query(
            r#"
            SELECT id, project_id, milestone_name, invoice_number, amount,
                   disbursement_date, recipient_name, recipient_iban,
                   payment_reference, disbursement_method, notes, created_at, authorized_by
            FROM capital_contractor_disbursements
            WHERE project_id = $1
            ORDER BY disbursement_date DESC, created_at DESC
            "#,
            &[&p_id],
        )
        .await
    else {
        return list;
    };
    list.extend(rows.iter().map(disbursement_from_row));
    list
}
