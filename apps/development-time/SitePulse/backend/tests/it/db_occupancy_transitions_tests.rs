//! PostgreSQL tests for the unit state model (EPIC-08 §3, STORY-08-06..10).
//!
//! One test per row of the transition table, the illegal commands, and the
//! end-to-end flow "tenant moves out, then the owner moves in" asserting that
//! the owner never changes. They run the real router on a throwaway database
//! (created and dropped per test) and need PostgreSQL and `DB_PASS`:
//!
//! ```text
//! cargo nextest run --locked --profile db --test it -E 'test(/db_occupancy_transitions_tests::/)' --run-ignored ignored-only --test-threads 4
//! ```
//!
//! The verification gate `rust-db-test` runs them.

use std::sync::OnceLock;

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use axum::Router;
use deadpool_postgres::Pool;
use serde_json::{json, Value};
use sitepulse_backend::authorization::AuthzContext;
use sitepulse_backend::models::*;
use sitepulse_backend::services::advance_exit_settlement_service::AdvanceExitSettlementService;
use sitepulse_backend::services::correction_service::CorrectionService;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::PaymentTrackingService;
use sitepulse_backend::{app::build_router, auth, state::AppState};
use tower::ServiceExt;

fn manager_password() -> &'static str {
    static PASSWORD: OnceLock<String> = OnceLock::new();
    PASSWORD.get_or_init(|| format!("Occupancy-Manager-{}", uuid::Uuid::new_v4()))
}

struct TestDb {
    name: String,
    admin: Pool,
    owner: Pool,
    pool: Pool,
}

impl TestDb {
    async fn create(tag: &str) -> Self {
        let crate::test_db::TestDatabase {
            name,
            admin,
            owner,
            pool,
        } = crate::test_db::create(tag).await;
        let hash = auth::hash_password(manager_password()).expect("hash");
        owner.get()
            .await
            .expect("connection")
            .execute(
                "WITH s AS (SELECT id FROM sites WHERE slug = 'begonya-sitesi'),
                      p AS (INSERT INTO persons (full_name, email, person_type, site_id)
                            SELECT 'Occupancy Manager', 'occupancy.manager@sitepulse.test', 'SITE_MANAGER', id FROM s
                            RETURNING id)
                 INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
                 SELECT s.id, p.id, 'occupancy.manager@sitepulse.test', $1, 'SITE_MANAGER', FALSE FROM s, p",
                &[&hash],
            )
            .await
            .expect("seed manager");
        Self {
            name,
            admin,
            owner,
            pool,
        }
    }

    async fn drop_db(self) {
        drop(self.pool);
        if let Ok(client) = self.admin.get().await {
            let _ = client
                .batch_execute(&format!(
                    "DROP DATABASE IF EXISTS {} WITH (FORCE)",
                    self.name
                ))
                .await;
        }
    }

    async fn text(&self, sql: &str) -> String {
        let client = self.owner.get().await.expect("connection");
        client.query_one(sql, &[]).await.expect(sql).get(0)
    }

    async fn int(&self, sql: &str) -> i64 {
        let client = self.owner.get().await.expect("connection");
        client.query_one(sql, &[]).await.expect(sql).get(0)
    }

    async fn exec(&self, sql: &str) {
        let client = self.owner.get().await.expect("connection");
        client.batch_execute(sql).await.expect(sql);
    }

    async fn app(&self) -> (Router, String) {
        let state = AppState::with_pool(Some(self.pool.clone()));
        state.reload_from_db().await.expect("load state");
        let app = build_router(state);
        let token = login(&app).await;
        (app, token)
    }

    /// The seeded unit A Blok D:14 and its owner on record.
    async fn unit_and_owner(&self) -> (i64, i64) {
        let unit = self
            .int("SELECT u.id FROM units u JOIN blocks b ON b.id = u.block_id JOIN sites s ON s.id = u.site_id
                  WHERE s.slug = 'begonya-sitesi' AND b.block_name = 'A Blok' AND u.unit_number = 14")
            .await;
        let owner = self
            .int(&format!(
                "SELECT owner_person_id FROM units WHERE id = {unit}"
            ))
            .await;
        (unit, owner)
    }

    async fn status(&self, unit: i64) -> String {
        self.text(&format!(
            "SELECT occupancy_status FROM units WHERE id = {unit}"
        ))
        .await
    }

    /// Every occupancy and ownership row of the unit, for "nothing changed".
    async fn fingerprint(&self, unit: i64) -> String {
        self.text(&format!(
            "SELECT COALESCE((SELECT string_agg(id || ':' || person_id || ':' || occupancy_type || ':' || is_active || ':' || COALESCE(end_date::text, '-'), ',' ORDER BY id)
                              FROM unit_occupancies WHERE unit_id = {unit}), '')
             || '|' || COALESCE((SELECT string_agg(id || ':' || person_id || ':' || is_active, ',' ORDER BY id)
                              FROM unit_ownerships WHERE unit_id = {unit}), '')
             || '|' || (SELECT COALESCE(owner_person_id::text, '-') || ':' || occupancy_status FROM units WHERE id = {unit})"
        ))
        .await
    }

    async fn site(&self) -> i64 {
        self.int("SELECT id FROM sites WHERE slug = 'begonya-sitesi'")
            .await
    }
}

async fn login(app: &Router) -> String {
    let (status, body) = send(
        app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(
            json!({ "email": "occupancy.manager@sitepulse.test", "password": manager_password() }),
        ),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "login: {body}");
    body["access_token"].as_str().expect("token").to_string()
}

async fn send(
    app: &Router,
    method: &str,
    uri: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let mut req = Request::builder().method(method).uri(uri);
    if let Some(token) = token {
        req = req.header("authorization", format!("Bearer {token}"));
    }
    let body = match body {
        Some(b) => {
            req = req.header("content-type", "application/json");
            Body::from(b.to_string())
        }
        None => Body::empty(),
    };
    let resp = app
        .clone()
        .oneshot(req.body(body).expect("request"))
        .await
        .expect("response");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 4 * 1024 * 1024)
        .await
        .expect("body");
    (
        status,
        serde_json::from_slice(&bytes)
            .unwrap_or_else(|_| Value::String(String::from_utf8_lossy(&bytes).into_owned())),
    )
}

