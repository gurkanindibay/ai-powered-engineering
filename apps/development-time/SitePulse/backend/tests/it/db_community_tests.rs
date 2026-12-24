//! PostgreSQL round trips of the resident community records a manager acts on:
//! announcements (#1646).

use axum::http::StatusCode;
use sitepulse_backend::app::build_router;

use crate::db_person_api_tests::{call, manager_token, TestDb};

#[tokio::test]
#[ignore = "requires PostgreSQL"]
// covers: SC-02-05-03, SC-02-05-04
async fn a_manager_edits_and_withdraws_a_published_announcement() {
    let t = TestDb::create("announcements").await;
    let a = t.site_id("begonya-sitesi").await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let url = "/api/v1/announcements";
    let (status, made) = call(
        &app,
        "POST",
        url,
        &token,
        Some(serde_json::json!({"site_id": a.to_string(), "title": "Su kesintisi", "body": "Salı"})),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{made}");
    let one = format!("{url}/{}", made["id"]);

    let (status, done) = call(
        &app,
        "PUT",
        &one,
        &token,
        Some(serde_json::json!({"site_id": a.to_string(), "title": "Su kesintisi", "body": "Çarşamba"})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{done}");
    let listed_url = format!("{url}?site_id={a}");
    // A fresh state reads the edit back from the database.
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let (_, listed) = call(&app, "GET", &listed_url, &token, None).await;
    assert_eq!(listed["items"][0]["body"], "Çarşamba", "{listed}");

    let withdraw = format!("{one}?site_id={a}");
    let (status, gone) = call(&app, "DELETE", &withdraw, &token, None).await;
    assert_eq!(status, StatusCode::OK, "{gone}");
    let (status, again) = call(&app, "DELETE", &withdraw, &token, None).await;
    assert_eq!(status, StatusCode::NOT_FOUND, "{again}");
    let (_, listed) = call(&app, "GET", &listed_url, &token, None).await;
    assert_eq!(listed["count"], 0, "{listed}");

    // Soft delete: the row stays, and both changes are in the audit log.
    assert_eq!(
        t.scalar_i64("SELECT COUNT(*) FROM notifications WHERE withdrawn_at IS NOT NULL")
            .await,
        1
    );
    assert_eq!(
        t.scalar_i64(
            "SELECT COUNT(*) FROM audit_events
              WHERE action IN ('ANNOUNCEMENT_EDITED', 'ANNOUNCEMENT_WITHDRAWN')"
        )
        .await,
        2
    );
    t.drop_db().await;
}
