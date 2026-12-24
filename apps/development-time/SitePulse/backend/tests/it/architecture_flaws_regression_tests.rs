use crate::support;
// Regression test suite verifying architectural flaw resolutions (AF-01 through AF-10 and NV-01 through NV-07).

use axum::body::Body;
use axum::http::{Request, StatusCode};
use rust_decimal::Decimal;
use sitepulse_backend::{
    app::build_router,
    models::{
        BankTransactionItem, ConfirmReconciliationRequest, PaymentStreamFilter,
        PendingRegistrationResponse, ReconciliationMatch, ReconciliationStatus, RegistrationStatus,
        Role,
    },
    services::PaymentTrackingService,
    state::AppState,
};
use tower::ServiceExt;

#[tokio::test]
async fn test_cross_tenant_reconciliation_confirmation_blocked() {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        // Match belongs to site-1
        inner.reconciliation_queue.push(ReconciliationMatch {
            match_id: "MATCH-SITE1-01".to_string(),
            site_id: "site-1".to_string(),
            transaction: BankTransactionItem {
                transaction_id: "TXN-01".to_string(),
                date: chrono::NaiveDate::from_ymd_opt(2026, 11, 1).unwrap(),
                amount: Decimal::new(1000, 0),
                currency: "TRY".to_string(),
                description: "Aidat".to_string(),
                sender_name: Some("Ali Veli".to_string()),
                sender_iban: None,
                reference_no: None,
            },
            matched_unit_id: Some("d-14".to_string()),
            matched_block: Some("A".to_string()),
            matched_unit_number: Some(14),
            matched_resident_name: Some("Ali Veli".to_string()),
            confidence_score: 100,
            matched_due_id: None,
            outstanding_balance: Some(Decimal::new(1000, 0)),
            amount_matches_balance: true,
            status: ReconciliationStatus::PendingApproval,
            status_code: "ONAY_BEKLIYOR".to_string(),
            notes: None,
            assigned_unit_id: None,
            assigned_debtor_role: None,
        });
    }

    let app = build_router(state.clone());
    // Manager of site-2 attempts to confirm site-1's match
    let token = support::token(&state, "mgr-site-2", Role::SiteManager, "site-2", None).await;
    let payload = ConfirmReconciliationRequest {
        site_id: "site-2".to_string(),
        match_ids: vec!["MATCH-SITE1-01".to_string()],
        matches: vec![],
        optional_message: None,
        remember_sender_iban: None,
        owner_capital_match_ids: Vec::new(),
        debtor_assignments: Default::default(),
    };

    let req = Request::builder()
        .method("POST")
        .uri("/api/v1/bank/statements/confirm-reconciliation")
        .header("authorization", format!("Bearer {}", token))
        .header("content-type", "application/json")
        .body(Body::from(serde_json::to_vec(&payload).unwrap()))
        .unwrap();

    let resp = app.oneshot(req).await.unwrap();
    assert!(matches!(
        resp.status(),
        StatusCode::FORBIDDEN | StatusCode::NOT_FOUND
    ));
}

#[tokio::test]
async fn test_cross_tenant_registration_approval_blocked() {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner
            .pending_registrations
            .push(PendingRegistrationResponse {
                request_id: "req-site-1-99".to_string(),
                site_id: "site-1".to_string(),
                block: "A Blok".to_string(),
                unit_no: 10,
                floor: 3,
                full_name: "Yabanci Basvuru".to_string(),
                email: "yabanci@sitepulse.io".to_string(),
                phone: "05551112233".to_string(),
                is_resident: true,
                status: RegistrationStatus::Pending,
                submitted_at: chrono::Utc::now(),
            });
    }

    let app = build_router(state.clone());
    // Site manager of site-2 attempts to approve site-1's pending application
    let token = support::token(&state, "mgr-site-2", Role::SiteManager, "site-2", None).await;

    let req = Request::builder()
        .method("POST")
        .uri("/api/v1/registration/approve/req-site-1-99")
        .header("authorization", format!("Bearer {}", token))
        .body(Body::empty())
        .unwrap();

    let resp = app.oneshot(req).await.unwrap();
    assert!(matches!(
        resp.status(),
        StatusCode::FORBIDDEN | StatusCode::NOT_FOUND
    ));
}

