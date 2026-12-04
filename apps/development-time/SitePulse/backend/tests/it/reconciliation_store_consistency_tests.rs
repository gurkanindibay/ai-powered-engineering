//! Multi-instance consistency checks for PostgreSQL-backed reconciliation reads.

use chrono::NaiveDate;
use rust_decimal::Decimal;
use sitepulse_backend::models::{BankTransactionItem, ReconciliationMatch, ReconciliationStatus};
use sitepulse_backend::services::reconciliation_service::ReconciliationService;
use sitepulse_backend::services::reconciliation_store::{
    reconciliation_store, ReconciliationStore,
};
use sitepulse_backend::state::AppState;

// covers: SC-07-02-06
#[tokio::test]
#[ignore = "needs PostgreSQL; run by the rust-db-test gate"]
async fn when_instance_a_writes_a_match_then_instance_b_reads_it_without_reload() {
    let database = crate::test_db::create("reconciliation_consistency").await;
    let state_a = AppState::with_pool(Some(database.pool.clone()));
    let state_b = AppState::with_pool(Some(database.pool.clone()));
    let suffix = uuid::Uuid::new_v4().simple().to_string();
    let match_id = format!("MATCH-{suffix}");
    let item = ReconciliationMatch {
        match_id: match_id.clone(),
        site_id: "1".to_string(),
        transaction: BankTransactionItem {
            transaction_id: format!("TXN-{suffix}"),
            date: NaiveDate::from_ymd_opt(2026, 12, 1).expect("valid fixture date"),
            amount: Decimal::new(12_500, 2),
            currency: "TRY".to_string(),
            description: "Inter-instance consistency fixture".to_string(),
            sender_name: Some("Test Sender".to_string()),
            sender_iban: None,
            reference_no: None,
        },
        matched_unit_id: None,
        matched_block: None,
        matched_unit_number: None,
        matched_resident_name: None,
        confidence_score: 0,
        matched_due_id: None,
        outstanding_balance: None,
        amount_matches_balance: false,
        status: ReconciliationStatus::PendingApproval,
        status_code: ReconciliationStatus::PendingApproval.as_str().to_string(),
        notes: None,
        assigned_unit_id: None,
        assigned_debtor_role: None,
    };

    ReconciliationService::save_match_for_site(
        state_a.db_pool().expect("instance A has PostgreSQL"),
        &item,
        "1",
        None,
    )
    .await
    .expect("instance A writes reconciliation match");

    let queue = reconciliation_store(&state_b)
        .get_queue(Some("1"))
        .await
        .expect("instance B reads PostgreSQL-backed reconciliation queue");
    assert!(queue.iter().any(|entry| entry.match_id == match_id));

    database.drop_db().await;
}
