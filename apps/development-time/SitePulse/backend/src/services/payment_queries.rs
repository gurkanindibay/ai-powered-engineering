//! Application service queries and persistence wrappers for payment handlers.

use deadpool_postgres::Pool;

use crate::db::{self, DbResult};
use crate::models::{HomeownerPaymentRecord, PaymentReceipt, ReconciliationMatch};

pub async fn save_reconciliation_match(pool: &Pool, item: &ReconciliationMatch) -> DbResult<()> {
    db::save_reconciliation_match(pool, item).await
}

pub async fn fetch_homeowner_payment_records(
    pool: &Pool,
    site_id: Option<&str>,
) -> DbResult<Vec<HomeownerPaymentRecord>> {
    db::fetch_homeowner_payment_records_from_db(pool, site_id).await
}

pub async fn fetch_site_payments(
    pool: &Pool,
    site_id: Option<&str>,
) -> DbResult<serde_json::Value> {
    db::payment_repository::fetch_site_payments_from_db(pool, site_id).await
}

pub async fn find_public_receipt(pool: &Pool, number: &str) -> DbResult<Option<PaymentReceipt>> {
    db::find_payment_receipt(pool, 0, number).await
}