async fn command(
    app: &Router,
    token: &str,
    site: i64,
    unit: i64,
    body: Value,
) -> (StatusCode, Value) {
    send(
        app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/occupancy-transitions?site_id={site}"),
        Some(token),
        Some(body),
    )
    .await
}

/// The seeded owner lives in the unit; T5 leaves it vacant with the owner kept.
async fn vacate(app: &Router, token: &str, site: i64, unit: i64) {
    let (status, body) = command(app, token, site, unit, json!({ "command": "MOVE_OUT" })).await;
    assert_eq!(status, StatusCode::OK, "owner move-out: {body}");
}

async fn tenant_move_in(
    app: &Router,
    token: &str,
    site: i64,
    unit: i64,
    name: &str,
    email: &str,
) -> Value {
    let (status, body) = send(
        app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/move-in?site_id={site}"),
        Some(token),
        Some(json!({ "role": "TENANT", "full_name": name, "email": email })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "tenant move-in: {body}");
    body
}

// covers: SC-08-06-01, SC-08-06-03, SC-08-10-01
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_tenant_leaves_and_owner_moves_in_then_owner_is_unchanged() {
    let t = TestDb::create("owner_in").await;
    let site = t.site().await;
    let (unit, owner) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let ownerships = t
        .text(&format!("SELECT COALESCE(string_agg(id || ':' || person_id || ':' || is_active, ',' ORDER BY id), '') FROM unit_ownerships WHERE unit_id = {unit}"))
        .await;
    assert_eq!(t.status(unit).await, "VACANT", "the owner moved out");

    // T2: a tenant moves in; the owner stays the owner.
    let opened = tenant_move_in(
        &app,
        &token,
        site,
        unit,
        "Zeynep Kaya",
        "zeynep.kaya@sitepulse.test",
    )
    .await;
    assert_eq!(opened["role"], "TENANT");
    assert_eq!(t.status(unit).await, "TENANT_OCCUPIED");
    let tenant = opened["person_id"].as_i64().expect("tenant id");
    let tenant_session = opened["id"].as_i64().expect("session id");

    // STORY-08-10: the owner owes ₺900 from a vacant period, the tenant ₺1.500.
    t.exec(&format!(
        "INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, liable_person_id, principal_amount, due_date, status)
         VALUES ({unit}, 'Eylül 2026', 'OWNER', 'OPERATIONAL_DUES', {owner}, 900.00, CURRENT_DATE - 40, 'PENDING');
         INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, liable_person_id, occupancy_id, principal_amount, due_date, status)
         VALUES ({unit}, 'Ekim 2026', 'TENANT', 'OPERATIONAL_DUES', {tenant}, {tenant_session}, 1500.00, CURRENT_DATE, 'PENDING');"
    ))
    .await;

    // T4: the tenant moves out with only their own balance.
    let (status, closed) = send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/move-out?site_id={site}"),
        Some(&token),
        Some(json!({ "notes": "Anahtar teslim edildi" })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "move-out: {closed}");
    assert_eq!(closed["exit_balance"], "1500.00");
    assert_eq!(t.status(unit).await, "VACANT");

    // T3: the owner on record moves in; no person data is entered.
    let (status, opened) = send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/move-in?site_id={site}"),
        Some(&token),
        Some(json!({ "role": "OWNER" })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "owner move-in: {opened}");
    assert_eq!(opened["person_id"].as_i64(), Some(owner));
    assert_eq!(opened["role"], "OWNER");
    assert_eq!(t.status(unit).await, "OWNER_OCCUPIED");
    assert_eq!(
        t.int(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await,
        owner,
        "the owner of the unit is unchanged"
    );
    assert_eq!(
        t.text(&format!("SELECT COALESCE(string_agg(id || ':' || person_id || ':' || is_active, ',' ORDER BY id), '') FROM unit_ownerships WHERE unit_id = {unit}"))
            .await,
        ownerships,
        "no unit_ownerships row is inserted, closed or modified"
    );
    assert_eq!(
        t.text(&format!("SELECT string_agg(command || ':' || from_occupancy || '>' || to_occupancy, ',' ORDER BY id) FROM occupancy_transitions WHERE unit_id = {unit}"))
            .await,
        "MOVE_OUT:OWNER_OCCUPIED>VACANT,TENANT_MOVE_IN:VACANT>TENANT_OCCUPIED,MOVE_OUT:TENANT_OCCUPIED>VACANT,OWNER_MOVE_IN:VACANT>OWNER_OCCUPIED",
        "every transition is audited"
    );
    // T5: the owner moves out and keeps the deed.
    let (status, _) = command(&app, &token, site, unit, json!({ "command": "MOVE_OUT" })).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(t.status(unit).await, "VACANT");
    assert_eq!(
        t.int(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await,
        owner
    );
    t.drop_db().await;
}

// covers: SC-08-06-02
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_owner_move_in_names_someone_else_then_it_is_rejected() {
    let t = TestDb::create("not_owner").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let before = t.fingerprint(unit).await;

    let (status, body) = send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/move-in?site_id={site}"),
        Some(&token),
        Some(json!({ "role": "OWNER", "full_name": "Mehmet Demir", "email": "mehmet.demir.new@sitepulse.test" })),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
    let other = t
        .int(&format!(
            "SELECT id FROM persons WHERE site_id = {site} AND email = 'mehmet.oz@begonya.com'"
        ))
        .await;
    let (status, _) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "OWNER_MOVE_IN", "owner_person_id": other }),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(
        t.fingerprint(unit).await,
        before,
        "the unit remains VACANT with its owner"
    );
    t.drop_db().await;
}

