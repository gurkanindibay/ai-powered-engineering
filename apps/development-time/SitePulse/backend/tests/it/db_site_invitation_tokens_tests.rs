//! Site invitation tokens are persisted as SHA-256 digests with site, expiry and
//! revocation/usage metadata, and `POST /api/v1/registration/submit/{slug}` rejects
//! unknown, expired and revoked tokens with HTTP 400 `INVALID_INVITATION` (issue #1315).
//!
//! Needs PostgreSQL and `DB_PASS`; run by the `rust-db-test` gate.

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use axum::Router;
use sitepulse_backend::{
    app::build_router, auth, services::registration_approval_service::RegistrationApprovalService,
    state::AppState,
};
use tower::ServiceExt;

async fn submit(app: &Router, email: &str, token: &str) -> (StatusCode, String) {
    submit_address(app, email, token, "A", 14).await
}

async fn submit_address(
    app: &Router,
    email: &str,
    token: &str,
    block: &str,
    unit_no: i32,
) -> (StatusCode, String) {
    submit_address_as(app, email, token, block, unit_no, false).await
}

async fn submit_address_as(
    app: &Router,
    email: &str,
    token: &str,
    block: &str,
    unit_no: i32,
    is_resident: bool,
) -> (StatusCode, String) {
    let body = serde_json::json!({
        "block": block, "unit_no": unit_no, "floor": 4, "full_name": "Kerem Yilmaz",
        "email": email, "phone": "05321112233", "is_resident": is_resident, "token": token,
    });
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/registration/submit/begonya-sitesi")
                .header("content-type", "application/json")
                .body(Body::from(body.to_string()))
                .unwrap(),
        )
        .await
        .unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
    (status, String::from_utf8_lossy(&bytes).to_string())
}

// covers: SC-04-03-06
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn failed_invitation_usage_update_does_not_publish_registration() {
    let db = crate::test_db::create("site_invite_atomic").await;
    let client = db.owner.get().await.expect("connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site")
        .get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let invite = RegistrationApprovalService::new(state.clone())
        .generate_invitation_link(&site.to_string())
        .await
        .expect("invite");
    client
        .batch_execute(
            "ALTER TABLE invitation_tokens ADD CONSTRAINT test_reject_usage CHECK (use_count = 0)",
        )
        .await
        .expect("install failure");
    let app = build_router(state.clone());
    let email = "atomic-failure@example.com";
    let (status, _) = submit(&app, email, &invite.token).await;
    assert!(!status.is_success());
    let count: i64 = client
        .query_one(
            "SELECT count(*) FROM pending_registrations WHERE email = $1",
            &[&email],
        )
        .await
        .expect("query registrations")
        .get(0);
    assert_eq!(count, 0);
    assert!(!state
        .inner
        .read()
        .await
        .pending_registrations
        .iter()
        .any(|r| r.email == email));
    drop(client);
    db.drop_db().await;
}

// covers: SC-04-03-06
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn site_invitation_token_is_persisted_validated_counted_and_revocable() {
    let db = crate::test_db::create("site_invite_tokens").await;
    let client = db.owner.get().await.expect("connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site")
        .get(0);

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let service = RegistrationApprovalService::new(state.clone());
    let invite = service
        .generate_invitation_link(&site.to_string())
        .await
        .expect("invite generated");
    let digest = auth::token_digest(&invite.token);
    let app = build_router(state);

    // Persisted as a digest (never the raw token) with site and a ~7-day expiry.
    let row = client
        .query_one(
            "SELECT token, site_id, expires_at > now() + interval '6 days 23 hours', \
             expires_at < now() + interval '7 days 1 hour', use_count, revoked_at IS NULL \
             FROM invitation_tokens WHERE token_type = 'SITE' AND site_id = $1",
            &[&site],
        )
        .await
        .expect("persisted token");
    assert_eq!(row.get::<_, String>(0), digest);
    assert_ne!(row.get::<_, String>(0), invite.token);
    assert_eq!(row.get::<_, i64>(1), site);
    assert!(row.get::<_, bool>(2) && row.get::<_, bool>(3));
    assert_eq!(row.get::<_, i32>(4), 0);
    assert!(row.get::<_, bool>(5));

    // Unknown token is rejected.
    let (status, body) = submit(&app, "k1@example.com", "SP-INV-WRONG").await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
    assert!(body.contains("INVALID_INVITATION"), "{body}");

    // Valid token is accepted and its use is counted.
    let (status, body) = submit(&app, "k2@example.com", &invite.token).await;
    assert!(status.is_success(), "{body}");
    let (count, used): (i32, bool) = {
        let r = client
            .query_one(
                "SELECT use_count, last_used_at IS NOT NULL FROM invitation_tokens WHERE token = $1",
                &[&digest],
            )
            .await
            .expect("usage");
        (r.get(0), r.get(1))
    };
    assert_eq!((count, used), (1, true));

    // Expired token is rejected.
    client
        .execute(
            "UPDATE invitation_tokens SET expires_at = now() - interval '1 day' WHERE token = $1",
            &[&digest],
        )
        .await
        .expect("expire");
    let (status, body) = submit(&app, "k3@example.com", &invite.token).await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
    assert!(
        body.contains("INVALID_INVITATION") && body.contains("expired"),
        "{body}"
    );

    // Revoked token is rejected even if it has not expired.
    client
        .execute(
            "UPDATE invitation_tokens SET expires_at = now() + interval '1 day' WHERE token = $1",
            &[&digest],
        )
        .await
        .expect("unexpire");
    let revoked = sitepulse_backend::db::registration_repository::revoke_site_invitation_tokens(
        Some(&db.pool),
        &site.to_string(),
    )
    .await
    .expect("revoke");
    assert_eq!(revoked, 1);
    let (status, body) = submit(&app, "k4@example.com", &invite.token).await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
    assert!(
        body.contains("INVALID_INVITATION") && body.contains("revoked"),
        "{body}"
    );

    drop(client);
    db.drop_db().await;
}

