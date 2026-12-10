//! PostgreSQL coverage for the fiscal year start-month guard (FY-7).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_fiscal_year_settings_tests::/)' --run-ignored ignored-only`.

use chrono::NaiveDate;
use sitepulse_backend::{
    db::fiscal_year_repository::FiscalYearRepository, models::FiscalYearSettings,
};
use sitepulse_domain::domain::FinanceError;

// covers: SC-07-12-49
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn billing_periods_without_a_fiscal_year_row_still_block_a_midyear_change() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("fiscal_settings").await;
    let client = owner.get().await.expect("test connection");
    let row = client
        .query_one(
            "SELECT id, fiscal_year_start_month FROM sites WHERE deleted_at IS NULL ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded site");
    let (site_id, current_month): (i64, i16) = (row.get(0), row.get(1));
    client
        .execute("DELETE FROM fiscal_years WHERE site_id = $1", &[&site_id])
        .await
        .expect("leave the site without a fiscal year row");
    client
        .execute(
            "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
             VALUES ($1, $2, $3, DATE '2026-09-25', 'OPEN')
             ON CONFLICT (site_id, period_key) WHERE period_key IS NOT NULL DO NOTHING",
            &[&site_id, &"2026-09", &"2026-09"],
        )
        .await
        .expect("give the site billing activity");

    let refused = FiscalYearRepository::for_pool(Some(&pool))
        .save_settings(
            &site_id.to_string(),
            FiscalYearSettings {
                start_month: if current_month == 4 { 5 } else { 4 },
                effective_on: None,
            },
            NaiveDate::from_ymd_opt(2026, 10, 15).expect("valid date"),
        )
        .await
        .expect_err("billing activity keeps the change at a boundary");

    assert!(
        matches!(&refused, FinanceError::Conflict(message) if message.contains("only at a fiscal year boundary")),
        "{refused:?}"
    );
    let stored: i16 = client
        .query_one(
            "SELECT fiscal_year_start_month FROM sites WHERE id = $1",
            &[&site_id],
        )
        .await
        .expect("read the start month")
        .get(0);
    assert_eq!(stored, current_month);

    drop(client);
    drop(pool);
    drop(owner);
    admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop test database");
}