// covers: SC-08-07-01, SC-08-07-02, SC-08-07-03, SC-08-07-04, SC-08-07-05, SC-08-07-06, SC-08-07-07
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_command_is_illegal_for_the_state_then_nothing_changes() {
    let t = TestDb::create("illegal").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let tenant_body = |n: &str| json!({ "command": "TENANT_MOVE_IN", "full_name": n, "email": format!("{n}@x.test") });

    // VACANT: move-out.
    let before = t.fingerprint(unit).await;
    let (status, _) = command(&app, &token, site, unit, json!({ "command": "MOVE_OUT" })).await;
    assert_eq!(status, StatusCode::CONFLICT);
    assert_eq!(t.fingerprint(unit).await, before);

    // OWNER_OCCUPIED: tenant move-in, owner move-in.
    let (status, _) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "OWNER_MOVE_IN" }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let before = t.fingerprint(unit).await;
    for body in [tenant_body("ayse"), json!({ "command": "OWNER_MOVE_IN" })] {
        let (status, _) = command(&app, &token, site, unit, body).await;
        assert_eq!(status, StatusCode::CONFLICT);
    }
    assert_eq!(t.fingerprint(unit).await, before);

    // TENANT_OCCUPIED (C2 owner rents out): tenant move-in, owner move-in.
    let (status, body) = command(
        &app,
        &token,
        site,
        unit,
        tenant_body("selin")
            .as_object()
            .map(|o| {
                let mut o = o.clone();
                o.insert("command".into(), json!("OWNER_RENTS_OUT"));
                Value::Object(o)
            })
            .unwrap_or_default(),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["closed"]["role"], "OWNER");
    assert_eq!(t.status(unit).await, "TENANT_OCCUPIED");
    let before = t.fingerprint(unit).await;
    for body in [tenant_body("burak"), json!({ "command": "OWNER_MOVE_IN" })] {
        let (status, _) = command(&app, &token, site, unit, body).await;
        assert_eq!(status, StatusCode::CONFLICT);
    }
    assert_eq!(t.fingerprint(unit).await, before);

    // UNOWNED, VACANT: tenant move-in, owner move-in.
    let unowned = t
        .int(&format!(
            "INSERT INTO units (block_id, site_id, unit_number, floor, land_share)
             SELECT block_id, site_id, 99, 9, 1 FROM units WHERE id = {unit} RETURNING id"
        ))
        .await;
    let before = t.fingerprint(unowned).await;
    for body in [tenant_body("cem"), json!({ "command": "OWNER_MOVE_IN" })] {
        let (status, _) = command(&app, &token, site, unowned, body).await;
        assert_eq!(status, StatusCode::CONFLICT);
    }
    assert_eq!(t.fingerprint(unowned).await, before);
    t.drop_db().await;
}

// covers: SC-08-08-01, SC-08-08-02, SC-08-08-03, SC-08-10-04
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_tenant_is_replaced_then_outgoing_tenant_is_settled() {
    let t = TestDb::create("replace").await;
    let site = t.site().await;
    let (unit, owner) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let opened = tenant_move_in(&app, &token, site, unit, "Zeynep Kaya", "zeynep@x.test").await;
    let session = opened["id"].as_i64().expect("session");
    let tenant = opened["person_id"].as_i64().expect("tenant");
    t.exec(&format!(
        "UPDATE unit_occupancies SET start_date = CURRENT_DATE - 60 WHERE id = {session};
         INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, liable_person_id, occupancy_id, principal_amount, due_date, status)
         VALUES ({unit}, 'Ekim 2026', 'TENANT', 'OPERATIONAL_DUES', {tenant}, {session}, 1500.00, CURRENT_DATE - 10, 'PENDING');
         INSERT INTO advance_balances (unit_id, debtor_type, balance) VALUES ({unit}, 'TENANT', 800.00)
         ON CONFLICT (unit_id, debtor_type) DO UPDATE SET balance = 800.00;"
    ))
    .await;
    let effective = t.text("SELECT (CURRENT_DATE - 1)::text").await;

    // Effective dates cannot be in the future.
    for date in [t.text("SELECT (CURRENT_DATE + 2)::text").await] {
        let (status, _) = command(&app, &token, site, unit, json!({
            "command": "REPLACE_TENANT", "full_name": "Mehmet Demir", "email": "mehmet.d@x.test", "effective_date": date
        }))
        .await;
        assert_eq!(status, StatusCode::BAD_REQUEST);
    }
    // A failed second step (the incoming tenant is the owner) leaves the tenant in place.
    let before = t.fingerprint(unit).await;
    let (status, _) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "REPLACE_TENANT", "person_id": owner }),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(
        t.fingerprint(unit).await,
        before,
        "the outgoing tenant's session is still open"
    );

    // C1: one transaction, one date, the exit settlement kept.
    let (status, body) = command(&app, &token, site, unit, json!({
        "command": "REPLACE_TENANT", "full_name": "Mehmet Demir", "email": "mehmet.d@x.test", "effective_date": effective
    }))
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["closed"]["end_date"], effective);
    assert_eq!(body["closed"]["exit_balance"], "1500.00");
    assert_eq!(body["opened"]["start_date"], effective);
    assert_eq!(body["to_state"]["occupancy"], "TENANT_OCCUPIED");
    assert_eq!(t.status(unit).await, "TENANT_OCCUPIED");
    // The next tenant starts at zero; the money stays with the departed one.
    assert_eq!(
        t.text(&format!(
            "SELECT (SELECT balance::text FROM advance_balances WHERE unit_id = {unit} AND debtor_type = 'TENANT') \
             || '|' || (SELECT balance::text FROM person_advance_holds WHERE unit_id = {unit} AND person_id = {tenant} AND debtor_type = 'TENANT')"
        ))
        .await,
        "0.00|800.00"
    );

    // C3: the owner takes the unit back.
    let (status, body) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "OWNER_TAKES_BACK" }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["opened"]["person_id"].as_i64(), Some(owner));
    assert_eq!(t.status(unit).await, "OWNER_OCCUPIED");
    assert_eq!(
        t.int(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await,
        owner
    );
    t.drop_db().await;
}