// covers: SC-04-03-07
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_registration_address_does_not_exist_then_submission_is_not_saved_or_counted() {
    let db = crate::test_db::create("site_invite_missing_unit").await;
    let client = db.owner.get().await.expect("connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site")
        .get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let invite = RegistrationApprovalService::new(state.clone())
        .generate_invitation_link(&site.to_string())
        .await
        .expect("invite");
    let app = build_router(state);
    let email = "missing-flat@example.com";
    for (block, number) in [("Z", 99), ("A", 99), ("Z", 14)] {
        let (status, body) = submit_address(&app, email, &invite.token, block, number).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
        assert!(body.contains("existing flat"), "{body}");
    }
    let row = client
        .query_one(
            "SELECT use_count, (SELECT count(*) FROM pending_registrations WHERE email = $2)
             FROM invitation_tokens WHERE token = $1",
            &[&auth::token_digest(&invite.token), &email],
        )
        .await
        .expect("invitation and registrations");
    assert_eq!((row.get::<_, i32>(0), row.get::<_, i64>(1)), (0, 0));
    drop(client);
    db.drop_db().await;
}

// covers: SC-04-03-08
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn duplicate_pending_registration_for_same_email_and_flat_is_rejected() {
    let db = crate::test_db::create("site_invite_duplicate").await;
    let client = db.owner.get().await.expect("connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site")
        .get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let invite = RegistrationApprovalService::new(state.clone())
        .generate_invitation_link(&site.to_string())
        .await
        .expect("invite");
    let app = build_router(state);
    let (first_status, first_body) =
        submit_address(&app, "repeat@example.com", &invite.token, "A", 14).await;
    assert_eq!(first_status, StatusCode::CREATED, "{first_body}");

    let (dup_status, dup_body) =
        submit_address(&app, "REPEAT@example.com", &invite.token, "A Blok", 14).await;
    assert_eq!(dup_status, StatusCode::CONFLICT, "{dup_body}");

    let row = client
        .query_one(
            "SELECT use_count, (SELECT count(*) FROM pending_registrations WHERE lower(email) = 'repeat@example.com')
             FROM invitation_tokens WHERE token = $1",
            &[&auth::token_digest(&invite.token)],
        )
        .await
        .expect("invitation and registrations");
    assert_eq!((row.get::<_, i32>(0), row.get::<_, i64>(1)), (1, 1));
    drop(client);
    db.drop_db().await;
}

