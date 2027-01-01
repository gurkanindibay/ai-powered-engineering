//! `GET /api/v1/audit/events` hides audit-access events unless asked, keeps
//! recording every read, and stays inside the caller's tenant.
//!
//! Needs PostgreSQL and `DB_PASS`; run by the `rust-db-test` gate.

use std::sync::OnceLock;

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use axum::Router;
use sitepulse_backend::{app::build_router, auth, state::AppState};
use tower::ServiceExt;

fn manager_password() -> &'static str {
    static PASSWORD: OnceLock<String> = OnceLock::new();
    PASSWORD.get_or_init(|| format!("Audit-Manager-{}", uuid::Uuid::new_v4()))
}

async fn login(app: &Router, email: &str) -> String {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    serde_json::json!({ "email": email, "password": manager_password() })
                        .to_string(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
    let json: serde_json::Value = serde_json::from_slice(&bytes).unwrap_or_default();
    assert_eq!(status, StatusCode::OK, "login as {}: {}", email, json);
    json["access_token"].as_str().expect("token").to_string()
}

async fn step_up(app: &Router, token: &str) {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/auth/step-up")
                .header("content-type", "application/json")
                .header("authorization", format!("Bearer {}", token))
                .body(Body::from(
                    serde_json::json!({ "password": manager_password() }).to_string(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK, "step-up");
}

async fn get(app: &Router, uri: &str, token: &str) -> (StatusCode, serde_json::Value) {
    let req = Request::builder()
        .method("GET")
        .uri(uri)
        .header("authorization", format!("Bearer {}", token))
        .body(Body::empty())
        .unwrap();
    let resp = app.clone().oneshot(req).await.unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 4 * 1024 * 1024).await.unwrap();
    (status, serde_json::from_slice(&bytes).unwrap_or_default())
}

fn actions(body: &serde_json::Value) -> Vec<String> {
    body["events"]
        .as_array()
        .expect("events array")
        .iter()
        .map(|e| e["action"].as_str().unwrap_or_default().to_string())
        .collect()
}

// covers: SC-06-08-07
// covers: SC-07-25-25
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn audit_access_events_are_hidden_by_default_but_still_recorded() {
    let db = crate::test_db::create("audit_access").await;
    let hash = auth::hash_password(manager_password()).expect("hash");
    let client = db.owner.get().await.expect("connection");
    client
        .execute(
            "WITH s AS (SELECT id FROM sites WHERE deleted_at IS NULL),
                  p AS (INSERT INTO persons (full_name, email, person_type)
                        SELECT 'Manager ' || id, 'manager' || id || '@audit.test', 'SITE_MANAGER' FROM s
                        RETURNING id, email)
             INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             SELECT s.id, p.id, p.email, $1, 'SITE_MANAGER', FALSE
             FROM s JOIN p ON p.email = 'manager' || s.id || '@audit.test'",
            &[&hash],
        )
        .await
        .expect("seed managers");
    let site_a: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site a")
        .get(0);
    let site_b: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'kardelen-rezidans'", &[])
        .await
        .expect("site b")
        .get(0);
    client
        .batch_execute(&format!(
            "INSERT INTO audit_events(request_id,actor_kind,site_id,action,resource_type,outcome)
             VALUES ('seed-a','SERVICE',{site_a},'PAYMENT_RECORDED','payments','SUCCESS'),
                    ('seed-b','SERVICE',{site_b},'OTHER_TENANT_EVENT','payments','SUCCESS')"
        ))
        .await
        .expect("seed events");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let app = build_router(state);
    let token = login(&app, &format!("manager{}@audit.test", site_a)).await;

    step_up(&app, &token).await;
    // First read is recorded but never shown by default.
    let (status, first) = get(&app, "/api/v1/audit/events", &token).await;
    assert_eq!(status, StatusCode::OK, "{first}");
    let (status, default_list) = get(&app, "/api/v1/audit/events", &token).await;
    assert_eq!(status, StatusCode::OK);
    let default_actions = actions(&default_list);
    assert!(default_actions.contains(&"PAYMENT_RECORDED".to_string()));
    assert!(!default_actions.iter().any(|a| a.starts_with("AUDIT_LOG_")));
    let (_, explicit_false) = get(
        &app,
        "/api/v1/audit/events?include_access_events=false",
        &token,
    )
    .await;
    assert!(!actions(&explicit_false)
        .iter()
        .any(|a| a.starts_with("AUDIT_LOG_")));

    // Opting in shows the access events that every read above recorded.
    let (status, all) = get(
        &app,
        "/api/v1/audit/events?include_access_events=true",
        &token,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let reads = actions(&all)
        .iter()
        .filter(|a| a.as_str() == "AUDIT_LOG_READ")
        .count();
    assert!(reads >= 3, "reads must stay recorded, saw {reads}");

    // An export is not filtered: it keeps the access events, with or without the flag.
    let (status, export) = get(&app, "/api/v1/audit/export", &token).await;
    assert_eq!(status, StatusCode::OK, "{export}");
    assert!(actions(&export).contains(&"AUDIT_LOG_READ".to_string()));

    // Tenant scope holds with and without the flag.
    for uri in [
        "/api/v1/audit/events",
        "/api/v1/audit/events?include_access_events=true",
    ] {
        let (_, body) = get(&app, uri, &token).await;
        assert!(
            !actions(&body).contains(&"OTHER_TENANT_EVENT".to_string()),
            "{uri} leaked another tenant's event"
        );
    }
    drop(client);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn audit_events_resolve_actor_name_inside_the_tenant_only() {
    let db = crate::test_db::create("audit_actor_name").await;
    let hash = auth::hash_password(manager_password()).expect("hash");
    let client = db.owner.get().await.expect("connection");
    client
        .execute(
            "WITH s AS (SELECT id FROM sites WHERE deleted_at IS NULL),
                  p AS (INSERT INTO persons (full_name, email, person_type)
                        SELECT 'Manager ' || id, 'manager' || id || '@audit.test', 'SITE_MANAGER' FROM s
                        RETURNING id, email)
             INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             SELECT s.id, p.id, p.email, $1, 'SITE_MANAGER', FALSE
             FROM s JOIN p ON p.email = 'manager' || s.id || '@audit.test'",
            &[&hash],
        )
        .await
        .expect("seed managers");
    let site_a: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site a")
        .get(0);
    let site_b: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'kardelen-rezidans'", &[])
        .await
        .expect("site b")
        .get(0);
    let manager_a: i64 = client
        .query_one(
            "SELECT id FROM users WHERE email = $1",
            &[&format!("manager{site_a}@audit.test")],
        )
        .await
        .expect("manager a")
        .get(0);
    // Site B's event names a site A user id: the name must not cross tenants.
    client
        .batch_execute(&format!(
            "INSERT INTO audit_events(request_id,actor_kind,actor_id,site_id,action,resource_type,outcome)
             VALUES ('seed-own','USER','{manager_a}',{site_a},'PAYMENT_RECORDED','payments','SUCCESS'),
                    ('seed-svc','SERVICE',NULL,{site_a},'LEDGER_POSTED','ledger','SUCCESS'),
                    ('seed-odd','USER','not-a-number',{site_a},'UNIT_UPDATED','units','SUCCESS'),
                    ('seed-b','USER','{manager_a}',{site_b},'OTHER_TENANT_EVENT','payments','SUCCESS')"
        ))
        .await
        .expect("seed events");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let state_after = state.clone();
    let app = build_router(state);
    let token = login(&app, &format!("manager{}@audit.test", site_a)).await;
    let (status, body) = get(&app, "/api/v1/audit/events", &token).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let name_of = |action: &str| {
        body["events"]
            .as_array()
            .expect("events")
            .iter()
            .find(|e| e["action"] == action)
            .map(|e| e["actor_name"].clone())
    };
    assert_eq!(
        name_of("PAYMENT_RECORDED"),
        Some(serde_json::json!(format!("Manager {site_a}")))
    );
    assert_eq!(name_of("LEDGER_POSTED"), Some(serde_json::Value::Null));
    assert_eq!(name_of("UNIT_UPDATED"), Some(serde_json::Value::Null));
    assert_eq!(name_of("OTHER_TENANT_EVENT"), None, "other tenant leaked");
    assert!(body["events"][0]["site_name"].is_string(), "{body}");
    // The site filter only narrows the caller's own tenant.
    let other = format!("/api/v1/audit/events?scope_site_id={site_b}");
    let (status, filtered) = get(&app, &other, &token).await;
    assert_eq!(status, StatusCode::OK, "{filtered}");
    assert_eq!(filtered["events"], serde_json::json!([]));
    assert!(
        !body.to_string().contains("@audit.test"),
        "email must never be returned"
    );
    // #1750: a deleted site's events are flagged, read by the platform admin
    // because a deleted site's own sessions are refused.
    assert_eq!(body["events"][0]["site_deleted"], false, "{body}");
    client
        .execute(
            "WITH p AS (INSERT INTO persons (full_name, email)
                        VALUES ('Platform Admin', 'platform@audit.test')
                        RETURNING id, email)
             INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             SELECT NULL, id, email, $1, 'SAAS_ADMIN', FALSE FROM p",
            &[&hash],
        )
        .await
        .expect("seed platform admin");
    client
        .batch_execute(&format!(
            "INSERT INTO audit_events(request_id,actor_kind,site_id,action,resource_type,resource_id,outcome)
             VALUES ('seed-del','SERVICE',NULL,'SITE_DELETED','sites','{site_b}','SUCCESS');
             UPDATE sites SET status = 'DELETED', deleted_at = CURRENT_TIMESTAMP WHERE id = {site_b}"
        ))
        .await
        .expect("delete site b");
    state_after.reload_from_db().await.expect("reload state");
    let admin = login(&app, "platform@audit.test").await;
    let (status, platform) = get(&app, &other, &admin).await;
    assert_eq!(status, StatusCode::OK, "{platform}");
    assert_eq!(platform["events"][0]["site_deleted"], true, "{platform}");
    drop(client);
    db.drop_db().await;
}

// covers: SC-06-08-12
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn platform_admin_sees_site_manager_email_change_with_actor_and_masked_values() {
    let db = crate::test_db::create("audit_manager_email").await;
    let hash = auth::hash_password(manager_password()).expect("hash");
    let client = db.owner.get().await.expect("connection");
    let site_a: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site a")
        .get(0);
    let site_b: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'kardelen-rezidans'", &[])
        .await
        .expect("site b")
        .get(0);
    client
        .execute(
            "WITH s AS (SELECT id FROM sites WHERE deleted_at IS NULL),
                  p AS (INSERT INTO persons (full_name, email, person_type)
                        SELECT 'Manager ' || id, 'manager' || id || '@audit.test', 'SITE_MANAGER' FROM s
                        RETURNING id, email)
             INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             SELECT s.id, p.id, p.email, $1, 'SITE_MANAGER', FALSE
             FROM s JOIN p ON p.email = 'manager' || s.id || '@audit.test'",
            &[&hash],
        )
        .await
        .expect("seed managers");
    let admin_id: i64 = client
        .query_one(
            "WITH p AS (INSERT INTO persons (full_name, email)
                        VALUES ('Platform Admin', 'platform@audit.test')
                        RETURNING id, email)
             INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             SELECT NULL, id, email, $1, 'SAAS_ADMIN', FALSE FROM p
             RETURNING id",
            &[&hash],
        )
        .await
        .expect("seed platform admin")
        .get(0);
    let manager_id: i64 = client
        .query_one(
            "SELECT id FROM users WHERE email = $1",
            &[&format!("manager{site_a}@audit.test")],
        )
        .await
        .expect("manager a")
        .get(0);
    client
        .execute(
            "INSERT INTO audit_events(request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes)
             VALUES ('manager-email-change','USER',$1,'SAAS_ADMIN',$2,'SITE_MANAGER_EMAIL_CHANGED','users',$3,'SUCCESS',
                     '{\"before\":{\"email\":\"p***e@sitepulse.test\"},\"after\":{\"email\":\"p***r@sitepulse.test\"}}'::jsonb)",
            &[&admin_id.to_string(), &site_a, &manager_id.to_string()],
        )
        .await
        .expect("seed manager email event");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let app = build_router(state);
    let admin = login(&app, "platform@audit.test").await;
    let (status, all) = get(&app, "/api/v1/audit/events", &admin).await;
    assert_eq!(status, StatusCode::OK, "{all}");
    let event = all["events"]
        .as_array()
        .expect("events")
        .iter()
        .find(|e| e["action"] == "SITE_MANAGER_EMAIL_CHANGED")
        .expect("platform admin sees the site-scoped manager e-mail event");
    assert_eq!(event["actor_name"], "Platform Admin");
    assert_eq!(event["changes"]["before"]["email"], "p***e@sitepulse.test");
    assert_eq!(event["changes"]["after"]["email"], "p***r@sitepulse.test");
    assert_eq!(event["scope_site_id"], serde_json::json!(site_a));

    let (status, chosen) = get(
        &app,
        &format!("/api/v1/audit/events?scope_site_id={site_a}"),
        &admin,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{chosen}");
    assert!(actions(&chosen).contains(&"SITE_MANAGER_EMAIL_CHANGED".to_string()));
    let (status, other) = get(
        &app,
        &format!("/api/v1/audit/events?scope_site_id={site_b}"),
        &admin,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{other}");
    assert!(!actions(&other).contains(&"SITE_MANAGER_EMAIL_CHANGED".to_string()));

    let manager = login(&app, &format!("manager{site_a}@audit.test")).await;
    let (status, own) = get(&app, "/api/v1/audit/events", &manager).await;
    assert_eq!(status, StatusCode::OK, "{own}");
    let manager_event = own["events"]
        .as_array()
        .expect("events")
        .iter()
        .find(|e| e["action"] == "SITE_MANAGER_EMAIL_CHANGED")
        .expect("site manager sees the event");
    assert_eq!(manager_event["actor_name"], "Platform Admin");
    drop(client);
    db.drop_db().await;
}

// covers: SC-06-08-90
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_period_action_is_listed_as_one_row_and_both_type_spellings_match() {
    use sitepulse_backend::audit_filter::{AuditFilter, RawAuditFilter, ONE_ROW_PER_ACTION_SQL};

    let db = crate::test_db::create("audit_one_row").await;
    let client = db.owner.get().await.expect("connection");
    client
        .batch_execute(
            "INSERT INTO audit_events(request_id,actor_kind,action,resource_type,outcome) VALUES
             ('one-row','SERVICE','DUES_PERIOD_REVIEWED','dues_period','SUCCESS'),
             ('one-row','SERVICE','dues_periods.UPDATE','dues_periods','SUCCESS'),
             ('lone','SERVICE','dues_periods.UPDATE','dues_periods','SUCCESS')",
        )
        .await
        .expect("seed events");
    let filter = AuditFilter::parse(&RawAuditFilter {
        resource_type: Some("dues_period".to_string()),
        ..Default::default()
    })
    .expect("filter");
    let (predicates, bound) = filter.predicates(1);
    let sql = format!(
        "SELECT request_id || ' ' || action FROM audit_events e
          WHERE request_id IN ('one-row','lone'){predicates}{ONE_ROW_PER_ACTION_SQL}
          ORDER BY 1"
    );
    let params: Vec<&(dyn tokio_postgres::types::ToSql + Sync)> = bound
        .iter()
        .map(|value| value.as_ref() as &(dyn tokio_postgres::types::ToSql + Sync))
        .collect();

    let listed: Vec<String> = client
        .query(&sql, &params)
        .await
        .expect("list")
        .iter()
        .map(|row| row.get(0))
        .collect();

    assert_eq!(
        listed,
        ["lone dues_periods.UPDATE", "one-row DUES_PERIOD_REVIEWED"]
    );
}
