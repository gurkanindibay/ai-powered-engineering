//! PostgreSQL coverage for the debt quote shown before matching a transfer (#1518).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_debt_quote_tests::/)' --run-ignored ignored-only`.

use rust_decimal::Decimal;
use sitepulse_backend::{
    models::{DebtorType, PaymentChannel, RecordManualPaymentRequest},
    services::PaymentTrackingService,
    state::AppState,
};

// covers: SC-09-10-05
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn the_quote_matches_the_posting_when_the_memory_mirror_is_stale() {
    let db = crate::test_db::create("debt_quote").await;
    let client = db.owner.get().await.expect("owner connection");
    let row = client
        .query_one("SELECT id, site_id FROM units ORDER BY id LIMIT 1", &[])
        .await
        .expect("seeded unit");
    let (unit_id, site_id): (i64, i64) = (row.get(0), row.get(1));
    let due_id: i64 = client
        .query_one(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, expense_type, principal_amount, due_date, status)
             VALUES ($1, 'Debt quote test', 'OWNER', 'OPERATIONAL_DUES', 1000, CURRENT_DATE - 40,
                     'PENDING')
             RETURNING id",
            &[&unit_id],
        )
        .await
        .expect("seed an overdue charge")
        .get(0);
    let person: Option<i64> = client
        .query_one(
            "SELECT liable_person_id FROM dues_liabilities WHERE id = $1",
            &[&due_id],
        )
        .await
        .expect("read the debtor")
        .get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load seeded data");
    // Written after the reload: the mirror still holds the old principal.
    client
        .execute(
            "UPDATE dues_liabilities SET principal_amount = principal_amount + 250 WHERE id = $1",
            &[&due_id],
        )
        .await
        .expect("raise the charge in the database only");
    let debtor_type = DebtorType::Owner;
    let service = PaymentTrackingService::new(state.clone());

    let quote = service
        .debt_quote(&site_id.to_string(), crate::support::site_today())
        .await
        .expect("quote the debt");
    let quoted = quote
        .items
        .iter()
        .find(|item| item.unit_id == unit_id.to_string() && item.debtor_type == debtor_type)
        .expect("the unit's debt is quoted");
    let (principal, delay_fee, total): (Decimal, Decimal, Decimal) =
        (quoted.principal, quoted.delay_fee, quoted.total);

    let receipt = service
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(site_id.to_string()),
            unit_id: unit_id.to_string(),
            amount: total,
            payer_name: "Quote Payer".to_string(),
            payer_role: debtor_type,
            payer_person_id: person,
            payment_channel: PaymentChannel::Cash,
            ..Default::default()
        })
        .await
        .expect("post the quoted amount");

    assert_eq!(receipt.allocated_principal, principal);
    assert_eq!(receipt.allocated_penalty, delay_fee);
    assert_eq!(receipt.allocated_advance, Decimal::ZERO);

    drop(client);
    drop(state);
    db.drop_db().await;
}
