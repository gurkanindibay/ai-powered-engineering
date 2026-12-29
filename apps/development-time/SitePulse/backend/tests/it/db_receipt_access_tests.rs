//! Receipt access through authenticated routes and a disposable PostgreSQL database.

use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
use sitepulse_backend::{
    app::build_router,
    auth,
    models::{PaymentIntent, ProviderWebhookEvent},
    services::CardPaymentService,
    state::AppState,
};
use tower::ServiceExt;

const PASSWORD: &str = "Receipt-Test-Password-1!";

async fn request(
    app: &Router,
    method: &str,
    uri: &str,
    token: Option<&str>,
    body: serde_json::Value,
) -> (StatusCode, Vec<u8>) {
    let mut builder = Request::builder()
        .method(method)
        .uri(uri)
        .header("content-type", "application/json");
    if let Some(token) = token {
        builder = builder.header("authorization", format!("Bearer {token}"));
    }
    let response = app
        .clone()
        .oneshot(builder.body(Body::from(body.to_string())).expect("request"))
        .await
        .expect("response");
    let status = response.status();
    let bytes = to_bytes(response.into_body(), 1 << 20).await.expect("body");
    (status, bytes.to_vec())
}

async fn login(app: &Router, email: &str) -> String {
    let (status, body) = request(
        app,
        "POST",
        "/api/v1/auth/login",
        None,
        serde_json::json!({"email": email, "password": PASSWORD}),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::OK,
        "login {email}: {}",
        String::from_utf8_lossy(&body)
    );
    serde_json::from_slice::<serde_json::Value>(&body).expect("login JSON")["access_token"]
        .as_str()
        .expect("token")
        .to_string()
}

