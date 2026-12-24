//! A site manager's temporary password expires 72 hours after issue (issue #1590).

use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::{DateTime, Duration, TimeZone, Utc};
use sitepulse_backend::{
    app::build_router,
    domain::clock::Clock,
    models::{ChangePasswordRequest, PasswordLoginRequest},
    services::{AuthService, SaasTenantService},
    state::AppState,
};
use std::sync::{Arc, Mutex};
use tower::ServiceExt;

const NEW_PASSWORD: &str = "Begonya-Yonetim-2026!";

#[derive(Debug)]
struct TestClock(Mutex<DateTime<Utc>>);

impl TestClock {
    fn advance(&self, by: Duration) {
        *self.0.lock().expect("clock") += by;
    }
}

impl Clock for TestClock {
    fn now(&self) -> DateTime<Utc> {
        *self.0.lock().expect("clock")
    }
}

fn start() -> DateTime<Utc> {
    Utc.with_ymd_and_hms(2026, 3, 2, 9, 0, 0).unwrap()
}

async fn login(state: &AppState, email: &str, password: &str) -> Result<(String, String), String> {
    AuthService::new(state.clone())
        .authenticate_with_password(PasswordLoginRequest {
            email: email.to_string(),
            password: password.to_string(),
        })
        .await
        .map(|r| (r.access_token, r.refresh_token))
        .map_err(|e| e.to_string())
}

async fn status(
    state: &AppState,
    method: &str,
    uri: &str,
    bearer: &str,
    body: String,
) -> StatusCode {
    let mut request = Request::builder()
        .method(method)
        .uri(uri)
        .header("content-type", "application/json");
    if !bearer.is_empty() {
        request = request.header("authorization", format!("Bearer {bearer}"));
    }
    build_router(state.clone())
        .oneshot(request.body(Body::from(body)).expect("request"))
        .await
        .expect("response")
        .status()
}

async fn expiry_scenario(state: AppState, clock: Arc<TestClock>, site_id: &str) {
    let saas = SaasTenantService::new(state.clone());
    let reset = saas
        .reset_site_admin_password(site_id)
        .await
        .expect("reset");
    let (email, temp) = (reset.admin_email, reset.temporary_password);
    let card = |sites: Vec<sitepulse_backend::models::SaasSiteSummaryDto>| {
        sites
            .into_iter()
            .find(|s| s.primary_manager_email == email)
            .expect("site card")
    };

    clock.advance(Duration::hours(72) - Duration::seconds(1));
    let (access, refresh) = login(&state, &email, &temp).await.expect("before expiry");
    assert_eq!(
        status(&state, "GET", "/api/v1/auth/me", &access, String::new()).await,
        StatusCode::OK
    );
    let before = card(saas.get_all_sites().await);
    assert_eq!(
        before.primary_manager_temporary_password_expires_at,
        Some(start() + Duration::hours(72))
    );
    assert_eq!(
        before.primary_manager_temporary_password_expired,
        Some(false)
    );

    clock.advance(Duration::seconds(1));
    let expired = login(&state, &email, &temp).await.expect_err("expired");
    assert!(expired.contains("süresi doldu"), "{expired}");
    let wrong = login(&state, &email, "Wrong-Password-123")
        .await
        .expect_err("wrong password");
    assert!(!wrong.contains("süresi"), "{wrong}");
    assert_eq!(
        status(&state, "GET", "/api/v1/auth/me", &access, String::new()).await,
        StatusCode::UNAUTHORIZED
    );
    let body = serde_json::json!({ "refresh_token": refresh }).to_string();
    assert_eq!(
        status(&state, "POST", "/api/v1/auth/refresh", "", body).await,
        StatusCode::UNAUTHORIZED
    );
    let change = |current: String| ChangePasswordRequest {
        email: email.clone(),
        current_password: current,
        new_password: NEW_PASSWORD.to_string(),
    };
    let auth = AuthService::new(state.clone());
    assert!(auth.change_password(change(temp)).await.is_err());
    assert_eq!(
        card(saas.get_all_sites().await).primary_manager_temporary_password_expired,
        Some(true)
    );

    let reissued = saas
        .reset_site_admin_password(site_id)
        .await
        .expect("reissue");
    login(&state, &email, &reissued.temporary_password)
        .await
        .expect("reissued password");
    auth.change_password(change(reissued.temporary_password))
        .await
        .expect("change");
    clock.advance(Duration::days(30));
    login(&state, &email, NEW_PASSWORD)
        .await
        .expect("a chosen password does not expire");
    let after = card(saas.get_all_sites().await);
    assert_eq!(after.primary_manager_temporary_password_expires_at, None);
    assert_eq!(after.primary_manager_temporary_password_expired, None);
}

#[tokio::test]
async fn temporary_password_expires_and_can_be_reissued() {
    let clock = Arc::new(TestClock(Mutex::new(start())));
    let state = AppState::new().with_clock(clock.clone());
    expiry_scenario(state, clock, "site-1").await;
}

// covers: SC-03-07-03
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn temporary_password_expiry_is_enforced_with_postgresql() {
    let db = crate::test_db::create("temp_password").await;
    let client = db.owner.get().await.expect("connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site")
        .get(0);

    // Temporary passwords issued before V98 get 72 hours from the migration.
    client
        .batch_execute(
            "UPDATE users SET must_change_password = true, temporary_password_expires_at = NULL
              WHERE role = 'SITE_MANAGER' AND password_hash IS NOT NULL",
        )
        .await
        .expect("legacy rows");
    client
        .batch_execute(include_str!(
            "../../migrations/V98__temporary_password_expiry.sql"
        ))
        .await
        .expect("backfill");
    let row = client
        .query_one(
            "SELECT COUNT(*), COUNT(*) FILTER (WHERE temporary_password_expires_at
                 BETWEEN now() + INTERVAL '71 hours' AND now() + INTERVAL '72 hours')
               FROM users WHERE role = 'SITE_MANAGER' AND password_hash IS NOT NULL",
            &[],
        )
        .await
        .expect("counts");
    assert!(row.get::<_, i64>(0) > 0);
    assert_eq!(row.get::<_, i64>(0), row.get::<_, i64>(1));

    let clock = Arc::new(TestClock(Mutex::new(start())));
    let state = AppState::with_pool(Some(db.pool.clone())).with_clock(clock.clone());
    state.reload_from_db().await.expect("load state");
    expiry_scenario(state, clock, &site.to_string()).await;
}