// covers: SC-13-03-14
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_replacement_fails_at_transition_insert_then_the_original_session_and_balance_remain()
{
    let t = TestDb::create("replace_rollback").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let opened = tenant_move_in(
        &app,
        &token,
        site,
        unit,
        "Zeynep Kaya",
        "rollback.zeynep@x.test",
    )
    .await;
    let session = opened["id"].as_i64().expect("session id");
    let tenant = opened["person_id"].as_i64().expect("tenant id");
    t.exec(&format!(
        "UPDATE unit_occupancies SET start_date = CURRENT_DATE - 60 WHERE id = {session};
         INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, liable_person_id, occupancy_id, principal_amount, due_date, status)
         VALUES ({unit}, 'Ekim 2026', 'TENANT', 'OPERATIONAL_DUES', {tenant}, {session}, 1500.00, CURRENT_DATE - 10, 'PENDING');
         CREATE FUNCTION reject_occupancy_transition() RETURNS trigger LANGUAGE plpgsql AS $$
         BEGIN RAISE EXCEPTION 'injected transition write failure'; END $$;
         CREATE TRIGGER reject_transition BEFORE INSERT ON occupancy_transitions
         FOR EACH ROW EXECUTE FUNCTION reject_occupancy_transition();"
    )).await;

    let before = t.fingerprint(unit).await;
    let (status, body) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "REPLACE_TENANT", "full_name": "Mehmet Demir", "email": "rollback.mehmet@x.test" }),
    ).await;
    assert_eq!(status, StatusCode::INTERNAL_SERVER_ERROR, "{body}");
    assert_eq!(
        t.fingerprint(unit).await,
        before,
        "failed replacement must roll back the close and open"
    );
    assert_eq!(t.int(&format!("SELECT count(*) FROM dues_liabilities WHERE unit_id = {unit} AND occupancy_id = {session} AND status = 'PENDING' AND principal_amount = 1500.00")).await, 1,
        "exit balance remains attached to the original tenant session");
    assert_eq!(t.int(&format!("SELECT count(*) FROM unit_occupancies WHERE unit_id = {unit} AND is_active AND person_id = {tenant}")).await, 1,
        "the original tenant remains the sole active occupant");
    t.exec("DROP TRIGGER reject_transition ON occupancy_transitions; DROP FUNCTION reject_occupancy_transition();").await;
    let (status, retry) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "REPLACE_TENANT", "full_name": "Mehmet Demir", "email": "rollback.mehmet@x.test" }),
    ).await;
    assert_eq!(status, StatusCode::OK, "{retry}");
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM unit_occupancies WHERE unit_id = {unit} AND is_active"
        ))
        .await,
        1
    );
    assert_eq!(t.int(&format!("SELECT count(*) FROM unit_occupancies WHERE unit_id = {unit} AND person_id = {tenant} AND is_active = FALSE")).await, 1);
    t.drop_db().await;
}

// covers: SC-08-09-01, SC-08-09-02, SC-08-09-03, SC-08-09-04, SC-08-05-08
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_title_is_transferred_then_occupancy_follows_the_state_table() {
    let t = TestDb::create("transfer").await;
    let site = t.site().await;
    let (unit, owner) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    let transfer = |body: Value| {
        let app = app.clone();
        let token = token.clone();
        async move {
            send(
                &app,
                "POST",
                &format!("/api/v1/site-admin/units/{unit}/transfer-ownership"),
                Some(&token),
                Some(body),
            )
            .await
        }
    };

    // A title transfer needs a recent password check.
    let (status, _) = send(
        &app,
        "POST",
        "/api/v1/auth/step-up",
        Some(&token),
        Some(json!({ "password": manager_password() })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);

    // OWNER_OCCUPIED (seeded) -> VACANT by default; the old owner's session closes.
    assert_eq!(t.status(unit).await, "OWNER_OCCUPIED");
    let buyer = t
        .int("INSERT INTO persons (full_name, person_type, site_id) SELECT 'Override Buyer', 'HOME_OWNER', id FROM sites WHERE slug = 'begonya-sitesi' RETURNING id")
        .await;
    let before_invalid_override = t.fingerprint(unit).await;
    let (status, body) = transfer(json!({
        "unit_id": unit.to_string(),
        "new_owner_name": "Override Buyer",
        "new_owner_person_id": buyer,
        "seller_pays_override_reason": "no"
    }))
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
    assert_eq!(t.fingerprint(unit).await, before_invalid_override);
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM seller_pays_overrides WHERE unit_id = {unit}"
        ))
        .await,
        0,
        "an invalid override must not leave a transfer or an override request"
    );

    let (status, body) = transfer(json!({ "unit_id": unit.to_string(), "new_owner_name": "Selim Evsahibi", "new_owner_email": "selim@x.test" })).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(t.status(unit).await, "VACANT");
    let selim = t
        .int("SELECT id FROM persons WHERE email = 'selim@x.test'")
        .await;
    assert_eq!(
        t.int(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await,
        selim
    );
    assert_eq!(
        t.int(&format!("SELECT count(*) FROM unit_occupancies WHERE unit_id = {unit} AND person_id = {owner} AND NOT is_active AND end_date IS NOT NULL")).await,
        1
    );

    // VACANT stays VACANT; the new owner then uses owner move-in.
    let (status, _) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "OWNER_MOVE_IN" }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);

    // OWNER_OCCUPIED with "new owner moves in".
    let (status, body) = transfer(json!({ "unit_id": unit.to_string(), "new_owner_name": "Ayla Yeni", "new_owner_email": "ayla@x.test", "new_owner_moves_in": true })).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let ayla = t
        .int("SELECT id FROM persons WHERE email = 'ayla@x.test'")
        .await;
    assert_eq!(t.status(unit).await, "OWNER_OCCUPIED");
    assert_eq!(
        t.int(&format!(
            "SELECT person_id FROM unit_occupancies WHERE unit_id = {unit} AND is_active"
        ))
        .await,
        ayla
    );

    // TENANT_OCCUPIED, the tenant buys the unit.
    let (status, _) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "OWNER_RENTS_OUT", "full_name": "Canan Kaya", "email": "canan@x.test" }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let canan = t
        .int("SELECT id FROM persons WHERE email = 'canan@x.test'")
        .await;
    let (status, body) = transfer(json!({ "unit_id": unit.to_string(), "new_owner_name": "Canan Kaya", "new_owner_person_id": canan })).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(t.status(unit).await, "OWNER_OCCUPIED");
    assert_eq!(
        t.text(&format!("SELECT occupancy_type || ':' || person_id FROM unit_occupancies WHERE unit_id = {unit} AND is_active")).await,
        format!("OWNER:{canan}")
    );
    assert_eq!(
        t.int(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await,
        canan
    );
    // A future transfer date is refused.
    let tomorrow = t.text("SELECT (CURRENT_DATE + 2)::text").await;
    let before = t.fingerprint(unit).await;
    let (status, _) = transfer(json!({ "unit_id": unit.to_string(), "new_owner_name": "Late", "new_owner_email": "late@x.test", "transfer_date": tomorrow })).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(t.fingerprint(unit).await, before);
    t.drop_db().await;
}

