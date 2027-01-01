//! STORY-07-23 site mode scenarios (SM-1–SM-4, FB-1, PM-1).

use axum::body::{to_bytes, Body};
use axum::http::{Method, Request, StatusCode};
use chrono::{DateTime, NaiveDate, Utc};
use serde_json::{json, Value};
use sitepulse_backend::app::build_router;
use sitepulse_backend::domain::accrual_schedule::previous_period;
use sitepulse_backend::domain::billing_period::BillingPeriod;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::models::*;
use sitepulse_backend::scheduler::run_automatic_period_closes;
use sitepulse_backend::security;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::state::AppState;
use std::sync::Arc;
use tower::ServiceExt;

use crate::billing_period_lifecycle_tests::{
    add_successful_close_notice, fixture, PERIOD_ID, SITE,
};

const MANAGER: &str = "9701";
const OWNER: &str = "9702";

/// The October fixture with a site that never saved its close policy.
async fn site_with_open_october() -> AppState {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    {
        let mut inner = state.inner.write().await;
        inner.sites.retain(|site| site.id != SITE);
        inner.sites.push(Site {
            id: SITE.to_string(),
            name: "Begonya".to_string(),
            city: String::new(),
            address: String::new(),
            slug: "begonya".to_string(),
            status: SiteStatus::Active,
            plan_type: PlanType::Standard,
            license_end_date: NaiveDate::from_ymd_opt(2030, 1, 1).unwrap(),
            timezone: "Europe/Istanbul".to_string(),
            proration_enabled: false,
            auto_close_enabled: false,
            auto_close_day: 10,
            max_open_periods: 3,
            fiscal_year_start_month: 1,
            fiscal_year_start_effective_on: None,
            tax_id: None,
            tax_office: None,
        });
        // The fixtures give the site no accountant of their own.
        inner
            .user_site_roles
            .retain(|row| row.role != Role::Accountant);
        inner.users.retain(|user| user.role != Role::Accountant);
        inner.users.push(user(MANAGER, Role::SiteManager));
        inner.users.push(user(OWNER, Role::HomeOwner));
    }
    add_successful_close_notice(&state, "2026-10", "2026-11-07").await;
    state
}

fn user(id: &str, role: Role) -> User {
    User {
        id: id.to_string(),
        email: format!("user{id}@example.test"),
        password_hash: None,
        auth_provider: AuthProvider::default(),
        google_sub: None,
        avatar_url: None,
        full_name: format!("User {id}"),
        phone: "5550000000".to_string(),
        role,
        site_id: SITE.to_string(),
        must_change_password: false,
        created_at: chrono::DateTime::UNIX_EPOCH,
        person_id: None,
    }
}

fn close_tick() -> DateTime<Utc> {
    DateTime::parse_from_rfc3339("2026-11-10T12:00:00+00:00")
        .unwrap()
        .to_utc()
}

#[derive(Debug)]
struct FixedClock(DateTime<Utc>);

impl Clock for FixedClock {
    fn now(&self) -> DateTime<Utc> {
        self.0
    }
}

async fn add_pending_expense(state: &AppState) {
    let mut inner = state.inner.write().await;
    inner.finance.expenses.push(ExpenseInvoice {
        id: 971,
        site_id: SITE.to_string(),
        vendor_id: 1,
        invoice_number: "INV-971".to_string(),
        invoice_date: NaiveDate::from_ymd_opt(2026, 10, 20).unwrap(),
        due_date: None,
        category: "MAINTENANCE".to_string(),
        description: None,
        net_amount: "500.00".parse().unwrap(),
        vat_amount: "100.00".parse().unwrap(),
        total_amount: "600.00".parse().unwrap(),
        document_ref: None,
        status: REQUEST_PENDING.to_string(),
        budget_id: None,
        approvals: Vec::new(),
        rejection_reason: None,
        rejected_by: None,
        rejected_at: None,
        created_by: MANAGER.to_string(),
        created_at: close_tick(),
        booked_on: None,
    });
}

async fn add_open_dispute(state: &AppState) {
    let mut inner = state.inner.write().await;
    inner.finance.disputes.push(LedgerDispute {
        id: 972,
        site_id: SITE.to_string(),
        unit_id: "d-14".to_string(),
        due_id: "due-oct".to_string(),
        debtor_type: "OWNER".to_string(),
        reason: "Amount is disputed".to_string(),
        raised_by: OWNER.to_string(),
        status: "OPEN".to_string(),
        resolution_note: None,
        resolved_by: None,
        resolved_at: None,
        created_at: close_tick(),
    });
}

