//! Persistence of the site mode and its `SITE_MODE_CHANGED` audit event (#1001).

use std::collections::HashMap;

use deadpool_postgres::Pool;

use crate::models::{ModeActor, SiteMode, SiteModeState};

use super::tenant_guard::begin_tenant_tx;

type DbResult<T> = Result<T, Box<dyn std::error::Error + Send + Sync>>;

pub(crate) fn mode_from_db(value: &str) -> SiteMode {
    if value == SiteMode::Standard.as_str() {
        SiteMode::Standard
    } else {
        SiteMode::Simple
    }
}

/// Stores the record and writes the audit event when the stored mode changes.
pub async fn save(
    pool: &Pool,
    site_id: i64,
    record: SiteModeState,
    actor: &ModeActor,
) -> DbResult<()> {
    let mut conn = pool.get().await?;
    let tx = begin_tenant_tx(&mut conn, site_id).await?;
    let row = tx
        .query_one(
            "SELECT site_mode FROM sites WHERE id = $1 AND deleted_at IS NULL FOR UPDATE",
            &[&site_id],
        )
        .await?;
    let previous = mode_from_db(row.get(0));
    tx.execute(
        "UPDATE sites SET site_mode = $2, accountant_present = $3, auto_close_chosen = $4 \
         WHERE id = $1",
        &[
            &site_id,
            &record.mode.as_str(),
            &record.accountant_present,
            &record.auto_close_chosen,
        ],
    )
    .await?;
    if previous != record.mode {
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,$2,$3,$4,$5,'SITE_MODE_CHANGED','site',$6,'SUCCESS',jsonb_build_object('from',$7::text,'to',$8::text))",
            &[
                &actor.request_id,
                &actor.kind,
                &actor.id,
                &actor.role,
                &site_id,
                &site_id.to_string(),
                &previous.as_str(),
                &record.mode.as_str(),
            ],
        )
        .await?;
    }
    tx.commit().await?;
    Ok(())
}

/// The record of every site, for the startup load of the read model.
pub(crate) async fn load_all(
    client: &tokio_postgres::Transaction<'_>,
) -> Result<HashMap<String, SiteModeState>, tokio_postgres::Error> {
    // tenant-guard: platform — startup load of every site.
    let rows = client
        .query(
            "SELECT id, site_mode, accountant_present, auto_close_chosen FROM sites WHERE deleted_at IS NULL",
            &[],
        )
        .await?;
    Ok(rows
        .iter()
        .map(|row| {
            (
                row.get::<_, i64>(0).to_string(),
                SiteModeState {
                    mode: mode_from_db(row.get(1)),
                    accountant_present: row.get(2),
                    auto_close_chosen: row.get(3),
                },
            )
        })
        .collect())
}
