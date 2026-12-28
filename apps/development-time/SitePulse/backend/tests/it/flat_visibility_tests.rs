//! Who may see a flat's tenant (#1731) and its account history (#1742).

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use chrono::NaiveDate;
use serde_json::Value;
use sitepulse_backend::app::build_router;
use sitepulse_backend::models::*;
use sitepulse_backend::security;
use sitepulse_backend::state::AppState;
use tower::ServiceExt;

fn user(id: &str, role: Role, site_id: &str) -> User {
    User {
        id: id.to_string(),
        email: format!("{id}@example.test"),
        password_hash: Some("hash".to_string()),
        auth_provider: AuthProvider::default(),
        google_sub: None,
        avatar_url: None,
        full_name: format!("User {id}"),
        phone: "5550000000".to_string(),
        role,
        site_id: site_id.to_string(),
        must_change_password: false,
        created_at: chrono::DateTime::default(),
        person_id: None,
    }
}

fn site(id: &str) -> Site {
    Site {
        id: id.to_string(),
        name: format!("Site {id}"),
        city: String::new(),
        address: "Istanbul".to_string(),
        slug: format!("site-{id}"),
        status: SiteStatus::Active,
        plan_type: PlanType::Standard,
        license_end_date: NaiveDate::from_ymd_opt(2030, 12, 31).unwrap_or_default(),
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

fn unit(id: &str, site_id: &str) -> IndependentUnit {
    IndependentUnit {
        id: id.to_string(),
        site_id: site_id.to_string(),
        block_id: "blk-10".to_string(),
        unit_number: 14,
        floor: 2,
        land_share: 10,
        owner_user_id: Some("usr-own-1".to_string()),
        tenant_user_id: Some("usr-ten-1".to_string()),
        virtual_iban: None,
        house_type: None,
        monthly_tariff_override: None,
        created_on: None,
    }
}

async fn rented_flat() -> (AppState, Vec<User>) {
    let state = AppState::new();
    let users = vec![
        user("usr-own-1", Role::HomeOwner, "10"),
        user("usr-ten-1", Role::HomeResident, "10"),
        user("usr-own-2", Role::HomeOwner, "10"),
        user("usr-acc-1", Role::Accountant, "10"),
        user("usr-aud-1", Role::Auditor, "10"),
    ];
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("10"));
        inner.users.extend(users.clone());
        inner.units.push(unit("d-140", "10"));
        inner.units.push(unit("d-240", "20"));
        inner.unit_occupancies.insert(
            "140".to_string(),
            vec![OccupancyHistoryItem {
                id: 1,
                unit_id: 140,
                person_id: 7,
                person_name: "Selin Demir".to_string(),
                person_phone: Some("5559998877".to_string()),
                person_email: Some("selin@example.test".to_string()),
                role: DebtorType::Tenant,
                start_date: NaiveDate::from_ymd_opt(2026, 3, 5)
                    .unwrap_or_default()
                    .to_string(),
                end_date: None,
                is_active: true,
                exit_balance: Default::default(),
                notes: None,
                created_at: chrono::DateTime::default(),
            }],
        );
    }
    crate::accountant_fixtures::record_agreements(&state).await;
    (state, users)
}

async fn get(state: &AppState, user: &User, uri: &str) -> (StatusCode, Value) {
    let token = security::create(state, user, None)
        .await
        .unwrap()
        .access_token;
    let request = Request::builder()
        .uri(uri)
        .header("authorization", format!("Bearer {token}"))
        .body(Body::empty())
        .unwrap();
    let response = build_router(state.clone()).oneshot(request).await.unwrap();
    let status = response.status();
    let bytes = to_bytes(response.into_body(), usize::MAX).await.unwrap();
    (
        status,
        serde_json::from_slice(&bytes).unwrap_or(Value::Null),
    )
}

async fn logged(state: &AppState, resource: &str) -> usize {
    let inner = state.inner.read().await;
    inner
        .finance
        .access_log
        .iter()
        .filter(|entry| entry.resource == resource)
        .count()
}

// covers: SC-08-04-06
#[tokio::test]
async fn when_owner_reads_tenant_then_only_name_and_move_in_date_are_returned_and_logged() {
    let (state, users) = rented_flat().await;

    let (status, body) = get(&state, &users[0], "/api/v1/residents/d-140/tenant").await;

    assert_eq!(status, StatusCode::OK);
    assert_eq!(
        body,
        serde_json::json!({"tenant": {"full_name": "Selin Demir", "move_in_date": "2026-03-05"}})
    );
    assert_eq!(logged(&state, "UNIT_TENANT").await, 1);
    for other in [&users[1], &users[2], &users[3]] {
        let (status, _) = get(&state, other, "/api/v1/residents/d-140/tenant").await;
        assert!(matches!(
            status,
            StatusCode::FORBIDDEN | StatusCode::NOT_FOUND
        ));
    }
}

// covers: SC-07-16-07
#[tokio::test]
async fn when_accountant_reads_a_statement_then_only_assigned_site_flats_open_and_views_are_logged()
{
    let (state, users) = rented_flat().await;

    let (status, body) = get(&state, &users[3], "/api/v1/residents/d-140/statement").await;

    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(logged(&state, "STATEMENT").await, 1);
    let (status, _) = get(&state, &users[3], "/api/v1/residents/d-240/statement").await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

// covers: SC-07-16-07
#[tokio::test]
async fn when_auditor_reads_a_statement_then_it_is_refused_and_not_logged() {
    let (state, users) = rented_flat().await;

    let (status, _) = get(&state, &users[4], "/api/v1/residents/d-140/statement").await;

    assert!(matches!(
        status,
        StatusCode::FORBIDDEN | StatusCode::NOT_FOUND
    ));
    assert_eq!(logged(&state, "STATEMENT").await, 0);
}
