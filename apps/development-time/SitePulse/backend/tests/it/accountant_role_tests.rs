//! Accountant role, site assignment, contact redaction, and close authority tests (RL-1, RL-4, CL-3, PM-1).

use axum::body::{to_bytes, Body};
use axum::http::{Method, Request, StatusCode};
use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde_json::{json, Value};
use sitepulse_backend::app::build_router;
use sitepulse_backend::models::*;
use sitepulse_backend::security;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::fiscal_year_service;
use sitepulse_backend::state::AppState;
use tower::ServiceExt;

fn site(id: &str, name: &str) -> Site {
    Site {
        id: id.to_string(),
        name: name.to_string(),
        city: String::new(),
        address: "Istanbul".to_string(),
        slug: format!("site-{id}"),
        status: SiteStatus::Active,
        plan_type: PlanType::Standard,
        license_end_date: NaiveDate::from_ymd_opt(2027, 12, 31).unwrap(),
        timezone: "Europe/Istanbul".to_string(),
        proration_enabled: false,
        auto_close_enabled: false,
        auto_close_day: 10,
        max_open_periods: 3,
        fiscal_year_start_month: 1,
        fiscal_year_start_effective_on: None,
        tax_id: None,
        tax_office: None,
    }
}

fn fixed_now() -> DateTime<Utc> {
    NaiveDate::from_ymd_opt(2026, 10, 1)
        .unwrap()
        .and_hms_opt(12, 0, 0)
        .unwrap()
        .and_utc()
}

fn user_record(id: &str, email: &str, role: Role, site_id: &str) -> User {
    User {
        id: id.to_string(),
        email: email.to_string(),
        password_hash: Some("hash".to_string()),
        auth_provider: AuthProvider::default(),
        google_sub: None,
        avatar_url: None,
        full_name: format!("User {id}"),
        phone: "5550000000".to_string(),
        role,
        site_id: site_id.to_string(),
        must_change_password: false,
        created_at: fixed_now(),
        person_id: None,
    }
}

fn open_period(id: &str, site_id: &str, period_name: &str) -> DuesPeriod {
    DuesPeriod {
        id: id.to_string(),
        site_id: site_id.to_string(),
        period_name: period_name.to_string(),
        due_date: NaiveDate::from_ymd_opt(2026, 10, 15).unwrap(),
        status: DuesPeriodStatus::Active,
        review_status: sitepulse_domain::domain::PeriodReviewStatus::AwaitingReview,
        created_at: None,
    }
}

async fn send_json(
    app: &axum::Router,
    method: Method,
    uri: &str,
    token: &str,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let req_builder = Request::builder()
        .method(method)
        .uri(uri)
        .header("authorization", format!("Bearer {token}"))
        .header("content-type", "application/json");
    let req = match body {
        Some(v) => req_builder.body(Body::from(v.to_string())).unwrap(),
        None => req_builder.body(Body::empty()).unwrap(),
    };
    let resp = app.clone().oneshot(req).await.unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1024 * 1024).await.unwrap();
    let json = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    (status, json)
}

