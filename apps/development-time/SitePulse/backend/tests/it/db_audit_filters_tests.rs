//! `GET /api/v1/audit/events` and `/audit/export` apply bounded server-side
//! filters, reject invalid ranges, stay inside the caller's tenant and record the
//! filter summary and row count on the audit-access event (issue #1287).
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
    PASSWORD.get_or_init(|| format!("Audit-Filter-{}", uuid::Uuid::new_v4()))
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

fn ids(body: &serde_json::Value) -> Vec<String> {
    body["events"]
        .as_array()
        .expect("events array")
        .iter()
        .map(|e| e["resource_id"].as_str().unwrap_or_default().to_string())
        .collect()
}

fn sorted(mut values: Vec<String>) -> Vec<String> {
    values.sort();
    values
}

// covers: SC-06-08-08
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn audit_filters_are_applied_server_side_validated_and_tenant_scoped() {
    let db = crate::test_db::create("audit_filters").await;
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
    // r1 payment reversed (Jan), r2 payment recorded denied (Feb), r3 role granted (Mar),
    // r4 lowercase table-style action (Mar). Site B repeats r1's shape and must never leak.
    client
        .batch_execute(&format!(
            "INSERT INTO audit_events(request_id,actor_kind,actor_id,site_id,action,resource_type,resource_id,outcome,occurred_at) VALUES
             ('f1','USER','actor-1',{site_a},'PAYMENT_REVERSED','payment_receipts','r1','SUCCESS','2026-01-10T10:00:00Z'),
             ('f2','USER','actor-2',{site_a},'PAYMENT_RECORDED','payment_receipts','r2','DENIED','2026-02-10T10:00:00Z'),
             ('f3','USER','actor-1',{site_a},'ROLE_GRANTED','users','r3','SUCCESS','2026-03-10T10:00:00Z'),
             ('f4','SERVICE',NULL,{site_a},'payments.INSERT','payments','r4','FAILURE','2026-03-11T10:00:00Z'),
             ('g1','USER','actor-1',{site_b},'PAYMENT_REVERSED','payment_receipts','b1','SUCCESS','2026-01-10T10:00:00Z')"
        ))
        .await
        .expect("seed events");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let app = build_router(state);
    let token = login(&app, &format!("manager{}@audit.test", site_a)).await;
    step_up(&app, &token).await;
    let list = |query: &str| format!("/api/v1/audit/events?{query}");

    let (status, all) = get(&app, &list("limit=1000"), &token).await;
    assert_eq!(status, StatusCode::OK, "{all}");
    assert!(!ids(&all).contains(&"b1".to_string()));

    let cases: [(&str, Vec<&str>); 9] = [
        ("action=PAYMENT_REVERSED", vec!["r1"]),
        ("action_category=PAYMENT", vec!["r1", "r2"]),
        ("action_category=payments", vec!["r4"]),
        ("actor=actor-1", vec!["r1", "r3"]),
        ("outcome=DENIED", vec!["r2"]),
        ("resource_type=payment_receipts", vec!["r1", "r2"]),
        ("resource_type=payment_receipts&resource_id=r2", vec!["r2"]),
        (
            "from=2026-02-01T00:00:00Z&to=2026-03-11T00:00:00Z",
            vec!["r2", "r3"],
        ),
        (
            "from=2026-01-01T00:00:00Z&to=2026-04-01T00:00:00Z&actor=actor-1&outcome=SUCCESS&action_category=PAYMENT",
            vec!["r1"],
        ),
    ];
    for (query, expected) in cases {
        let (status, body) = get(&app, &list(query), &token).await;
        assert_eq!(status, StatusCode::OK, "{query}: {body}");
        assert_eq!(
            sorted(ids(&body)),
            sorted(expected.iter().map(ToString::to_string).collect()),
            "{query}"
        );
    }

    // A filter stays combinable with the cursor and the access-event switch.
    let (_, page) = get(&app, &list("action_category=PAYMENT&limit=1"), &token).await;
    assert_eq!(ids(&page), vec!["r2".to_string()]);
    let cursor = page["events"][0]["event_id"].as_i64().expect("event id");
    let (_, next) = get(
        &app,
        &list(&format!("action_category=PAYMENT&limit=1&before={cursor}")),
        &token,
    )
    .await;
    assert_eq!(ids(&next), vec!["r1".to_string()]);
    let (_, access) = get(
        &app,
        &list("include_access_events=true&action=AUDIT_LOG_READ"),
        &token,
    )
    .await;
    assert!(!actions(&access).is_empty());
    assert!(actions(&access).iter().all(|a| a == "AUDIT_LOG_READ"));

    // Invalid, unbounded, inverted or over-long ranges and bad values are 400s.
    for query in [
        "from=2026-01-01T00:00:00Z",
        "to=2026-01-01T00:00:00Z",
        "from=2026-02-01T00:00:00Z&to=2026-01-01T00:00:00Z",
        "from=2026-01-01T00:00:00Z&to=2026-06-01T00:00:00Z",
        "from=yesterday&to=today",
        "outcome=MAYBE",
        "action_category=PAY%25",
    ] {
        for path in ["events", "export"] {
            let (status, _) = get(&app, &format!("/api/v1/audit/{path}?{query}"), &token).await;
            assert_eq!(status, StatusCode::BAD_REQUEST, "{path}?{query}");
        }
    }

    // Another tenant's data never matches, whatever the filter.
    let (_, other) = get(&app, &list("resource_id=b1"), &token).await;
    assert!(ids(&other).is_empty());

    // An export records its filter summary and row count.
    let (status, export) = get(
        &app,
        "/api/v1/audit/export?action_category=PAYMENT&outcome=SUCCESS",
        &token,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{export}");
    assert_eq!(ids(&export), vec!["r1".to_string()]);
    let recorded: String = client
        .query_one(
            "SELECT changes::text FROM audit_events WHERE site_id = $1 AND action = 'AUDIT_LOG_EXPORTED' ORDER BY event_id DESC LIMIT 1",
            &[&site_a],
        )
        .await
        .expect("export event")
        .get(0);
    let changes: serde_json::Value = serde_json::from_str(&recorded).expect("json");
    assert_eq!(changes["row_count"], 1);
    assert_eq!(
        changes["filters"],
        serde_json::json!({"action_category":"PAYMENT","outcome":"SUCCESS"})
    );
    drop(client);
    db.drop_db().await;
}
