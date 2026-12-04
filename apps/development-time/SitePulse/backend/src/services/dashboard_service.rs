//! Application queries used by resident and manager dashboard handlers.

use deadpool_postgres::Pool;

use crate::models::{CapitalDuesSummaryDto, IndependentUnit};

pub async fn find_unit_by_id(pool: &Pool, unit_id: &str) -> Option<IndependentUnit> {
    crate::db::system_repository::find_unit_by_id_for_dashboard(pool, unit_id).await
}

pub async fn fetch_unit_capital_dues(
    pool: &Pool,
    site_id: &str,
    unit_id: &str,
) -> crate::db::DbResult<Vec<CapitalDuesSummaryDto>> {
    crate::db::fetch_unit_capital_dues_from_db(pool, site_id, unit_id).await
}
