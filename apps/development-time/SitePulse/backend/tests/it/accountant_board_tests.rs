//! STORY-07-18 accountant board scenarios (UX-7).

use std::sync::Arc;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::app::build_router;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::models::*;
use sitepulse_backend::security;
use sitepulse_backend::services::accountant_board_service::{
    awaiting_decision_count, AccountantBoardService,
};
use sitepulse_backend::services::approval_queue_service::waiting_approvals;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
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
        city: String::new(),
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

// covers: SC-07-18-28
#[tokio::test]
async fn the_board_counts_pending_corrections_and_payment_reassignments() {
    let (state, accountant) = board_state().await;
    let manager = user("usr-board-mgr", Role::SiteManager, "71");
    {
        let mut inner = state.inner.write().await;
        inner.users.push(manager.clone());
        inner.finance.corrections.push(AccrualCorrection {
            id: 41,
            site_id: "71".into(),
            unit_id: "d-1".into(),
            due_id: "due-1".into(),
            period: "Kasım 2026".into(),
            debtor_type: "OWNER".into(),
            kind: "CREDIT_NOTE".into(),
            amount: Decimal::new(10000, 2),
            new_due_date: None,
            new_debtor_type: None,
            reason: "Fazla tahakkuk".into(),
            requested_by: manager.id.clone(),
            requested_at: Utc.with_ymd_and_hms(2026, 11, 20, 9, 0, 0).unwrap(),
            status: REQUEST_PENDING.into(),
            decided_by: None,
            decided_at: None,
            decision_note: None,
            principal_before: None,
            penalty_before: None,
            paid_before: None,
            penalty_reversed: None,
            advance_credited: None,
            replacement_due_id: None,
            replacement_shares: Vec::new(),
            replacement_due_ids: Vec::new(),
            self_approved: false,
            occupancy_origin: false,
        });
        inner
            .finance
            .payment_reassignments
            .push(PaymentReassignment {
                id: "reassign-1".into(),
                site_id: "72".into(),
                original_receipt_number: "TAH-1".into(),
                original_receipt_id: 1,
                original_unit_id: "d-2".into(),
                original_payer_role: DebtorType::Owner,
                amount: Decimal::new(50000, 2),
                target_unit_id: "d-3".into(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: None,
                target_due_ids: Vec::new(),
                reason: "Yanlış daire".into(),
                status: REQUEST_PENDING.into(),
                requested_by: manager.id.clone(),
                requested_at: Utc.with_ymd_and_hms(2026, 11, 20, 9, 0, 0).unwrap(),
                decided_by: None,
                decided_at: None,
                decision_note: None,
                reversal_receipt_number: None,
                replacement_receipt_number: None,
                self_approved: false,
            });
        // The accountant's own requests are excluded, like the waiting list.
        let mut own_correction = inner.finance.corrections.last().unwrap().clone();
        own_correction.id = 42;
        own_correction.requested_by = accountant.id.clone();
        inner.finance.corrections.push(own_correction);
        let mut own_reassignment = inner.finance.payment_reassignments.last().unwrap().clone();
        own_reassignment.id = "reassign-own".into();
        own_reassignment.requested_by = accountant.id.clone();
        inner.finance.payment_reassignments.push(own_reassignment);
    }
    let board = rows(&state, &accountant).await;
    assert_eq!(row(&board, "71").pending_corrections, 1);
    assert_eq!(row(&board, "72").pending_payment_reassignments, 1);
    assert_eq!(row(&board, "71").pending_payment_reassignments, 0);
}

// covers: SC-09-09-11
#[tokio::test]
async fn pending_payment_reassignments_appear_in_the_managers_waiting_list() {
    let (state, _accountant) = board_state().await;
    let manager = user("usr-board-mgr", Role::SiteManager, "71");
    {
        let mut inner = state.inner.write().await;
        inner.users.push(manager.clone());
        inner
            .finance
            .payment_reassignments
            .push(PaymentReassignment {
                id: "reassign-2".into(),
                site_id: "71".into(),
                original_receipt_number: "TAH-2".into(),
                original_receipt_id: 2,
                original_unit_id: "d-4".into(),
                original_payer_role: DebtorType::Owner,
                amount: Decimal::new(25000, 2),
                target_unit_id: "d-5".into(),
                target_payer_role: DebtorType::Tenant,
                target_payer_name: None,
                target_due_ids: Vec::new(),
                reason: "Kiracı ödedi".into(),
                status: REQUEST_PENDING.into(),
                requested_by: "usr-other-manager".into(),
                requested_at: Utc.with_ymd_and_hms(2026, 11, 20, 9, 0, 0).unwrap(),
                decided_by: None,
                decided_at: None,
                decision_note: None,
                reversal_receipt_number: None,
                replacement_receipt_number: None,
                self_approved: false,
            });
    }
    let caller = Caller {
        site_id: "71".into(),
        user_id: manager.id.clone(),
        email: manager.email.clone(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let waiting = waiting_approvals(&state, &caller).await.unwrap();
    let reassignments = waiting
        .iter()
        .find(|q| q.queue == ApprovalQueue::PaymentReassignments);
    assert_eq!(reassignments.map(|q| q.count), Some(1));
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

// covers: SC-07-18-03, SC-07-18-13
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
    assert!(row(&reviewed, "71").open_findings.is_empty());

    state
        .inner
        .write()
        .await
        .dues_periods
        .iter_mut()
        .for_each(|period| period.review_status = PeriodReviewStatus::FindingRaised);
    let flagged = rows(&state, &accountant).await;
    assert_eq!(row(&flagged, "71").open_findings, ["2026-10"]);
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

// covers: SC-09-01-12
#[tokio::test]
async fn readers_of_the_books_trace_payments_and_receipts_without_writing() {
    let (state, accountant) = board_state().await;
    let auditor = user("usr-trace-aud", Role::Auditor, "71");
    let resident = user("usr-trace-res", Role::HomeResident, "71");
    state
        .inner
        .write()
        .await
        .users
        .extend([auditor.clone(), resident.clone()]);

    for (caller, method, uri, expected) in [
        (&auditor, "GET", "/api/v1/payments/stream", StatusCode::OK),
        (
            &accountant,
            "GET",
            "/api/v1/payments/stream",
            StatusCode::OK,
        ),
        (
            &resident,
            "GET",
            "/api/v1/payments/stream",
            StatusCode::FORBIDDEN,
        ),
        (
            &auditor,
            "GET",
            "/api/v1/finance/receipts/999",
            StatusCode::NOT_FOUND,
        ),
        (
            &resident,
            "GET",
            "/api/v1/finance/receipts/999",
            StatusCode::FORBIDDEN,
        ),
        // covers: SC-07-25-17
        (
            &auditor,
            "GET",
            "/api/v1/payments/receipts/999",
            StatusCode::NOT_FOUND,
        ),
        (
            &auditor,
            "GET",
            "/api/v1/payments/receipts/999/pdf",
            StatusCode::NOT_FOUND,
        ),
        (
            &auditor,
            "POST",
            "/api/v1/payments/record-manual",
            StatusCode::FORBIDDEN,
        ),
    ] {
        let credentials = security::create(&state, caller, None).await.unwrap();
        let request = Request::builder()
            .method(method)
            .uri(uri)
            .header(
                "authorization",
                format!("Bearer {}", credentials.access_token),
            )
            .header("content-type", "application/json")
            .body(Body::from("{}"))
            .unwrap();
        let response = build_router(state.clone()).oneshot(request).await.unwrap();
        assert_eq!(
            response.status(),
            expected,
            "{:?} {method} {uri}",
            caller.role
        );
    }
}

fn unit(site_id: &str, number: i32) -> IndependentUnit {
    IndependentUnit {
        id: format!("unit-{site_id}-{number}"),
        site_id: site_id.to_string(),
        block_id: format!("blk-{site_id}"),
        unit_number: number,
        floor: 1,
        land_share: 10,
        owner_user_id: None,
        tenant_user_id: None,
        virtual_iban: None,
        house_type: None,
        monthly_tariff_override: None,
        created_on: None,
    }
}

fn due(unit: &IndependentUnit, month: u32, principal: i64, paid: i64) -> DuesLiability {
    DuesLiability {
        id: format!("due-{}-{month}", unit.id),
        unit_id: unit.id.clone(),
        period: format!("2026-{month:02}"),
        principal_amount: Decimal::new(principal, 2),
        delay_penalty: Decimal::ZERO,
        total_amount: Decimal::new(principal - paid, 2),
        due_date: date(2026, month, 15),
        status: DebtStatus::Pending,
        paid_principal: Decimal::new(paid, 2),
        paid_penalty: Decimal::ZERO,
        debtor_type: DebtorType::Owner,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    }
}

async fn add_dues(state: &AppState, site_id: &str, dues: &[(i32, u32, i64, i64)]) {
    let mut inner = state.inner.write().await;
    for (number, month, principal, paid) in dues {
        let flat = unit(site_id, *number);
        if !inner.units.iter().any(|existing| existing.id == flat.id) {
            inner.units.push(flat.clone());
        }
        inner.dues.push(due(&flat, *month, *principal, *paid));
    }
}

// covers: SC-07-18-09
#[tokio::test]
async fn the_board_shows_the_money_of_assigned_sites_only() {
    let (state, accountant) = board_state().await;
    state
        .inner
        .write()
        .await
        .dues_periods
        .push(period("71", 2026, 10, DuesPeriodStatus::Active));
    // September is closed history; October is the month to close.
    add_dues(
        &state,
        "71",
        &[
            (1, 9, 10_000, 9_000),
            (1, 10, 100_010, 0),
            (2, 10, 100_010, 100_010),
            (3, 10, 100_010, 40_000),
        ],
    )
    .await;
    add_dues(&state, "73", &[(1, 10, 999_900, 0)]).await;

    let board = rows(&state, &accountant).await;

    assert!(board.iter().all(|row| row.site_id != "73"));
    let akasya = row(&board, "71");
    // 1,610.20 principal and the 97.12 late fee accrued up to 20 November (#2112).
    assert_eq!(akasya.outstanding, Decimal::new(170_732, 2));
    assert_eq!(akasya.units_in_debt, 2);
    assert_eq!(akasya.month_accrued, Some(Decimal::new(300_030, 2)));
    assert_eq!(akasya.month_collected, Some(Decimal::new(140_010, 2)));
    assert_eq!(akasya.month_outstanding, Some(Decimal::new(160_020, 2)));
    assert_eq!(akasya.months_awaiting_close, 1);
    // covers: SC-07-18-16
    assert_eq!(akasya.waiting_periods.len(), 1);
    assert_eq!(akasya.waiting_periods.first(), akasya.period_name.as_ref());
    assert_eq!(akasya.close_due_date, Some(date(2026, 11, 10)));
    let summary = BillingPeriodService::new(&state)
        .summary("71", "period-71-2026-10")
        .await
        .unwrap();
    assert_eq!(akasya.month_outstanding, Some(summary.outstanding));
    assert_eq!(akasya.advance_balance, Decimal::ZERO);
    let begonya = row(&board, "72");
    assert_eq!(begonya.outstanding, Decimal::ZERO);
    assert_eq!(begonya.month_accrued, None);
    assert!(!begonya.close_available);
}

// covers: SC-07-18-22
#[tokio::test]
async fn the_board_advance_includes_money_held_for_a_former_resident() {
    let (state, accountant) = board_state().await;
    add_dues(&state, "71", &[(1, 9, 10_000, 0)]).await;
    {
        let mut inner = state.inner.write().await;
        let unit_id = unit("71", 1).id;
        inner.adjust_advance(&unit_id, "OWNER", Decimal::new(6_669, 2));
        inner.hold_advance(&unit_id, "7", "TENANT", Decimal::new(150_000, 2));
    }

    let board = rows(&state, &accountant).await;

    assert_eq!(row(&board, "71").advance_balance, Decimal::new(156_669, 2));
}

// covers: SC-07-18-10
#[tokio::test]
async fn equally_overdue_sites_are_ordered_by_open_debt() {
    let (state, accountant) = board_state().await;
    add_dues(&state, "71", &[(1, 9, 10_000, 0)]).await;
    add_dues(&state, "72", &[(1, 9, 20_000, 0)]).await;

    let board = rows(&state, &accountant).await;

    let names: Vec<&str> = board.iter().map(|row| row.site_name.as_str()).collect();
    assert_eq!(names, vec!["Begonya", "Akasya"]);
}

// covers: SC-07-19-11
#[tokio::test]
async fn a_reopened_month_is_offered_for_closing_again() {
    let (state, accountant) = board_state().await;
    state
        .inner
        .write()
        .await
        .dues_periods
        .push(period("71", 2026, 10, DuesPeriodStatus::Reopened));

    let board = rows(&state, &accountant).await;

    let akasya = row(&board, "71");
    assert_eq!(
        akasya.checklist_status,
        AccountantChecklistStatus::Ready,
        "{:?}",
        akasya.blocked_checks
    );
    assert!(akasya.close_available);
}

// covers: SC-07-18-23
#[tokio::test]
async fn the_open_total_includes_the_late_fee_evaluated_up_to_today() {
    let (state, accountant) = board_state().await;
    {
        let mut inner = state.inner.write().await;
        let flat = unit("71", 1);
        // 100.00 due on 15 October, 36 days before the board's 20 November:
        // the 5% monthly fee is 6.00 although no accrual row is stored yet.
        inner.dues.push(due(&flat, 10, 10_000, 0));
        inner.units.push(flat);
    }

    let board = rows(&state, &accountant).await;

    assert_eq!(row(&board, "71").outstanding, Decimal::new(10_600, 2));
}

// covers: SC-07-18-26
#[test]
fn only_pending_requests_the_accountant_may_decide_are_counted() {
    let request = |id: i64, requested_by: &str, status: &str| AdvanceExitSettlement {
        id,
        site_id: "71".to_string(),
        unit_id: "1".to_string(),
        unit_label: String::new(),
        request_key: id.to_string(),
        kind: "PAYOUT".to_string(),
        source_debtor: "TENANT".to_string(),
        target_debtor: None,
        amount: Decimal::ONE,
        beneficiary_name: "Departing Resident".to_string(),
        beneficiary_person_id: None,
        note: None,
        requested_by: requested_by.to_string(),
        status: status.to_string(),
        decided_by: None,
        decided_at: None,
        decision_note: None,
        payment_reference: None,
        self_approved: false,
        created_at: Utc.with_ymd_and_hms(2026, 11, 20, 9, 0, 0).unwrap(),
    };
    let settlements = [
        request(1, "manager@site.test", REQUEST_PENDING),
        request(2, "accountant@site.test", REQUEST_PENDING),
        request(3, "manager@site.test", "APPROVED"),
    ];

    assert_eq!(
        awaiting_decision_count(&settlements, "accountant@site.test", false),
        1
    );
    assert_eq!(
        awaiting_decision_count(&settlements, "accountant@site.test", true),
        2
    );
}
