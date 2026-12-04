//! Application service wrappers for platform system health, resets, purges, and provisioning.

use chrono::NaiveDate;
use deadpool_postgres::Pool;

pub use crate::db::system_repository::ProvisionedSiteRow;
use crate::db::{self, DbResult, ProvisionedSiteBatch, RuntimeRoleStatus, UnitSummaryDto};

pub async fn tenant_rls_readiness(
    pool: Option<&Pool>,
) -> DbResult<Option<(bool, RuntimeRoleStatus)>> {
    db::tenant_rls_readiness(pool).await
}

pub async fn reset_db_to_seed_data(pool: &Pool) -> DbResult<()> {
    db::reset_db_to_seed_data(pool).await
}

pub async fn seed_test_data(pool: &Pool) -> DbResult<()> {
    db::seed_test_data(pool).await
}

pub async fn wipe_all_db_data(pool: &Pool) -> DbResult<()> {
    db::wipe_all_db_data(pool).await
}

pub async fn recreate_db_schema_and_seed(pool: &Pool) -> DbResult<()> {
    db::recreate_db_schema_and_seed(pool).await
}

pub async fn ensure_bootstrap_admin(pool: &Pool) -> DbResult<()> {
    db::ensure_bootstrap_admin(pool).await
}

pub async fn purge_site_rows(pool: &Pool, site_id: i64) -> DbResult<()> {
    db::system_repository::purge_site_rows(pool, site_id).await
}

pub async fn find_site_by_id_for_provision(
    pool: &Pool,
    site_id: i64,
) -> DbResult<Option<ProvisionedSiteRow>> {
    db::system_repository::find_site_by_id_for_provision(pool, site_id).await
}

pub async fn find_or_create_site_for_provision(
    pool: &Pool,
    site_name: &str,
    slug: &str,
    license_end: NaiveDate,
) -> DbResult<(Option<ProvisionedSiteRow>, i64)> {
    db::system_repository::find_or_create_site_for_provision(pool, site_name, slug, license_end)
        .await
}

pub async fn persist_provisioned_site(pool: &Pool, batch: &ProvisionedSiteBatch) -> DbResult<()> {
    db::persist_provisioned_site(pool, batch).await
}

pub async fn fetch_units_summary(pool: &Pool) -> DbResult<Vec<UnitSummaryDto>> {
    db::unit_repository::fetch_units_summary_from_db(pool).await
}
