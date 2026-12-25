//! PostgreSQL coverage for the manual payment preview and for the unit label of
//! receipts read back from the database.

use deadpool_postgres::Pool;
use rust_decimal::Decimal;
use sitepulse_backend::{
    authorization::AuthzContext,
    models::{
        DebtorType, PaymentChannel, PaymentDesignation, Permission, RecordManualPaymentRequest,
        ReversePaymentRequest, Role,
    },
    services::{PaymentError, PaymentTrackingService},
    state::AppState,
};

fn manager_authz(site_id: &str) -> AuthzContext {
    let token = sitepulse_backend::auth::issue_token(
        "usr-test-manager",
        "",
        Role::SiteManager,
        site_id,
        None,
    )
    .expect("token");
    let mut claims = sitepulse_backend::auth::verify_token(&token).expect("claims");
    claims.role = Role::SiteManager;
    claims.site_id = site_id.to_string();
    AuthzContext {
        claims,
        permissions: Permission::permissions_for_role(Role::SiteManager),
        request_id: "manual-preview-test".to_string(),
        stepped_up: false,
    }
}

/// Receipts, entries, the sum of the receipt counters and the sum paid on dues.
async fn ledger_footprint(pool: &Pool) -> (i64, i64, i64, Decimal) {
    let row = pool
        .get()
        .await
        .expect("test connection")
        .query_one(
            "SELECT (SELECT COUNT(*) FROM payment_receipts),
                    (SELECT COUNT(*) FROM payment_entries),
                    (SELECT COALESCE(SUM(last_sequence), 0)::bigint FROM receipt_counters),
                    (SELECT COALESCE(SUM(paid_principal), 0) FROM dues_liabilities)",
            &[],
        )
        .await
        .expect("read the ledger footprint");
    (row.get(0), row.get(1), row.get(2), row.get(3))
}

// covers: SC-09-04-10
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn a_preview_consumes_nothing_and_a_stored_receipt_reads_back_with_its_unit_label() {
    let db = crate::test_db::create("manual_preview").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load seeded data");
    let row = db
        .owner
        .get()
        .await
        .expect("test connection")
        .query_one("SELECT id, site_id FROM units ORDER BY id LIMIT 1", &[])
        .await
        .expect("seeded unit");
    let (unit_id, site_id): (i64, i64) = (row.get(0), row.get(1));
    let request = RecordManualPaymentRequest {
        site_id: Some(site_id.to_string()),
        unit_id: unit_id.to_string(),
        amount: Decimal::new(10000, 2),
        payer_name: "Preview Payer".to_string(),
        payer_role: DebtorType::Owner,
        payment_channel: PaymentChannel::Cash,
        ..Default::default()
    };
    let service = PaymentTrackingService::new(state.clone());
    let before = ledger_footprint(&db.owner).await;

    service
        .preview_manual_payment(request.clone())
        .await
        .expect("preview");
    assert_eq!(ledger_footprint(&db.owner).await, before);

    let recorded = service
        .record_and_allocate_payment(request)
        .await
        .expect("record");
    assert!(recorded.unit_label.is_some());

    // A fresh process holds only what the database stores.
    let restarted = AppState::with_pool(Some(db.pool.clone()));
    restarted.reload_from_db().await.expect("reload");
    let service = PaymentTrackingService::new(restarted);
    let read = service
        .get_receipt(&site_id.to_string(), &recorded.receipt_number)
        .await
        .expect("read");
    assert_eq!(read.unit_label, recorded.unit_label);
    let reversed = service
        .reverse_payment(
            ReversePaymentRequest {
                site_id: Some(site_id.to_string()),
                receipt: recorded.receipt_number.clone(),
                reason: "test reversal".to_string(),
            },
            &manager_authz(&site_id.to_string()),
        )
        .await
        .expect("reverse");
    assert_eq!(reversed.reversal_receipt.unit_label, recorded.unit_label);

    drop(service);
    drop(state);
    db.drop_db().await;
}

// covers: SC-09-04-19
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn a_preview_reports_the_amount_above_the_selected_debt_instead_of_refusing() {
    let db = crate::test_db::create("manual_preview_excess").await;
    let client = db.owner.get().await.expect("test connection");
    let unit = client
        .query_one("SELECT id, site_id FROM units ORDER BY id LIMIT 1", &[])
        .await
        .expect("seeded unit");
    let (unit_id, site_id): (i64, i64) = (unit.get(0), unit.get(1));
    let period = "January 2026".to_string();
    // Not yet due, so no late fee changes what is owed.
    let due = client
        .query_one(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, expense_type, principal_amount, due_date)
             VALUES ($1, $2, 'OWNER', 'OPERATIONAL_DUES', 10.00, CURRENT_DATE + 5)
             RETURNING id",
            &[&unit_id, &period],
        )
        .await
        .expect("open due");
    let due_id: i64 = due.get(0);
    let owed = Decimal::new(1000, 2);
    drop(client);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load seeded data");
    let extra = Decimal::new(100_000_000, 2);
    let request = RecordManualPaymentRequest {
        site_id: Some(site_id.to_string()),
        unit_id: unit_id.to_string(),
        amount: owed + extra,
        payer_name: "Preview Payer".to_string(),
        payer_role: DebtorType::Owner,
        payment_channel: PaymentChannel::Cash,
        designation: Some(PaymentDesignation {
            periods: vec![period],
            due_ids: vec![due_id.to_string()],
            exact: true,
            ..Default::default()
        }),
        ..Default::default()
    };
    let service = PaymentTrackingService::new(state.clone());

    let preview = service
        .preview_manual_payment(request.clone())
        .await
        .expect("preview");
    assert!(preview.excess > Decimal::ZERO);
    assert_eq!(preview.advance, Decimal::ZERO);
    let applied: Decimal = preview
        .items
        .iter()
        .map(|item| item.applied_principal + item.applied_penalty)
        .sum();
    assert_eq!(applied + preview.excess, request.amount);
    assert!(matches!(
        service.record_and_allocate_payment(request).await,
        Err(PaymentError::Invalid(_))
    ));

    drop(service);
    drop(state);
    db.drop_db().await;
}