async fn october_status(state: &AppState) -> DuesPeriodStatus {
    state
        .inner
        .read()
        .await
        .dues_periods
        .iter()
        .find(|period| period.id == PERIOD_ID)
        .unwrap()
        .status
}

async fn send(
    state: &AppState,
    user_id: &str,
    method: Method,
    uri: &str,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let account = state
        .inner
        .read()
        .await
        .users
        .iter()
        .find(|u| u.id == user_id)
        .cloned()
        .unwrap();
    let token = security::create(state, &account, None)
        .await
        .unwrap()
        .access_token;
    let request = Request::builder()
        .method(method)
        .uri(uri)
        .header("content-type", "application/json")
        .header("authorization", format!("Bearer {token}"))
        .body(body.map_or_else(Body::empty, |v| Body::from(v.to_string())))
        .unwrap();
    let response = build_router(state.clone()).oneshot(request).await.unwrap();
    let status = response.status();
    let bytes = to_bytes(response.into_body(), 1024 * 1024).await.unwrap();
    (
        status,
        serde_json::from_slice(&bytes).unwrap_or(Value::Null),
    )
}

async fn mode(state: &AppState) -> Value {
    let (status, body) = send(state, MANAGER, Method::GET, "/api/v1/site-mode", None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    body
}

async fn switch(state: &AppState, to: &str) -> Value {
    let (status, body) = send(
        state,
        MANAGER,
        Method::PUT,
        "/api/v1/site-mode",
        Some(json!({ "mode": to })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    body
}

async fn assign_accountant(state: &AppState, assigned: bool) {
    let mut inner = state.inner.write().await;
    inner
        .accountant_data_agreements
        .retain(|a| a.user_id != "9703");
    inner.user_site_roles.retain(|row| row.user_id != "9703");
    inner.users.retain(|u| u.id != "9703");
    if assigned {
        inner.users.push(user("9703", Role::Accountant));
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: "9703".to_string(),
            site_id: SITE.to_string(),
            role: Role::Accountant,
        });
        inner
            .accountant_data_agreements
            .push(AccountantDataAgreement {
                user_id: "9703".to_string(),
                site_id: SITE.to_string(),
                signed_on: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
                reference: "DPA-1".to_string(),
            });
    }
}

// covers: SC-07-23-01
// covers: SC-07-23-02
#[tokio::test]
async fn the_mode_follows_the_accountant() {
    let state = site_with_open_october().await;
    let before = mode(&state).await;
    assert_eq!(before["mode"], "SIMPLE");
    assert_eq!(before["has_accountant"], false);
    assert_eq!(before["auto_close_enabled"], true);

    assign_accountant(&state, true).await;
    let assigned = mode(&state).await;
    assert_eq!(assigned["mode"], "STANDARD");
    assert_eq!(assigned["auto_close_enabled"], false);

    assign_accountant(&state, false).await;
    assert_eq!(mode(&state).await["mode"], "SIMPLE");
}

// covers: SC-07-23-03
#[tokio::test]
async fn a_manual_switch_stands_until_the_accountant_changes() {
    let state = site_with_open_october().await;
    mode(&state).await;
    assert_eq!(switch(&state, "STANDARD").await["mode"], "STANDARD");
    assert_eq!(mode(&state).await["mode"], "STANDARD");

    assign_accountant(&state, true).await;
    assert_eq!(switch(&state, "SIMPLE").await["mode"], "SIMPLE");
    assert_eq!(mode(&state).await["mode"], "SIMPLE");

    assign_accountant(&state, false).await;
    assert_eq!(mode(&state).await["mode"], "SIMPLE");
}

// covers: SC-07-23-04
#[tokio::test]
async fn only_the_manager_switches_the_mode() {
    let state = site_with_open_october().await;
    assign_accountant(&state, true).await;
    for (who, id) in [("accountant", "9703"), ("owner", OWNER)] {
        let (status, _) = send(
            &state,
            id,
            Method::PUT,
            "/api/v1/site-mode",
            Some(json!({ "mode": "SIMPLE" })),
        )
        .await;
        assert_eq!(status, StatusCode::FORBIDDEN, "{who}");
    }
    assert_eq!(mode(&state).await["mode"], "STANDARD");
}

// covers: SC-07-23-05
#[tokio::test]
async fn switching_the_mode_changes_no_check_result() {
    let state = site_with_open_october().await;
    add_pending_expense(&state).await;
    add_open_dispute(&state).await;
    let service = BillingPeriodService::new(&state);
    let simple = service.evaluate_close(SITE, PERIOD_ID).await.unwrap();
    switch(&state, "STANDARD").await;
    let standard = service.evaluate_close(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(
        serde_json::to_value(&simple).unwrap(),
        serde_json::to_value(&standard).unwrap()
    );
}

// covers: SC-07-23-06
#[tokio::test]
async fn a_simple_mode_auto_close_accepts_c8_with_the_system_reason() {
    let state = site_with_open_october().await;
    add_pending_expense(&state).await;
    assert_eq!(run_automatic_period_closes(&state, close_tick()).await, 1);
    assert_eq!(october_status(&state).await, DuesPeriodStatus::Closed);
    let pack = BillingPeriodService::new(&state)
        .closing_pack(SITE, PERIOD_ID, None)
        .await
        .unwrap();
    let printed = format!("{:?}", pack.document);
    assert!(printed.contains("Basit mod otomatik kapanışı"), "{printed}");
}

// covers: SC-07-23-07
#[tokio::test]
async fn an_open_dispute_still_stops_a_simple_mode_auto_close() {
    let state = site_with_open_october().await;
    add_open_dispute(&state).await;
    assert_eq!(run_automatic_period_closes(&state, close_tick()).await, 0);
    assert_eq!(october_status(&state).await, DuesPeriodStatus::Active);
}

// covers: SC-07-23-08
#[tokio::test]
async fn a_standard_mode_auto_close_accepts_no_warning() {
    let state = site_with_open_october().await;
    add_pending_expense(&state).await;
    switch(&state, "STANDARD").await;
    let (status, body) = send(
        &state,
        MANAGER,
        Method::PUT,
        "/api/v1/billing-period-close-policy",
        Some(json!({ "auto_close_enabled": true, "auto_close_day": 10, "max_open_periods": 3 })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(run_automatic_period_closes(&state, close_tick()).await, 0);
    assert_eq!(october_status(&state).await, DuesPeriodStatus::Active);
}

// covers: SC-07-23-09
#[tokio::test]
async fn a_saved_close_policy_outlives_the_simple_mode_default() {
    let state = site_with_open_october().await;
    let (status, body) = send(
        &state,
        MANAGER,
        Method::PUT,
        "/api/v1/billing-period-close-policy",
        Some(json!({ "auto_close_enabled": false, "auto_close_day": 10, "max_open_periods": 3 })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(mode(&state).await["auto_close_enabled"], false);
    assert_eq!(run_automatic_period_closes(&state, close_tick()).await, 0);
}

// covers: SC-07-23-10
#[tokio::test]
async fn a_simple_mode_manager_has_no_period_task_before_the_auto_close_date() {
    let state = site_with_open_october().await;
    // October's auto-close date is long past, so the month waits for the manager.
    assert_eq!(mode(&state).await["period_task_due"], true);

    let today = sitepulse_backend::e2e_clock::now_utc().date_naive();
    let last_month = previous_period(BillingPeriod::of_date(today));
    for (month, due) in [(BillingPeriod::of_date(today), false), (last_month, true)] {
        state.inner.write().await.dues_periods[0].period_name = month.key();
        let auto_close_passed = due && chrono::Datelike::day(&today) >= 10;
        assert_eq!(
            mode(&state).await["period_task_due"],
            auto_close_passed,
            "{}",
            month.key()
        );
    }
    // Standard mode keeps the task: the accountant runs the wizard.
    assert_eq!(switch(&state, "STANDARD").await["period_task_due"], true);
}

// covers: SC-07-23-17
#[tokio::test]
async fn overdue_auto_close_reports_the_notice_wait() {
    let state = site_with_open_october()
        .await
        .with_clock(Arc::new(FixedClock(close_tick())));
    assert_eq!(mode(&state).await["auto_close_attention"], "REVIEW_CHECKS");

    state.inner.write().await.finance.notifications.clear();
    assert_eq!(
        mode(&state).await["auto_close_attention"],
        "REMINDER_PENDING"
    );
    add_successful_close_notice(&state, "2026-10", "2026-11-09").await;
    let pending = mode(&state).await;
    assert_eq!(pending["auto_close_attention"], "REMINDER_PENDING");
    assert_eq!(
        pending["auto_close_retry_date"], "2026-11-12",
        "the three-day notice wait ends on the 12th"
    );

    assert!(switch(&state, "STANDARD")
        .await
        .get("auto_close_attention")
        .is_none());
}
