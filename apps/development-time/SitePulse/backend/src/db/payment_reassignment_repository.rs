//! Durable payment reassignment requests. Decision callers hold the row lock
//! through the ledger transaction and update the request before committing.

use chrono::{DateTime, Utc};
use deadpool_postgres::{Pool, Transaction};
use serde_json::Value;
use sitepulse_domain::domain::self_approval::{
    authorize_four_eyes_approval, FourEyesApprovalContext, FourEyesApprovalError, FourEyesApprover,
};
use tokio_postgres::Row;

use super::{begin_tenant_read, require_id, tx_bind_tenant, DbResult, RepositoryError};
use crate::models::{DebtorType, PaymentReassignment, Role, REQUEST_APPROVED, REQUEST_PENDING};

const COLUMNS: &str = "id, site_id, original_receipt_id, original_receipt_number, \
    original_unit_id, original_payer_role, amount, target_unit_id, target_payer_role, \
    target_payer_name, target_due_ids, reason, status, requested_by, requested_at, \
    decided_by, decided_at, decision_note, reversal_receipt_number, \
    replacement_receipt_number, self_approved";

fn reference(id: i64) -> String {
    format!("PRG-{id:06}")
}

fn numeric_id(id: &str) -> Result<i64, RepositoryError> {
    let value = id.strip_prefix("PRG-").and_then(|n| n.parse::<i64>().ok());
    match value {
        Some(n) if n > 0 && reference(n) == id => Ok(n),
        _ => Err(RepositoryError::InvalidInput(
            "Invalid reassignment id".into(),
        )),
    }
}

fn role(value: &str) -> Result<DebtorType, RepositoryError> {
    match value {
        "OWNER" => Ok(DebtorType::Owner),
        "TENANT" => Ok(DebtorType::Tenant),
        _ => Err(RepositoryError::InvalidInput("Invalid payer role".into())),
    }
}

fn from_row(row: &Row) -> DbResult<PaymentReassignment> {
    let id: i64 = row.try_get("id")?;
    let site: i64 = row.try_get("site_id")?;
    let original_unit: i64 = row.try_get("original_unit_id")?;
    let target_unit: i64 = row.try_get("target_unit_id")?;
    let due_ids: Value = row.try_get("target_due_ids")?;
    Ok(PaymentReassignment {
        id: reference(id),
        site_id: site.to_string(),
        original_receipt_id: row.try_get("original_receipt_id")?,
        original_receipt_number: row.try_get("original_receipt_number")?,
        original_unit_id: original_unit.to_string(),
        original_payer_role: role(row.try_get("original_payer_role")?)?,
        amount: row.try_get("amount")?,
        target_unit_id: target_unit.to_string(),
        target_payer_role: role(row.try_get("target_payer_role")?)?,
        target_payer_name: row.try_get("target_payer_name")?,
        target_due_ids: serde_json::from_value(due_ids)?,
        reason: row.try_get("reason")?,
        status: row.try_get("status")?,
        requested_by: row.try_get("requested_by")?,
        requested_at: row.try_get("requested_at")?,
        decided_by: row.try_get("decided_by")?,
        decided_at: row.try_get("decided_at")?,
        decision_note: row.try_get("decision_note")?,
        reversal_receipt_number: row.try_get("reversal_receipt_number")?,
        replacement_receipt_number: row.try_get("replacement_receipt_number")?,
        self_approved: row.try_get("self_approved")?,
    })
}

/// Serialize reassignment decisions and requests for this site until commit.
pub async fn tx_lock_reassignment_site(tx: &Transaction<'_>, site: i64) -> DbResult<()> {
    tx.query_one(
        "WITH site_lock AS MATERIALIZED (
             SELECT pg_advisory_xact_lock(
                 hashtextextended('payment-reassignment-site:' || $1::bigint::text, 0)
             )
         ) SELECT true FROM site_lock",
        &[&site],
    )
    .await?;
    Ok(())
}

/// Create a pending request with references verified against the bound site.
pub async fn insert(pool: &Pool, site: i64, request: &mut PaymentReassignment) -> DbResult<()> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    tx_insert(&tx, site, request).await?;
    tx.commit().await?;
    Ok(())
}

