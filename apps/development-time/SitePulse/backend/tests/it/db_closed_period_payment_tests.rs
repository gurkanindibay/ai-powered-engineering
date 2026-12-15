//! PostgreSQL coverage for the closed-month payment guard (RC-1 / CL-1).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_closed_period_payment_tests::/)' --run-ignored ignored-only`.

use chrono::{Duration, NaiveTime};
use deadpool_postgres::Pool;
use rust_decimal::Decimal;
use sitepulse_backend::{
    models::{DebtorType, PaymentChannel, RecordManualPaymentRequest},
    services::PaymentTrackingService,
    state::AppState,
};

async fn receipt_count(pool: &Pool) -> i64 {
    pool.get()
        .await
        .expect("test connection")
        .query_one("SELECT COUNT(*) FROM payment_receipts", &[])
        .await
        .expect("count receipts")
        .get(0)
}

// covers: SC-07-12-95
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn a_close_committed_after_the_memory_check_still_refuses_the_backdated_payment() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("closed_payment").await;
    let state = AppState::with_pool(Some(pool.clone()));
    state.reload_from_db().await.expect("load seeded data");
    let client = owner.get().await.expect("test connection");
    let row = client
        .query_one("SELECT id, site_id FROM units ORDER BY id LIMIT 1", &[])
        .await
        .expect("seeded unit");
    let (unit_id, site_id): (i64, i64) = (row.get(0), row.get(1));
    // Inside the 90-day back-dating limit.
    let paid_on = crate::support::site_today() - Duration::days(45);
    let period_key = paid_on.format("%Y-%m").to_string();
    // Written after the reload: memory has not seen this month being closed.
    client
        .execute(
            "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
             VALUES ($1, $2, $3, $4, 'CLOSED')
             ON CONFLICT (site_id, period_key) WHERE period_key IS NOT NULL
             DO UPDATE SET status = 'CLOSED'",
            &[&site_id, &period_key, &period_key, &paid_on],
        )
        .await
        .expect("close the month in the database only");
    let request = RecordManualPaymentRequest {
        site_id: Some(site_id.to_string()),
        unit_id: unit_id.to_string(),
        amount: Decimal::new(10000, 2),
        payer_name: "Closed Month Payer".to_string(),
        payer_role: DebtorType::Owner,
        payment_channel: PaymentChannel::Cash,
        payment_date: Some(paid_on.and_time(NaiveTime::MIN).and_utc() + Duration::hours(9)),
        ..Default::default()
    };
    let service = PaymentTrackingService::new(state.clone());
    let before = receipt_count(&owner).await;

    let refused = service
        .record_and_allocate_payment(request.clone())
        .await
        .expect_err("a month closed in the database refuses the payment");

    assert!(refused.to_string().contains("RC-1 (CL-1)"), "{refused}");
    assert_eq!(receipt_count(&owner).await, before);

    // The same payment is accepted while the month is open.
    client
        .execute(
            "UPDATE dues_periods SET status = 'OPEN' WHERE site_id = $1 AND period_key = $2",
            &[&site_id, &period_key],
        )
        .await
        .expect("reopen the month");
    service
        .record_and_allocate_payment(request)
        .await
        .expect("an open month accepts the payment");
    assert_eq!(receipt_count(&owner).await, before + 1);

    drop(client);
    drop(state);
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

#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn payment_stream_reads_receipt_allocation_periods_in_order() {
    let db = crate::test_db::create("stream_periods").await;
    let client = db.owner.get().await.expect("owner connection");
    let row = client
        .query_one("SELECT id, site_id FROM units ORDER BY id LIMIT 1", &[])
        .await
        .expect("seeded unit");
    let (unit_id, site_id): (i64, i64) = (row.get(0), row.get(1));
    let receipt_id: i64 = client.query_one(
        "INSERT INTO payment_receipts (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role, total_amount, payment_channel, allocated_principal, allocation_breakdown, verification_hash) VALUES ($1, $2, 'TAH-TEST-PERIODS', 999999, 'Test Payer', 'OWNER', 100, 'MANUAL_CASH', 100, '[{\"period\":\"Eylül 2026\"},{\"period\":\"Ekim 2026\"},{\"period\":\"Eylül 2026\"}]'::jsonb, 'test') RETURNING id",
        &[&site_id, &unit_id],
    ).await.expect("insert receipt").get(0);
    let entry_id: i64 = client.query_one(
        "INSERT INTO payment_entries (site_id, unit_id, payer_name, payer_role, receipt_id, amount, payment_channel, settlement_status) VALUES ($1, $2, 'Test Payer', 'OWNER', $3, 100, 'MANUAL_CASH', 'SETTLED') RETURNING id",
        &[&site_id, &unit_id, &receipt_id],
    ).await.expect("insert payment").get(0);
    let entries =
        sitepulse_backend::db::fetch_payment_entries_from_db(&db.pool, Some(&site_id.to_string()))
            .await
            .expect("fetch payment stream");
    let entry = entries
        .iter()
        .find(|entry| entry.id == entry_id)
        .expect("inserted payment");
    assert_eq!(entry.settled_periods, ["Eylül 2026", "Ekim 2026"]);
    drop(client);
    db.drop_db().await;
}
