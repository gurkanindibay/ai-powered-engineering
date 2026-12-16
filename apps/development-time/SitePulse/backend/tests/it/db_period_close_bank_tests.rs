//! PostgreSQL coverage for month close check C5 (bank lines).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_period_close_bank_tests::/)' --run-ignored ignored-only`.

use sitepulse_backend::models::CloseCheckStatus;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::state::AppState;

async fn c5_status(state: &AppState, site: i64, period: i64) -> CloseCheckStatus {
    state.reload_from_db().await.expect("load the read model");
    BillingPeriodService::new(state)
        .evaluate_close(&site.to_string(), &period.to_string())
        .await
        .expect("evaluate the month")
        .checks
        .into_iter()
        .find(|check| check.check_id == "C5")
        .expect("C5")
        .status
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-07-12-67
async fn unmatched_bank_lines_block_close_with_or_without_an_active_account() {
    let db = crate::test_db::create("period_close_bank").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    let period: i64 = client
        .query_one(
            "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
             VALUES ($1, '2000-01', '2000-01', '2000-01-15', 'OPEN') RETURNING id",
            &[&site],
        )
        .await
        .expect("open period")
        .get(0);
    client
        .execute(
            "UPDATE site_bank_accounts SET is_active = FALSE WHERE site_id = $1",
            &[&site],
        )
        .await
        .expect("deactivate bank accounts");
    client
        .execute(
            "INSERT INTO reconciliation_queue
                 (match_id, transaction_id, txn_date, amount, description, status, site_id)
             VALUES ('m-c5', 't-c5', '2000-01-10', 100.00, 'unknown sender', 'UNMATCHED', $1)",
            &[&site],
        )
        .await
        .expect("unmatched bank line");

    let state = AppState::with_pool(Some(db.pool.clone()));
    assert_eq!(
        c5_status(&state, site, period).await,
        CloseCheckStatus::Blocked
    );

    client
        .execute(
            "INSERT INTO site_bank_accounts
                 (site_id, bank_code, bank_name, iban, account_holder, statement_format)
             VALUES ($1, 'ZIRAAT', 'Ziraat Bankasi', 'TR330006100519786457841326',
                     'Begonya Sitesi', 'EXCEL')",
            &[&site],
        )
        .await
        .expect("active bank account");
    assert_eq!(
        c5_status(&state, site, period).await,
        CloseCheckStatus::Blocked
    );

    drop(client);
    drop(state);
    db.drop_db().await;
}
