//! PostgreSQL-backed tests for the unified person API (task-33): scoped search,
//! card create/edit, reference-based commands and the primary contact.
//!
//! ```text
//! cargo nextest run --locked --profile db --test it -E 'test(/db_person_api_tests::/)' --run-ignored ignored-only --test-threads 4
//! ```

use std::sync::OnceLock;

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use axum::Router;
use deadpool_postgres::Pool;
use sitepulse_backend::{app::build_router, auth, state::AppState};
use tower::ServiceExt;

pub(crate) struct TestDb {
    name: String,
    admin: Pool,
    owner: Pool,
    pool: Pool,
}

impl TestDb {
    pub(crate) async fn create(tag: &str) -> Self {
        let crate::test_db::TestDatabase {
            name,
            admin,
            owner,
            pool,
        } = crate::test_db::create(tag).await;
        // One real site manager per site: tokens are session-backed, so the
        // tests log in through /api/v1/auth/login instead of minting tokens.
        let hash = auth::hash_password(manager_password()).expect("hash");
        owner.get()
            .await
            .expect("connection")
            .execute(
                "WITH s AS (SELECT id FROM sites WHERE deleted_at IS NULL),
                      p AS (INSERT INTO persons (full_name, email, person_type)
                            SELECT 'Manager ' || id, 'manager' || id || '@tenant.test', 'SITE_MANAGER' FROM s
                            RETURNING id, email)
                 INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
                 SELECT s.id, p.id, p.email, $1, 'SITE_MANAGER', FALSE
                 FROM s JOIN p ON p.email = 'manager' || s.id || '@tenant.test'",
                &[&hash],
            )
            .await
            .expect("seed site managers");
        Self {
            name,
            admin,
            owner,
            pool,
        }
    }

    pub(crate) async fn drop_db(self) {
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

    pub(crate) async fn scalar_i64(&self, sql: &str) -> i64 {
        let client = self.owner.get().await.expect("connection");
        client.query_one(sql, &[]).await.expect(sql).get(0)
    }

    pub(crate) async fn scalar_text(&self, sql: &str) -> String {
        let client = self.owner.get().await.expect("connection");
        client.query_one(sql, &[]).await.expect(sql).get(0)
    }

    pub(crate) async fn exec_batch(&self, sql: &str) {
        let client = self.owner.get().await.expect("connection");
        client.batch_execute(sql).await.expect(sql);
    }

    pub(crate) async fn exec(&self, sql: &str) {
        let client = self.owner.get().await.expect("connection");
        client.batch_execute(sql).await.expect(sql);
    }

    pub(crate) async fn state(&self) -> AppState {
        let state = AppState::with_pool(Some(self.pool.clone()));
        state.reload_from_db().await.expect("load state");
        state
    }

    pub(crate) async fn site_id(&self, slug: &str) -> i64 {
        self.scalar_i64(&format!("SELECT id FROM sites WHERE slug = '{}'", slug))
            .await
    }

    /// A unit of the site, its id as text.
    pub(crate) async fn unit_of(&self, site: i64) -> i64 {
        self.scalar_i64(&format!(
            "SELECT id FROM units WHERE site_id = {} ORDER BY id LIMIT 1",
            site
        ))
        .await
    }

    /// A fingerprint of every liability's payment state and every advance.
    pub(crate) async fn ledger_fingerprint(&self) -> String {
        self.scalar_text(
            "SELECT COALESCE((SELECT string_agg(id || ':' || status || ':' || paid_principal || ':' || paid_penalty, ',' ORDER BY id) FROM dues_liabilities), '')
             || '|' || COALESCE((SELECT string_agg(unit_id || ':' || debtor_type || ':' || balance, ',' ORDER BY unit_id, debtor_type) FROM advance_balances), '')
             || '|' || (SELECT count(*) FROM advance_ledger_entries)
             || '|' || (SELECT count(*) FROM payment_receipts)",
        )
        .await
    }
}

fn manager_password() -> &'static str {
    static PASSWORD: OnceLock<String> = OnceLock::new();
    PASSWORD.get_or_init(|| format!("Tenant-Manager-{}", uuid::Uuid::new_v4()))
}

/// Logs in as the seeded manager of `site` and returns a session-backed token.
pub(crate) async fn manager_token(app: &Router, site: i64) -> String {
    login(
        app,
        &format!("manager{}@tenant.test", site),
        manager_password(),
    )
    .await
}

/// Logs in through /api/v1/auth/login and returns the access token.
async fn login(app: &Router, email: &str, password: &str) -> String {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    serde_json::json!({ "email": email, "password": password }).to_string(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
    let json: serde_json::Value = serde_json::from_slice(&bytes).unwrap_or_default();
    assert_eq!(status, StatusCode::OK, "login as {}: {}", email, json);
    json["access_token"]
        .as_str()
        .expect("access_token")
        .to_string()
}

pub(crate) async fn call(
    app: &Router,
    method: &str,
    uri: &str,
    token: &str,
    body: Option<serde_json::Value>,
) -> (StatusCode, serde_json::Value) {
    let mut req = Request::builder()
        .method(method)
        .uri(uri)
        .header("authorization", format!("Bearer {}", token));
    let body = match body {
        Some(b) => {
            req = req.header("content-type", "application/json");
            Body::from(b.to_string())
        }
        None => Body::empty(),
    };
    let resp = app.clone().oneshot(req.body(body).unwrap()).await.unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 4 * 1024 * 1024).await.unwrap();
    let json = serde_json::from_slice(&bytes).unwrap_or(serde_json::Value::Null);
    (status, json)
}

