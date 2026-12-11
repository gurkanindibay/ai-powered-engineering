//! STORY-07-18 accountant board scenarios (UX-7).

use std::sync::Arc;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use sitepulse_backend::app::build_router;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::models::*;
use sitepulse_backend::security;
use sitepulse_backend::services::accountant_board_service::AccountantBoardService;
use sitepulse_backend::services::finance_common::FinanceError;
use sitepulse_backend::state::AppState;
use sitepulse_domain::domain::{FiscalYearState, PeriodReviewStatus};
use tower::ServiceExt;

#[derive(Debug)]
struct FixedClock(DateTime<Utc>);

impl Clock for FixedClock {
    fn now(&self) -> DateTime<Utc> {
        self.0
    }
}

fn date(year: i32, month: u32, day: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(year, month, day).unwrap()
}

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
        created_at: DateTime::UNIX_EPOCH,
        person_id: None,
    }
}

fn site(id: &str, name: &str, auto_close_enabled: bool) -> Site {
    Site {
        id: id.to_string(),
        name: name.to_string(),
        address: String::new(),
        slug: format!("site-{id}"),
        status: SiteStatus::Active,
        plan_type: PlanType::Standard,
        license_end_date: date(2030, 1, 1),
        timezone: "Europe/Istanbul".to_string(),
        proration_enabled: false,
        auto_close_enabled,
        auto_close_day: 10,
        max_open_periods: 3,
        fiscal_year_start_month: 1,
        fiscal_year_start_effective_on: None,
        tax_id: None,
        tax_office: None,
    }
}

fn period(site_id: &str, year: i32, month: u32, status: DuesPeriodStatus) -> DuesPeriod {
    DuesPeriod {
        id: format!("period-{site_id}-{year}-{month:02}"),
        site_id: site_id.to_string(),
        period_name: format!("{year}-{month:02}"),
        due_date: date(year, month, 15),
        status,
        review_status: PeriodReviewStatus::AwaitingReview,
        created_at: None,
    }
}

fn year(site_id: &str, year: i32, state: FiscalYearState) -> FiscalYearRecord {
    FiscalYearRecord {
        id: format!("year-{site_id}-{year}"),
        site_id: site_id.to_string(),
        year,
        start_month: 1,
        start_date: date(year, 1, 1),
        end_date: date(year, 12, 31),
        state,
        snapshot_voided: false,
        audit_signature_voided: false,
        rejection_flag: false,
    }
}

/// An accountant of sites 71 and 72 on 20 November 2026; site 73 is not theirs.
async fn board_state() -> (AppState, User) {
    let now = Utc.with_ymd_and_hms(2026, 11, 20, 9, 0, 0).unwrap();
    let state = AppState::new().with_clock(Arc::new(FixedClock(now)));
    let accountant = user("usr-board-acc", Role::Accountant, "71");
    {
        let mut inner = state.inner.write().await;
        inner.sites.push(site("71", "Akasya", true));
        inner.sites.push(site("72", "Begonya", false));
        inner.sites.push(site("73", "Camlik", false));
        inner.users.push(accountant.clone());
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: accountant.id.clone(),
            site_id: "72".to_string(),
            role: Role::Accountant,
        });
    }
    crate::accountant_fixtures::record_agreements(&state).await;
    (state, accountant)
}

async fn rows(state: &AppState, accountant: &User) -> Vec<AccountantBoardRow> {
    AccountantBoardService::new(state)
        .board(accountant)
        .await
        .unwrap()
}

fn row<'a>(rows: &'a [AccountantBoardRow], site_id: &str) -> &'a AccountantBoardRow {
    rows.iter().find(|row| row.site_id == site_id).unwrap()
}

// covers: SC-07-18-01
#[tokio::test]
async fn the_board_has_one_row_per_assigned_site_only() {
    let (state, accountant) = board_state().await;

    let board = rows(&state, &accountant).await;

    let names: Vec<&str> = board.iter().map(|row| row.site_name.as_str()).collect();
    assert_eq!(names, vec!["Akasya", "Begonya"]);
    assert!(board
        .iter()
        .all(|row| row.checklist_status == AccountantChecklistStatus::UpToDate));

    let manager = user("usr-board-mgr", Role::SiteManager, "71");
    let refused = AccountantBoardService::new(&state).board(&manager).await;
    assert!(matches!(refused, Err(FinanceError::Forbidden(_))));
}