/// Insert while the caller holds the original payment's ledger lock.
pub async fn tx_insert(
    tx: &Transaction<'_>,
    site: i64,
    request: &mut PaymentReassignment,
) -> DbResult<()> {
    if require_id("site", &request.site_id)? != site || request.status != REQUEST_PENDING {
        return Err(
            RepositoryError::InvalidInput("Invalid reassignment site or status".into()).into(),
        );
    }
    let original_unit = require_id("unit", &request.original_unit_id)?;
    let target_unit = require_id("unit", &request.target_unit_id)?;
    let due_ids = serde_json::to_value(&request.target_due_ids)?;
    let row = tx
        .query_opt(
            "INSERT INTO payment_reassignments
         (site_id, original_receipt_id, original_receipt_number, original_unit_id,
          original_payer_role, amount, target_unit_id, target_payer_role, target_payer_name,
          target_due_ids, reason, requested_by, requested_at)
         SELECT $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13
         WHERE EXISTS (SELECT 1 FROM payment_receipts r WHERE r.id = $2 AND r.site_id = $1
            AND r.unit_id = $4 AND r.receipt_number = $3)
           AND EXISTS (SELECT 1 FROM units u WHERE u.id = $7 AND u.site_id = $1)
         RETURNING id",
            &[
                &site,
                &request.original_receipt_id,
                &request.original_receipt_number,
                &original_unit,
                &request.original_payer_role.as_str(),
                &request.amount,
                &target_unit,
                &request.target_payer_role.as_str(),
                &request.target_payer_name,
                &due_ids,
                &request.reason,
                &request.requested_by,
                &request.requested_at,
            ],
        )
        .await?;
    let Some(row) = row else {
        return Err(RepositoryError::InvalidInput(
            "Receipt or target unit is outside the site".into(),
        )
        .into());
    };
    let id: i64 = row.try_get("id")?;
    request.id = reference(id);
    Ok(())
}

/// List requests for exactly one site.
pub async fn list(pool: &Pool, site: i64) -> DbResult<Vec<PaymentReassignment>> {
    let mut client = pool.get().await?;
    let tx = begin_tenant_read(&mut client, site).await?;
    let records = tx_list(&tx, site).await?;
    tx.commit().await?;
    Ok(records)
}

/// List one site's requests in a caller-owned, tenant-bound transaction.
pub async fn tx_list(tx: &Transaction<'_>, site: i64) -> DbResult<Vec<PaymentReassignment>> {
    let rows = tx.query(
        &format!("SELECT {COLUMNS} FROM payment_reassignments WHERE site_id = $1 ORDER BY requested_at DESC, id DESC"),
        &[&site],
    ).await?;
    rows.iter().map(from_row).collect()
}

/// Whether a receipt already has a pending or approved reassignment at this site.
pub async fn tx_has_active(tx: &Transaction<'_>, site: i64, receipt_id: i64) -> DbResult<bool> {
    let row = tx
        .query_one(
            "SELECT EXISTS (SELECT 1 FROM payment_reassignments
             WHERE site_id = $1 AND original_receipt_id = $2 AND status IN ($3, $4))",
            &[&site, &receipt_id, &REQUEST_PENDING, &REQUEST_APPROVED],
        )
        .await?;
    Ok(row.get(0))
}

/// Load the complete read model in the platform startup transaction.
pub async fn load_all(
    client: &impl tokio_postgres::GenericClient,
) -> DbResult<Vec<PaymentReassignment>> {
    let rows = client
        .query(
            &format!(
                "SELECT {COLUMNS} FROM payment_reassignments ORDER BY requested_at DESC, id DESC"
            ),
            &[],
        )
        .await?;
    rows.iter().map(from_row).collect()
}

/// The caller binds the tenant and keeps this transaction open until the
/// ledger operations and decision update have all succeeded.
pub async fn tx_get_for_update(
    tx: &Transaction<'_>,
    site: i64,
    id: &str,
) -> DbResult<Option<PaymentReassignment>> {
    let id = numeric_id(id)?;
    let row = tx.query_opt(
        &format!("SELECT {COLUMNS} FROM payment_reassignments WHERE site_id = $1 AND id = $2 FOR UPDATE"),
        &[&site, &id],
    ).await?;
    row.as_ref().map(from_row).transpose()
}

/// Update only decision fields of a locked, still-pending request.
pub async fn tx_update(
    tx: &Transaction<'_>,
    site: i64,
    request: &PaymentReassignment,
) -> DbResult<()> {
    if require_id("site", &request.site_id)? != site {
        return Err(RepositoryError::InvalidInput("Invalid reassignment site".into()).into());
    }
    let id = numeric_id(&request.id)?;
    let updated = tx
        .execute(
            "UPDATE payment_reassignments SET status = $3, decided_by = $4, decided_at = $5,
         decision_note = $6, reversal_receipt_number = $7, replacement_receipt_number = $8,
         self_approved = $9 WHERE site_id = $1 AND id = $2 AND status = 'PENDING'",
            &[
                &site,
                &id,
                &request.status,
                &request.decided_by,
                &request.decided_at,
                &request.decision_note,
                &request.reversal_receipt_number,
                &request.replacement_receipt_number,
                &request.self_approved,
            ],
        )
        .await?;
    if updated != 1 {
        return Err(
            RepositoryError::InvalidInput("Reassignment is no longer pending".into()).into(),
        );
    }
    Ok(())
}

