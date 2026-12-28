//! PostgreSQL-backed end-to-end HTTP tests for SM-5 sole-manager approvals when
//! the manager also has a `person-<id>` card (`v_person_roles.derived_role = 'SITE_MANAGER'`)
//! and no `management_terms` are recorded (#1974).
//!
//! ```text
//! cargo nextest run --locked --profile db --test it -E 'test(/db_sole_manager_approval_tests::/)' --run-ignored ignored-only --test-threads 4
//! ```

use std::sync::OnceLock;

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use axum::Router;
use chrono::Days;
use serde_json::{json, Value};
use sitepulse_backend::{app::build_router, auth, models::Role, state::AppState};
use tower::ServiceExt;

fn test_password() -> &'static str {
    static PASSWORD: OnceLock<String> = OnceLock::new();
    PASSWORD.get_or_init(|| format!("SoleMgr-{}", uuid::Uuid::new_v4()))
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
                    json!({ "email": email, "password": test_password() }).to_string(),
                ))
                .expect("login request"),
        )
        .await
        .expect("login response");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1 << 20).await.expect("body");
    let body: Value = serde_json::from_slice(&bytes).unwrap_or_default();
    assert_eq!(status, StatusCode::OK, "login {}: {}", email, body);
    body["access_token"].as_str().expect("token").to_string()
}

async fn step_up(app: &Router, token: &str) {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/auth/step-up")
                .header("content-type", "application/json")
                .header("authorization", format!("Bearer {token}"))
                .body(Body::from(
                    json!({ "password": test_password() }).to_string(),
                ))
                .expect("step-up request"),
        )
        .await
        .expect("step-up response");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1 << 20).await.expect("body");
    let body: Value = serde_json::from_slice(&bytes).unwrap_or_default();
    assert_eq!(status, StatusCode::OK, "step-up failed: {}", body);
}

async fn get_json(app: &Router, uri: &str, token: &str) -> (StatusCode, Value) {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("GET")
                .uri(uri)
                .header("authorization", format!("Bearer {token}"))
                .body(Body::empty())
                .expect("get request"),
        )
        .await
        .expect("get response");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 2 * 1024 * 1024)
        .await
        .expect("body");
    (status, serde_json::from_slice(&bytes).unwrap_or_default())
}

async fn post_json(app: &Router, uri: &str, token: &str, payload: Value) -> (StatusCode, Value) {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(uri)
                .header("content-type", "application/json")
                .header("authorization", format!("Bearer {token}"))
                .body(Body::from(payload.to_string()))
                .expect("post request"),
        )
        .await
        .expect("post response");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 2 * 1024 * 1024)
        .await
        .expect("body");
    (status, serde_json::from_slice(&bytes).unwrap_or_default())
}

async fn post_empty(app: &Router, uri: &str, token: &str) -> (StatusCode, Value) {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(uri)
                .header("authorization", format!("Bearer {token}"))
                .body(Body::empty())
                .expect("post request"),
        )
        .await
        .expect("post response");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 2 * 1024 * 1024)
        .await
        .expect("body");
    (status, serde_json::from_slice(&bytes).unwrap_or_default())
}

