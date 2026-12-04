//! PostgreSQL persistence for seller-pays overrides on unit sales (STORY-08-05).

use chrono::{DateTime, NaiveDate, Utc};
use deadpool_postgres::{GenericClient, Pool};

use crate::domain::finance_error::{conflict, invalid, not_found, FinanceError, FinanceResult};
use crate::models::SellerPaysOverride;

const PENDING: &str = "PENDING";
const APPROVED: &str = "APPROVED";
const REJECTED: &str = "REJECTED";

const COLUMNS: &str = "id, site_id, unit_id, seller_person_id, buyer_person_id, transfer_date, \
reason, requested_by, status, decided_by, decided_at, decision_note, created_at";

fn db_unavailable<E: std::fmt::Display>(error: E) -> FinanceError {
    FinanceError::Unavailable(format!("Database operation failed: {}", error))
}

fn from_row(row: &tokio_postgres::Row) -> SellerPaysOverride {
    SellerPaysOverride {
        id: row.get(0),
        site_id: row.get::<_, i64>(1).to_string(),
        unit_id: row.get::<_, i64>(2).to_string(),
        seller_person_id: row.get(3),
        buyer_person_id: row.get(4),
        transfer_date: row.get(5),
        reason: row.get(6),
        requested_by: row.get(7),
        status: row.get(8),
        decided_by: row.get(9),
        decided_at: row.get::<_, Option<DateTime<Utc>>>(10),
        decision_note: row.get(11),
        created_at: row.get(12),
    }
}

pub async fn latest_override_for_unit(
    pool: &Pool,
    site: i64,
    unit: i64,
) -> FinanceResult<Option<SellerPaysOverride>> {
    let mut client = pool.get().await.map_err(db_unavailable)?;
    let tx = client.transaction().await.map_err(db_unavailable)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(db_unavailable)?;
    let row = tx
        .query_opt(
            &format!(
                "SELECT {COLUMNS} FROM seller_pays_overrides
                  WHERE site_id = $1 AND unit_id = $2 ORDER BY id DESC LIMIT 1"
            ),
            &[&site, &unit],
        )
        .await
        .map_err(db_unavailable)?;
    tx.commit().await.map_err(db_unavailable)?;
    Ok(row.map(|r| from_row(&r)))
}

pub async fn discard_pending_override(pool: &Pool, site: i64, id: i64) -> FinanceResult<()> {
    let mut client = pool.get().await.map_err(db_unavailable)?;
    let tx = client.transaction().await.map_err(db_unavailable)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(db_unavailable)?;
    tx.execute(
        "DELETE FROM seller_pays_overrides
          WHERE id = $1 AND site_id = $2 AND status = 'PENDING'",
        &[&id, &site],
    )
    .await
    .map_err(db_unavailable)?;
    tx.commit().await.map_err(db_unavailable)?;
    Ok(())
}

#[allow(clippy::too_many_arguments)]
pub async fn create_override(
    pool: &Pool,
    site: i64,
    unit: i64,
    explicit_seller: Option<i64>,
    buyer_person_id: i64,
    transfer_date: NaiveDate,
    reason: &str,
    actor: &str,
) -> FinanceResult<SellerPaysOverride> {
    let mut client = pool.get().await.map_err(db_unavailable)?;
    let tx = client.transaction().await.map_err(db_unavailable)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(db_unavailable)?;
    let owner: Option<Option<i64>> = tx
        .query_opt(
            "SELECT owner_person_id FROM units WHERE id = $1 AND site_id = $2",
            &[&unit, &site],
        )
        .await
        .map_err(db_unavailable)?
        .map(|r| r.get(0));
    let owner = owner.ok_or_else(|| not_found("Unit not found in this site"))?;
    let seller = explicit_seller
        .or(owner)
        .ok_or_else(|| conflict("The unit has no owner on record to act as the seller"))?;
    if seller == buyer_person_id {
        return Err(invalid("The seller and the buyer must be different people"));
    }
    let buyer_exists: bool = tx
        .query_one(
            "SELECT EXISTS(SELECT 1 FROM persons WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL)",
            &[&buyer_person_id, &site],
        )
        .await
        .map_err(db_unavailable)?
        .get(0);
    if !buyer_exists {
        return Err(not_found("Buyer not found in this site"));
    }
    let pending: bool = tx
        .query_one(
            "SELECT EXISTS(SELECT 1 FROM seller_pays_overrides
                            WHERE unit_id = $1 AND buyer_person_id = $2 AND status = 'PENDING')",
            &[&unit, &buyer_person_id],
        )
        .await
        .map_err(db_unavailable)?
        .get(0);
    if pending {
        return Err(conflict(
            "A seller-pays override for this sale is already waiting for approval",
        ));
    }
    let row = tx
        .query_one(
            &format!(
                "INSERT INTO seller_pays_overrides
                     (site_id, unit_id, seller_person_id, buyer_person_id, transfer_date,
                      reason, requested_by)
                 VALUES ($1, $2, $3, $4, $5, $6, $7)
                 RETURNING {COLUMNS}"
            ),
            &[
                &site,
                &unit,
                &seller,
                &buyer_person_id,
                &transfer_date,
                &reason,
                &actor,
            ],
        )
        .await
        .map_err(db_unavailable)?;
    tx.commit().await.map_err(db_unavailable)?;
    Ok(from_row(&row))
}