// covers: SC-08-10-02, SC-08-10-03
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_status_or_sessions_are_written_by_hand_then_the_model_holds() {
    let t = TestDb::create("derived").await;
    let (unit, _) = t.unit_and_owner().await;
    let stranger = t
        .int("INSERT INTO persons (full_name, person_type) VALUES ('Stranger', 'HOME_OWNER') RETURNING id")
        .await;

    // occupancy_status is derived from the sessions and cannot drift.
    t.exec(&format!(
        "UPDATE units SET occupancy_status = 'TENANT_OCCUPIED' WHERE id = {unit}"
    ))
    .await;
    assert_eq!(t.status(unit).await, "OWNER_OCCUPIED");
    t.exec(&format!(
        "UPDATE unit_occupancies SET is_active = FALSE, end_date = start_date WHERE unit_id = {unit} AND is_active"
    ))
    .await;
    assert_eq!(t.status(unit).await, "VACANT");
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM v_unit_state_drift WHERE unit_id = {unit}"
        ))
        .await,
        0
    );

    // An OWNER session for someone who is not an owner is refused at commit.
    let client = t.owner.get().await.expect("connection");
    let refused = client
        .batch_execute(&format!(
            "INSERT INTO unit_occupancies (unit_id, person_id, occupancy_type) VALUES ({unit}, {stranger}, 'OWNER')"
        ))
        .await;
    assert!(refused.is_err(), "owner session of a non-owner must fail");
    drop(client);
    assert_eq!(t.status(unit).await, "VACANT");

    // The audit trail is append-only.
    t.exec(&format!(
        "INSERT INTO occupancy_transitions (site_id, unit_id, command, from_ownership, from_occupancy, to_ownership, to_occupancy, effective_date)
         SELECT site_id, id, 'MOVE_OUT', 'OWNED', 'TENANT_OCCUPIED', 'OWNED', 'VACANT', CURRENT_DATE FROM units WHERE id = {unit}"
    ))
    .await;
    let client = t.owner.get().await.expect("connection");
    assert!(client
        .batch_execute("DELETE FROM occupancy_transitions")
        .await
        .is_err());
    drop(client);
    t.drop_db().await;
}

// covers: SC-08-11-01
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_state_is_read_then_allowed_commands_follow_the_table() {
    let t = TestDb::create("state").await;
    let site = t.site().await;
    let (unit, owner) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let (status, body) = send(
        &app,
        "GET",
        &format!("/api/v1/site-admin/units/{unit}/occupancy-state?site_id={site}"),
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["ownership"], "OWNED");
    assert_eq!(body["occupancy"], "VACANT");
    assert_eq!(body["owners"][0]["person_id"].as_i64(), Some(owner));
    assert_eq!(
        body["allowed_commands"],
        json!(["TENANT_MOVE_IN", "OWNER_MOVE_IN", "TITLE_TRANSFER"])
    );
    t.drop_db().await;
}

// covers: SC-04-05-07
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn approving_the_current_tenant_without_an_email_creates_a_login_for_the_same_person() {
    let t = TestDb::create("approval_current_tenant").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let opened = tenant_move_in(&app, &token, site, unit, "Selin Demir", "selin@x.test").await;
    let person = opened["person_id"].as_i64().expect("tenant person");
    t.exec(&format!(
        "UPDATE persons SET email = NULL WHERE id = {person}"
    ))
    .await;
    let before = t.fingerprint(unit).await;
    t.exec(&format!(
        "INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status)
         VALUES ('approval-current-tenant', {site}, 'A Blok', 14, 4, 'Selin Demir', 'selin@x.test', '05320000000', TRUE, 'PENDING')"
    )).await;
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/approval-current-tenant",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(t.fingerprint(unit).await, before);
    assert_eq!(
        t.int("SELECT person_id FROM users WHERE email = 'selin@x.test'")
            .await,
        person
    );
    assert_eq!(
        t.int("SELECT count(*) FROM persons WHERE full_name = 'Selin Demir'")
            .await,
        1
    );
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({ "email": "selin@x.test", "password": body["temporary_password"] })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    t.drop_db().await;
}

// covers: SC-08-07-08
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_registration_is_approved_on_an_occupied_unit_then_it_is_rejected() {
    let t = TestDb::create("approval").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let opened = tenant_move_in(&app, &token, site, unit, "Selin Demir", "selin@x.test").await;
    let person = opened["person_id"].as_i64().expect("tenant person");
    t.exec(&format!(
        "UPDATE persons SET email = NULL WHERE id = {person}"
    ))
    .await;
    t.exec(&format!(
        "INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status, submitted_at)
         VALUES ('occ-approval-1', {site}, 'A Blok', 14, 4, 'Second Tenant', 'second.tenant@x.test', '05320000000', TRUE, 'PENDING', CURRENT_TIMESTAMP)"
    ))
    .await;
    let before = t.fingerprint(unit).await;
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/occ-approval-1",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");
    assert_eq!(t.fingerprint(unit).await, before);
    assert_eq!(
        t.int(&format!(
            "SELECT person_id FROM unit_occupancies WHERE unit_id = {unit} AND is_active"
        ))
        .await,
        opened["person_id"].as_i64().unwrap_or_default(),
        "Selin Demir remains the active tenant"
    );
    t.drop_db().await;
}