#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
// covers: SC-01-05-03, SC-07-25-17, SC-07-25-28
async fn tenant_and_site_auditor_can_read_their_authorized_receipts() {
    let db = crate::test_db::create("receipt_access").await;
    let owner = db.owner.get().await.expect("fixture connection");
    let unit = owner.query_one("SELECT u.id, u.site_id, u.owner_person_id, p.id AS tenant FROM units u JOIN persons p ON p.site_id=u.site_id AND p.email='zeynep@example.com' WHERE u.unit_number=14 AND u.deleted_at IS NULL LIMIT 1", &[]).await.expect("seeded unit");
    let unit_id: i64 = unit.get(0);
    let site: i64 = unit.get(1);
    let owner_id: i64 = unit.get(2);
    let tenant_id: i64 = unit.get(3);
    let other_site: i64 = owner
        .query_one(
            "SELECT id FROM sites WHERE id <> $1 AND deleted_at IS NULL LIMIT 1",
            &[&site],
        )
        .await
        .expect("other site")
        .get(0);
    let hash = auth::hash_password(PASSWORD).expect("password hash");
    owner.execute("UPDATE users SET password_hash=$1, must_change_password=FALSE WHERE person_id IN ($2,$3)", &[&hash, &owner_id, &tenant_id]).await.expect("resident passwords");
    owner.execute("INSERT INTO users (site_id,person_id,email,password_hash,role,must_change_password) VALUES ($1,$2,'zeynep@example.com',$3,'HOME_RESIDENT',FALSE)", &[&site, &tenant_id, &hash]).await.expect("tenant login");
    owner
        .execute(
            "UPDATE units SET tenant_person_id=$1 WHERE id=$2",
            &[&tenant_id, &unit_id],
        )
        .await
        .expect("tenant assignment");
    for (site_id, email) in [
        (site, "auditor-receipt@example.test"),
        (other_site, "other-auditor-receipt@example.test"),
    ] {
        owner.execute("WITH p AS (INSERT INTO persons (site_id,full_name,email,person_type) VALUES ($1,'Receipt Auditor',$2,'AUDITOR') RETURNING id) INSERT INTO users (site_id,person_id,email,password_hash,role,must_change_password) SELECT $1,id,$2,$3,'AUDITOR',FALSE FROM p", &[&site_id, &email, &hash]).await.expect("auditor fixture");
    }
    let due: i64 = owner.query_one("INSERT INTO dues_liabilities (unit_id,period,debtor_type,expense_type,principal_amount,due_date,liable_person_id) VALUES ($1,'Receipt joint fixture','TENANT','OPERATIONAL_DUES',100.00,CURRENT_DATE+5,$2) RETURNING id", &[&unit_id, &tenant_id]).await.expect("tenant due").get(0);
    owner.execute("INSERT INTO dues_liability_joint_owners (site_id,due_id,owner_person_id,tenant_person_id,liable_from,liable_through) VALUES ($1,$2,$3,$4,CURRENT_DATE-5,CURRENT_DATE+5)", &[&site, &due, &owner_id, &tenant_id]).await.expect("joint liability");
    let owner_due: i64 = owner
        .query_one(
            "INSERT INTO dues_liabilities (unit_id,period,debtor_type,expense_type,principal_amount,due_date,liable_person_id) VALUES ($1,'Receipt owner fixture','OWNER','OPERATIONAL_DUES',80.00,CURRENT_DATE+5,$2) RETURNING id",
            &[&unit_id, &owner_id],
        )
        .await
        .expect("owner due")
        .get(0);
    let owner_email: String = owner
        .query_one(
            "SELECT email FROM users WHERE person_id=$1 AND site_id=$2",
            &[&owner_id, &site],
        )
        .await
        .expect("owner user")
        .get(0);
    drop(owner);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load fixture");
    let app = build_router(state.clone());
    let owner_token = login(&app, &owner_email).await;
    let (status, dashboard) = request(
        &app,
        "GET",
        &format!("/api/v1/residents/{unit_id}/dashboard"),
        Some(&owner_token),
        serde_json::Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let dashboard: serde_json::Value = serde_json::from_slice(&dashboard).expect("dashboard");
    let dues = dashboard["dues"].as_array().expect("dues");
    let owner_due_id = owner_due.to_string();
    let tenant_due_id = due.to_string();
    let owner_due = dues
        .iter()
        .find(|due| due["id"].as_str() == Some(owner_due_id.as_str()))
        .expect("owner due in dashboard");
    assert_eq!(owner_due["debtor_type"], "OWNER");
    assert!(dashboard["jointly_liable_total"]
        .as_str()
        .and_then(|amount| amount.parse::<rust_decimal::Decimal>().ok())
        .is_some_and(|amount| amount > rust_decimal::Decimal::ZERO));
    assert!(dues
        .iter()
        .all(|row| row["id"].as_str() != Some(tenant_due_id.as_str())));
    let tenant_token = login(&app, "zeynep@example.com").await;
    let auditor_token = login(&app, "auditor-receipt@example.test").await;
    let other_token = login(&app, "other-auditor-receipt@example.test").await;
    let (status, body) = request(
        &app,
        "POST",
        &format!("/api/v1/residents/{unit_id}/payment-intents"),
        Some(&owner_token),
        serde_json::json!({"amount":"100.00", "pays_tenant_liability":true}),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::CREATED,
        "{}",
        String::from_utf8_lossy(&body)
    );
    let intent: PaymentIntent = serde_json::from_slice(&body).expect("intent");
    assert!(intent.pays_tenant_liability);
    let captured = CardPaymentService::new(state.clone())
        .apply_provider_event(ProviderWebhookEvent {
            provider: intent.provider.clone(),
            provider_ref: intent.provider_ref.clone(),
            status: "CAPTURED".into(),
            amount: intent.amount,
            fee_amount: None,
            three_ds_status: None,
            failure_reason: None,
        })
        .await
        .expect("capture");
    let number = captured.receipt_number.expect("receipt");
    for token in [&tenant_token, &auditor_token] {
        let (status, _) = request(
            &app,
            "GET",
            &format!("/api/v1/payments/receipts/{number}"),
            Some(token),
            serde_json::Value::Null,
        )
        .await;
        assert_eq!(status, StatusCode::OK);
        let (status, pdf) = request(
            &app,
            "GET",
            &format!("/api/v1/payments/receipts/{number}/pdf"),
            Some(token),
            serde_json::Value::Null,
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{}", String::from_utf8_lossy(&pdf));
        assert!(pdf.starts_with(b"%PDF"));
    }
    for suffix in ["", "/pdf"] {
        let (status, _) = request(
            &app,
            "GET",
            &format!("/api/v1/payments/receipts/{number}{suffix}"),
            Some(&other_token),
            serde_json::Value::Null,
        )
        .await;
        assert_eq!(status, StatusCode::NOT_FOUND);
    }
    // A previously issued auditor token cannot retain site-wide access after
    // the account's current role changes.
    let owner = db.owner.get().await.expect("role update connection");
    owner
        .execute(
            "UPDATE users SET role='HOME_RESIDENT' WHERE email='auditor-receipt@example.test' AND site_id=$1",
            &[&site],
        )
        .await
        .expect("change auditor role");
    drop(owner);
    let mut stale_claims = auth::verify_token(&auditor_token).expect("original token");
    // Middleware resolves the active site from the session before resource checks.
    stale_claims.site_id = site.to_string();
    let access =
        sitepulse_backend::authorization::resource(&state, &stale_claims, "receipt", &number).await;
    assert!(
        matches!(
            access,
            Err(sitepulse_backend::authorization::SecurityError::NotFound)
        ),
        "{access:?}"
    );
    for suffix in ["", "/pdf"] {
        let (status, _) = request(
            &app,
            "GET",
            &format!("/api/v1/payments/receipts/{number}{suffix}"),
            Some(&auditor_token),
            serde_json::Value::Null,
        )
        .await;
        assert_eq!(status, StatusCode::UNAUTHORIZED);
    }
    // #2114: after the move-out nothing is open, and the tenant still reads her
    // receipt and the statement, but no other part of the flat.
    let owner = db.owner.get().await.expect("fixture connection");
    owner
        .execute(
            "UPDATE units SET tenant_person_id=NULL WHERE id=$1",
            &[&unit_id],
        )
        .await
        .expect("move out");
    owner
        .execute(
            "UPDATE dues_liabilities SET status='CANCELLED' WHERE unit_id=$1 AND liable_person_id=$2 AND status<>'PAID'",
            &[&unit_id, &tenant_id],
        )
        .await
        .expect("close her charges");
    drop(owner);
    state.reload_from_db().await.expect("reload");
    let departed = login(&app, "zeynep@example.com").await;
    for uri in [
        format!("/api/v1/payments/receipts/{number}"),
        format!("/api/v1/payments/receipts/{number}/pdf"),
        format!("/api/v1/residents/{unit_id}/statement"),
    ] {
        let (status, body) =
            request(&app, "GET", &uri, Some(&departed), serde_json::Value::Null).await;
        assert_eq!(
            status,
            StatusCode::OK,
            "{uri}: {}",
            String::from_utf8_lossy(&body)
        );
    }
    let (status, body) = request(
        &app,
        "GET",
        "/api/v1/auth/past-units",
        Some(&departed),
        serde_json::Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let past: serde_json::Value = serde_json::from_slice(&body).expect("past units");
    assert_eq!(past[0]["unit_id"], unit_id.to_string(), "{past}");
    let (status, _) = request(
        &app,
        "GET",
        &format!("/api/v1/residents/{unit_id}/dashboard"),
        Some(&departed),
        serde_json::Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    drop(app);
    drop(state);
    db.drop_db().await;
}
