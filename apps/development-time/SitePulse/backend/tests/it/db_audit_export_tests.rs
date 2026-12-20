//! `GET /api/v1/audit/export` is a protected file download: it needs a recent
//! step-up, masks device columns, escapes CSV, audits filter + row count and
//! stays inside the caller's tenant.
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
    PASSWORD.get_or_init(|| format!("Audit-Export-{}", uuid::Uuid::new_v4()))
}

async fn send(
    app: &Router,
    method: &str,
    uri: &str,
    token: Option<&str>,
    body: Option<serde_json::Value>,
) -> (StatusCode, axum::http::HeaderMap, String) {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(token) = token {
        builder = builder.header("authorization", format!("Bearer {token}"));
    }
    let request = match body {
        Some(json) => builder
            .header("content-type", "application/json")
            .body(Body::from(json.to_string())),
        None => builder.body(Body::empty()),
    }
    .unwrap();
    let resp = app.clone().oneshot(request).await.unwrap();
    let status = resp.status();
    let headers = resp.headers().clone();
    let bytes = to_bytes(resp.into_body(), 4 * 1024 * 1024).await.unwrap();
    (status, headers, String::from_utf8_lossy(&bytes).to_string())
}

// covers: SC-06-08-09
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn audit_export_is_step_up_protected_masked_escaped_and_audited() {
    let db = crate::test_db::create("audit_export").await;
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
            "INSERT INTO audit_events(request_id,actor_kind,actor_id,site_id,action,resource_type,resource_id,outcome,source_ip,user_agent,session_reference) VALUES
             ('e1','USER','actor-1',{site_a},'PAYMENT_REVERSED','payment_receipts','=SUM(1,2)','SUCCESS','203.0.113.9','Probe/1.0 \"quoted\", agent','sess-secret-1'),
             ('e2','USER','actor-2',{site_a},'ROLE_GRANTED','users','r2','SUCCESS',NULL,NULL,NULL),
             ('e3','USER','actor-9',{site_b},'PAYMENT_REVERSED','payment_receipts','other-tenant','SUCCESS','198.51.100.7','Other/2.0','sess-other')"
        ))
        .await
        .expect("seed events");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let app = build_router(state);
    let (status, _, login) = send(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(serde_json::json!({
            "email": format!("manager{site_a}@audit.test"),
            "password": manager_password()
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{login}");
    let login: serde_json::Value = serde_json::from_str(&login).expect("login json");
    let token = login["access_token"].as_str().expect("token").to_string();

    // Without a recent step-up the export is refused and nothing is recorded.
    let (status, _, body) = send(
        &app,
        "GET",
        "/api/v1/audit/export?format=csv",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN, "{body}");
    assert!(body.contains("STEP_UP_REQUIRED"), "{body}");
    let exported: i64 = client
        .query_one(
            "SELECT count(*) FROM audit_events WHERE site_id = $1 AND action = 'AUDIT_LOG_EXPORTED'",
            &[&site_a],
        )
        .await
        .expect("count")
        .get(0);
    assert_eq!(exported, 0);

    let (status, _, body) = send(
        &app,
        "POST",
        "/api/v1/auth/step-up",
        Some(&token),
        Some(serde_json::json!({ "password": manager_password() })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");

    // CSV: attachment headers, masked columns, escaped cells, tenant scope.
    let (status, headers, csv) = send(
        &app,
        "GET",
        "/api/v1/audit/export?format=csv&action_category=PAYMENT",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{csv}");
    assert!(headers["content-type"]
        .to_str()
        .unwrap()
        .starts_with("text/csv"));
    let disposition = headers["content-disposition"].to_str().unwrap();
    assert!(disposition.starts_with("attachment; filename=\"audit-export-"));
    assert!(disposition.ends_with(".csv\""));
    let header_line = csv.lines().next().expect("header");
    for column in ["source_ip", "user_agent", "session_reference"] {
        assert!(!header_line.contains(column), "{column} must be masked");
    }
    for secret in ["203.0.113.9", "sess-secret-1", "Probe/1.0"] {
        assert!(!csv.contains(secret), "{secret} leaked into the export");
    }
    assert!(
        csv.contains("'=SUM(1,2)") || csv.contains("\"'=SUM(1,2)\""),
        "{csv}"
    );
    assert!(!csv.contains("other-tenant"), "tenant leak");
    assert!(csv.contains("PAYMENT_REVERSED"));
    assert!(!csv.contains("ROLE_GRANTED"), "filter must apply");

    // JSON export is masked too.
    let (status, _, json) = send(&app, "GET", "/api/v1/audit/export", Some(&token), None).await;
    assert_eq!(status, StatusCode::OK, "{json}");
    let json: serde_json::Value = serde_json::from_str(&json).expect("json");
    for event in json["events"].as_array().expect("events") {
        for column in ["source_ip", "user_agent", "session_reference"] {
            assert!(event.get(column).is_none(), "{column} must be masked");
        }
    }

    // Sensitive columns need an explicit request AND permission; a site manager has none.
    let (status, _, _) = send(
        &app,
        "GET",
        "/api/v1/audit/export?include_sensitive=true",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let (status, _, _) = send(
        &app,
        "GET",
        "/api/v1/audit/export?format=xml",
        Some(&token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    // The CSV export is audited with its filter summary and row count.
    let recorded: String = client
        .query_one(
            "SELECT changes::text FROM audit_events WHERE site_id = $1 AND action = 'AUDIT_LOG_EXPORTED' AND changes->>'format' = 'csv' ORDER BY event_id DESC LIMIT 1",
            &[&site_a],
        )
        .await
        .expect("export event")
        .get(0);
    let changes: serde_json::Value = serde_json::from_str(&recorded).expect("json");
    assert_eq!(changes["row_count"], 1);
    assert_eq!(changes["include_sensitive"], false);
    assert_eq!(
        changes["filters"],
        serde_json::json!({"action_category":"PAYMENT"})
    );
    drop(client);
    db.drop_db().await;
}
