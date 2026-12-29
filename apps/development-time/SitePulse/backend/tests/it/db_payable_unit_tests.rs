//! PostgreSQL-backed tests for `authorization::payable_unit` (#2173, #2189 notes).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_payable_unit_tests::/)' --run-ignored ignored-only`.

use sitepulse_backend::{
    auth::{self, Claims},
    authorization::{payable_unit, SecurityError, StatementAccess},
    models::Role,
    state::AppState,
};

const TEST_PASSWORD: &str = "Payable-Unit-Test-1!";

fn claims(user_id: i64, site_id: i64, email: &str) -> Claims {
    Claims {
        sid: "sid-payable-unit-test".to_string(),
        ver: 1,
        iss: "sitepulse".to_string(),
        aud: "sitepulse-api".to_string(),
        jti: uuid::Uuid::new_v4().to_string(),
        sub: user_id.to_string(),
        email: email.to_string(),
        role: Role::HomeResident,
        site_id: site_id.to_string(),
        unit_id: None,
        iat: 1_760_000_000,
        exp: 1_900_000_000,
    }
}

async fn seed_former_occupant(
    owner: &tokio_postgres::Client,
    site_id: i64,
    email: &str,
) -> (i64, i64) {
    let person_id: i64 = owner
        .query_one(
            "INSERT INTO persons (site_id, full_name, email, person_type)
             VALUES ($1, 'Former Occupant', $2, 'HOME_RESIDENT')
             RETURNING id",
            &[&site_id, &email],
        )
        .await
        .expect("insert former occupant person")
        .get(0);
    let hash = auth::hash_password(TEST_PASSWORD).expect("password hash");
    let user_id: i64 = owner
        .query_one(
            "INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             VALUES ($1, $2, $3, $4, 'HOME_RESIDENT', FALSE)
             RETURNING id",
            &[&site_id, &person_id, &email, &hash],
        )
        .await
        .expect("insert former occupant user")
        .get(0);
    (person_id, user_id)
}

#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn db_former_occupant_with_open_debt_gets_historical_payable_access() {
    let db = crate::test_db::create("payable_unit_open").await;
    let owner = db.owner.get().await.expect("fixture connection");
    let unit = owner
        .query_one(
            "SELECT id, site_id FROM units WHERE unit_number = 14 AND deleted_at IS NULL LIMIT 1",
            &[],
        )
        .await
        .expect("seeded unit");
    let (unit_id, site_id): (i64, i64) = (unit.get(0), unit.get(1));
    let email = "former-open@example.test";
    let (person_id, user_id) = seed_former_occupant(&owner, site_id, email).await;

    owner
        .execute(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, expense_type, principal_amount, due_date, status, liable_person_id)
             VALUES ($1, 'Former payable open', 'TENANT', 'OPERATIONAL_DUES', 250.00, CURRENT_DATE + 5, 'PENDING', $2)",
            &[&unit_id, &person_id],
        )
        .await
        .expect("insert open liability");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let actor = claims(user_id, site_id, email);

    let access = payable_unit(&state, &actor, &unit_id.to_string()).await;
    assert!(
        matches!(access, Ok(StatementAccess::Historical)),
        "expected Historical access, got {access:?}"
    );

    drop(owner);
    drop(state);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn db_former_occupant_without_open_debt_is_denied_payable_access() {
    let db = crate::test_db::create("payable_unit_none").await;
    let owner = db.owner.get().await.expect("fixture connection");
    let unit = owner
        .query_one(
            "SELECT id, site_id FROM units WHERE unit_number = 14 AND deleted_at IS NULL LIMIT 1",
            &[],
        )
        .await
        .expect("seeded unit");
    let (unit_id, site_id): (i64, i64) = (unit.get(0), unit.get(1));
    let email = "former-none@example.test";
    let (person_id, user_id) = seed_former_occupant(&owner, site_id, email).await;

    owner
        .execute(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, expense_type, principal_amount, delay_penalty, paid_principal, paid_penalty, paid_amount, due_date, status, liable_person_id)
             VALUES ($1, 'Former payable settled', 'TENANT', 'OPERATIONAL_DUES', 250.00, 0.00, 250.00, 0.00, 250.00, CURRENT_DATE - 10, 'PAID', $2)",
            &[&unit_id, &person_id],
        )
        .await
        .expect("insert settled liability");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let actor = claims(user_id, site_id, email);

    let access = payable_unit(&state, &actor, &unit_id.to_string()).await;
    assert!(
        matches!(access, Err(SecurityError::NotFound)),
        "expected NotFound for settled former occupant, got {access:?}"
    );

    drop(owner);
    drop(state);
    db.drop_db().await;
}
