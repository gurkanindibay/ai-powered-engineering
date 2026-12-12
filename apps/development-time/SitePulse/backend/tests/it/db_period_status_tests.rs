//! PostgreSQL refuses a billing period status the application does not know.

// covers: SC-07-12-09
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn an_unknown_billing_period_status_is_rejected() {
    let db = crate::test_db::create("period_status").await;
    let client = db.owner.get().await.expect("test connection");
    let insert = |status: &'static str, month: &'static str| {
        let client = &client;
        async move {
            client
                .execute(
                    "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
                     SELECT id, $1::text, $1::text, $1::text::date + 14, $2::text
                     FROM sites WHERE slug = 'begonya-sitesi'",
                    &[&month, &status],
                )
                .await
        }
    };

    assert_eq!(insert("CLOSED", "2000-01-01").await.expect("known"), 1);
    let refused = insert("PAID", "2000-02-01").await.expect_err("unknown");
    assert_eq!(
        refused.code(),
        Some(&tokio_postgres::error::SqlState::CHECK_VIOLATION)
    );
}
