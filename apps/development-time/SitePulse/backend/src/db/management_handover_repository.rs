//! Persistence of management handovers and their acknowledgements (#1010).

use chrono::{DateTime, Utc};
use deadpool_postgres::{Pool, Transaction};
use tokio_postgres::types::Json;

use crate::db::{require_id, tx_bind_platform, tx_bind_tenant, DbResult};
use crate::models::{
    HandoverKind, HandoverParty, HandoverSide, HandoverSnapshot, ManagementHandover,
};

const COLUMNS: &str = "id, site_id::text, kind, fiscal_year, handover_date, decision_number, \
                       snapshot, recorded_by, recorded_at";

const PARTY_COLUMNS: &str = "handover_id, user_id::text, side, acknowledged_at";

fn handover(row: &tokio_postgres::Row) -> DbResult<ManagementHandover> {
    let kind: String = row.get(2);
    let Json(snapshot): Json<HandoverSnapshot> = row.get(6);
    Ok(ManagementHandover {
        id: row.get(0),
        site_id: row.get(1),
        kind: HandoverKind::parse(&kind).ok_or_else(|| format!("Unknown handover kind: {kind}"))?,
        fiscal_year: row.get(3),
        handover_date: row.get(4),
        decision_number: row.get(5),
        snapshot,
        parties: Vec::new(),
        recorded_by: row.get(7),
        recorded_at: row.get(8),
    })
}

fn party(row: &tokio_postgres::Row) -> DbResult<(i64, HandoverParty)> {
    let side: String = row.get(2);
    Ok((
        row.get(0),
        HandoverParty {
            user_id: row.get(1),
            full_name: String::new(),
            side: HandoverSide::parse(&side)
                .ok_or_else(|| format!("Unknown handover side: {side}"))?,
            acknowledged_at: row.get(3),
        },
    ))
}

/// Stores a handover and the people who must acknowledge it inside an existing
/// tenant-bound transaction, so it commits with the election that caused it.
/// Returns the stored id.
pub(crate) async fn insert_in_tx(
    tx: &Transaction<'_>,
    site: i64,
    record: &ManagementHandover,
) -> DbResult<i64> {
    let snapshot = Json(serde_json::to_value(&record.snapshot).map_err(|e| e.to_string())?);
    let id: i64 = tx
        .query_one(
            "INSERT INTO management_handovers
             (site_id, kind, fiscal_year, handover_date, decision_number, snapshot, recorded_by, recorded_at)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id",
            &[
                &site,
                &record.kind.as_str(),
                &record.fiscal_year,
                &record.handover_date,
                &record.decision_number,
                &snapshot,
                &record.recorded_by,
                &record.recorded_at,
            ],
        )
        .await?
        .get(0);
    for party in &record.parties {
        let user = require_id("user", &party.user_id)?;
        tx.execute(
            "INSERT INTO management_handover_parties (site_id, handover_id, user_id, side)
             VALUES ($1,$2,$3,$4)",
            &[&site, &id, &user, &party.side.as_str()],
        )
        .await?;
    }
    Ok(id)
}

/// Every handover of the site, newest first, with its parties.
pub async fn site_handovers(pool: &Pool, site: i64) -> DbResult<Vec<ManagementHandover>> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let rows = tx
        .query(
            &format!(
                "SELECT {COLUMNS} FROM management_handovers WHERE site_id = $1
                 ORDER BY handover_date DESC, id DESC"
            ),
            &[&site],
        )
        .await?;
    let mut handovers = rows.iter().map(handover).collect::<DbResult<Vec<_>>>()?;
    let parties = tx
        .query(
            &format!(
                "SELECT {PARTY_COLUMNS} FROM management_handover_parties WHERE site_id = $1
                 ORDER BY id"
            ),
            &[&site],
        )
        .await?;
    tx.commit().await?;
    for row in &parties {
        let (handover_id, party) = party(row)?;
        if let Some(owner) = handovers.iter_mut().find(|h| h.id == handover_id) {
            owner.parties.push(party);
        }
    }
    Ok(handovers)
}

/// Marks every row of `user` on the handover acknowledged at `at`. Returns the
/// rows that were open: zero when the person is not on it, or already done.
pub async fn acknowledge(
    pool: &Pool,
    site: i64,
    handover_id: i64,
    user: i64,
    at: DateTime<Utc>,
) -> DbResult<u64> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let updated = tx
        .execute(
            "UPDATE management_handover_parties SET acknowledged_at = $4
             WHERE site_id = $1 AND handover_id = $2 AND user_id = $3 AND acknowledged_at IS NULL",
            &[&site, &handover_id, &user, &at],
        )
        .await?;
    tx.commit().await?;
    Ok(updated)
}

/// The sites where `user` still has to acknowledge a handover as the outgoing
/// manager. The incoming manager is in office already.
pub async fn pending_sites(pool: &Pool, user: i64) -> DbResult<Vec<String>> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    // tenant-guard: platform — one account's duties span sites.
    tx_bind_platform(&tx).await?;
    let rows = tx
        .query(
            // person-scope: identity — the authenticated user's own open duties
            "SELECT DISTINCT site_id::text FROM management_handover_parties
             WHERE user_id = $1 AND side = 'OUTGOING' AND acknowledged_at IS NULL",
            &[&user],
        )
        .await?;
    tx.commit().await?;
    Ok(rows.iter().map(|row| row.get(0)).collect())
}