/// Read current self-approval eligibility without locking the decision roster.
pub async fn self_approval_allowed(
    pool: &deadpool_postgres::Pool,
    site: i64,
    caller_id: &str,
    role: Role,
    now: DateTime<Utc>,
) -> DbResult<bool> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    crate::db::tx_bind_tenant(&tx, site).await?;
    // Queue visibility is advisory. Read the roster without taking the decision lock.
    let caller_id = require_id("user", caller_id)?;
    let allowed = read_four_eyes_eligibility(&tx, site, caller_id, role, true, true, true, now)
        .await?
        .is_ok();
    tx.commit().await?;
    Ok(allowed)
}

/// Evaluate self-approval against the current roster while holding the same
/// site lock used by management roster changes. The caller retains the lock
/// until the ledger and decision commit together.
#[allow(clippy::too_many_arguments)]
pub async fn tx_authorize_four_eyes(
    tx: &Transaction<'_>,
    site: i64,
    caller_id: &str,
    role: Role,
    is_requester: bool,
    approve: bool,
    stepped_up: bool,
    now: DateTime<Utc>,
) -> DbResult<Result<bool, FourEyesApprovalError>> {
    if !is_requester || !approve {
        return Ok(Ok(false));
    }
    let caller_id = require_id("user", caller_id)?;
    tx.query_one(
        "WITH roster_lock AS MATERIALIZED (
             SELECT pg_advisory_xact_lock(
                 hashtextextended('site-manager-roster:' || $1::bigint::text, 0)
             )
         ) SELECT true FROM roster_lock",
        &[&site],
    )
    .await?;
    read_four_eyes_eligibility(
        tx,
        site,
        caller_id,
        role,
        is_requester,
        approve,
        stepped_up,
        now,
    )
    .await
}

/// Read roster eligibility. Decision callers must hold the site roster lock.
#[allow(clippy::too_many_arguments)]
async fn read_four_eyes_eligibility(
    tx: &Transaction<'_>,
    site: i64,
    caller_id: i64,
    role: Role,
    is_requester: bool,
    approve: bool,
    stepped_up: bool,
    now: DateTime<Utc>,
) -> DbResult<Result<bool, FourEyesApprovalError>> {
    // Match the roster rules used by period reopen decisions. Accountant
    // assignments count only while the data processing agreement is active.
    let roster = tx
        .query_one(
            // person-scope: site — role holders of the site in $1, ids and roles only
            "WITH assigned AS (
                 SELECT id AS user_id, role FROM users
                  WHERE site_id = $1 AND is_active
                    AND role NOT IN ('AUDITOR', 'ACCOUNTANT')
                 UNION
                 SELECT r.user_id, r.role FROM user_site_roles r
                   JOIN users u ON u.id = r.user_id AND u.is_active
                  WHERE r.site_id = $1
                    AND (r.role = 'AUDITOR' OR (r.role = 'ACCOUNTANT' AND EXISTS (
                            SELECT 1 FROM accountant_data_agreements a
                             WHERE a.site_id = r.site_id AND a.accountant_user_id = r.user_id
                               AND a.revoked_at IS NULL)))
             ), holders AS (
                 SELECT user_id, role FROM assigned s
                  WHERE NOT EXISTS (SELECT 1 FROM management_terms g
                                     WHERE g.site_id = $1 AND g.role = s.role)
                 UNION
                 SELECT t.user_id, t.role FROM management_terms t
                   JOIN users u ON u.id = t.user_id AND u.is_active
                  WHERE t.site_id = $1
                    AND t.starts_on <= ($4::timestamptz AT TIME ZONE
                        (SELECT timezone FROM sites WHERE id = $1))::date
                    AND (t.ends_before IS NULL OR t.ends_before > ($4::timestamptz AT TIME ZONE
                        (SELECT timezone FROM sites WHERE id = $1))::date)
             )
             SELECT count(*) FILTER (WHERE role = 'SITE_MANAGER')::BIGINT,
                    count(*) FILTER (WHERE role = 'ACCOUNTANT')::BIGINT,
                    count(*) FILTER (WHERE user_id = $2 AND role = $3)::BIGINT
               FROM holders",
            &[&site, &caller_id, &role.as_str(), &now],
        )
        .await?;
    let managers: i64 = roster.try_get(0)?;
    let accountants: i64 = roster.try_get(1)?;
    let memberships: i64 = roster.try_get(2)?;
    if memberships != 1 {
        return Ok(Err(FourEyesApprovalError::FourEyesRequired));
    }
    Ok(authorize_four_eyes_approval(FourEyesApprovalContext {
        approver: if role == Role::SiteManager {
            FourEyesApprover::Manager
        } else {
            FourEyesApprover::OtherAuthorized
        },
        has_accountant: accountants > 0,
        active_managers: usize::try_from(managers).unwrap_or(usize::MAX),
        is_requester,
        approve,
        stepped_up,
    }))
}
