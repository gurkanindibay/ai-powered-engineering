//! PostgreSQL-backed remembered sender IBAN persistence tests.

use sitepulse_backend::services::reconciliation_store::{
    reconciliation_store, ReconciliationStore,
};
use sitepulse_backend::state::AppState;

// covers: SC-07-03-07
#[tokio::test]
#[ignore = "needs PostgreSQL; run by the rust-db-test gate"]
async fn when_database_backed_state_reloads_then_remembered_sender_iban_is_read_from_postgres() {
    let database = crate::test_db::create("remembered_sender_store").await;
    let sender_iban = format!("TR{:024}", 987_654_321_u64);
    sitepulse_backend::db::save_remembered_sender_iban(
        &database.pool,
        &sender_iban,
        "1",
        Some("Payroll"),
        Some("Example Bank"),
    )
    .await
    .expect("seed remembered sender IBAN");

    let state = AppState::with_pool(Some(database.pool.clone()));
    state
        .reload_from_db()
        .await
        .expect("load database snapshot");
    assert!(state.inner.read().await.remembered_sender_ibans.is_empty());
    assert!(state.inner.read().await.sender_iban_metadata.is_empty());

    let store = reconciliation_store(&state);
    assert_eq!(
        store
            .get_sender_iban_mapping(&sender_iban)
            .await
            .expect("query remembered sender from PostgreSQL"),
        Some(("1".to_string(), "1".to_string()))
    );
    let rows = store
        .list_sender_ibans("1", "1")
        .await
        .expect("list remembered senders from PostgreSQL");
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].sender_iban, sender_iban);
    assert_eq!(rows[0].label.as_deref(), Some("Payroll"));
    assert_eq!(rows[0].bank_name.as_deref(), Some("Example Bank"));
    assert!(state.inner.read().await.remembered_sender_ibans.is_empty());
    assert!(state.inner.read().await.sender_iban_metadata.is_empty());

    database.drop_db().await;
}
