//! Database boot-snapshot loader and provisioned-site batch persistence.

use deadpool_postgres::Pool;
use tracing::info;

use super::base::DbResult;
use super::dues_repository::*;
use super::site_repository::*;
use super::sync_loaders_core::load_core_tables;
use super::sync_loaders_ledger::load_ledger_tables;
pub use super::sync_snapshot::DbLoadedSnapshot;
use super::unit_repository::*;
use super::user_repository::*;
use crate::models::*;

pub async fn load_snapshot_from_db(pool: &Pool) -> DbResult<DbLoadedSnapshot> {
    // tenant-guard: platform — startup load of all sites and tenant tables.
    let mut conn = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_read(&mut conn).await?;
    let mut snapshot = DbLoadedSnapshot::default();
    load_core_tables(&tx, &mut snapshot).await?;
    load_ledger_tables(&tx, &mut snapshot).await?;
    tx.commit().await?;
    Ok(snapshot)
}

/// The rows one `provision-site-units` call created or changed, all of a single
/// site. Replaces the former `sync_all_in_memory_to_db`, which re-upserted every
/// tenant's sites, users, units, dues and advance balances from memory (and so
/// could overwrite committed payments of other tenants with stale values).
pub struct ProvisionedSiteBatch {
    pub site: Option<Site>,
    pub users: Vec<User>,
    pub units: Vec<IndependentUnit>,
    pub new_dues: Vec<DuesLiability>,
    pub sender_ibans: Vec<(String, String, Option<String>, Option<String>)>,
    pub payer_names: Vec<(String, Vec<String>)>,
}

/// Persists one provisioned site's rows. Stops at the first error.
pub async fn persist_provisioned_site(
    pool: &Pool,
    batch: &ProvisionedSiteBatch,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    if let Some(site) = &batch.site {
        save_site(pool, site).await.map_err(|e| e.to_string())?;
    }
    for user in &batch.users {
        save_user(pool, user).await.map_err(|e| e.to_string())?;
    }
    for unit in &batch.units {
        save_unit(pool, unit).await.map_err(|e| e.to_string())?;
    }
    for due in &batch.new_dues {
        save_due_liability(pool, due)
            .await
            .map_err(|e| e.to_string())?;
    }
    for (iban, unit_id, label, bank) in &batch.sender_ibans {
        save_remembered_sender_iban(pool, iban, unit_id, label.as_deref(), bank.as_deref())
            .await
            .map_err(|e| e.to_string())?;
    }
    for (unit_id, names) in &batch.payer_names {
        save_unit_payer_names(pool, unit_id, names)
            .await
            .map_err(|e| e.to_string())?;
    }
    info!(
        "Persisted provisioned site: {} users, {} units, {} dues",
        batch.users.len(),
        batch.units.len(),
        batch.new_dues.len()
    );
    Ok(())
}
