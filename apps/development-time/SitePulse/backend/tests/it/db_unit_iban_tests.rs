//! A flat without a stored IBAN must read as having none (#2082).

use sitepulse_backend::state::AppState;

// covers: SC-07-01-92
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_unit_without_a_stored_iban_gets_none_on_load() {
    let db = crate::test_db::create("unit_iban").await;
    let unit: i64 = db
        .owner
        .get()
        .await
        .expect("test connection")
        .query_one(
            "UPDATE units SET virtual_iban = NULL
              WHERE id = (SELECT MIN(id) FROM units WHERE deleted_at IS NULL)
              RETURNING id",
            &[],
        )
        .await
        .expect("clear one stored IBAN")
        .get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load the units");

    let inner = state.inner.read().await;
    let loaded = inner
        .units
        .iter()
        .find(|u| u.id == unit.to_string())
        .expect("the unit is loaded");
    assert_eq!(loaded.virtual_iban, None);
    drop(inner);
    drop(db.pool);
    let client = db.admin.get().await.expect("admin connection");
    client
        .batch_execute(&format!("DROP DATABASE IF EXISTS {} WITH (FORCE)", db.name))
        .await
        .expect("drop the test database");
}