// covers: SC-11-07-11
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn sole_manager_with_person_card_and_no_terms_approves_own_expense_correction_and_waiver_after_step_up_while_two_managers_refuse(
) {
    let db = crate::test_db::create("sole_mgr_person_card").await;
    let hash = auth::hash_password(test_password()).expect("hash");
    let today = crate::support::site_today();
    let overdue = today - Days::new(60);

    let owner = db.owner.get().await.expect("owner connection");
    let site: i64 = owner
        .query_one(
            "INSERT INTO sites (name, slug, status, plan_type, license_end_date)
             VALUES ('Sole Manager Approvals Site', 'sole-mgr-approvals', 'ACTIVE', 'PREMIUM', '2099-01-01')
             RETURNING id",
            &[],
        )
        .await
        .expect("insert site")
        .get(0);
    let block: i64 = owner
        .query_one(
            "INSERT INTO blocks (site_id, block_name, total_floors) VALUES ($1, 'A Blok', 5) RETURNING id",
            &[&site],
        )
        .await
        .expect("insert block")
        .get(0);
    let mgr_person: i64 = owner
        .query_one(
            "INSERT INTO persons (site_id, full_name, email, person_type)
             VALUES ($1, 'Tek Yönetici', 'sole-mgr@tenant.test', 'SITE_MANAGER')
             RETURNING id",
            &[&site],
        )
        .await
        .expect("insert manager person")
        .get(0);
    let _mgr_user: i64 = owner
        .query_one(
            "INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             VALUES ($1, $2, 'sole-mgr@tenant.test', $3, 'SITE_MANAGER', FALSE)
             RETURNING id",
            &[&site, &mgr_person, &hash],
        )
        .await
        .expect("insert manager user")
        .get(0);
    let owner_person: i64 = owner
        .query_one(
            "INSERT INTO persons (site_id, full_name, email, person_type)
             VALUES ($1, 'Kat Maliki', 'owner-sm@tenant.test', 'HOME_OWNER')
             RETURNING id",
            &[&site],
        )
        .await
        .expect("insert owner person")
        .get(0);
    let unit: i64 = owner
        .query_one(
            "INSERT INTO units (block_id, site_id, unit_number, floor, land_share, owner_person_id, house_type)
             VALUES ($1, $2, 1, 1, 10, $3, '2+1')
             RETURNING id",
            &[&block, &site, &owner_person],
        )
        .await
        .expect("insert unit")
        .get(0);
    let mut due_ids = Vec::new();
    for period in ["2026-01", "2026-02", "2026-03", "2026-04", "2026-05"] {
        let due_id: i64 = owner
            .query_one(
                "INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, principal_amount, delay_penalty, due_date, status)
                 VALUES ($1, $2, 'OWNER', 'OPERATIONAL_DUES', 1000.00, 120.00, $3, 'OVERDUE')
                 RETURNING id",
                &[&unit, &period, &overdue],
            )
            .await
            .expect("insert liability")
            .get(0);
        due_ids.push(due_id);
    }
    drop(owner);

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload from db");
    {
        let inner = state.inner.read().await;
        let site_str = site.to_string();
        let mgr_shadow_id = format!("person-{mgr_person}");
        assert!(
            inner.users.iter().any(|u| u.id == mgr_shadow_id
                && u.role == Role::SiteManager
                && u.site_id == site_str),
            "DB reload must include the manager's person-<id> card with derived role SITE_MANAGER"
        );
        assert!(
            !inner.management_terms.iter().any(|t| t.site_id == site_str),
            "site must have no management_terms for this regression test"
        );
    }

    let app = build_router(state.clone());
    let token = login(&app, "sole-mgr@tenant.test").await;

    let (status, vendor) = post_json(
        &app,
        "/api/v1/accounting/vendors",
        &token,
        json!({ "name": "Temiz A.Ş.", "tax_id": "0010180009" }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "vendor: {}", vendor);
    let vendor_id = vendor["id"].as_i64().expect("vendor id");

    let (status, exp1) = post_json(
        &app,
        "/api/v1/accounting/expenses",
        &token,
        json!({
            "vendor_id": vendor_id,
            "invoice_number": "F-DB-SM5-1",
            "invoice_date": today.to_string(),
            "category": "CLEANING",
            "net_amount": "1200.00",
            "vat_amount": "0.00"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "expense: {}", exp1);
    let exp1_id = exp1["id"].as_i64().expect("expense id");

    let (status, corr1) = post_json(
        &app,
        "/api/v1/accrual-corrections",
        &token,
        json!({
            "due_id": due_ids[0].to_string(),
            "kind": "CANCEL",
            "reason": "Duplicate accrual entry"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "correction: {}", corr1);
    let corr1_id = corr1["id"].as_i64().expect("correction id");

    let (status, adj1) = post_json(
        &app,
        "/api/v1/adjustments",
        &token,
        json!({
            "due_id": due_ids[1].to_string(),
            "kind": "PENALTY_WAIVER",
            "reason": "Sole manager late fee waiver"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "waiver: {}", adj1);
    let adj1_id = adj1["id"].as_i64().expect("adjustment id");

    let (status, plan1) = post_json(
        &app,
        "/api/v1/payment-plans",
        &token,
        json!({
            "unit_id": unit.to_string(),
            "due_ids": [due_ids[2].to_string()],
            "installment_count": 2,
            "first_due_date": today.to_string(),
            "grace_days": 5,
            "waive_penalty_on_completion": false
        }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "plan: {}", plan1);
    let plan1_id = plan1["id"].as_i64().expect("plan id");

    // Verify list endpoints surface approve eligibility accurately before step-up.
    let (status, expenses_list) = get_json(&app, "/api/v1/accounting/expenses", &token).await;
    assert_eq!(status, StatusCode::OK);
    let listed_exp = expenses_list
        .as_array()
        .expect("expenses array")
        .iter()
        .find(|e| e["id"].as_i64() == Some(exp1_id))
        .expect("created expense");
    assert_eq!(listed_exp["may_approve"], json!(true));

    let (status, waiting) = get_json(&app, "/api/v1/approvals/waiting", &token).await;
    assert_eq!(status, StatusCode::OK);
    assert!(
        waiting
            .as_array()
            .expect("waiting queues")
            .iter()
            .any(|q| q["queue"] == "EXPENSE_INVOICES" && q["count"].as_u64() == Some(1)),
        "waiting approvals must include sole manager's own expense: {}",
        waiting
    );

    let (status, corr_list) = get_json(&app, "/api/v1/accrual-corrections", &token).await;
    assert_eq!(status, StatusCode::OK);
    let listed_corr = corr_list
        .as_array()
        .expect("corrections array")
        .iter()
        .find(|c| c["id"].as_i64() == Some(corr1_id))
        .expect("created correction");
    assert_eq!(listed_corr["caller_can_approve"], json!(true));

    let (status, adj_list) = get_json(&app, "/api/v1/adjustments", &token).await;
    assert_eq!(status, StatusCode::OK);
    let listed_adj = adj_list
        .as_array()
        .expect("adjustments array")
        .iter()
        .find(|a| a["id"].as_i64() == Some(adj1_id))
        .expect("created waiver");
    assert_eq!(listed_adj["caller_can_approve"], json!(true));

    let (status, approvers) = get_json(&app, "/api/v1/payment-plans/approvers", &token).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(
        approvers.as_array().expect("approvers array").len(),
        0,
        "person-<id> card must not appear as an eligible payment plan approver: {}",
        approvers
    );

    let (status, plan_list) = get_json(&app, "/api/v1/payment-plans", &token).await;
    assert_eq!(status, StatusCode::OK);
    let listed_plan = plan_list
        .as_array()
        .expect("plans array")
        .iter()
        .find(|p| p["id"].as_i64() == Some(plan1_id))
        .expect("created plan");
    assert_eq!(listed_plan["can_decide"], json!(false));

    // Without step-up, sole-manager self-approvals are refused with STEP_UP_REQUIRED.
    let (status, body) = post_empty(
        &app,
        &format!("/api/v1/accounting/expenses/{exp1_id}/approve"),
        &token,
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    assert_eq!(body["error"]["code"], "STEP_UP_REQUIRED");

    let (status, body) = post_json(
        &app,
        &format!("/api/v1/accrual-corrections/{corr1_id}/decide"),
        &token,
        json!({ "approve": true }),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    assert_eq!(body["error"]["code"], "STEP_UP_REQUIRED");

    let (status, body) = post_json(
        &app,
        &format!("/api/v1/adjustments/{adj1_id}/decide"),
        &token,
        json!({ "approve": true }),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    assert_eq!(body["error"]["code"], "STEP_UP_REQUIRED");

    // Step up once, then self-approve expense, correction, and waiver; payment plan stays four-eyes.
    step_up(&app, &token).await;

    let (status, approved_exp) = post_empty(
        &app,
        &format!("/api/v1/accounting/expenses/{exp1_id}/approve"),
        &token,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "approve expense: {}", approved_exp);
    assert_eq!(approved_exp["status"], "APPROVED");
    assert_eq!(approved_exp["approvals"][0]["self_approved"], json!(true));

    let (status, approved_corr) = post_json(
        &app,
        &format!("/api/v1/accrual-corrections/{corr1_id}/decide"),
        &token,
        json!({ "approve": true }),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::OK,
        "approve correction: {}",
        approved_corr
    );
    assert_eq!(approved_corr["status"], "APPROVED");
    assert_eq!(approved_corr["self_approved"], json!(true));

    let (status, approved_adj) = post_json(
        &app,
        &format!("/api/v1/adjustments/{adj1_id}/decide"),
        &token,
        json!({ "approve": true }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "approve waiver: {}", approved_adj);
    assert_eq!(approved_adj["status"], "APPROVED");
    assert_eq!(approved_adj["self_approved"], json!(true));

    let (status, refused_plan) = post_json(
        &app,
        &format!("/api/v1/payment-plans/{plan1_id}/decide"),
        &token,
        json!({ "approve": true }),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::FORBIDDEN,
        "payment plan must still require a second person: {}",
        refused_plan
    );

    // Add a second real manager account, reload from PostgreSQL (simulating backend restart),
    // and verify self-approval is now refused while the second manager can approve the plan.
    let owner = db.owner.get().await.expect("owner connection");
    let mgr2_person: i64 = owner
        .query_one(
            "INSERT INTO persons (site_id, full_name, email, person_type)
             VALUES ($1, 'İkinci Yönetici', 'second-mgr@tenant.test', 'SITE_MANAGER')
             RETURNING id",
            &[&site],
        )
        .await
        .expect("insert second manager person")
        .get(0);
    owner
        .execute(
            "INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             VALUES ($1, $2, 'second-mgr@tenant.test', $3, 'SITE_MANAGER', FALSE)",
            &[&site, &mgr2_person, &hash],
        )
        .await
        .expect("insert second manager user");
    drop(owner);

    let restarted = AppState::with_pool(Some(db.pool.clone()));
    restarted
        .reload_from_db()
        .await
        .expect("reload with 2 managers");
    let app2 = build_router(restarted);
    let token1 = login(&app2, "sole-mgr@tenant.test").await;
    step_up(&app2, &token1).await;

    let (status, exp2) = post_json(
        &app2,
        "/api/v1/accounting/expenses",
        &token1,
        json!({
            "vendor_id": vendor_id,
            "invoice_number": "F-DB-SM5-2",
            "invoice_date": today.to_string(),
            "category": "CLEANING",
            "net_amount": "800.00",
            "vat_amount": "0.00"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "second expense: {}", exp2);
    let exp2_id = exp2["id"].as_i64().expect("exp2 id");
    assert_eq!(exp2["may_approve"], json!(false));

    let (status, _) = post_empty(
        &app2,
        &format!("/api/v1/accounting/expenses/{exp2_id}/approve"),
        &token1,
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    let (status, corr2) = post_json(
        &app2,
        "/api/v1/accrual-corrections",
        &token1,
        json!({
            "due_id": due_ids[3].to_string(),
            "kind": "CANCEL",
            "reason": "Two managers check"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    let corr2_id = corr2["id"].as_i64().expect("corr2 id");
    let (status, corr2_list) = get_json(&app2, "/api/v1/accrual-corrections", &token1).await;
    assert_eq!(status, StatusCode::OK);
    let listed_corr2 = corr2_list
        .as_array()
        .expect("corr2 array")
        .iter()
        .find(|c| c["id"].as_i64() == Some(corr2_id))
        .expect("corr2");
    assert_eq!(listed_corr2["caller_can_approve"], json!(false));
    let (status, _) = post_json(
        &app2,
        &format!("/api/v1/accrual-corrections/{corr2_id}/decide"),
        &token1,
        json!({ "approve": true }),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    let (status, adj2) = post_json(
        &app2,
        "/api/v1/adjustments",
        &token1,
        json!({
            "due_id": due_ids[4].to_string(),
            "kind": "PENALTY_WAIVER",
            "reason": "Two managers waiver check"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    let adj2_id = adj2["id"].as_i64().expect("adj2 id");
    let (status, adj2_list) = get_json(&app2, "/api/v1/adjustments", &token1).await;
    assert_eq!(status, StatusCode::OK);
    let listed_adj2 = adj2_list
        .as_array()
        .expect("adj2 array")
        .iter()
        .find(|a| a["id"].as_i64() == Some(adj2_id))
        .expect("adj2");
    assert_eq!(listed_adj2["caller_can_approve"], json!(false));
    let (status, _) = post_json(
        &app2,
        &format!("/api/v1/adjustments/{adj2_id}/decide"),
        &token1,
        json!({ "approve": true }),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    let (status, approvers2) = get_json(&app2, "/api/v1/payment-plans/approvers", &token1).await;
    assert_eq!(status, StatusCode::OK);
    let approvers2 = approvers2.as_array().expect("approvers2");
    assert_eq!(
        approvers2.len(),
        1,
        "only the second real manager account must appear (no person-<id> cards): {:?}",
        approvers2
    );

    let token2 = login(&app2, "second-mgr@tenant.test").await;
    step_up(&app2, &token2).await;
    let (status, approved_plan) = post_json(
        &app2,
        &format!("/api/v1/payment-plans/{plan1_id}/decide"),
        &token2,
        json!({ "approve": true }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "approve plan: {}", approved_plan);
    assert_eq!(approved_plan["status"], "ACTIVE");

    db.drop_db().await;
}
