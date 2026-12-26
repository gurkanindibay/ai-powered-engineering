//! PostgreSQL round trips of the resident community records a manager acts on:
//! announcements (#1646) and fault reports (#1667).

use axum::http::StatusCode;
use sitepulse_backend::app::build_router;
use sitepulse_backend::db::announcement_repository::AnnouncementChange;
use sitepulse_backend::services::finance_store::FinanceStore;

use crate::db_person_api_tests::{call, manager_token, TestDb};

#[tokio::test]
#[ignore = "requires PostgreSQL"]
// covers: SC-02-05-03, SC-02-05-04, SC-02-05-06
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
        Some(
            serde_json::json!({"site_id": a.to_string(), "title": "Su kesintisi", "body": "Salı"}),
        ),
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
    assert!(listed["items"][0]["edited_at"].is_string(), "{listed}");

    // An edit that read the announcement before the withdrawal and writes after it.
    let stale = t.state().await;
    let withdraw = format!("{one}?site_id={a}");
    let (status, gone) = call(&app, "DELETE", &withdraw, &token, None).await;
    assert_eq!(status, StatusCode::OK, "{gone}");
    let (status, again) = call(&app, "DELETE", &withdraw, &token, None).await;
    assert_eq!(status, StatusCode::NOT_FOUND, "{again}");
    let (_, listed) = call(&app, "GET", &listed_url, &token, None).await;
    assert_eq!(listed["count"], 0, "{listed}");

    let written = FinanceStore::new(&stale)
        .change_announcement(
            &a.to_string(),
            made["id"].as_i64().expect("id"),
            AnnouncementChange::Edit {
                title: "Su kesintisi".into(),
                body: "Perşembe".into(),
                at: chrono::DateTime::UNIX_EPOCH,
            },
            "stale-editor",
            "ANNOUNCEMENT_EDITED",
            serde_json::json!({}),
        )
        .await
        .expect("stale edit");
    assert!(!written, "a withdrawn announcement is not editable");
    for app in [app, build_router(t.state().await)] {
        let token = manager_token(&app, a).await;
        let (_, listed) = call(&app, "GET", &listed_url, &token, None).await;
        assert_eq!(listed["count"], 0, "{listed}");
    }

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

#[tokio::test]
#[ignore = "requires PostgreSQL"]
// covers: SC-01-04-10
async fn the_managers_status_and_note_on_a_fault_report_reach_the_flat() {
    let t = TestDb::create("issue_reports").await;
    let a = t.site_id("begonya-sitesi").await;
    let unit = t
        .scalar_i64(&format!(
            "SELECT MIN(u.id) FROM units u JOIN blocks b ON b.id = u.block_id WHERE b.site_id = {a}"
        ))
        .await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let flat_url = format!("/api/v1/residents/{unit}/issue-reports");
    let (status, filed) = call(
        &app,
        "POST",
        &flat_url,
        &token,
        Some(serde_json::json!({"category": "Asansör", "description": "Asansör takılıyor"})),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{filed}");

    let (status, done) = call(
        &app,
        "POST",
        &format!(
            "/api/v1/resident-requests/issue-reports/{}/status",
            filed["id"]
        ),
        &token,
        Some(serde_json::json!({"status": "IN_PROGRESS", "note": "Usta yarın gelecek"})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{done}");

    // A fresh state reads the answer back from the database.
    let app = build_router(t.state().await);
    let token = manager_token(&app, a).await;
    let (_, listed) = call(&app, "GET", &flat_url, &token, None).await;
    assert_eq!(listed[0]["status"], "IN_PROGRESS", "{listed}");
    assert_eq!(listed[0]["status_note"], "Usta yarın gelecek", "{listed}");
    assert_eq!(
        t.scalar_i64(
            "SELECT COUNT(*) FROM audit_events
              WHERE action = 'ISSUE_REPORT_STATUS_CHANGED' AND changes->>'status' = 'IN_PROGRESS'"
        )
        .await,
        1
    );
    t.drop_db().await;
}