// covers: SC-04-05-06
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_tenant_registration_is_approved_on_an_owner_occupied_unit_then_it_records_tenancy() {
    let t = TestDb::create("approval_owner_occ").await;
    let site = t.site().await;
    let (unit, owner) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    assert_eq!(t.status(unit).await, "OWNER_OCCUPIED");
    t.exec(&format!(
        "INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status, submitted_at)
         VALUES ('owner-occ-tenant-1', {site}, 'A Blok', 14, 4, 'Ayse Kiraci', 'ayse.kiraci@x.test', '05320000099', TRUE, 'PENDING', CURRENT_TIMESTAMP)"
    ))
    .await;

    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/owner-occ-tenant-1",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(t.status(unit).await, "TENANT_OCCUPIED");
    assert_eq!(
        t.int(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await,
        owner,
        "owner on record must stay unchanged"
    );
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM unit_ownerships WHERE unit_id = {unit} AND person_id = {owner} AND is_active"
        ))
        .await,
        1
    );
    let tenant_person = t
        .int(&format!(
            "SELECT tenant_person_id FROM units WHERE id = {unit}"
        ))
        .await;
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM unit_occupancies WHERE unit_id = {unit} AND person_id = {owner} AND occupancy_type = 'OWNER' AND NOT is_active"
        ))
        .await,
        1
    );
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM unit_occupancies WHERE unit_id = {unit} AND person_id = {tenant_person} AND occupancy_type = 'TENANT' AND is_active"
        ))
        .await,
        1
    );
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM occupancy_transitions WHERE unit_id = {unit} AND command = 'OWNER_RENTS_OUT'"
        ))
        .await,
        1
    );
    assert_eq!(
        t.text("SELECT status FROM pending_registrations WHERE request_id = 'owner-occ-tenant-1'")
            .await,
        "APPROVED"
    );
    t.drop_db().await;
}

// covers: SC-04-05-05
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_a_tenant_approval_names_a_move_in_date_then_the_occupancy_starts_that_day() {
    let t = TestDb::create("approval_move_in_date").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    let (status, body) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "MOVE_OUT", "effective_date": "2026-01-10" }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "owner move-out: {body}");
    t.exec(&format!(
        "INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status)
         VALUES ('approval-dated', {site}, 'A', 14, 4, 'New Tenant', 'approval.dated@x.test', '05321112255', TRUE, 'PENDING')"
    ))
    .await;
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/approval-dated",
        Some(&token),
        Some(serde_json::json!({ "effective_date": "2999-01-01" })),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/approval-dated",
        Some(&token),
        Some(serde_json::json!({ "effective_date": "2026-01-09" })),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::BAD_REQUEST,
        "before the vacancy: {body}"
    );
    let (status, refused) = command(
        &app,
        &token,
        site,
        unit,
        json!({ "command": "TENANT_MOVE_IN", "full_name": "Early Tenant",
                "email": "early.tenant@x.test", "effective_date": "2026-01-09" }),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::BAD_REQUEST,
        "move-in command: {refused}"
    );
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/approval-dated",
        Some(&token),
        Some(serde_json::json!({ "effective_date": "2026-01-15" })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM unit_occupancies WHERE unit_id = {unit} AND is_active AND start_date = DATE '2026-01-15'"
        ))
        .await,
        1
    );
    t.drop_db().await;
}

// covers: SC-04-05-04
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_approving_legacy_registrations_then_only_an_existing_flat_is_used() {
    let t = TestDb::create("approval_existing_unit").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    t.exec(&format!(
        "INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status)
         VALUES ('approval-alias', {site}, 'A', 14, 4, 'New Tenant', 'approval.alias@x.test', '05321112233', TRUE, 'PENDING'),
                ('approval-missing', {site}, 'Z', 99, 1, 'Unknown Tenant', 'approval.missing@x.test', '05321112244', TRUE, 'PENDING')"
    ))
    .await;
    let blocks = t.int("SELECT count(*) FROM blocks").await;
    let units = t.int("SELECT count(*) FROM units").await;
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/approval-alias",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["unit_id"], unit.to_string());

    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/approval-missing",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");
    assert_eq!(body["error"]["code"], "REGISTRATION_INVALID_UNIT");
    assert_eq!(
        t.text("SELECT status FROM pending_registrations WHERE request_id = 'approval-missing'")
            .await,
        "PENDING"
    );
    assert_eq!(
        t.int("SELECT count(*) FROM users WHERE email = 'approval.missing@x.test'")
            .await,
        0
    );
    assert_eq!(t.int("SELECT count(*) FROM blocks").await, blocks);
    assert_eq!(t.int("SELECT count(*) FROM units").await, units);
    t.drop_db().await;
}

// covers: SC-08-07-12
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_a_tenant_registration_has_no_unit_owner_then_approval_returns_the_reason() {
    let t = TestDb::create("approval_owner_required").await;
    let site = t.site().await;
    let (app, token) = t.app().await;
    t.exec(&format!(
        "INSERT INTO units (site_id, block_id, unit_number, floor, land_share)
         SELECT {site}, id, 702, 7, 1 FROM blocks WHERE site_id = {site} AND block_name = 'A Blok';"
    ))
    .await;
    t.exec(&format!(
        "INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status, submitted_at)
         VALUES ('approval-owner-required', {site}, 'A Blok', 702, 7, 'Incoming Tenant', 'incoming.tenant@x.test', '05320000000', TRUE, 'PENDING', CURRENT_TIMESTAMP)"
    ))
    .await;

    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/approval-owner-required",
        Some(&token),
        None,
    )
    .await;

    assert_eq!(status, StatusCode::CONFLICT, "{body}");
    assert_eq!(body["error"]["code"], "REGISTRATION_OWNER_REQUIRED");
    assert_eq!(
        t.text(
            "SELECT status FROM pending_registrations WHERE request_id = 'approval-owner-required'"
        )
        .await,
        "PENDING"
    );
    t.drop_db().await;
}