const IGNORE: &str = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate";

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-11-17-02
async fn resident_matching_criteria_does_not_disclose_owner_data_from_database() {
    let db = TestDb::create("matching_privacy").await;
    let site = db.site_id("begonya-sitesi").await;
    let unit = db.scalar_i64(&format!(
        "SELECT id FROM units WHERE site_id={site} AND owner_person_id IS NOT NULL AND deleted_at IS NULL ORDER BY id LIMIT 1"
    )).await;
    let hash = auth::hash_password(manager_password()).expect("password hash");
    let conn = db.owner.get().await.expect("fixture connection");
    conn.execute(
        "WITH p AS (INSERT INTO persons (site_id, full_name, email, person_type) VALUES ($1, 'Resident Private', 'resident-1982@example.test', 'HOME_RESIDENT') RETURNING id)
         INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
         SELECT $1, id, 'resident-1982@example.test', $2, 'HOME_RESIDENT', FALSE FROM p",
        &[&site, &hash],
    ).await.expect("resident account");
    conn.execute(
        "UPDATE units SET tenant_person_id=(SELECT person_id FROM users WHERE email='resident-1982@example.test') WHERE id=$1",
        &[&unit],
    ).await.expect("resident assignment");
    conn.execute(
        "INSERT INTO unit_payer_names (unit_id,payer_name) VALUES ($1,'Owner Private'),($1,'Resident Private')",
        &[&unit],
    ).await.expect("payer names");
    drop(conn);
    let app = build_router(db.state().await);
    let token = login(&app, "resident-1982@example.test", manager_password()).await;
    let (status, body) = call(
        &app,
        "GET",
        &format!("/api/v1/residents/{unit}/matching-criteria"),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["resident_name"], "Resident Private");
    assert_eq!(
        body["registered_payer_names"],
        serde_json::json!(["Resident Private"])
    );
    assert_eq!(body["remembered_ibans"], serde_json::json!([]));
    assert!(!body.to_string().contains("Owner Private"));
    let (status, _) = call(
        &app,
        "GET",
        &format!("/api/v1/home-residents/members/{unit}"),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    db.drop_db().await;
}

/// Gives the unit an active occupancy (when it has none) so households can be used.
async fn ensure_occupancy(t: &TestDb, unit: i64) {
    t.exec(&format!(
        "INSERT INTO unit_occupancies (unit_id, person_id, occupancy_type, start_date, is_active)
         SELECT id, COALESCE(tenant_person_id, owner_person_id),
                CASE WHEN tenant_person_id IS NULL THEN 'OWNER' ELSE 'TENANT' END, CURRENT_DATE, TRUE
         FROM units WHERE id = {unit} AND NOT EXISTS
             (SELECT 1 FROM unit_occupancies WHERE unit_id = {unit} AND is_active = TRUE)"
    ))
    .await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-08-02-03, SC-12-05-02, SC-12-05-03
async fn person_cards_are_created_edited_and_stay_in_their_site() {
    let t = TestDb::create("person_card").await;
    let a = t.site_id("begonya-sitesi").await;
    let b = t.site_id("kardelen-rezidans").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let foreign = manager_token(&app, b).await;
    let create = format!("/api/v1/site-admin/persons?site_id={a}");
    let card = serde_json::json!({"full_name": "  Ayse   Demir ", "phone": "05329990001", "email": "Ayse.Demir@rust.test"});

    let (status, created) = call(
        &app,
        "POST",
        &create,
        &token,
        Some(serde_json::json!({"card": card})),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{created}");
    assert_eq!(created["card"]["full_name"], "Ayse Demir");
    assert_eq!(created["card"]["email"], "ayse.demir@rust.test");
    assert_eq!(created["card"]["roles"], serde_json::json!([]));
    let id = created["card"]["person_id"].as_i64().unwrap();

    // Same email: a hard duplicate that cannot be overridden.
    let (status, taken) = call(&app, "POST", &create, &token, Some(serde_json::json!({
        "card": {"full_name": "Other Name", "email": "ayse.demir@rust.test"}, "confirm_distinct": true
    }))).await;
    assert_eq!(status, StatusCode::CONFLICT, "{taken}");
    assert_eq!(taken["error"]["code"], "PERSON_IDENTITY_TAKEN");

    // Same phone, different email: a soft duplicate, accepted once confirmed.
    let phone_twin = serde_json::json!({"full_name": "Mehmet Demir", "phone": "05329990001"});
    let (status, dup) = call(
        &app,
        "POST",
        &create,
        &token,
        Some(serde_json::json!({"card": phone_twin})),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{dup}");
    assert_eq!(dup["error"]["code"], "PERSON_POSSIBLE_DUPLICATE");
    assert_eq!(dup["error"]["details"]["overridable"], true);
    let (status, _) = call(
        &app,
        "POST",
        &create,
        &token,
        Some(serde_json::json!({"card": phone_twin, "confirm_distinct": true})),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);

    // Edits need the current version.
    let patch = format!("/api/v1/site-admin/persons/{id}?site_id={a}");
    let (status, edited) = call(
        &app,
        "PATCH",
        &patch,
        &token,
        Some(serde_json::json!({"full_name": "Ayse Y. Demir", "version": 0})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{edited}");
    assert_eq!(edited["card"]["version"], 1);
    let (status, stale) = call(
        &app,
        "PATCH",
        &patch,
        &token,
        Some(serde_json::json!({"full_name": "Late Edit", "version": 0})),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{stale}");
    assert_eq!(stale["error"]["code"], "PERSON_VERSION_CONFLICT");

    // Search finds the card in its own site only.
    let (status, found) = call(
        &app,
        "GET",
        &format!("/api/v1/site-admin/persons/search?site_id={a}&q=ayse"),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(found["total"], 1, "{found}");
    let (_, other) = call(
        &app,
        "GET",
        &format!("/api/v1/site-admin/persons/search?site_id={b}&q=ayse"),
        &foreign,
        None,
    )
    .await;
    assert_eq!(other["total"], 0, "{other}");

    // Another site's manager cannot read or edit the card.
    let card_uri = format!("/api/v1/site-admin/persons/{id}/card?site_id={b}");
    let (status, _) = call(&app, "GET", &card_uri, &foreign, None).await;
    assert!(
        matches!(status, StatusCode::NOT_FOUND | StatusCode::FORBIDDEN),
        "{status}"
    );
    let (status, _) = call(
        &app,
        "PATCH",
        &format!("/api/v1/site-admin/persons/{id}?site_id={b}"),
        &foreign,
        Some(serde_json::json!({"full_name": "Hijack", "version": 1})),
    )
    .await;
    assert!(
        matches!(status, StatusCode::NOT_FOUND | StatusCode::FORBIDDEN),
        "{status}"
    );
    assert_eq!(
        t.scalar_text(&format!("SELECT full_name FROM persons WHERE id = {id}"))
            .await,
        "Ayse Y. Demir"
    );
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-12-05-01, SC-12-05-06
async fn search_reports_role_eligibility_for_a_unit() {
    let t = TestDb::create("person_eligibility").await;
    let a = t.site_id("begonya-sitesi").await;
    let unit = t.unit_of(a).await;
    ensure_occupancy(&t, unit).await;
    let owner_name = t.scalar_text(&format!(
        "SELECT p.full_name FROM units u JOIN persons p ON p.id = u.owner_person_id WHERE u.id = {unit}"
    )).await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let needle = owner_name.split_whitespace().next().unwrap().to_lowercase();
    let (status, found) = call(
        &app,
        "GET",
        &format!(
        "/api/v1/site-admin/persons/search?site_id={a}&q={needle}&context=tenant&unit_id={unit}&page=1&limit=50"),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{found}");
    let owner = found["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|i| i["card"]["full_name"] == owner_name)
        .expect("owner is listed");
    assert_eq!(owner["eligibility"]["allowed"], false, "{owner}");
    assert_eq!(owner["eligibility"]["code"], "OWNER_CANNOT_BE_TENANT");
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-12-05-04, SC-12-05-05
async fn household_by_reference_and_primary_contact_by_person() {
    let t = TestDb::create("person_household").await;
    let a = t.site_id("begonya-sitesi").await;
    let b = t.site_id("kardelen-rezidans").await;
    let unit = t.unit_of(a).await;
    ensure_occupancy(&t, unit).await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let members = format!("/api/v1/home-residents/members/{unit}?site_id={a}");

    // A new card created together with the member.
    let (status, member) = call(&app, "POST", &members, &token, Some(serde_json::json!({
        "person": {"kind": "new", "card": {"full_name": "Zeynep Aydin", "phone": "05328880002"}},
        "relationship": "SPOUSE"
    }))).await;
    assert_eq!(status, StatusCode::CREATED, "{member}");
    let person_id = member["person_id"]
        .as_i64()
        .expect("member is linked to a card");
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM persons WHERE site_id = {a} AND full_name = 'Zeynep Aydin'"
        ))
        .await,
        1
    );

    // The same card again does not create a second person.
    let (status, _) = call(
        &app,
        "POST",
        &members,
        &token,
        Some(serde_json::json!({
            "person": {"kind": "existing", "person_id": person_id}, "relationship": "SPOUSE"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM persons WHERE site_id = {a} AND full_name = 'Zeynep Aydin'"
        ))
        .await,
        1
    );

    // Primary contact by person; a stranger is refused.
    let contact = format!("/api/v1/site-admin/units/{unit}/responsible-contact?site_id={a}");
    let (status, saved) = call(
        &app,
        "PUT",
        &contact,
        &token,
        Some(serde_json::json!({"person_id": person_id})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{saved}");
    assert_eq!(saved["primary_responsible_name"], "Zeynep Aydin");
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT primary_contact_person_id FROM units WHERE id = {unit}"
        ))
        .await,
        person_id
    );
    let stranger = t.scalar_i64(&format!(
        "SELECT id FROM persons WHERE site_id = {a} AND id NOT IN (SELECT person_id FROM v_person_unit_relations WHERE unit_id = {unit}) ORDER BY id LIMIT 1")).await;
    let (status, _) = call(
        &app,
        "PUT",
        &contact,
        &token,
        Some(serde_json::json!({"person_id": stranger})),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    // A card of another site cannot be added to this household.
    let foreign_card = t
        .scalar_i64(&format!(
            "SELECT id FROM persons WHERE site_id = {b} ORDER BY id LIMIT 1"
        ))
        .await;
    let (status, _) = call(
        &app,
        "POST",
        &members,
        &token,
        Some(serde_json::json!({
            "person": {"kind": "existing", "person_id": foreign_card}
        })),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    // Removing the member clears the primary contact.
    let member_id = member["resident_id"].as_str().unwrap();
    let (status, _) = call(
        &app,
        "DELETE",
        &format!("/api/v1/home-residents/members/{unit}/{member_id}?site_id={a}"),
        &token,
        None,
    )
    .await;
    assert!(status.is_success(), "{status}");
    assert_eq!(t.scalar_i64(&format!("SELECT count(*) FROM units WHERE id = {unit} AND primary_contact_person_id IS NOT NULL")).await, 0);
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn logins_open_with_an_activation_link_and_removal_needs_step_up() {
    let t = TestDb::create("person_login").await;
    let a = t.site_id("begonya-sitesi").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let (status, created) = call(&app, "POST", &format!("/api/v1/site-admin/persons?site_id={a}"), &token, Some(serde_json::json!({
        "card": {"full_name": "Can Ozturk", "phone": "05327770003", "email": "can.ozturk@rust.test"}}))).await;
    assert_eq!(status, StatusCode::CREATED, "{created}");
    let id = created["card"]["person_id"].as_i64().unwrap();
    let login = format!("/api/v1/site-admin/persons/{id}/login?site_id={a}");
    let (status, delivery) = call(&app, "POST", &login, &token, None).await;
    assert_eq!(status, StatusCode::OK, "{delivery}");
    assert_eq!(t.scalar_i64(&format!("SELECT count(*) FROM users WHERE person_id = {id} AND is_active AND password_hash IS NULL")).await, 1);
    assert_eq!(t.scalar_i64(&format!("SELECT count(*) FROM account_activations WHERE user_id IN (SELECT id FROM users WHERE person_id = {id}) AND used_at IS NULL")).await, 1);

    // Without a recent step-up the login stays.
    let (status, _) = call(&app, "DELETE", &login, &token, None).await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM users WHERE person_id = {id} AND is_active"
        ))
        .await,
        1
    );

    // After a step-up the login is removed and its link no longer works.
    let (status, _) = call(
        &app,
        "POST",
        "/api/v1/auth/step-up",
        &token,
        Some(serde_json::json!({ "password": manager_password() })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let (status, _) = call(&app, "DELETE", &login, &token, None).await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM users WHERE person_id = {id} AND is_active"
        ))
        .await,
        0
    );
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM account_activations WHERE user_id IN (SELECT id FROM users WHERE person_id = {id}) AND used_at IS NULL"
        ))
        .await,
        0
    );

    // A card without an email cannot receive a login.
    let (_, bare) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/persons?site_id={a}"),
        &token,
        Some(serde_json::json!({
        "card": {"full_name": "No Mail Person"}})),
    )
    .await;
    let bare_id = bare["card"]["person_id"].as_i64().unwrap();
    let (status, _) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/persons/{bare_id}/login?site_id={a}"),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-12-05-04
async fn registration_accepts_person_references_for_owner_and_members() {
    let t = TestDb::create("person_register").await;
    let a = t.site_id("begonya-sitesi").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let (_, helper) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/persons?site_id={a}"),
        &token,
        Some(serde_json::json!({
        "card": {"full_name": "Household Helper", "phone": "05326660004"}})),
    )
    .await;
    let helper_id = helper["card"]["person_id"].as_i64().unwrap();
    let body = serde_json::json!({
        "block": "Z", "unit_no": 901, "floor": 3, "is_resident": true,
        "owner": {"kind": "new", "card": {"full_name": "Selin Korkmaz", "phone": "05325550005", "email": "selin.korkmaz@rust.test"}},
        "members": [{"person": {"kind": "existing", "person_id": helper_id}, "relationship": "OTHER"}]
    });
    let (status, unit) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/home-owners?site_id={a}"),
        &token,
        Some(body.clone()),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{unit}");
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM persons WHERE site_id = {a} AND full_name = 'Selin Korkmaz'"
        ))
        .await,
        1
    );
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM occupancy_members WHERE person_id = {helper_id}"
        ))
        .await,
        1
    );

    // The same owner on another unit reuses the card and its login.
    let owner_id = t
        .scalar_i64(&format!(
            "SELECT id FROM persons WHERE site_id = {a} AND full_name = 'Selin Korkmaz'"
        ))
        .await;
    let again = serde_json::json!({
        "block": "Z", "unit_no": 902, "floor": 3, "is_resident": true,
        "owner": {"kind": "existing", "person_id": owner_id}
    });
    let (status, second) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/home-owners?site_id={a}"),
        &token,
        Some(again),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{second}");
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM users WHERE person_id = {owner_id} AND is_active"
        ))
        .await,
        1
    );
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM persons WHERE site_id = {a} AND full_name = 'Selin Korkmaz'"
        ))
        .await,
        1
    );

    // A similar new owner is reported as a coded duplicate and nothing is created.
    let twin = serde_json::json!({
        "block": "Z", "unit_no": 903, "floor": 3, "is_resident": true,
        "owner": {"kind": "new", "card": {"full_name": "Selin K.", "phone": "05325550005", "email": "selin.twin@rust.test"}}
    });
    let (status, dup) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/home-owners?site_id={a}"),
        &token,
        Some(twin),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{dup}");
    assert_eq!(dup["error"]["code"], "PERSON_POSSIBLE_DUPLICATE");
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM units WHERE site_id = {a} AND unit_number = 903"
        ))
        .await,
        0
    );
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn registration_accepts_existing_owner_without_phone() {
    let t = TestDb::create("person_owner_no_phone").await;
    let a = t.site_id("begonya-sitesi").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;

    let (status, created) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/persons?site_id={a}"),
        &token,
        Some(serde_json::json!({
            "card": {
                "full_name": "Deniz Arslan",
                "email": "deniz.arslan@rust.test"
            }
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{created}");
    let person_id = created["card"]["person_id"].as_i64().unwrap();

    let (status, assigned) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/home-owners?site_id={a}"),
        &token,
        Some(serde_json::json!({
            "block": "Z",
            "unit_no": 904,
            "floor": 3,
            "is_resident": false,
            "owner": {"kind": "existing", "person_id": person_id}
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{assigned}");

    let (status, resident_assigned) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/home-owners?site_id={a}"),
        &token,
        Some(serde_json::json!({
            "block": "Z",
            "unit_no": 905,
            "floor": 3,
            "is_resident": true,
            "owner": {"kind": "existing", "person_id": person_id}
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{resident_assigned}");
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn title_transfer_honors_new_owner_reference_and_clears_the_old_primary_contact() {
    let t = TestDb::create("person_transfer").await;
    let a = t.site_id("begonya-sitesi").await;
    let unit = t.unit_of(a).await;
    let old_owner = t
        .scalar_i64(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await;
    t.exec(&format!(
        "UPDATE units SET primary_contact_person_id = {old_owner} WHERE id = {unit}"
    ))
    .await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let (status, _) = call(
        &app,
        "POST",
        "/api/v1/auth/step-up",
        &token,
        Some(serde_json::json!({ "password": manager_password() })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let uri = format!("/api/v1/site-admin/units/{unit}/transfer-ownership?site_id={a}");
    // The phone matches an existing person of the site: a soft duplicate.
    let buyer = serde_json::json!({"kind": "new", "card": {"full_name": "Yeni Malik", "phone": "05321002030", "email": "yeni.malik@rust.test"}});
    let (status, dup) = call(
        &app,
        "POST",
        &uri,
        &token,
        Some(serde_json::json!({"unit_id": unit.to_string(), "new_owner": buyer})),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{dup}");
    assert_eq!(dup["error"]["code"], "PERSON_POSSIBLE_DUPLICATE");
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await,
        old_owner
    );

    let mut confirmed = buyer.clone();
    confirmed["confirm_distinct"] = serde_json::json!(true);
    let (status, done) = call(
        &app,
        "POST",
        &uri,
        &token,
        Some(serde_json::json!({"unit_id": unit.to_string(), "new_owner": confirmed})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{done}");
    let new_owner = t
        .scalar_i64(&format!(
            "SELECT owner_person_id FROM units WHERE id = {unit}"
        ))
        .await;
    assert_ne!(new_owner, old_owner);
    assert_eq!(
        t.scalar_text(&format!(
            "SELECT full_name FROM persons WHERE id = {new_owner}"
        ))
        .await,
        "Yeni Malik"
    );
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM units WHERE id = {unit} AND primary_contact_person_id IS NOT NULL"
        ))
        .await,
        0,
        "the previous owner must not stay the primary contact"
    );
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-12-05-02
async fn role_free_card_has_no_stored_role_and_leaves_the_ledger_intact() {
    let t = TestDb::create("person_role_free").await;
    let site = t.site_id("begonya-sitesi").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, site).await;
    let before = t.ledger_fingerprint().await;

    let (status, created) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/persons?site_id={site}"),
        &token,
        Some(
            serde_json::json!({"card": {"full_name": "Role Free", "email": "role.free@rust.test"}}),
        ),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{created}");
    let id = created["card"]["person_id"].as_i64().unwrap();

    let stored = t
        .scalar_text(&format!(
            "SELECT COALESCE(person_type, 'NULL') FROM persons WHERE id = {id}"
        ))
        .await;
    assert_eq!(stored, "NULL", "a role-free card stores no role");
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM v_person_roles WHERE person_id = {id} AND derived_role IS NULL"
        ))
        .await,
        1
    );
    assert_eq!(t.ledger_fingerprint().await, before, "ledger is untouched");
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-08-11-05
async fn when_unit_has_no_owner_then_home_owners_endpoint_returns_empty_owner_full_name() {
    // Sentinel unit number outside the seeded demo units so the insert does not collide.
    const UNOWNED_SENTINEL_UNIT_NO: i64 = 9901;

    let t = TestDb::create("unowned_owner_name").await;
    let site = t.site_id("begonya-sitesi").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, site).await;

    let block_id = t
        .scalar_i64(&format!(
            "SELECT id FROM blocks WHERE site_id = {site} ORDER BY id LIMIT 1"
        ))
        .await;
    t.exec(&format!(
        "INSERT INTO units (block_id, site_id, unit_number, floor, occupancy_status, owner_person_id, tenant_person_id) \
         VALUES ({block_id}, {site}, {UNOWNED_SENTINEL_UNIT_NO}, 1, 'VACANT', NULL, NULL)"
    ))
    .await;

    let (status, body) = call(
        &app,
        "GET",
        &format!("/api/v1/site-admin/home-owners?site_id={site}"),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");

    let units = body.as_array().expect("home-owners array");
    let unowned = units
        .iter()
        .find(|u| u["unit_no"].as_i64() == Some(UNOWNED_SENTINEL_UNIT_NO))
        .expect("unowned sentinel unit in response");
    assert_eq!(unowned["owner_full_name"].as_str(), Some(""));
    assert!(unowned["owner_person_id"].is_null());
    assert_eq!(unowned["occupancy_status"].as_str(), Some("VACANT"));

    let owned = units
        .iter()
        .find(|u| !u["owner_person_id"].is_null())
        .expect("at least one owned unit in response");
    assert!(
        !owned["owner_full_name"].as_str().unwrap_or("").is_empty(),
        "owned unit must still report its owner_full_name: {owned}"
    );

    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn owner_operating_debt_is_not_counted_as_capital_debt() {
    const UNIT_NO: i64 = 9902;

    let t = TestDb::create("balance_split").await;
    let site = t.site_id("begonya-sitesi").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, site).await;
    let block_id = t
        .scalar_i64(&format!(
            "SELECT id FROM blocks WHERE site_id = {site} ORDER BY id LIMIT 1"
        ))
        .await;
    t.exec(&format!(
        "INSERT INTO units (block_id, site_id, unit_number, floor, occupancy_status) \
         VALUES ({block_id}, {site}, {UNIT_NO}, 1, 'OWNER_OCCUPIED')"
    ))
    .await;
    t.exec(&format!(
        "INSERT INTO dues_liabilities (unit_id, period, principal_amount, due_date, status, debtor_type, expense_type) \
         SELECT id, 'Ocak 2026', 1675.00, '2026-01-10', 'PENDING', 'OWNER', 'OPERATIONAL_DUES' \
         FROM units WHERE site_id = {site} AND unit_number = {UNIT_NO}"
    ))
    .await;

    let (status, body) = call(
        &app,
        "GET",
        &format!("/api/v1/site-admin/home-owners?site_id={site}"),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let unit = body
        .as_array()
        .expect("home-owners array")
        .iter()
        .find(|u| u["unit_no"].as_i64() == Some(UNIT_NO))
        .expect("test unit in response");
    let amount = |field: &str| {
        unit[field]
            .as_str()
            .and_then(|v| v.parse::<rust_decimal::Decimal>().ok())
    };
    assert_eq!(
        amount("operational_dues_balance"),
        Some(rust_decimal::Decimal::new(1675, 0)),
        "{unit}"
    );
    assert_eq!(
        amount("capital_dues_balance"),
        Some(rust_decimal::Decimal::ZERO),
        "{unit}"
    );
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn add_unit_member_returns_404_when_unit_does_not_exist() {
    let t = TestDb::create("unit_member_404").await;
    let site = t.site_id("begonya-sitesi").await;
    let state = t.state().await;
    let app = build_router(state.clone());
    let token = manager_token(&app, site).await;

    let person_ref = sitepulse_backend::models::PersonRef::Existing { person_id: 1 };
    let (status, body) = call(
        &app,
        "POST",
        &format!("/api/v1/home-residents/members/999999999?site_id={site}"),
        &token,
        Some(serde_json::json!({
            "person": person_ref,
            "relationship": "SPOUSE"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
    assert_eq!(body["error"]["code"], "NOT_FOUND", "{body}");

    let service_err = sitepulse_backend::services::person_service::PersonService::new(&state)
        .add_unit_member_ref(&site.to_string(), "999999999", &person_ref, "SPOUSE")
        .await
        .expect_err("unknown unit must fail");
    assert!(
        matches!(
            service_err,
            sitepulse_backend::services::person_service::AddUnitMemberError::UnitNotFound(ref id)
                if id == "999999999"
        ),
        "expected UnitNotFound(\"999999999\"), got: {service_err:?}"
    );

    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-12-05-07
async fn add_unit_member_rejects_unit_from_another_site() {
    let t = TestDb::create("unit_member_cross_site").await;
    let site_a = t.site_id("begonya-sitesi").await;
    let site_b = t.site_id("kardelen-rezidans").await;
    let foreign_person = t
        .scalar_i64(&format!(
            "INSERT INTO persons (site_id, full_name) VALUES ({site_b}, 'Site B Owner') RETURNING id"
        ))
        .await;
    let foreign_block = t
        .scalar_i64(&format!(
            "INSERT INTO blocks (site_id, block_name) VALUES ({site_b}, 'CrossSiteBlock') RETURNING id"
        ))
        .await;
    let foreign_unit = t
        .scalar_i64(&format!(
            "INSERT INTO units (block_id, site_id, unit_number, floor, occupancy_status, owner_person_id) \
             VALUES ({foreign_block}, {site_b}, 9902, 1, 'OWNER_OCCUPIED', {foreign_person}) RETURNING id"
        ))
        .await;
    t.exec(&format!(
        "INSERT INTO unit_occupancies (unit_id, person_id, occupancy_type, start_date, is_active) \
         VALUES ({foreign_unit}, {foreign_person}, 'OWNER', CURRENT_DATE, TRUE)"
    ))
    .await;
    let foreign_member = t
        .scalar_i64(&format!(
            "INSERT INTO occupancy_members (occupancy_id, person_id, full_name, relationship) \
             SELECT id, {foreign_person}, 'Site B Member', 'OTHER' FROM unit_occupancies WHERE unit_id = {foreign_unit} RETURNING id"
        ))
        .await;
    let members_before = t
        .scalar_i64(&format!(
            "SELECT count(*) FROM occupancy_members m JOIN unit_occupancies o ON o.id = m.occupancy_id WHERE o.unit_id = {foreign_unit}"
        ))
        .await;

    let site_admin = sitepulse_backend::services::SiteAdminService::new(t.state().await);
    let legacy_add = site_admin
        .add_unit_member(
            &site_a.to_string(),
            &foreign_unit.to_string(),
            "Cross Site Legacy Probe",
            "+905551112244",
            "legacy-probe@example.test",
            "SPOUSE",
        )
        .await
        .expect_err("the legacy service must reject a unit outside the pinned site");
    assert!(
        matches!(
            legacy_add,
            sitepulse_backend::services::SiteAdminError::NotFound(ref message)
                if message == sitepulse_backend::services::site_admin_service::UNIT_NOT_FOUND
        ),
        "expected a non-disclosing unit-not-found error, got {legacy_add:?}"
    );
    let invalid_unit = site_admin
        .add_unit_member(
            &site_a.to_string(),
            "not-a-number",
            "Invalid Unit Probe",
            "+905551112245",
            "invalid-unit@example.test",
            "SPOUSE",
        )
        .await
        .expect_err("malformed unit IDs must be rejected as invalid input");
    assert!(
        matches!(
            invalid_unit,
            sitepulse_backend::services::SiteAdminError::Invalid(_)
        ),
        "expected invalid input instead of not-found or unavailable, got {invalid_unit:?}"
    );
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM persons WHERE site_id = {site_b} AND email = 'legacy-probe@example.test'"
        ))
        .await,
        0,
        "cross-site legacy add must not create a person"
    );

    let app = build_router(t.state().await);
    let token = manager_token(&app, site_a).await;

    let (status, body) = call(
        &app,
        "POST",
        &format!("/api/v1/home-residents/members/{foreign_unit}?site_id={site_a}"),
        &token,
        Some(serde_json::json!({
            "person": {
                "kind": "new",
                "card": {"full_name": "Cross Site Probe", "phone": "+905551112233"}
            },
            "relationship": "SPOUSE"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
    assert_eq!(body["error"]["code"], "NOT_FOUND", "{body}");
    assert_eq!(
        t.scalar_i64(&format!(
            "SELECT count(*) FROM occupancy_members m JOIN unit_occupancies o ON o.id = m.occupancy_id WHERE o.unit_id = {foreign_unit}"
        ))
        .await,
        members_before,
        "cross-site request must not insert into foreign occupancy_members"
    );

    let (status, body) = call(
        &app,
        "DELETE",
        &format!("/api/v1/home-residents/members/{foreign_unit}/{foreign_member}?site_id={site_a}"),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
    let (status, body) = call(
        &app,
        "PUT",
        &format!("/api/v1/home-residents/members/{foreign_unit}/{foreign_member}?site_id={site_a}"),
        &token,
        Some(serde_json::json!({
            "full_name": "Foreign Member Changed",
            "phone": "",
            "email": "",
            "relationship": "OTHER"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
    assert_eq!(
        t.scalar_text(&format!(
            "SELECT full_name FROM occupancy_members WHERE id = {foreign_member}"
        ))
        .await,
        "Site B Member",
        "site A delete/update requests must not mutate a site B member"
    );

    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn describe_db_error_preserves_postgres_detail_through_repository_error() {
    let t = TestDb::create("repo_err_detail").await;
    let fixed_ts = chrono::DateTime::<chrono::Utc>::UNIX_EPOCH;
    let bad_account = sitepulse_backend::models::SiteBankAccount {
        id: String::new(),
        site_id: "999999999".to_string(),
        bank_code: "0046".to_string(),
        bank_name: "Akbank".to_string(),
        iban: "TR330006100519786457841326".to_string(),
        account_holder: "Test Site".to_string(),
        statement_format: sitepulse_backend::models::BankStatementFormat::Mt940,
        is_active: true,
        configured_by: None,
        created_at: fixed_ts,
        updated_at: fixed_ts,
    };

    let err = sitepulse_backend::db::save_site_bank_account(&t.pool, &bad_account)
        .await
        .expect_err("nonexistent site_id must fail foreign key check");
    let described = sitepulse_backend::db::describe_db_error(&err);
    let pg_error = match &err {
        sitepulse_backend::db::RepositoryError::Postgres(pg) => pg
            .as_db_error()
            .expect("the failure must contain a PostgreSQL database error"),
        other => panic!("expected a PostgreSQL repository error, got {other:?}"),
    };
    let detail = pg_error
        .detail()
        .expect("foreign key errors include detail");
    assert!(
        !described.contains("db error")
            && pg_error.constraint() == Some("site_bank_accounts_site_id_fkey")
            && described.contains("site_bank_accounts_site_id_fkey")
            && detail.contains("sites")
            && described.contains(pg_error.message())
            && described.contains(detail),
        "expected the PostgreSQL constraint, key, and relation detail to be preserved; detail: {detail}; described: {described}"
    );

    let occupancy_err = sitepulse_backend::db::occupancy_repository::OccupancyError::from(err);
    assert!(
        matches!(
            occupancy_err,
            sitepulse_backend::db::occupancy_repository::OccupancyError::Storage(ref msg)
                if msg == &described
        ),
        "expected OccupancyError::Storage to preserve described detail, got: {occupancy_err:?}"
    );

    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn pending_account_recovers_first_password_in_postgres() {
    use sitepulse_backend::db::activation_repository::{
        issue_password_reset, tx_store_activation_token,
    };
    let db = TestDb::create("pending_recovery").await;
    let email = db
        .scalar_text(
            "SELECT email FROM users WHERE email LIKE 'manager%@tenant.test' ORDER BY id LIMIT 1",
        )
        .await;
    let conn = db.owner.get().await.expect("connection");
    let row = conn
        .query_one(
            "UPDATE users SET password_hash = NULL WHERE email = $1 RETURNING id, site_id",
            &[&email],
        )
        .await
        .expect("pending account");
    let user_id: i64 = row.get(0);
    let site_id: Option<i64> = row.get(1);
    let expires = chrono::DateTime::parse_from_rfc3339("2099-01-01T00:00:00Z")
        .expect("valid date")
        .with_timezone(&chrono::Utc);
    tx_store_activation_token(
        &conn,
        user_id,
        site_id,
        "ACTIVATE",
        None,
        &auth::token_digest("old-activation"),
        expires,
    )
    .await
    .expect("activation issued");
    issue_password_reset(
        &db.pool,
        &email,
        &auth::token_digest("pending-reset"),
        expires,
    )
    .await
    .expect("recovery issued")
    .expect("eligible account");
    let app = build_router(db.state().await);
    let password = manager_password();
    let (status, _) = call(
        &app,
        "POST",
        "/api/v1/auth/reset-password",
        "",
        Some(serde_json::json!({"token": "pending-reset", "new_password": password})),
    )
    .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    let _session = login(&app, &email, password).await;
    let (status, _) = call(&app, "POST", "/api/v1/auth/activate", "", Some(serde_json::json!({"token": "old-activation", "new_password": "Another-Strong-Password-123"}))).await;
    assert_ne!(status, StatusCode::NO_CONTENT);
    let _session = login(&app, &email, password).await;
    drop(conn);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn recovery_link_cannot_follow_changed_email_in_postgres() {
    use sitepulse_backend::db::activation_repository::{
        confirm_email_change_in_db, issue_password_reset, reset_password_in_db,
        tx_store_activation_token, PasswordResetResult,
    };
    let db = TestDb::create("recovery_email").await;
    let email = db
        .scalar_text(
            "SELECT email FROM users WHERE email LIKE 'manager%@tenant.test' ORDER BY id LIMIT 1",
        )
        .await;
    let digest = auth::token_digest("old-address-token");
    let expires = chrono::DateTime::parse_from_rfc3339("2099-01-01T00:00:00Z")
        .expect("valid date")
        .with_timezone(&chrono::Utc);
    issue_password_reset(&db.pool, &email, &digest, expires)
        .await
        .expect("issued")
        .expect("account");
    assert!(matches!(
        reset_password_in_db(&db.pool, &digest, "new-hash", &email)
            .await
            .expect("policy"),
        PasswordResetResult::PasswordRejected(_)
    ));
    let conn = db.owner.get().await.expect("connection");
    let row = conn
        .query_one("SELECT id, site_id FROM users WHERE email = $1", &[&email])
        .await
        .expect("user");
    let user_id: i64 = row.get(0);
    let site_id: Option<i64> = row.get(1);
    for (token, address) in [
        ("email-change-first", "changed-recovery@tenant.test"),
        ("email-change-back", email.as_str()),
    ] {
        let change_digest = auth::token_digest(token);
        tx_store_activation_token(
            &conn,
            user_id,
            site_id,
            "EMAIL_CHANGE",
            Some(address),
            &change_digest,
            expires,
        )
        .await
        .expect("issue email change");
        confirm_email_change_in_db(&db.pool, &change_digest)
            .await
            .expect("confirm")
            .expect("changed");
    }
    assert_eq!(
        reset_password_in_db(&db.pool, &digest, "new-hash", "Long-Strong-Password-123")
            .await
            .expect("reset"),
        PasswordResetResult::InvalidToken
    );
    conn.execute("UPDATE account_activations SET created_at = created_at - interval '2 minutes' WHERE token_hash = $1", &[&digest]).await.expect("allow retry");
    let fresh = auth::token_digest("fresh-policy-token");
    issue_password_reset(&db.pool, &email, &fresh, expires)
        .await
        .expect("issue fresh")
        .expect("account");
    assert!(matches!(
        reset_password_in_db(&db.pool, &fresh, "new-hash", &email)
            .await
            .expect("policy"),
        PasswordResetResult::PasswordRejected(_)
    ));
    assert_eq!(
        reset_password_in_db(&db.pool, &fresh, "new-hash", "Long-Strong-Password-123")
            .await
            .expect("reset"),
        PasswordResetResult::Reset(user_id)
    );
    drop(conn);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn concurrent_recovery_resend_and_redemption_do_not_deadlock() {
    use sitepulse_backend::db::activation_repository::{
        issue_password_reset, reset_password_in_db,
    };
    let db = TestDb::create("recovery_race").await;
    let email = db
        .scalar_text(
            "SELECT email FROM users WHERE email LIKE 'manager%@tenant.test' ORDER BY id LIMIT 1",
        )
        .await;
    let old = auth::token_digest("recovery-old");
    let new = auth::token_digest("recovery-new");
    let expires = chrono::DateTime::parse_from_rfc3339("2099-01-01T00:00:00Z")
        .expect("valid date")
        .with_timezone(&chrono::Utc);
    issue_password_reset(&db.pool, &email, &old, expires)
        .await
        .expect("issue")
        .expect("account");
    db.owner.get().await.expect("connection").execute("UPDATE account_activations SET created_at = created_at - interval '2 minutes' WHERE token_hash = $1", &[&old]).await.expect("allow resend");
    let mut locker = db.owner.get().await.expect("connection");
    let tx = locker.transaction().await.expect("transaction");
    tx.query_one(
        "SELECT id FROM users WHERE email = $1 FOR UPDATE",
        &[&email],
    )
    .await
    .expect("lock user");
    let pool_a = db.pool.clone();
    let pool_b = db.pool.clone();
    let old_task = tokio::spawn(async move {
        reset_password_in_db(&pool_a, &old, "new-hash", "Long-Strong-Password-123").await
    });
    let email_task = email.clone();
    let new_task =
        tokio::spawn(
            async move { issue_password_reset(&pool_b, &email_task, &new, expires).await },
        );
    tokio::task::yield_now().await;
    tx.commit().await.expect("release lock");
    let (reset, resend) = tokio::time::timeout(std::time::Duration::from_secs(10), async {
        tokio::join!(old_task, new_task)
    })
    .await
    .expect("no deadlock");
    reset.expect("reset task").expect("reset transaction");
    assert!(resend
        .expect("resend task")
        .expect("resend transaction")
        .is_some());
    assert_eq!(db.scalar_i64("SELECT count(*) FROM account_activations WHERE purpose = 'PASSWORD_RESET' AND used_at IS NULL").await, 1);
    drop(locker);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-12-06-07, SC-12-06-08
async fn assigning_a_resident_keeps_the_flats_house_type_and_dues() {
    let t = TestDb::create("assign_keeps_type").await;
    let a = t.site_id("begonya-sitesi").await;
    t.exec(&format!(
        "INSERT INTO house_types (site_id, type_name, dues_amount)
         VALUES ({a}, '2+1', 1250.75), ({a}, '3+1', 1500.50)
         ON CONFLICT (site_id, type_name) DO UPDATE SET dues_amount = EXCLUDED.dues_amount"
    ))
    .await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let url = format!("/api/v1/site-admin/home-owners?site_id={a}");
    // Distinct names, so no card is refused as a possible duplicate.
    let names = [
        "Aylin Demir",
        "Burak Yildiz",
        "Ceyda Ozturk",
        "Deniz Kaplan",
        "Emre Sahin",
        "Fatma Arslan",
    ];
    let assign = |n: u32, extra: serde_json::Value| {
        let mut body = serde_json::json!({
            "block": "Z", "unit_no": 950, "floor": 3, "is_resident": true,
            "owner": {"kind": "new", "card": {
                "full_name": names[n as usize - 1],
                "phone": format!("0532770000{n}"),
                "email": format!("owner{n}@assign.test")}}
        });
        if let (Some(body), Some(extra)) = (body.as_object_mut(), extra.as_object()) {
            body.extend(extra.clone());
        }
        body
    };
    let flat = "FROM units u JOIN blocks b ON b.id = u.block_id
                WHERE u.unit_number = 950 AND b.block_name LIKE 'Z%'";
    let state = format!(
        "SELECT concat_ws('|', u.house_type,
                (SELECT type_name FROM house_types WHERE id = u.house_type_id),
                COALESCE(u.monthly_tariff_override::text, 'none')) {flat}"
    );

    // A new 3+1 flat: the type text and its reference are written together.
    let (status, unit) = call(
        &app,
        "POST",
        &url,
        &token,
        Some(assign(1, serde_json::json!({"house_type": "3+1"}))),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{unit}");
    assert_eq!(t.scalar_text(&state).await, "3+1|3+1|none");

    // Each later assignment starts from the flat standing vacant again.
    // The start date is the site's local day, which can be ahead of the database's UTC one.
    let vacate = "UPDATE unit_ownerships SET is_active = FALSE,
                      end_date = GREATEST(CURRENT_DATE, start_date)
                      WHERE unit_id IN (SELECT id FROM units WHERE unit_number = 950);
                  UPDATE unit_occupancies SET is_active = FALSE,
                      end_date = GREATEST(CURRENT_DATE, start_date)
                      WHERE unit_id IN (SELECT id FROM units WHERE unit_number = 950);
                  UPDATE units SET owner_person_id = NULL, tenant_person_id = NULL,
                      occupancy_status = 'VACANT' WHERE unit_number = 950";

    t.exec_batch(vacate).await;
    // Neither type nor dues sent: the existing flat keeps both.
    let (status, kept) = call(
        &app,
        "POST",
        &url,
        &token,
        Some(assign(2, serde_json::json!({}))),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{kept}");
    assert_eq!(t.scalar_text(&state).await, "3+1|3+1|none");
    assert_eq!(kept["house_type"], "3+1");
    assert_eq!(kept["monthly_dues"], "1500.50");

    t.exec_batch(vacate).await;
    // The flat's current tariff sent without a type is not frozen as an override.
    let (status, same) = call(
        &app,
        "POST",
        &url,
        &token,
        Some(assign(3, serde_json::json!({"monthly_dues": "1500.50"}))),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{same}");
    assert_eq!(t.scalar_text(&state).await, "3+1|3+1|none");

    t.exec_batch(vacate).await;
    // A flat's own override survives an assignment that says nothing about dues.
    t.exec("UPDATE units SET monthly_tariff_override = 1999.99 WHERE unit_number = 950")
        .await;
    let (status, overridden) = call(
        &app,
        "POST",
        &url,
        &token,
        Some(assign(4, serde_json::json!({}))),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{overridden}");
    assert_eq!(t.scalar_text(&state).await, "3+1|3+1|1999.99");
    assert_eq!(overridden["monthly_dues"], "1999.99");

    t.exec_batch(vacate).await;
    // An explicit change moves the text and the reference together.
    let (status, changed) = call(
        &app,
        "POST",
        &url,
        &token,
        Some(assign(5, serde_json::json!({"house_type": "2+1"}))),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{changed}");
    assert_eq!(t.scalar_text(&state).await, "2+1|2+1|1999.99");

    t.exec_batch(vacate).await;
    // A type the site has not defined is kept as text; the flat then has no reference.
    let (status, undefined) = call(
        &app,
        "POST",
        &url,
        &token,
        Some(assign(6, serde_json::json!({"house_type": "Loft"}))),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{undefined}");
    let reference =
        format!("SELECT concat_ws('|', u.house_type, (u.house_type_id IS NULL)::text) {flat}");
    assert_eq!(t.scalar_text(&reference).await, "Loft|true");

    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-12-09-03, SC-12-09-04, SC-12-09-05
async fn importing_into_vacant_bulk_flats_attaches_people_and_keeps_the_flat() {
    let t = TestDb::create("import_vacant").await;
    let a = t.site_id("begonya-sitesi").await;
    t.exec(&format!(
        "INSERT INTO house_types (site_id, type_name, dues_amount) VALUES ({a}, '3+1', 1500.50)
         ON CONFLICT (site_id, type_name) DO UPDATE SET dues_amount = EXCLUDED.dues_amount"
    ))
    .await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let (status, made) = call(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units?site_id={a}"),
        &token,
        Some(
            serde_json::json!({"block_name": "Q-Blok", "start_unit": 1, "end_unit": 3,
                                "floor": 5, "land_share": 7, "house_type": "3+1"}),
        ),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{made}");

    let flats = "FROM units u JOIN blocks b ON b.id = u.block_id WHERE b.block_name LIKE 'Q%'";
    let state_of = |no: u32| {
        format!(
            "SELECT concat_ws('|', u.floor, u.land_share, u.house_type,
                    (SELECT type_name FROM house_types WHERE id = u.house_type_id),
                    COALESCE(u.monthly_tariff_override::text, 'none'),
                    (u.owner_person_id IS NOT NULL)::text, (u.tenant_person_id IS NOT NULL)::text)
             {flats} AND u.unit_number = {no}"
        )
    };
    // Flat 2 stands vacant with its own override.
    t.exec(
        "UPDATE units SET monthly_tariff_override = 900.00 WHERE unit_number = 2
              AND block_id IN (SELECT id FROM blocks WHERE block_name = 'Q-Blok')",
    )
    .await;

    let url = format!("/api/v1/site-admin/persons/import?site_id={a}");
    let csv = "block,unit_no,floor,owner_full_name,owner_email,owner_phone,land_share,monthly_dues,is_resident,tenant_full_name,tenant_email,tenant_phone\n\
        Q,1,,Aylin Demir,aylin@import.test,05327700001,,,evet,,,\n\
        q blok,2,2,Burak Yildiz,burak@import.test,05327700002,9,\"1.500,50\",hayır,Ceyda Ozturk,ceyda@import.test,05327700003\n\
        Q,99,,Deniz Kaplan,deniz@import.test,,,,evet,,,\n";
    let import = |dry_run: bool| serde_json::json!({"csv": csv, "dry_run": dry_run});

    let (status, dry) = call(&app, "POST", &url, &token, Some(import(true))).await;
    assert_eq!(status, StatusCode::OK, "{dry}");
    assert_eq!(dry["invalid"], 0, "{dry}");
    assert!(
        dry["rows"][2]["warnings"][0]
            .as_str()
            .is_some_and(|note| note
                .starts_with("Q-Blok: 99 numaralı daire yok; içe aktarılırsa ")
                && note.contains("tipinde yeni bir daire eklenir")),
        "{dry}"
    );

    let (status, done) = call(&app, "POST", &url, &token, Some(import(false))).await;
    assert_eq!(status, StatusCode::OK, "{done}");
    assert_eq!(done["created"], 3, "{done}");
    assert_eq!(done["rows"][0]["warnings"], serde_json::json!([]));
    // Flat 99's owner gave no phone: none is stored, as on a person card.
    assert_eq!(
        t.scalar_i64(
            "SELECT COUNT(*) FROM persons WHERE email = 'deniz@import.test' AND phone IS NULL"
        )
        .await,
        1
    );
    // Three bulk flats and the one the file asked for; no second block.
    assert_eq!(t.scalar_i64(&format!("SELECT COUNT(*) {flats}")).await, 4);
    assert_eq!(
        t.scalar_text(&state_of(1)).await,
        "5|7|3+1|3+1|none|true|false"
    );
    assert_eq!(
        t.scalar_text(&state_of(2)).await,
        "2|9|3+1|3+1|none|true|true"
    );

    let (_, again) = call(&app, "POST", &url, &token, Some(import(false))).await;
    assert_eq!(again["created"], 0, "{again}");
    assert_eq!(
        again["rows"][0]["errors"][0],
        "Bu satır daha önce içe aktarılmış."
    );

    t.drop_db().await;
}

/// #1817: a later row of the same owner reuses the account the earlier row created.
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn an_imported_owner_of_two_flats_gets_one_account() {
    let t = TestDb::create("import_two_flats").await;
    let a = t.site_id("begonya-sitesi").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let url = format!("/api/v1/site-admin/persons/import?site_id={a}");
    let csv = "block,unit_no,floor,owner_full_name,owner_email,owner_phone,land_share,monthly_dues,is_resident,tenant_full_name,tenant_email,tenant_phone\n\
        Q,1,1,Aylin Demir,aylin@import.test,,,,evet,,,\n\
        Q,2,1,Aylin Demir,aylin@import.test,,,,evet,,,\n";

    let (status, done) = call(
        &app,
        "POST",
        &url,
        &token,
        Some(serde_json::json!({"csv": csv, "dry_run": false})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{done}");
    assert_eq!(done["created"], 2, "{done}");
    assert_eq!(
        t.scalar_i64("SELECT COUNT(*) FROM users WHERE email = 'aylin@import.test'")
            .await,
        1
    );
    assert_eq!(
        t.scalar_i64(
            "SELECT COUNT(*) FROM units u JOIN users x ON x.person_id = u.owner_person_id
             WHERE x.email = 'aylin@import.test'"
        )
        .await,
        2
    );
    t.drop_db().await;
}