// covers: SC-07-16-01
#[tokio::test]
async fn when_accountant_switches_among_assigned_sites_then_unassigned_site_is_refused() {
    let state = AppState::new();
    let accountant = user_record("usr-acc-1", "acc@example.test", Role::Accountant, "1");
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("1", "Site One"));
        inner.sites.push(site("2", "Site Two"));
        inner.sites.push(site("3", "Site Three"));
        inner.sites.push(site("4", "Site Four"));
        inner.users.push(accountant.clone());
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: "usr-acc-1".to_string(),
            site_id: "2".to_string(),
            role: Role::Accountant,
        });
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: "usr-acc-1".to_string(),
            site_id: "3".to_string(),
            role: Role::Accountant,
        });
        inner
            .dues_periods
            .push(open_period("period-s2", "2", "2026-10"));
    }

    crate::accountant_fixtures::record_agreements(&state).await;
    let creds = security::create(&state, &accountant, None).await.unwrap();
    let app = build_router(state.clone());

    let (status, sites_json) = send_json(
        &app,
        Method::GET,
        "/api/v1/auth/sites",
        &creds.access_token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let listed = sites_json.as_array().unwrap();
    assert_eq!(listed.len(), 3);

    let (status, switched) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/switch-site",
        &creds.access_token,
        Some(json!({ "site_id": "2" })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(switched["site_id"], "2");

    let (status, periods) = send_json(
        &app,
        Method::GET,
        "/api/v1/dues/periods",
        &creds.access_token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(periods.as_array().unwrap().len(), 1);
    assert_eq!(periods[0]["id"], "period-s2");

    let (status, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/switch-site",
        &creds.access_token,
        Some(json!({ "site_id": "3" })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);

    let (status, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/switch-site",
        &creds.access_token,
        Some(json!({ "site_id": "4" })),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
}

// covers: SC-07-16-02
#[tokio::test]
async fn when_accountant_reads_residents_without_and_with_case_grant_then_contact_data_is_gated() {
    let state = AppState::new();
    let manager = user_record("usr-mgr-1", "mgr@example.test", Role::SiteManager, "10");
    let accountant = user_record("usr-acc-1", "acc@example.test", Role::Accountant, "10");
    let owner = user_record("usr-own-1", "ayse@example.test", Role::HomeOwner, "10");
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10", "Site Ten"));
        inner.users.push(manager.clone());
        inner.users.push(accountant.clone());
        inner.users.push(User {
            full_name: "Ayse Yilmaz".to_string(),
            phone: "5551234567".to_string(),
            ..owner
        });
        inner.units.push(IndependentUnit {
            id: "d-140".to_string(),
            site_id: "10".to_string(),
            block_id: "blk-10".to_string(),
            unit_number: 14,
            floor: 2,
            land_share: 10,
            owner_user_id: Some("usr-own-1".to_string()),
            tenant_user_id: None,
            virtual_iban: None,
            house_type: None,
            monthly_tariff_override: None,
            created_on: None,
        });
        inner.finance.cases.push(CollectionCase {
            id: 42,
            site_id: "10".to_string(),
            unit_id: "d-140".to_string(),
            debtor_type: "OWNER".to_string(),
            due_ids: vec![],
            opened_amount: Decimal::new(50000, 2),
            status: "OPEN".to_string(),
            lawyer_name: None,
            lawyer_contact: None,
            lawyer_token_digest: None,
            lawyer_token_expires_at: None,
            opened_by: "usr-mgr-1".to_string(),
            opened_at: fixed_now(),
            closed_at: None,
            note: None,
        });
    }

    crate::accountant_fixtures::record_agreements(&state).await;
    let mgr_creds = security::create(&state, &manager, None).await.unwrap();
    let acc_creds = security::create(&state, &accountant, None).await.unwrap();
    let app = build_router(state.clone());

    let (status, owners) = send_json(
        &app,
        Method::GET,
        "/api/v1/site-admin/home-owners",
        &acc_creds.access_token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(owners[0]["owner_full_name"], "Ayse Yilmaz");
    assert_eq!(owners[0]["email"], "");
    assert_eq!(owners[0]["phone"], "");

    let (status, grant) = send_json(
        &app,
        Method::POST,
        "/api/v1/collections/cases/42/accountant-contact-access",
        &mgr_creds.access_token,
        Some(json!({
            "accountant_id": "usr-acc-1",
            "duration_hours": 24,
            "reason": "Legal debt collection notice"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let grant_id = grant["id"].as_str().unwrap().to_string();

    let (status, owners_with_grant) = send_json(
        &app,
        Method::GET,
        "/api/v1/site-admin/home-owners?case_id=42",
        &acc_creds.access_token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(owners_with_grant[0]["email"], "ayse@example.test");
    assert_eq!(owners_with_grant[0]["phone"], "5551234567");

    let (status, _) = send_json(
        &app,
        Method::DELETE,
        &format!("/api/v1/collections/cases/42/accountant-contact-access/{grant_id}"),
        &mgr_creds.access_token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);

    let (status, owners_revoked) = send_json(
        &app,
        Method::GET,
        "/api/v1/site-admin/home-owners?case_id=42",
        &acc_creds.access_token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(owners_revoked[0]["email"], "");
    assert_eq!(owners_revoked[0]["phone"], "");
}

// covers: SC-07-16-03
#[tokio::test]
async fn when_site_has_assigned_accountant_then_only_accountant_closes_else_manager_fallback() {
    let state = AppState::new();
    let manager_s1 = user_record("usr-mgr-1", "mgr1@example.test", Role::SiteManager, "10");
    let accountant = user_record("usr-acc-1", "acc@example.test", Role::Accountant, "10");
    let manager_s2 = user_record("usr-mgr-2", "mgr2@example.test", Role::SiteManager, "20");
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10", "Site Ten"));
        inner.sites.push(site("20", "Site Twenty"));
        inner.users.push(manager_s1);
        inner.users.push(accountant);
        inner.users.push(manager_s2);
        inner
            .dues_periods
            .push(open_period("period-1", "10", "2025-10"));
        inner
            .dues_periods
            .push(open_period("period-2", "20", "2025-10"));
    }

    crate::accountant_fixtures::record_agreements(&state).await;
    let svc = BillingPeriodService::new(&state);
    let mgr1_caller = Caller {
        site_id: "10".to_string(),
        user_id: "usr-mgr-1".to_string(),
        email: "mgr1@example.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let acc_caller = Caller {
        site_id: "10".to_string(),
        user_id: "usr-acc-1".to_string(),
        email: "acc@example.test".to_string(),
        role: Role::Accountant,
        unit_id: None,
    };
    let mgr2_caller = Caller {
        site_id: "20".to_string(),
        user_id: "usr-mgr-2".to_string(),
        email: "mgr2@example.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };

    let err = svc
        .close(&mgr1_caller, "period-1", "req-1")
        .await
        .unwrap_err();
    assert!(matches!(err, FinanceError::Forbidden(_)));

    let snap1 = svc.close(&acc_caller, "period-1", "req-2").await.unwrap();
    assert_eq!(snap1.period_id, "period-1");

    let snap2 = svc.close(&mgr2_caller, "period-2", "req-3").await.unwrap();
    assert_eq!(snap2.period_id, "period-2");
}

// covers: SC-07-16-04
#[tokio::test]
async fn when_accountant_acts_under_pm1_then_period_and_year_close_succeed_and_setup_or_reversal_forbid(
) {
    let state = AppState::new();
    let accountant = user_record("usr-acc-1", "acc@example.test", Role::Accountant, "10");
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10", "Site Ten"));
        inner.users.push(accountant.clone());
        inner
            .dues_periods
            .push(open_period("period-1", "10", "2025-10"));
    }

    crate::accountant_fixtures::record_agreements(&state).await;
    let creds = security::create(&state, &accountant, None).await.unwrap();
    let app = build_router(state.clone());

    let (status, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/dues/periods/period-1/close",
        &creds.access_token,
        Some(json!({})),
    )
    .await;
    assert_eq!(status, StatusCode::OK);

    let acc_caller = Caller {
        site_id: "10".to_string(),
        user_id: "usr-acc-1".to_string(),
        email: "acc@example.test".to_string(),
        role: Role::Accountant,
        unit_id: None,
    };
    assert!(
        fiscal_year_service::authorize_fiscal_year_close(&state, &acc_caller)
            .await
            .is_ok()
    );

    let (status, _) = send_json(
        &app,
        Method::GET,
        "/api/v1/site-admin/blocks",
        &creds.access_token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    let (status, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/dues/accrue-period",
        &creds.access_token,
        Some(json!({ "period": "2026-11" })),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    let (status, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/payments/reverse",
        &creds.access_token,
        Some(json!({})),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    let (status, _) = send_json(
        &app,
        Method::PUT,
        "/api/v1/fiscal-year-settings",
        &creds.access_token,
        Some(json!({ "start_month": 3 })),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn when_site_has_assigned_accountant_then_system_auto_close_still_closes_period() {
    let state = AppState::new();
    let accountant = user_record("usr-acc-1", "acc@example.test", Role::Accountant, "10");
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10", "Site Ten"));
        inner.users.push(accountant);
        inner
            .dues_periods
            .push(open_period("period-1", "10", "2025-10"));
    }

    crate::accountant_fixtures::record_agreements(&state).await;
    let svc = BillingPeriodService::new(&state);
    let sys = Caller::system("10", "period-close-scheduler");
    let closed = svc
        .close_through(&sys, "period-1", "auto-close-tick")
        .await
        .expect("system auto-close must bypass CL-3 human close authority");
    assert_eq!(closed.len(), 1);
    assert_eq!(closed[0].period_id, "period-1");
}

#[tokio::test]
async fn when_accountant_calls_any_person_read_route_without_grant_then_no_contact_data_leaks() {
    let state = AppState::new_with_test_fixtures();
    let accountant = user_record(
        "usr-acc-read",
        "acc@example.test",
        Role::Accountant,
        "site-1",
    );
    let unit_id = {
        let mut inner = state.inner.write().await;
        inner.users.push(accountant.clone());
        let uid = inner
            .units
            .iter()
            .find(|u| u.site_id == "site-1")
            .expect("fixture must include a site-1 unit")
            .id
            .clone();
        let unit_num = uid
            .strip_prefix("d-")
            .and_then(|s| s.parse::<i64>().ok())
            .unwrap_or(14);
        inner.unit_occupancies.entry(uid.clone()).or_default().push(
            sitepulse_backend::models::OccupancyHistoryItem {
                id: 1,
                unit_id: unit_num,
                person_id: 1,
                person_name: "Ahmet Yılmaz".to_string(),
                person_phone: Some("+90 532 111 22 33".to_string()),
                person_email: Some("ahmet.yilmaz@begonya.com".to_string()),
                role: sitepulse_backend::models::DebtorType::Owner,
                start_date: "2025-01-01".to_string(),
                end_date: None,
                is_active: true,
                exit_balance: Decimal::ZERO,
                notes: None,
                created_at: fixed_now(),
            },
        );
        uid
    };

    crate::accountant_fixtures::record_agreements(&state).await;
    let creds = security::create(&state, &accountant, None).await.unwrap();
    let app = build_router(state.clone());

    let (persons_status, persons_body) = send_json(
        &app,
        Method::GET,
        "/api/v1/site-admin/persons?site_id=site-1",
        &creds.access_token,
        None,
    )
    .await;
    assert_eq!(persons_status, StatusCode::OK);
    let first_person = persons_body
        .get("items")
        .and_then(|v| v.get(0))
        .or_else(|| persons_body.get("persons").and_then(|v| v.get(0)))
        .or_else(|| persons_body.get(0))
        .expect("persons list should contain at least one entry");
    let person_id = first_person
        .get("id")
        .or_else(|| first_person.get("person_id"))
        .and_then(|v| {
            v.as_str()
                .map(ToString::to_string)
                .or_else(|| Some(v.to_string()))
        })
        .unwrap_or_else(|| "usr-ahmet-14".to_string());

    let get_routes = [
        (
            "/api/v1/site-admin/home-owners?site_id=site-1".to_string(),
            false,
        ),
        (
            "/api/v1/site-admin/persons?site_id=site-1".to_string(),
            false,
        ),
        (
            "/api/v1/site-admin/persons/search?site_id=site-1&q=Ahmet".to_string(),
            true,
        ),
        (
            format!("/api/v1/site-admin/persons/{person_id}?site_id=site-1"),
            true,
        ),
        (
            format!("/api/v1/site-admin/persons/{person_id}/card?site_id=site-1"),
            true,
        ),
        (
            format!("/api/v1/site-admin/units/{unit_id}/occupancy-state?site_id=site-1"),
            true,
        ),
        (
            format!("/api/v1/site-admin/units/{unit_id}/occupancy-history?site_id=site-1"),
            true,
        ),
    ];
    let redacted_values = [
        "ahmet.yilmaz@begonya.com",
        "+90 532 111 22 33",
        "zeynep@example.com",
        "+90 542 333 44 55",
        "\"address\"",
    ];

    for (route, allow_db_unavailable) in &get_routes {
        let (status, body) = send_json(&app, Method::GET, route, &creds.access_token, None).await;
        if *allow_db_unavailable {
            assert!(
                matches!(
                    status,
                    StatusCode::OK | StatusCode::NOT_FOUND | StatusCode::SERVICE_UNAVAILABLE
                ),
                "route {route} unexpected status {status}"
            );
        } else {
            assert_eq!(status, StatusCode::OK, "route {route} failed: {body}");
        }
        let serialized = body.to_string();
        for value in &redacted_values {
            assert!(
                !serialized.contains(value),
                "route {route} leaked a redacted contact field"
            );
        }
    }

    let (dup_status, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/site-admin/persons/duplicate-check?site_id=site-1",
        &creds.access_token,
        Some(json!({ "phone": "+90 532 111 22 33" })),
    )
    .await;
    assert_eq!(dup_status, StatusCode::FORBIDDEN);
}

// covers: SC-11-10-07
#[tokio::test]
async fn when_site_has_assigned_accountant_then_manual_adjustment_requires_accountant() {
    let state = AppState::new();
    let accountant = user_record("usr-acc-1", "acc@example.test", Role::Accountant, "10");
    let manager = user_record("usr-mgr-1", "mgr@example.test", Role::SiteManager, "10");
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10", "Site Ten"));
        inner.users.push(accountant);
        inner.users.push(manager.clone());
    }

    crate::accountant_fixtures::record_agreements(&state).await;
    let mgr_creds = security::create(&state, &manager, None).await.unwrap();
    let app = build_router(state.clone());

    let (status, body) = send_json(
        &app,
        Method::POST,
        "/api/v1/adjustments",
        &mgr_creds.access_token,
        Some(json!({
            "due_id": "due-missing",
            "kind": "PENALTY_WAIVER",
            "reason": "Manager fallback check"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    assert!(
        body.to_string()
            .contains("only the accountant can request waivers or write-offs"),
        "unexpected refusal: {body}"
    );
}

// covers: SC-07-21-06
#[tokio::test]
async fn when_periods_are_listed_then_each_says_whether_the_accountant_closes_it() {
    let state = AppState::new();
    let manager_s1 = user_record("usr-mgr-1", "mgr1@example.test", Role::SiteManager, "10");
    let accountant = user_record("usr-acc-1", "acc@example.test", Role::Accountant, "10");
    let manager_s2 = user_record("usr-mgr-2", "mgr2@example.test", Role::SiteManager, "20");
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10", "Site Ten"));
        inner.sites.push(site("20", "Site Twenty"));
        inner.users.push(manager_s1.clone());
        inner.users.push(accountant);
        inner.users.push(manager_s2.clone());
        inner
            .dues_periods
            .push(open_period("period-1", "10", "2025-10"));
        inner
            .dues_periods
            .push(open_period("period-2", "20", "2025-10"));
    }
    crate::accountant_fixtures::record_agreements(&state).await;
    let app = build_router(state.clone());

    for (manager, site_id, expected) in [(manager_s1, "10", true), (manager_s2, "20", false)] {
        let creds = security::create(&state, &manager, None).await.unwrap();
        let (status, periods) = send_json(
            &app,
            Method::GET,
            &format!("/api/v1/dues/periods?site_id={site_id}"),
            &creds.access_token,
            None,
        )
        .await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(periods[0]["accountant_closes"], json!(expected));
    }
}

// covers: SC-11-10-04
#[tokio::test]
async fn when_accountant_files_a_waiver_then_the_debt_picker_reads_open_dues() {
    let state = AppState::new_with_test_fixtures();
    let accountant = user_record(
        "usr-acc-waiver",
        "acc.waiver@example.test",
        Role::Accountant,
        "site-1",
    );
    {
        let mut inner = state.inner.write().await;
        inner.users.push(accountant.clone());
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: accountant.id.clone(),
            site_id: "site-1".to_string(),
            role: Role::Accountant,
        });
        let today = sitepulse_backend::services::finance_common::site_today(&inner, "site-1");
        inner.dues.push(DuesLiability {
            id: "due-waiver".to_string(),
            unit_id: "d-14".to_string(),
            period: "Ekim 2026".to_string(),
            principal_amount: Decimal::new(101_613, 2),
            delay_penalty: Decimal::ZERO,
            total_amount: Decimal::new(101_613, 2),
            due_date: today - chrono::Days::new(30),
            status: DebtStatus::Pending,
            paid_principal: Decimal::ZERO,
            paid_penalty: Decimal::ZERO,
            debtor_type: DebtorType::Owner,
            expense_type: ExpenseType::OperationalDues,
            penalty_accrued_through: Some(today),
            grace_days: 0,
            effective_due_date: None,
            liable_person_id: None,
        });
    }
    crate::accountant_fixtures::record_agreements(&state).await;
    let creds = security::create(&state, &accountant, None).await.unwrap();
    let app = build_router(state.clone());
    let token = creds.access_token.as_str();

    // The accountant opens the flat's statement read-only (#1742), and the view
    // is access-logged.
    let (status, _) = send_json(
        &app,
        Method::GET,
        "/api/v1/residents/d-14/statement",
        token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert!(state
        .inner
        .read()
        .await
        .finance
        .access_log
        .iter()
        .any(|e| e.resource == "STATEMENT" && e.subject_unit_id.as_deref() == Some("d-14")));

    let (status, workspace) = send_json(
        &app,
        Method::GET,
        "/api/v1/collections/workspace",
        token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert!(workspace["rows"]
        .as_array()
        .unwrap()
        .iter()
        .any(|row| row["unit_id"] == "d-14"));

    let (status, open) = send_json(
        &app,
        Method::GET,
        "/api/v1/collections/open-dues/d-14",
        token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{open}");
    assert_eq!(open["receipts"], json!([]));
    let picked = open["debtors"]
        .as_array()
        .unwrap()
        .iter()
        .flat_map(|d| d["open_items"].as_array().unwrap().clone())
        .find(|item| item["due_id"] == "due-waiver")
        .expect("open due offered");
    assert!(state
        .inner
        .read()
        .await
        .finance
        .access_log
        .iter()
        .any(|e| e.resource == "OPEN_DUES" && e.subject_unit_id.as_deref() == Some("d-14")));

    let (status, filed) = send_json(
        &app,
        Method::POST,
        "/api/v1/adjustments",
        token,
        Some(json!({
            "due_id": picked["due_id"],
            "kind": "PRINCIPAL_WRITE_OFF",
            "reason": "Board decision",
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{filed}");

    let (status, _) = send_json(
        &app,
        Method::GET,
        "/api/v1/collections/open-dues/999999",
        token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

// covers: SC-09-05-08
#[tokio::test]
async fn when_accountant_accesses_exit_settlements_then_only_manager_and_accountant_pass_authz() {
    let state = AppState::new();
    let accountant = user_record(
        "usr-acc-exit",
        "acc.exit@example.test",
        Role::Accountant,
        "10",
    );
    let auditor = user_record("usr-aud-exit", "aud.exit@example.test", Role::Auditor, "10");
    let owner = user_record(
        "usr-own-exit",
        "own.exit@example.test",
        Role::HomeOwner,
        "10",
    );
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10", "Site Ten"));
        inner.users.push(accountant.clone());
        inner.users.push(auditor.clone());
        inner.users.push(owner.clone());
    }
    crate::accountant_fixtures::record_agreements(&state).await;
    let acc_creds = security::create(&state, &accountant, None).await.unwrap();
    let aud_creds = security::create(&state, &auditor, None).await.unwrap();
    let own_creds = security::create(&state, &owner, None).await.unwrap();
    let app = build_router(state);

    // Without a PostgreSQL pool the post-authz handler returns 503 with
    // `{"status": "ERROR", "message": "Service temporarily unavailable"}`
    // (distinct from authz's `error.code == "SECURITY_UNAVAILABLE"`),
    // whereas unauthorized roles are rejected with 403 PERMISSION_DENIED.
    let (acc_list, acc_list_body) = send_json(
        &app,
        Method::GET,
        "/api/v1/site-admin/advance-exit-settlements",
        &acc_creds.access_token,
        None,
    )
    .await;
    assert_eq!(acc_list, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(acc_list_body["status"], "ERROR");
    assert_eq!(acc_list_body["message"], "Service temporarily unavailable");
    assert!(
        acc_list_body.get("error").is_none(),
        "503 must come from post-authz handler, not authz SECURITY_UNAVAILABLE: {acc_list_body}"
    );

    let (acc_decide, acc_decide_body) = send_json(
        &app,
        Method::POST,
        "/api/v1/site-admin/advance-exit-settlements/1/decide",
        &acc_creds.access_token,
        Some(json!({ "approve": true, "payment_reference": "REF-1" })),
    )
    .await;
    assert_eq!(acc_decide, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(acc_decide_body["status"], "ERROR");
    assert_eq!(
        acc_decide_body["message"],
        "Service temporarily unavailable"
    );
    assert!(
        acc_decide_body.get("error").is_none(),
        "503 must come from post-authz handler, not authz SECURITY_UNAVAILABLE: {acc_decide_body}"
    );

    for token in [&aud_creds.access_token, &own_creds.access_token] {
        let (list_status, list_body) = send_json(
            &app,
            Method::GET,
            "/api/v1/site-admin/advance-exit-settlements",
            token,
            None,
        )
        .await;
        assert_eq!(list_status, StatusCode::FORBIDDEN);
        assert_eq!(list_body["error"]["code"], "PERMISSION_DENIED");

        let (decide_status, decide_body) = send_json(
            &app,
            Method::POST,
            "/api/v1/site-admin/advance-exit-settlements/1/decide",
            token,
            Some(json!({ "approve": true, "payment_reference": "REF-1" })),
        )
        .await;
        assert_eq!(decide_status, StatusCode::FORBIDDEN);
        assert_eq!(decide_body["error"]["code"], "PERMISSION_DENIED");
    }
}

// covers: SC-09-05-08
#[tokio::test]
async fn when_exit_settlement_views_are_built_then_caller_can_approve_reflects_four_eyes() {
    let state = AppState::new();
    let mut manager = user_record("41", "mgr@example.test", Role::SiteManager, "10");
    manager.full_name = "Tek Yonetici".to_string();
    let mut accountant = user_record("42", "acc@example.test", Role::Accountant, "10");
    accountant.full_name = "Yetkili Muhasebeci".to_string();
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10", "Site Ten"));
        inner.blocks.push(BlockDto {
            id: "blk-1".to_string(),
            site_id: "10".to_string(),
            block_name: "A Blok".to_string(),
            total_floors: 5,
        });
        inner.units.push(IndependentUnit {
            id: "6".to_string(),
            site_id: "10".to_string(),
            block_id: "blk-1".to_string(),
            unit_number: 6,
            floor: 2,
            land_share: 10,
            owner_user_id: None,
            tenant_user_id: None,
            virtual_iban: None,
            house_type: None,
            monthly_tariff_override: None,
            created_on: None,
        });
        inner.users.push(manager);
        inner.users.push(accountant);
    }

    let manager_caller = Caller {
        user_id: "41".to_string(),
        email: "mgr@example.test".to_string(),
        site_id: "10".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let accountant_caller = Caller {
        user_id: "42".to_string(),
        email: "acc@example.test".to_string(),
        site_id: "10".to_string(),
        role: Role::Accountant,
        unit_id: None,
    };
    let row = AdvanceExitSettlement {
        id: 10,
        site_id: "10".to_string(),
        unit_id: "6".to_string(),
        unit_label: String::new(),
        request_key: "req-1".to_string(),
        kind: "PAYOUT".to_string(),
        source_debtor: "TENANT".to_string(),
        target_debtor: None,
        amount: Decimal::new(125000, 2),
        beneficiary_name: "Kiraci".to_string(),
        beneficiary_person_id: Some("99".to_string()),
        note: None,
        requested_by: manager_caller.actor(),
        status: "PENDING".to_string(),
        decided_by: None,
        decided_at: None,
        decision_note: None,
        payment_reference: None,
        self_approved: false,
        created_at: fixed_now(),
    };

    let mgr_blocked = sitepulse_backend::services::approval_views::advance_exit_settlement_views(
        &state,
        &manager_caller,
        vec![row.clone()],
        false,
    )
    .await;
    assert!(!mgr_blocked[0].caller_can_approve);
    assert_eq!(mgr_blocked[0].settlement.requested_by, "Tek Yonetici");
    assert_eq!(mgr_blocked[0].settlement.unit_label, "A Blok D:6");

    let mgr_sole = sitepulse_backend::services::approval_views::advance_exit_settlement_views(
        &state,
        &manager_caller,
        vec![row.clone()],
        true,
    )
    .await;
    assert!(mgr_sole[0].caller_can_approve);

    let acc_view = sitepulse_backend::services::approval_views::advance_exit_settlement_views(
        &state,
        &accountant_caller,
        vec![row.clone()],
        false,
    )
    .await;
    assert!(acc_view[0].caller_can_approve);

    let mut decided = row;
    decided.status = "APPROVED".to_string();
    let acc_decided = sitepulse_backend::services::approval_views::advance_exit_settlement_views(
        &state,
        &accountant_caller,
        vec![decided.clone()],
        false,
    )
    .await;
    assert!(!acc_decided[0].caller_can_approve);

    let mgr_decided = sitepulse_backend::services::approval_views::advance_exit_settlement_views(
        &state,
        &manager_caller,
        vec![decided],
        true,
    )
    .await;
    assert!(!mgr_decided[0].caller_can_approve);
}

// covers: SC-12-04-08
#[test]
fn read_only_person_cards_do_not_advertise_mutations() {
    let card: PersonCard = serde_json::from_value(json!({
        "person_id": 1, "full_name": "Example Person", "email": null,
        "phone": null, "masked_national_id": null, "roles": [],
        "unit_labels": [], "login": "ACTIVE", "version": 1,
        "allowed_actions": ["EDIT", "REMOVE_LOGIN"]
    }))
    .expect("card");
    let mut read_only = card.clone();
    read_only.restrict_actions(&[Permission::PersonRead]);
    assert!(read_only.allowed_actions.is_empty());
    let mut manager = card;
    manager.restrict_actions(&[Permission::PersonManage]);
    assert_eq!(manager.allowed_actions.len(), 2);
}