// covers: SC-08-07-13
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_a_tenant_is_approved_then_their_statement_holds_nothing_of_the_owners() {
    let t = TestDb::create("approval_tenant_scope").await;
    let site = t.site().await;
    let (unit, owner) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    t.exec(&format!(
        "INSERT INTO dues_liabilities
             (unit_id, period, debtor_type, expense_type, liable_person_id, principal_amount, due_date, status)
         VALUES ({unit}, 'Owner only debt', 'OWNER', 'OPERATIONAL_DUES', {owner}, 1500, CURRENT_DATE - 40, 'PENDING');
         INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status)
         VALUES ('approval-scope', {site}, 'A Blok', 14, 4, 'New Tenant', 'scope.tenant@x.test', '05321112255', TRUE, 'PENDING')"
    ))
    .await;
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/approve/approval-scope",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let temporary = body["temporary_password"]
        .as_str()
        .expect("password")
        .to_string();
    let email = "scope.tenant@x.test";
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({ "email": email, "password": temporary })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let first = body["access_token"].as_str().expect("token").to_string();
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/auth/change-password",
        Some(&first),
        Some(json!({ "email": email, "current_password": temporary, "new_password": "Tenant-Pass-2026!" })),
    )
    .await;
    assert!(status.is_success(), "{body}");
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({ "email": email, "password": "Tenant-Pass-2026!" })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let tenant = body["access_token"].as_str().expect("token").to_string();
    let (status, body) = send(
        &app,
        "GET",
        &format!("/api/v1/residents/{unit}/statement"),
        Some(&tenant),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert!(
        !body.to_string().contains("Owner only debt"),
        "the owner's charge is not shown to the tenant: {body}"
    );
    assert!(body["debtors"]
        .as_array()
        .is_some_and(|rows| rows.iter().all(|row| row["debtor_type"] == "TENANT")));
    t.drop_db().await;
}