// covers: SC-07-18-02
#[tokio::test]
async fn the_oldest_open_month_shows_its_checklist_and_deadlines() {
    let (state, accountant) = board_state().await;
    {
        let mut inner = state.inner.write().await;
        // Site 71: October is open and due to close on 10 November.
        inner
            .dues_periods
            .push(period("71", 2026, 10, DuesPeriodStatus::Active));
        inner
            .dues_periods
            .push(period("71", 2026, 11, DuesPeriodStatus::Active));
        // Site 72: only the running month is open.
        inner
            .dues_periods
            .push(period("72", 2026, 11, DuesPeriodStatus::Active));
    }

    let board = rows(&state, &accountant).await;

    let overdue = row(&board, "71");
    assert_eq!(overdue.period_name.as_deref(), Some("2026-10"));
    assert_eq!(overdue.days_overdue, 10);
    assert_eq!(overdue.auto_close_date, Some(date(2026, 11, 10)));
    let blocked = !overdue.blocked_checks.is_empty();
    assert_eq!(
        overdue.checklist_status,
        if blocked {
            AccountantChecklistStatus::Blocked
        } else {
            AccountantChecklistStatus::Ready
        }
    );
    let running = row(&board, "72");
    assert_eq!(
        running.checklist_status,
        AccountantChecklistStatus::InProgress
    );
    assert_eq!(running.days_overdue, 0);
    assert_eq!(running.auto_close_date, None);
    assert_eq!(board[0].site_id, "71", "the most overdue site comes first");
}

// covers: SC-07-18-03
#[tokio::test]
async fn a_site_waits_for_the_auditor_only_when_it_has_one() {
    let (state, accountant) = board_state().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .dues_periods
            .push(period("71", 2026, 10, DuesPeriodStatus::Closed));
        inner
            .fiscal_years
            .push(year("72", 2025, FiscalYearState::Closed));
    }
    let without = rows(&state, &accountant).await;
    assert!(without.iter().all(|row| !row.waiting_for_auditor));

    {
        let mut inner = state.inner.write().await;
        inner
            .users
            .push(user("usr-board-aud-1", Role::Auditor, "71"));
        inner
            .users
            .push(user("usr-board-aud-2", Role::Auditor, "72"));
    }
    let with = rows(&state, &accountant).await;
    assert!(row(&with, "71").waiting_for_auditor, "a month to review");
    assert!(row(&with, "72").waiting_for_auditor, "a year to sign");

    state
        .inner
        .write()
        .await
        .dues_periods
        .iter_mut()
        .for_each(|period| period.review_status = PeriodReviewStatus::Reviewed);
    let reviewed = rows(&state, &accountant).await;
    assert!(!row(&reviewed, "71").waiting_for_auditor);
}

// covers: SC-07-18-04
#[tokio::test]
async fn a_year_that_ended_without_closing_is_due() {
    let (state, accountant) = board_state().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .fiscal_years
            .push(year("71", 2025, FiscalYearState::Closing));
        inner
            .fiscal_years
            .push(year("71", 2026, FiscalYearState::Open));
        inner
            .fiscal_years
            .push(year("72", 2026, FiscalYearState::Open));
    }

    let board = rows(&state, &accountant).await;

    assert_eq!(row(&board, "71").year_end_due, Some(2025));
    assert_eq!(row(&board, "72").year_end_due, None);
}

// covers: SC-07-18-05
#[tokio::test]
async fn the_board_route_answers_the_accountant_and_refuses_the_manager() {
    let (state, accountant) = board_state().await;
    let manager = user("usr-board-mgr", Role::SiteManager, "71");
    state.inner.write().await.users.push(manager.clone());

    for (caller, expected) in [
        (&accountant, StatusCode::OK),
        (&manager, StatusCode::FORBIDDEN),
    ] {
        let credentials = security::create(&state, caller, None).await.unwrap();
        let request = Request::builder()
            .uri("/api/v1/accountant/board")
            .header(
                "authorization",
                format!("Bearer {}", credentials.access_token),
            )
            .body(Body::empty())
            .unwrap();
        let response = build_router(state.clone()).oneshot(request).await.unwrap();
        assert_eq!(response.status(), expected);
    }
}