pub async fn list_overrides(pool: &Pool, site: i64) -> FinanceResult<Vec<SellerPaysOverride>> {
    let mut client = pool.get().await.map_err(db_unavailable)?;
    let tx = client.transaction().await.map_err(db_unavailable)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(db_unavailable)?;
    let rows = tx
        .query(
            &format!(
                "SELECT {COLUMNS} FROM seller_pays_overrides WHERE site_id = $1 ORDER BY id DESC"
            ),
            &[&site],
        )
        .await
        .map_err(db_unavailable)?;
    tx.commit().await.map_err(db_unavailable)?;
    Ok(rows.iter().map(from_row).collect())
}

pub async fn decide_override(
    pool: &Pool,
    site: i64,
    override_id: i64,
    approve: bool,
    actor: &str,
    note: Option<&str>,
    is_same_actor: impl Fn(&str, &str) -> bool,
) -> FinanceResult<SellerPaysOverride> {
    let mut client = pool.get().await.map_err(db_unavailable)?;
    let tx = client.transaction().await.map_err(db_unavailable)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(db_unavailable)?;
    let row = tx
        .query_opt(
            &format!(
                "SELECT {COLUMNS} FROM seller_pays_overrides
                  WHERE site_id = $1 AND id = $2 FOR UPDATE"
            ),
            &[&site, &override_id],
        )
        .await
        .map_err(db_unavailable)?
        .ok_or_else(|| not_found(format!("Seller-pays override {override_id} not found")))?;
    let current = from_row(&row);
    if current.status != PENDING {
        return Err(conflict(format!(
            "Seller-pays override {} is already {}",
            current.id, current.status
        )));
    }
    if is_same_actor(&current.requested_by, actor) {
        return Err(FinanceError::Forbidden(
            "The approver must be a different person from the requester (four-eyes)".into(),
        ));
    }
    let status = if approve { APPROVED } else { REJECTED };
    let decided_at = Utc::now();
    let updated = tx
        .query_one(
            &format!(
                "UPDATE seller_pays_overrides
                    SET status = $3, decided_by = $4, decided_at = $5, decision_note = $6
                  WHERE site_id = $1 AND id = $2
                  RETURNING {COLUMNS}"
            ),
            &[&site, &override_id, &status, &actor, &decided_at, &note],
        )
        .await
        .map_err(db_unavailable)?;
    tx.commit().await.map_err(db_unavailable)?;
    Ok(from_row(&updated))
}

/// The seller who pays the capital installments of `unit` accruing now, if an approved
/// override names the owner on record as the buyer. `None` is the default: the owner on record.
pub async fn approved_seller_for_unit<C: GenericClient>(
    client: &C,
    unit: i64,
) -> Result<Option<i64>, tokio_postgres::Error> {
    let row = client
        .query_opt(
            "SELECT o.seller_person_id
               FROM seller_pays_overrides o
               JOIN units u ON u.id = o.unit_id AND u.owner_person_id = o.buyer_person_id
              WHERE o.unit_id = $1 AND o.status = 'APPROVED'
              ORDER BY o.id DESC LIMIT 1",
            &[&unit],
        )
        .await?;
    Ok(row.map(|r| r.get(0)))
}