// covers: SC-04-03-08
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn db_duplicate_pending_registration_check_rejects_unloaded_row_and_keeps_use_count() {
    let db = crate::test_db::create("site_invite_duplicate_db").await;
    let client = db.owner.get().await.expect("connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("site")
        .get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let invite = RegistrationApprovalService::new(state.clone())
        .generate_invitation_link(&site.to_string())
        .await
        .expect("invite");

    // Insert a pending row directly in SQL without reloading AppState so the DB-side
    // duplicate guard inside save_invited_registration is exercised directly.
    client
        .execute(
            "INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status, submitted_at)
             VALUES ('db-dup-1', $1, 'A', 14, 4, 'Kerem Yilmaz', 'db-repeat@example.com', '05321112233', false, 'PENDING', now())",
            &[&site],
        )
        .await
        .expect("insert existing pending registration");

    let app = build_router(state);
    let (dup_status, dup_body) =
        submit_address(&app, "DB-REPEAT@example.com", &invite.token, "A Blok", 14).await;
    assert_eq!(dup_status, StatusCode::CONFLICT, "{dup_body}");

    let row = client
        .query_one(
            "SELECT use_count, (SELECT count(*) FROM pending_registrations WHERE lower(email) = 'db-repeat@example.com')
             FROM invitation_tokens WHERE token = $1",
            &[&auth::token_digest(&invite.token)],
        )
        .await
        .expect("invitation and registrations");
    assert_eq!((row.get::<_, i32>(0), row.get::<_, i64>(1)), (0, 1));
    drop(client);
    db.drop_db().await;
}

async fn check(app: &Router, body: serde_json::Value) -> (StatusCode, String) {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/public/invitations/check")
                .header("content-type", "application/json")
                .body(Body::from(body.to_string()))
                .unwrap(),
        )
        .await
        .unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
    (status, String::from_utf8_lossy(&bytes).to_string())
}