// covers: SC-04-06-02
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_a_registration_is_rejected_with_a_reason_then_the_reason_is_persisted() {
    let t = TestDb::create("reject_reason").await;
    let site = t.site().await;
    let (app, token) = t.app().await;
    t.exec(&format!(
        "INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status, submitted_at)
         VALUES ('rej-reason-1', {site}, 'A Blok', 14, 4, 'Reject Me', 'reject.me@x.test', '05320000001', TRUE, 'PENDING', CURRENT_TIMESTAMP),
                ('rej-reason-2', {site}, 'A Blok', 15, 4, 'Reject Me Too', 'reject.too@x.test', '05320000002', TRUE, 'PENDING', CURRENT_TIMESTAMP)"
    ))
    .await;
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/reject/rej-reason-1",
        Some(&token),
        Some(json!({ "reason": "  Not a resident of this site  " })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(
        t.text("SELECT status || '|' || rejection_reason FROM pending_registrations WHERE request_id = 'rej-reason-1'")
            .await,
        "REJECTED|Not a resident of this site"
    );
    let (status, body) = send(
        &app,
        "POST",
        "/api/v1/registration/reject/rej-reason-2",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(
        t.int("SELECT COUNT(*) FROM pending_registrations WHERE request_id = 'rej-reason-2' AND status = 'REJECTED' AND rejection_reason IS NULL")
            .await,
        1
    );
    // covers: SC-04-04-09
    let (status, body) = send(
        &app,
        "GET",
        &format!("/api/v1/registration/history?site_id={site}"),
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let rows = body.as_array().expect("history rows");
    let first = rows
        .iter()
        .find(|row| row["request_id"] == "rej-reason-1")
        .expect("rejected request in history");
    assert_eq!(first["status"], "REJECTED");
    assert_eq!(first["rejection_reason"], "Not a resident of this site");
    assert!(first["decided_at"].is_string(), "{first}");
    assert!(first.get("email").is_none() && first.get("phone").is_none());
    assert_eq!(
        t.int("SELECT COUNT(*) FROM pending_registrations WHERE request_id = 'rej-reason-1' AND decided_by IS NOT NULL")
            .await,
        1
    );
    t.drop_db().await;
}

// covers: SC-08-04-02
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_an_owner_is_registered_then_t1_records_ownership_and_the_unit_can_be_archived() {
    let t = TestDb::create("register").await;
    let site = t.site().await;
    let (app, token) = t.app().await;
    let (status, body) = send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/home-owners?site_id={site}"),
        Some(&token),
        Some(json!({
            "block": "C", "unit_no": 701, "floor": 7, "owner_full_name": "Kayıt Malik",
            "email": "kayit.malik@x.test", "phone": "05321112233", "is_resident": true
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{body}");
    let unit: i64 = body["unit_id"]
        .as_str()
        .and_then(|u| u.parse().ok())
        .expect("unit id");
    assert_eq!(t.status(unit).await, "OWNER_OCCUPIED");
    assert_eq!(
        t.int(&format!(
            "SELECT count(*) FROM unit_ownerships WHERE unit_id = {unit} AND is_active"
        ))
        .await,
        1,
        "T1 opens the ownership"
    );
    let (status, body) = send(
        &app,
        "DELETE",
        &format!("/api/v1/site-admin/home-owners/{unit}?site_id={site}"),
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::NO_CONTENT, "{body}");
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_a_block_name_has_a_dotted_capital_i_then_both_spellings_are_one_block() {
    use sitepulse_backend::db::site_admin_repository::upsert_block_in_db;
    let t = TestDb::create("block_name_match").await;
    let site = t.site().await;
    let (first, _) = upsert_block_in_db(&t.pool, site, "İnci", 4).await.unwrap();
    let (second, _) = upsert_block_in_db(&t.pool, site, "İnci Blok", 4)
        .await
        .unwrap();
    assert_eq!(first, second);
    t.drop_db().await;
}

// A person created by a move is named on the cards without a reload (#2115).
// covers: SC-13-03-23
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_a_move_creates_a_tenant_then_the_read_model_names_them_at_once() {
    let t = TestDb::create("moved_name").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let state = AppState::with_pool(Some(t.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let app = build_router(state.clone());
    let token = login(&app).await;
    vacate(&app, &token, site, unit).await;

    let opened = tenant_move_in(&app, &token, site, unit, "Yeni Kiraci", "yeni@x.test").await;

    let key = format!("person-{}", opened["person_id"].as_i64().expect("person"));
    let inner = state.inner.read().await;
    let name = inner
        .users
        .iter()
        .find(|u| u.id == key)
        .map(|u| u.full_name.clone());
    assert_eq!(name.as_deref(), Some("Yeni Kiraci"));
    drop(inner);
    t.drop_db().await;
}

// covers: SC-07-09-03, SC-07-09-13, SC-08-03-05
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_a_paid_month_is_split_after_a_tenant_change_then_each_persons_money_stays_theirs() {
    let t = TestDb::create("split_payer").await;
    let site = t.site().await;
    let (unit, _) = t.unit_and_owner().await;
    let (app, token) = t.app().await;
    vacate(&app, &token, site, unit).await;
    let opened = tenant_move_in(&app, &token, site, unit, "Deniz Ak", "deniz@x.test").await;
    let departed = opened["person_id"].as_i64().expect("tenant");
    let session = opened["id"].as_i64().expect("session");
    t.exec(&format!(
        "UPDATE unit_occupancies SET start_date = CURRENT_DATE - 60 WHERE id = {session};
         DELETE FROM dues_liabilities WHERE unit_id = {unit};
         INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, liable_person_id, occupancy_id, principal_amount, due_date, status)
         VALUES ({unit}, 'Kasım 2026', 'TENANT', 'OPERATIONAL_DUES', {departed}, {session}, 1522.50, CURRENT_DATE + 5, 'PENDING');"
    ))
    .await;
    let (_, token) = t.app().await;
    let state = AppState::with_pool(Some(t.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let app = build_router(state.clone());
    let (status, body) = send(
        &app,
        "POST",
        &format!("/api/v1/payments/record-manual?site_id={site}"),
        Some(&token),
        Some(json!({
            "unit_id": unit.to_string(), "amount": "1522.50", "payer_name": "Deniz Ak",
            "payer_role": "TENANT", "payer_person_id": departed, "payment_channel": "MANUAL_CASH"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{body}");
    let (status, body) = command(
        &app,
        &token,
        site,
        unit,
        json!({
            "command": "REPLACE_TENANT", "full_name": "Can Er", "email": "can@x.test"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let incoming = body["opened"]["person_id"].as_i64().expect("incoming");

    let due = t
        .int(&format!(
            "SELECT id FROM dues_liabilities WHERE unit_id = {unit} AND principal_amount = 1522.50"
        ))
        .await;
    let first = Caller {
        site_id: site.to_string(),
        user_id: "1".into(),
        email: "m@pg".into(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let second = Caller {
        user_id: "990001".into(),
        email: "m2@pg".into(),
        ..first.clone()
    };
    let corrections = CorrectionService::new(&state);
    let share = |person: i64, amount: &str| CorrectionReplacementShare {
        debtor_type: DebtorType::Tenant,
        amount: amount.parse().expect("amount"),
        liable_person_id: Some(person),
        due_date: None,
    };
    let requested = corrections
        .request(
            &first,
            RequestCorrectionRequest {
                due_id: due.to_string(),
                kind: CORRECTION_SPLIT_REISSUE.to_string(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: vec![share(departed, "913.50"), share(incoming, "609.00")],
                reason: "tenant change".to_string(),
            },
        )
        .await
        .expect("request");
    corrections
        .decide(
            &second,
            requested.id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .expect("approve");

    let money = format!(
        "SELECT (SELECT status || ' ' || paid_amount::text FROM dues_liabilities
                  WHERE unit_id = {unit} AND liable_person_id = {departed} AND principal_amount = 913.50)
             || '|' || (SELECT status || ' ' || paid_amount::text FROM dues_liabilities
                  WHERE unit_id = {unit} AND liable_person_id = {incoming} AND principal_amount = 609.00)
             || '|' || COALESCE((SELECT balance::text FROM advance_balances
                  WHERE unit_id = {unit} AND debtor_type = 'TENANT'), '0.00')
             || '|' || COALESCE((SELECT balance::text FROM person_advance_holds
                  WHERE unit_id = {unit} AND person_id = {departed} AND debtor_type = 'TENANT'), '0.00')"
    );
    assert_eq!(t.text(&money).await, "PAID 913.50|PENDING 0.00|0.00|609.00");
    assert_eq!(
        t.int("SELECT COUNT(*) FROM v_integrity_violations").await,
        0
    );

    // Refund: only the person who paid can take the excess back.
    let settlements = AdvanceExitSettlementService::new(&state);
    let claim = |person: i64, key: &str| CreateAdvanceExitSettlementRequest {
        request_key: key.to_string(),
        kind: "PAYOUT".to_string(),
        source_debtor: "TENANT".to_string(),
        beneficiary_name: "Tenant".to_string(),
        beneficiary_person_id: Some(person.to_string()),
        target_debtor: None,
        amount: "609.00".parse().expect("amount"),
        note: None,
    };
    assert!(matches!(
        settlements
            .create(&first, &unit.to_string(), claim(incoming, "newcomer"))
            .await,
        Err(FinanceError::Conflict(_))
    ));
    let refund = settlements
        .create(&first, &unit.to_string(), claim(departed, "departed"))
        .await
        .expect("the departed tenant claims the excess");
    settlements
        .decide(
            &second,
            refund.id,
            DecideAdvanceExitSettlementRequest {
                approve: true,
                payment_reference: Some("EFT-1".to_string()),
                note: None,
            },
        )
        .await
        .expect("payout");

    // Reversing the automatic mahsup returns the money to the person, not the role.
    let virman = t
        .text(&format!(
            "SELECT receipt_number FROM payment_receipts
              WHERE unit_id = {unit} AND payment_channel = 'INTER_LEDGER'"
        ))
        .await;
    let auth = auth::issue_token(
        "usr-test-manager",
        "",
        Role::SiteManager,
        &site.to_string(),
        None,
    )
    .expect("token");
    let mut claims = auth::verify_token(&auth).expect("claims");
    claims.site_id = site.to_string();
    state.reload_from_db().await.expect("reload state");
    PaymentTrackingService::new(state.clone())
        .reverse_payment(
            ReversePaymentRequest {
                site_id: Some(site.to_string()),
                receipt: virman,
                reason: "test reversal".to_string(),
            },
            &AuthzContext {
                claims,
                permissions: Permission::permissions_for_role(Role::SiteManager),
                request_id: "split-payer-test".to_string(),
                stepped_up: true,
            },
        )
        .await
        .expect("reverse");
    assert_eq!(
        t.text(&money).await,
        "PENDING 0.00|PENDING 0.00|0.00|913.50"
    );
    assert_eq!(
        t.int("SELECT COUNT(*) FROM v_integrity_violations").await,
        0
    );
    t.drop_db().await;
}
