//! PostgreSQL-backed bank-account persistence tests.

use sitepulse_backend::services::SiteBankAccountService;
use sitepulse_backend::state::AppState;

// covers: SC-07-06-05
#[tokio::test]
#[ignore = "needs PostgreSQL; run by the rust-db-test gate"]
async fn when_database_backed_state_reloads_then_active_bank_account_reads_from_postgres() {
    let database = crate::test_db::create("bank_account_store").await;
    let state = AppState::with_pool(Some(database.pool.clone()));
    state
        .reload_from_db()
        .await
        .expect("load database snapshot");

    assert!(state.inner.read().await.site_bank_accounts.is_empty());

    let account = SiteBankAccountService::new(state.clone())
        .get_active_account("1")
        .await
        .expect("read active account from PostgreSQL")
        .expect("seeded site has an active bank account");

    assert_eq!(account.site_id, "1");
    assert!(account.is_active);
    assert_eq!(account.iban, "TR620020500009863791600001");
    assert!(state.inner.read().await.site_bank_accounts.is_empty());

    database.drop_db().await;
}