// covers: SC-04-03-11
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn checking_an_invitation_neither_counts_a_use_nor_consumes_it() {
    let db = crate::test_db::create("invite_check").await;
    let client = db.owner.get().await.expect("connection");
    let row = client
        .query_one(
            "SELECT s.id, u.id FROM sites s JOIN units u ON u.site_id = s.id \
             JOIN unit_occupancies o ON o.unit_id = u.id AND o.is_active AND o.end_date IS NULL \
             WHERE s.slug = 'begonya-sitesi' AND u.deleted_at IS NULL ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("unit");
    let (site, unit): (i64, i64) = (row.get(0), row.get(1));
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let site_invite = RegistrationApprovalService::new(state.clone())
        .generate_invitation_link(&site.to_string())
        .await
        .expect("site invite");
    let unit_invite =
        sitepulse_backend::services::HomeResidentInvitationService::new(state.clone())
            .generate_unit_invite_link(&unit.to_string(), None)
            .await
            .expect("unit invite");
    let app = build_router(state);

    for _ in 0..2 {
        let (status, body) = check(
            &app,
            serde_json::json!({"token": site_invite.token, "site_slug": "begonya-sitesi"}),
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{body}");
        assert!(body.contains(&site_invite.site_name), "{body}");
        let (status, body) = check(
            &app,
            serde_json::json!({
                "token": unit_invite.token,
                "site_slug": "begonya-sitesi",
                "unit_invite": true,
            }),
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{body}");
        assert!(
            body.contains(&format!("D:{}", unit_invite.unit_number)),
            "{body}"
        );
    }
    let row = client
        .query_one(
            "SELECT coalesce(sum(use_count), 0)::bigint, count(*) FROM invitation_tokens \
             WHERE token IN ($1, $2)",
            &[
                &auth::token_digest(&site_invite.token),
                &auth::token_digest(&unit_invite.token),
            ],
        )
        .await
        .expect("tokens");
    assert_eq!(row.get::<_, i64>(0), 0);
    assert_eq!(row.get::<_, i64>(1), 2);

    let (status, body) = check(
        &app,
        serde_json::json!({"token": "SP-HANE-WRONG", "site_slug": "begonya-sitesi", "unit_invite": true}),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
    assert!(body.contains("INVALID_INVITATION"), "{body}");
    drop(client);
    db.drop_db().await;
}

// covers: SC-04-03-15, SC-04-03-17
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_person_card_without_a_login_can_apply_and_be_approved() {
    let db = crate::test_db::create("person_card_apply").await;
    let client = db.owner.get().await.expect("connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug='begonya-sitesi'", &[])
        .await
        .expect("site")
        .get(0);
    let block: i64 = client
        .query_one(
            "SELECT id FROM blocks WHERE site_id=$1 AND block_name='A Blok' LIMIT 1",
            &[&site],
        )
        .await
        .expect("block")
        .get(0);
    let unit: i64 = client.query_one(
        "INSERT INTO units(block_id,site_id,unit_number,floor,occupancy_status) VALUES ($1,$2,9999,1,'VACANT') RETURNING id",
        &[&block, &site],
    ).await.expect("vacant unit").get(0);
    let person: i64 = client.query_one(
        "INSERT INTO persons(site_id,full_name,email,person_type) VALUES ($1,'Kerem Yilmaz','card-applicant@example.com','HOME_OWNER') RETURNING id",
        &[&site],
    ).await.expect("person without login").get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let service = RegistrationApprovalService::new(state.clone());
    let invite = service
        .generate_invitation_link(&site.to_string())
        .await
        .expect("invite");
    let (status, body) = submit_address(
        &build_router(state.clone()),
        "card-applicant@example.com",
        &invite.token,
        "A",
        9999,
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{body}");
    let request: serde_json::Value = serde_json::from_str(&body).expect("response");
    let request_id = request["request_id"].as_str().expect("request id");
    let today = chrono::NaiveDate::from_ymd_opt(2026, 12, 29).expect("date");
    client
        .execute(
            "UPDATE persons SET full_name='Different Name' WHERE id=$1",
            &[&person],
        )
        .await
        .expect("change card name");
    let mismatch = sitepulse_backend::db::registration_repository::approve_registration_in_db(
        Some(&db.pool),
        site,
        request_id,
        None,
        "test-password-hash",
        sitepulse_backend::db::registration_repository::ApprovalDates {
            effective_date: today,
            today,
        },
        None,
    )
    .await;
    assert!(matches!(
        mismatch,
        Err(
            sitepulse_backend::db::registration_repository::RegistrationDbError::PersonNameMismatch
        )
    ));
    client
        .execute(
            "UPDATE persons SET full_name='Kerem Yilmaz' WHERE id=$1",
            &[&person],
        )
        .await
        .expect("restore card name");
    let approval = sitepulse_backend::db::registration_repository::approve_registration_in_db(
        Some(&db.pool),
        site,
        request_id,
        None,
        "test-password-hash",
        sitepulse_backend::db::registration_repository::ApprovalDates {
            effective_date: today,
            today,
        },
        None,
    )
    .await;
    assert!(approval.is_ok());
    assert!(approval.ok().flatten().is_some());
    let row = client.query_one(
        "SELECT u.person_id, (SELECT count(*) FROM persons WHERE site_id=$1 AND email='card-applicant@example.com') FROM users u WHERE u.email='card-applicant@example.com'",
        &[&site],
    ).await.expect("approved login");
    assert_eq!(row.get::<_, i64>(0), person);
    assert_eq!(row.get::<_, i64>(1), 1);
    assert_eq!(
        client
            .query_one("SELECT owner_person_id FROM units WHERE id=$1", &[&unit])
            .await
            .expect("unit")
            .get::<_, i64>(0),
        person
    );
    state.reload_from_db().await.expect("reload approved login");
    let (status, body) = submit_address(
        &build_router(state),
        "card-applicant@example.com",
        &invite.token,
        "A",
        9999,
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");
    let error: serde_json::Value = serde_json::from_str(&body).expect("error response");
    assert_eq!(error["error"]["code"], "ACCOUNT_EXISTS");
    drop(client);
    db.drop_db().await;
}

// covers: SC-04-03-16
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn current_tenant_can_activate_without_changing_occupancy() {
    let db = crate::test_db::create("active_tenant_apply").await;
    let client = db.owner.get().await.expect("connection");
    let row = client.query_one(
        "SELECT b.site_id, b.id, u.owner_person_id FROM blocks b JOIN sites s ON s.id=b.site_id JOIN units u ON u.block_id=b.id WHERE s.slug='begonya-sitesi' AND b.block_name='A Blok' AND u.owner_person_id IS NOT NULL LIMIT 1",
        &[],
    ).await.expect("site and owner");
    let site: i64 = row.get(0);
    let block: i64 = row.get(1);
    let owner: i64 = row.get(2);
    let tenant: i64 = client.query_one(
        "INSERT INTO persons(site_id,full_name,email,person_type) VALUES ($1,'Kerem Yilmaz','tenant-card@example.com','HOME_RESIDENT') RETURNING id",
        &[&site],
    ).await.expect("tenant card").get(0);
    let unit: i64 = client.query_one(
        "INSERT INTO units(block_id,site_id,unit_number,floor,owner_person_id,tenant_person_id,occupancy_status) VALUES ($1,$2,9998,1,$3,$4,'TENANT_OCCUPIED') RETURNING id",
        &[&block, &site, &owner, &tenant],
    ).await.expect("occupied unit").get(0);
    let occupancy: i64 = client.query_one(
        "INSERT INTO unit_occupancies(unit_id,person_id,occupancy_type,start_date,is_active) VALUES ($1,$2,'TENANT',DATE '2026-01-01',TRUE) RETURNING id",
        &[&unit, &tenant],
    ).await.expect("active tenancy").get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let invite = RegistrationApprovalService::new(state.clone())
        .generate_invitation_link(&site.to_string())
        .await
        .expect("invite");
    let (status, body) = submit_address_as(
        &build_router(state),
        "tenant-card@example.com",
        &invite.token,
        "A",
        9998,
        true,
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{body}");
    let request: serde_json::Value = serde_json::from_str(&body).expect("response");
    let today = chrono::NaiveDate::from_ymd_opt(2026, 12, 29).expect("date");
    let result = sitepulse_backend::db::registration_repository::approve_registration_in_db(
        Some(&db.pool),
        site,
        request["request_id"].as_str().expect("request id"),
        None,
        "test-password-hash",
        sitepulse_backend::db::registration_repository::ApprovalDates {
            effective_date: today,
            today,
        },
        None,
    )
    .await;
    assert!(result.is_ok());
    assert!(result.ok().flatten().is_some());
    let row = client.query_one(
        "SELECT u.person_id, oc.id, oc.person_id, oc.start_date, oc.is_active, (SELECT count(*) FROM unit_occupancies WHERE unit_id=$1) FROM users u JOIN unit_occupancies oc ON oc.unit_id=$1 WHERE u.email='tenant-card@example.com'",
        &[&unit],
    ).await.expect("login and occupancy");
    assert_eq!(row.get::<_, i64>(0), tenant);
    assert_eq!(row.get::<_, i64>(1), occupancy);
    assert_eq!(row.get::<_, i64>(2), tenant);
    assert_eq!(
        row.get::<_, chrono::NaiveDate>(3),
        chrono::NaiveDate::from_ymd_opt(2026, 1, 1).expect("start")
    );
    assert!(row.get::<_, bool>(4));
    assert_eq!(row.get::<_, i64>(5), 1);
    drop(client);
    db.drop_db().await;
}

// covers: SC-04-07-05
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn an_empty_unit_invite_reports_no_active_household_and_remains_usable() {
    let db = crate::test_db::create("empty_household").await;
    let client = db.owner.get().await.expect("connection");
    let row = client.query_one(
        "SELECT b.site_id,b.id FROM blocks b JOIN sites s ON s.id=b.site_id WHERE s.slug='begonya-sitesi' AND b.block_name='A Blok' LIMIT 1",
        &[],
    ).await.expect("block");
    let (site, block): (i64, i64) = (row.get(0), row.get(1));
    let unit: i64 = client.query_one(
        "INSERT INTO units(block_id,site_id,unit_number,floor,occupancy_status) VALUES ($1,$2,9998,1,'VACANT') RETURNING id",
        &[&block, &site],
    ).await.expect("vacant unit").get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load state");
    let service = sitepulse_backend::services::HomeResidentInvitationService::new(state.clone());
    assert!(matches!(
        service.generate_unit_invite_link(&unit.to_string(), None).await,
        Err(sitepulse_backend::services::home_resident_invitation_service::InvitationError::NoActiveHousehold)
    ));

    let person: i64 = client
        .query_one(
            "SELECT id FROM persons WHERE site_id=$1 AND deleted_at IS NULL ORDER BY id LIMIT 1",
            &[&site],
        )
        .await
        .expect("site person")
        .get(0);
    let occupancy: i64 = client.query_one(
        "INSERT INTO unit_occupancies(unit_id,person_id,occupancy_type,start_date,is_active) VALUES ($1,$2,'TENANT',CURRENT_DATE,TRUE) RETURNING id",
        &[&unit, &person],
    ).await.expect("active occupancy").get(0);
    let invite = service
        .generate_unit_invite_link(&unit.to_string(), None)
        .await
        .expect("invite");
    client
        .execute(
            "UPDATE unit_occupancies SET is_active=FALSE,end_date=CURRENT_DATE WHERE id=$1",
            &[&occupancy],
        )
        .await
        .expect("close occupancy before redemption");
    let response = build_router(state).oneshot(
        Request::builder().method("POST").uri("/api/v1/home-residents/register")
            .header("content-type", "application/json")
            .body(Body::from(serde_json::json!({
                "token": invite.token, "full_name": "New Resident", "email": "new-resident@example.com"
            }).to_string())).expect("request"),
    ).await.expect("response");
    assert_eq!(response.status(), StatusCode::CONFLICT);
    let body = to_bytes(response.into_body(), 1 << 20).await.expect("body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("error response");
    assert_eq!(json["error"]["code"], "NO_ACTIVE_HOUSEHOLD");
    let count: i64 = client
        .query_one(
            "SELECT count(*) FROM invitation_tokens WHERE token=$1",
            &[&auth::token_digest(&invite.token)],
        )
        .await
        .expect("unconsumed invite")
        .get(0);
    assert_eq!(count, 1);
    drop(client);
    db.drop_db().await;
}