#[tokio::test]
async fn test_reject_registration_already_processed_blocked() {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner
            .pending_registrations
            .push(PendingRegistrationResponse {
                request_id: "req-already-approved".to_string(),
                site_id: "site-1".to_string(),
                block: "A Blok".to_string(),
                unit_no: 12,
                floor: 3,
                full_name: "Onaylanmis Basvuru".to_string(),
                email: "onayli@sitepulse.io".to_string(),
                phone: "05551112233".to_string(),
                is_resident: true,
                status: RegistrationStatus::Approved,
                submitted_at: chrono::Utc::now(),
            });
    }

    let app = build_router(state.clone());
    let token = support::token(&state, "mgr-site-1", Role::SiteManager, "site-1", None).await;

    let req = Request::builder()
        .method("POST")
        .uri("/api/v1/registration/reject/req-already-approved")
        .header("authorization", format!("Bearer {}", token))
        .body(Body::empty())
        .unwrap();

    let resp = app.oneshot(req).await.unwrap();
    // Cannot reject an application that is already processed (APPROVED)
    assert_eq!(resp.status(), StatusCode::CONFLICT);
}

// covers: SC-04-06-02
#[tokio::test]
async fn test_reject_registration_accepts_optional_reason_body() {
    let state = AppState::new_with_test_fixtures();
    let app = build_router(state.clone());
    let token = support::token(&state, "mgr-site-1", Role::SiteManager, "site-1", None).await;

    // Over-long reason is a bad request and does not reject the request.
    let too_long = serde_json::json!({ "reason": "x".repeat(501) });
    let req = Request::builder()
        .method("POST")
        .uri("/api/v1/registration/reject/req-seed-01")
        .header("authorization", format!("Bearer {}", token))
        .header("content-type", "application/json")
        .body(Body::from(too_long.to_string()))
        .unwrap();
    let resp = app.clone().oneshot(req).await.unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Malformed body is a bad request.
    let req = Request::builder()
        .method("POST")
        .uri("/api/v1/registration/reject/req-seed-01")
        .header("authorization", format!("Bearer {}", token))
        .body(Body::from("not-json"))
        .unwrap();
    let resp = app.clone().oneshot(req).await.unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // A valid reason rejects the request.
    let req = Request::builder()
        .method("POST")
        .uri("/api/v1/registration/reject/req-seed-01")
        .header("authorization", format!("Bearer {}", token))
        .header("content-type", "application/json")
        .body(Body::from(r#"{"reason":"Unit is not part of this site"}"#))
        .unwrap();
    let resp = app.oneshot(req).await.unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn record_payment_rejects_foreign_unit_via_handler_scope() {
    let state = AppState::new_with_test_fixtures();
    let app = build_router(state.clone());
    let token = support::token(&state, "mgr-site-2", Role::SiteManager, "site-2", None).await;

    // Direct foreign unit_id on record_homeowner_payment is rejected by handler TenantScope.
    let payload = serde_json::json!({
        "unit_id": "d-14",
        "amount": "10.00",
        "payment_method": "CREDIT_CARD"
    });

    let req = Request::builder()
        .method("POST")
        .uri("/api/v1/payments/record")
        .header("authorization", format!("Bearer {}", token))
        .header("content-type", "application/json")
        .body(Body::from(serde_json::to_vec(&payload).unwrap()))
        .unwrap();

    let resp = app.oneshot(req).await.unwrap();
    // unit d-14 belongs to site-1, not site-2
    assert!(
        resp.status() == StatusCode::NOT_FOUND
            || resp.status() == StatusCode::FORBIDDEN
            || resp.status() == StatusCode::BAD_REQUEST
    );
}

#[tokio::test]
async fn test_payment_stream_pagination() {
    let state = AppState::new_with_test_fixtures();
    let service = PaymentTrackingService::new(state);

    let filter_p1 = PaymentStreamFilter {
        site_id: Some("site-1".to_string()),
        page: Some(1),
        page_size: Some(2),
        ..Default::default()
    };
    let stream_p1 = service.get_payment_stream(filter_p1).await.unwrap();
    assert!(stream_p1.entries.len() <= 2);

    let filter_p2 = PaymentStreamFilter {
        site_id: Some("site-1".to_string()),
        page: Some(2),
        page_size: Some(2),
        ..Default::default()
    };
    let stream_p2 = service.get_payment_stream(filter_p2).await.unwrap();
    assert!(stream_p2.entries.len() <= 2);
}

/// Issue #1654: a unit names a person, but the lookup matched by number and returned the
/// account or person that happened to share it, so debt notices named a stranger.
// covers: SC-02-04-14
#[tokio::test]
async fn a_debt_notice_names_the_units_own_person_and_reaches_only_them() {
    use sitepulse_backend::{
        domain::kvkk::DeliveryChannel,
        models::{Role, User},
        services::{
            finance_common::{self, Caller},
            notification_service::{Message, NotificationService, Recipient},
        },
        state::AppState,
    };

    let state = AppState::new_with_test_fixtures();
    let mut inner = state.inner.write().await;
    let template: User = inner.users[0].clone();
    let entry = |id: &str, name: &str, person: i64| User {
        id: id.to_string(),
        full_name: name.to_string(),
        person_id: Some(person),
        ..template.clone()
    };
    // Account 2 belongs to person 7; the unit's tenant is person 2, whose account is 9.
    inner.users = vec![
        entry("2", "Ayse Kaya", 7),
        entry("9", "Selin Demir", 2),
        entry("person-7", "Ayse Kaya", 7),
        entry("person-2", "Selin Demir", 2),
    ];
    let mut unit = inner.units[0].clone();
    unit.tenant_user_id = Some("person-2".to_string());

    let debtor = finance_common::debtor_user(&inner, &unit, "TENANT").expect("the tenant is known");
    assert_eq!(
        (debtor.id.as_str(), debtor.full_name.as_str()),
        ("9", "Selin Demir")
    );

    // Without a login the person's own entry is addressed, never account 2.
    inner.users.remove(1);
    let debtor = finance_common::debtor_user(&inner, &unit, "TENANT").expect("the tenant is known");
    assert_eq!(debtor.id, "person-2");

    // The message stored for person 2 reaches the account linked to person 2 only.
    let site = unit.site_id.clone();
    inner.users.push(User {
        id: "9".to_string(),
        full_name: "Selin Demir".to_string(),
        person_id: Some(2),
        ..template.clone()
    });
    drop(inner);
    let service = NotificationService::new(&state);
    let to = Recipient {
        reference: "person-2".into(),
        name: "Selin Demir".into(),
        email: None,
        phone: None,
        has_app: true,
    };
    let message = Message {
        site_id: site.clone(),
        unit_id: None,
        channel: DeliveryChannel::Sms,
        category: "DEBT_REMINDER",
        subject: "Borc".into(),
        body: "Borc".into(),
        dedupe_key: "issue-1654".into(),
        mandatory: false,
    };
    service.deliver(message, &to).await.expect("delivered");
    let caller = |user_id: &str| Caller {
        site_id: site.clone(),
        user_id: user_id.into(),
        email: String::new(),
        role: Role::HomeResident,
        unit_id: None,
    };
    assert!(service.list(&caller("2"), 10).await.is_empty());
    assert_eq!(service.list(&caller("9"), 10).await.len(), 1);
}

/// Issue #1683: the directory lists persons (`person-<id>`) before an account created after
/// start-up, so an account lookup by number named whoever had that person id.
// covers: SC-07-25-15
#[test]
fn an_actor_is_named_after_the_account_not_the_person_with_the_same_number() {
    use sitepulse_backend::{auth, models::User, services::finance_common, state::AppState};

    let state = AppState::new_with_test_fixtures();
    let mut inner = state.inner.blocking_write();
    let template: User = inner.users[0].clone();
    let entry = |id: &str, name: &str| User {
        id: id.to_string(),
        full_name: name.to_string(),
        ..template.clone()
    };
    inner.users = vec![
        entry("person-54", "Elif Aydin"),
        entry("54", "Test Denetci"),
    ];

    assert_eq!(
        finance_common::actor_display_name(&inner, "user:54 auditor@tenant.test"),
        "Test Denetci"
    );
    assert_eq!(
        auth::find_account(&inner.users, "person-54").map(|u| u.full_name.as_str()),
        Some("Elif Aydin")
    );
    inner.users.remove(1);
    assert!(
        auth::find_account(&inner.users, "54").is_none(),
        "a person is never an account"
    );
}
