//! PostgreSQL-backed unit-store consistency tests.

use rust_decimal::Decimal;
use sitepulse_backend::models::CreateHouseTypeRequest;
use sitepulse_backend::services::SiteAdminService;
use sitepulse_backend::state::AppState;

// covers: SC-03-03-02
#[tokio::test]
#[ignore = "needs PostgreSQL; run by the rust-db-test gate"]
async fn when_instance_a_creates_a_tariff_then_instance_b_reads_it_without_reload() {
    let database = crate::test_db::create("unit_store_house_type").await;
    let state_a = AppState::with_pool(Some(database.pool.clone()));
    let state_b = AppState::with_pool(Some(database.pool.clone()));
    state_a.reload_from_db().await.expect("load instance A");
    state_b.reload_from_db().await.expect("load instance B");

    assert!(state_a.inner.read().await.house_types.is_empty());
    assert!(state_b.inner.read().await.house_types.is_empty());

    let site_id = "1";
    let type_name = format!("Store Test {}", uuid::Uuid::new_v4().simple());
    let created = SiteAdminService::new(state_a.clone())
        .create_house_type(
            site_id,
            CreateHouseTypeRequest {
                type_name: type_name.clone(),
                dues_amount: Decimal::new(175_000, 2),
                description: Some("Shared database tariff".to_string()),
            },
        )
        .await
        .expect("instance A creates tariff");

    let duplicate = SiteAdminService::new(state_a.clone())
        .create_house_type(
            site_id,
            CreateHouseTypeRequest {
                type_name: type_name.clone(),
                dues_amount: Decimal::new(90_000, 2),
                description: None,
            },
        )
        .await
        .expect_err("duplicate house type name must be refused");
    assert!(matches!(
        duplicate,
        sitepulse_backend::services::SiteAdminError::Conflict(_)
    ));

    let rows = SiteAdminService::new(state_b.clone())
        .get_house_types_for_site(site_id)
        .await
        .expect("instance B reads from PostgreSQL");
    let observed = rows
        .iter()
        .find(|tariff| tariff.id == created.id)
        .expect("instance B sees the newly committed tariff");
    assert_eq!(observed.type_name, type_name);
    assert_eq!(observed.dues_amount, Decimal::new(175_000, 2));
    assert!(state_b.inner.read().await.house_types.is_empty());

    database.drop_db().await;
}
