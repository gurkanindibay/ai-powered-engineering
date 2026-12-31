//! STORY-07-28: opening balances of a site that joins mid-year (SPEC-010).

use chrono::{Days, NaiveDate};
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::accounting_service::AccountingService;
use sitepulse_backend::services::advance_offset_service::{settle_advances, OffsetScope};
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::fiscal_year_close_service::FiscalYearCloseService;
use sitepulse_backend::services::opening_balance_service::OpeningBalanceService;
use sitepulse_backend::services::opening_correction::correct;
use sitepulse_backend::services::resident_statement::build_statement;
use sitepulse_backend::services::DuesCalculationService;
use sitepulse_backend::state::AppState;

use crate::billing_period_lifecycle_tests::{liability, manager, SITE};

fn d(value: &str) -> Decimal {
    Decimal::from_str_exact(value).expect("decimal")
}

fn day(year: i32, month: u32, day: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(year, month, day).expect("date")
}

/// A site that has billed nothing yet, and one of its flats.
async fn new_site() -> (AppState, String) {
    let state = AppState::new_with_test_fixtures();
    let mut inner = state.inner.write().await;
    inner.dues.clear();
    inner.dues_periods.clear();
    inner.fiscal_years.clear();
    let unit = inner
        .units
        .iter()
        .find(|unit| unit.site_id == SITE)
        .map(|unit| unit.id.clone())
        .expect("a seeded flat");
    inner.advance_balances.clear();
    drop(inner);
    (state, unit)
}

fn debt(unit: &str) -> OpeningLine {
    OpeningLine {
        line_id: None,
        unit_id: unit.to_string(),
        debtor_type: DebtorType::Owner,
        liable_person_id: None,
        kind: OpeningLineKind::Debt,
        period_key: Some("2026-02".to_string()),
        due_date: Some(day(2026, 2, 10)),
        principal: d("900.00"),
        late_fee: d("90.00"),
        note: None,
        due_id: None,
    }
}

fn request(lines: Vec<OpeningLine>) -> SaveOpeningRequest {
    SaveOpeningRequest {
        opening_date: day(2026, 5, 1),
        cash: d("1500.00"),
        bank: d("42000.00"),
        reserve: d("2000.00"),
        vendor_payables: d("750.00"),
        lines,
    }
}

async fn confirmed(state: &AppState, lines: Vec<OpeningLine>) -> OpeningBalanceView {
    let service = OpeningBalanceService::new(state);
    let caller = manager("usr-site-manager-1");
    service
        .save_draft(&caller, request(lines))
        .await
        .expect("draft saves");
    service.confirm(&caller).await.expect("confirmation")
}

async fn balance_of(state: &AppState, account: &str) -> Decimal {
    AccountingService::new(state)
        .journal(SITE, None, None)
        .await
        .iter()
        .flat_map(|entry| entry.lines.iter())
        .filter(|line| line.account_code == account)
        .map(|line| line.debit - line.credit)
        .sum()
}

// covers: SC-07-28-01
#[tokio::test]
async fn the_first_fiscal_year_starts_on_the_opening_date() {
    let (state, _) = new_site().await;
    let view = confirmed(&state, Vec::new()).await;

    let year = view.first_year.expect("first year");
    assert_eq!(
        (year.year, year.start_date, year.end_date),
        (2026, day(2026, 5, 1), day(2026, 12, 31))
    );
    assert_eq!(state.inner.read().await.fiscal_years.len(), 1);
    let (status, _) = sitepulse_backend::handlers::accrue_monthly_dues(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::site(SITE),
        axum::Json(AccrueDuesPeriodRequest {
            site_id: SITE.to_string(),
            period: "2026-04".to_string(),
            amount: Some(d("500.00")),
            due_date: day(2026, 4, 15),
        }),
    )
    .await
    .expect_err("April is before the opening date");
    assert_eq!(status, axum::http::StatusCode::CONFLICT);
}

// covers: SC-07-28-02
#[tokio::test]
async fn opening_balances_are_not_income_or_expense() {
    let (state, unit) = new_site().await;
    confirmed(&state, vec![debt(&unit)]).await;

    assert_eq!(balance_of(&state, "100").await, d("1500.00"));
    assert_eq!(balance_of(&state, "102").await, d("42000.00"));
    assert_eq!(balance_of(&state, "320").await, d("-750.00"));
    assert_eq!(balance_of(&state, "549").await, d("-2000.00"));
    let report = AccountingService::new(&state)
        .account_report(SITE, 2026)
        .await
        .expect("report");
    assert_eq!(report.dues_accrued, Decimal::ZERO);
    assert_eq!(report.total_expenses, Decimal::ZERO);
    assert!(report.trial_balance_balanced);
}

// covers: SC-07-28-03
#[tokio::test]
async fn an_opening_debt_keeps_its_late_fee_and_accrues_from_the_opening_date() {
    let (state, unit) = new_site().await;
    confirmed(&state, vec![debt(&unit)]).await;
    let due = state.inner.read().await.dues[0].clone();
    let calc = DuesCalculationService::new();

    let on_opening = calc.calculate_delay_penalty(due.clone(), day(2026, 5, 1));
    assert_eq!(
        (on_opening.principal_amount, on_opening.delay_penalty),
        (d("900.00"), d("90.00"))
    );
    let later = calc.calculate_delay_penalty(due, day(2026, 5, 1) + Days::new(30));
    assert_eq!(later.delay_penalty, d("135.00"));

    // OB-7: the statement marks the carried-over debt, and the view lists the flats.
    let view = OpeningBalanceService::new(&state).get(SITE).await;
    assert!(view.units.iter().any(|flat| flat.unit_id == unit));
    let inner = state.inner.read().await;
    let flat = inner
        .units
        .iter()
        .find(|flat| flat.id == unit)
        .expect("flat");
    let statement = build_statement(&inner, flat, None, day(2026, 5, 1));
    assert!(statement
        .debtors
        .iter()
        .flat_map(|debtor| debtor.open_items.iter())
        .all(|item| item.opening_balance));
    assert!(statement
        .debtors
        .iter()
        .any(|debtor| !debtor.open_items.is_empty()));
}

// covers: SC-07-28-04
#[tokio::test]
async fn an_opening_credit_pays_a_later_bill() {
    let (state, unit) = new_site().await;
    let credit = OpeningLine {
        kind: OpeningLineKind::Credit,
        period_key: None,
        due_date: None,
        principal: d("600.00"),
        late_fee: Decimal::ZERO,
        ..debt(&unit)
    };
    confirmed(&state, vec![credit]).await;
    assert_eq!(balance_of(&state, "340").await, d("-600.00"));

    let mut bill = liability("due-may", "500.00", "0.00");
    bill.unit_id = unit.clone();
    bill.period = "2026-05".to_string();
    bill.due_date = day(2099, 1, 15);
    state.inner.write().await.dues.push(bill);
    settle_advances(
        &state,
        OffsetScope::Unit {
            site_id: SITE,
            unit_id: &unit,
        },
    )
    .await
    .expect("offset");

    let inner = state.inner.read().await;
    assert_eq!(inner.dues[0].status, DebtStatus::Paid);
    assert_eq!(inner.advance_balances[&unit].owner, d("100.00"));
}

// covers: SC-07-28-05
#[tokio::test]
async fn a_draft_changes_nothing() {
    let (state, unit) = new_site().await;
    let view = OpeningBalanceService::new(&state)
        .save_draft(&manager("usr-site-manager-1"), request(vec![debt(&unit)]))
        .await
        .expect("draft saves");

    assert_eq!(view.total_debts, d("990.00"));
    assert!(state.inner.read().await.dues.is_empty());
    assert!(AccountingService::new(&state)
        .journal(SITE, None, None)
        .await
        .iter()
        .all(|entry| entry.source != "OPENING"));
}

// covers: SC-07-28-06
#[tokio::test]
async fn confirmation_is_refused_once_a_month_is_billed() {
    let (state, _) = new_site().await;
    let service = OpeningBalanceService::new(&state);
    let caller = manager("usr-site-manager-1");
    service
        .save_draft(&caller, request(Vec::new()))
        .await
        .expect("draft saves");
    let mut bill = liability("due-may", "500.00", "0.00");
    bill.unit_id = state
        .inner
        .read()
        .await
        .units
        .iter()
        .find(|unit| unit.site_id == SITE)
        .map(|unit| unit.id.clone())
        .expect("flat");
    state.inner.write().await.dues.push(bill);

    let refused = service.confirm(&caller).await.expect_err("already billed");
    assert!(matches!(refused, FinanceError::Conflict(_)), "{refused:?}");
    assert_eq!(balance_of(&state, "500").await, Decimal::ZERO);
}

// covers: SC-07-28-09
#[tokio::test]
async fn the_account_report_follows_the_first_fiscal_year() {
    let (state, _) = new_site().await;
    confirmed(&state, Vec::new()).await;

    let report = AccountingService::new(&state)
        .account_report(SITE, 2026)
        .await
        .expect("report");
    assert_eq!(report.period_start, day(2026, 5, 1));
    assert_eq!(report.opening_cash, d("43500.00"));
    assert_eq!(
        report.opening_cash + report.collected - report.expenses_paid,
        report.closing_cash
    );
}

// covers: SC-07-28-10
#[tokio::test]
async fn only_a_finance_manager_can_confirm() {
    use axum::{body::Body, http::Request};
    use tower::ServiceExt;

    let (state, _) = new_site().await;
    let accountant = {
        let mut inner = state.inner.write().await;
        let mut accountant = inner
            .users
            .iter()
            .find(|user| user.id == "usr-site-manager-1")
            .cloned()
            .expect("seeded manager");
        accountant.id = "usr-accountant-1".to_string();
        accountant.email = "accountant@example.test".to_string();
        accountant.role = Role::Accountant;
        inner.users.push(accountant.clone());
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: accountant.id.clone(),
            site_id: SITE.to_string(),
            role: Role::Accountant,
        });
        accountant
    };
    crate::accountant_fixtures::record_agreements(&state).await;
    let token = sitepulse_backend::security::create(&state, &accountant, None)
        .await
        .expect("session")
        .access_token;
    let response = sitepulse_backend::app::build_router(state)
        .oneshot(
            Request::post("/api/v1/accounting/opening-balances/confirm")
                .header("authorization", format!("Bearer {token}"))
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(response.status(), axum::http::StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn invalid_drafts_and_second_confirmations_are_refused() {
    let (state, unit) = new_site().await;
    let service = OpeningBalanceService::new(&state);
    let caller: Caller = manager("usr-site-manager-1");
    let credit = OpeningLine {
        kind: OpeningLineKind::Credit,
        late_fee: Decimal::ZERO,
        ..debt(&unit)
    };
    let both = service
        .save_draft(&caller, request(vec![debt(&unit), credit]))
        .await
        .expect_err("debt and credit");
    assert!(matches!(both, FinanceError::Invalid(_)), "{both:?}");
    let mut mid_month = request(Vec::new());
    mid_month.opening_date = day(2026, 5, 2);
    assert!(matches!(
        service.save_draft(&caller, mid_month).await,
        Err(FinanceError::Invalid(_))
    ));

    confirmed(&state, Vec::new()).await;
    assert!(matches!(
        service.confirm(&caller).await,
        Err(FinanceError::Conflict(_))
    ));
    assert!(matches!(
        service.save_draft(&caller, request(Vec::new())).await,
        Err(FinanceError::Conflict(_))
    ));
}

fn correction(target: OpeningTarget, unit: &str, amount: &str) -> CorrectOpeningRequest {
    CorrectOpeningRequest {
        target,
        unit_id: Some(unit.to_string()),
        debtor_type: Some(DebtorType::Owner),
        liable_person_id: None,
        due_id: None,
        period_key: None,
        due_date: None,
        amount: d(amount),
        late_fee: Decimal::ZERO,
        reason: "Old books were misread".to_string(),
    }
}

async fn close_month(state: &AppState, period: &str) {
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "opening-month".to_string(),
        site_id: SITE.to_string(),
        period_name: period.to_string(),
        due_date: day(2026, 5, 15),
        status: DuesPeriodStatus::Closed,
        review_status: Default::default(),
        created_at: None,
    });
}

// covers: SC-07-28-07
#[tokio::test]
async fn a_correction_after_the_first_month_closed_is_reversed_and_replaced_today() {
    let (state, unit) = new_site().await;
    // Pinned so the late fee accrued by "today" stays below the amounts compared below.
    let state = state.with_clock(crate::support::clock_at(2026, 7, 15));
    let view = confirmed(&state, vec![debt(&unit)]).await;
    let due_id = view.opening.expect("opening").lines[0]
        .due_id
        .clone()
        .expect("liability");
    close_month(&state, "Mayıs 2026").await;
    let caller = manager("usr-site-manager-1");

    let mut request = correction(OpeningTarget::Debt, &unit, "700.00");
    request.due_id = Some(due_id.clone());
    request.late_fee = d("90.00");
    let view = correct(&state, &caller, request).await.expect("corrected");

    assert_eq!(view.total_debts, d("790.00"));
    let record = view.opening.expect("opening").corrections[0].clone();
    assert!(record.effective_date > day(2026, 5, 31));
    // The history names the person who made the correction (#1993).
    let name = state
        .inner
        .read()
        .await
        .users
        .iter()
        .find(|user| user.id == "usr-site-manager-1")
        .map(|user| user.full_name.clone())
        .expect("manager account");
    assert_eq!(record.created_by, name);
    assert_eq!(
        (record.old_amount, record.new_amount),
        (d("900.00"), d("700.00"))
    );
    let journal = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await;
    let receivable = |on: NaiveDate| -> Vec<Decimal> {
        journal
            .iter()
            .filter(|entry| entry.date == on && entry.reference == due_id)
            .flat_map(|entry| entry.lines.iter())
            .filter(|line| line.account_code == "120")
            .map(|line| line.debit - line.credit)
            .collect()
    };
    assert_eq!(receivable(day(2026, 5, 1)), [d("990.00")]);
    let mut posted = receivable(record.effective_date);
    posted.retain(|amount| amount.abs() >= d("790.00"));
    posted.sort();
    assert_eq!(posted, [d("-990.00"), d("790.00")]);
    let inner = state.inner.read().await;
    let due = inner.dues.iter().find(|due| due.id == due_id).expect("due");
    assert_eq!(
        (due.principal_amount, due.delay_penalty),
        (d("700.00"), d("90.00"))
    );
}

#[tokio::test]
async fn corrections_add_change_and_remove_figures_while_the_first_month_is_open() {
    let (state, unit) = new_site().await;
    let view = confirmed(&state, vec![debt(&unit)]).await;
    let due_id = view.opening.expect("opening").lines[0]
        .due_id
        .clone()
        .expect("liability");
    let caller = manager("usr-site-manager-1");

    let mut removal = correction(OpeningTarget::Debt, &unit, "0.00");
    removal.due_id = Some(due_id.clone());
    correct(&state, &caller, removal).await.expect("removed");
    let view = correct(
        &state,
        &caller,
        correction(OpeningTarget::Credit, &unit, "250.00"),
    )
    .await
    .expect("credit added");
    let view_cash = correct(
        &state,
        &caller,
        correction(OpeningTarget::Cash, &unit, "1800.00"),
    )
    .await
    .expect("cash corrected");

    assert_eq!(view.total_debts, Decimal::ZERO);
    assert_eq!(view_cash.total_credits, d("250.00"));
    assert_eq!(balance_of(&state, "100").await, d("1800.00"));
    assert_eq!(balance_of(&state, "340").await, d("-250.00"));
    assert_eq!(balance_of(&state, "120").await, Decimal::ZERO);
    let inner = state.inner.read().await;
    assert_eq!(inner.advance_of(&unit, "OWNER"), d("250.00"));
    let due = inner.dues.iter().find(|due| due.id == due_id).expect("due");
    assert_eq!(due.status, DebtStatus::Cancelled);
    drop(inner);

    let mut missed = correction(OpeningTarget::Debt, &unit, "100.00");
    missed.period_key = Some("2026-03".to_string());
    missed.due_date = Some(day(2026, 3, 10));
    assert!(matches!(
        correct(&state, &caller, missed.clone()).await,
        Err(FinanceError::Invalid(_))
    ));
    correct(
        &state,
        &caller,
        correction(OpeningTarget::Credit, &unit, "0.00"),
    )
    .await
    .expect("credit removed");
    let view = correct(&state, &caller, missed).await.expect("debt added");
    assert_eq!(view.total_debts, d("100.00"));
    // The added debt also earns late fee from the opening date.
    assert!(balance_of(&state, "120").await >= d("100.00"));
}

#[tokio::test]
async fn a_correction_needs_a_reason_and_cannot_go_below_what_is_paid_or_used() {
    let (state, unit) = new_site().await;
    let caller = manager("usr-site-manager-1");
    let early = correct(
        &state,
        &caller,
        correction(OpeningTarget::Cash, &unit, "1.00"),
    )
    .await;
    assert!(matches!(early, Err(FinanceError::Conflict(_))), "{early:?}");
    let view = confirmed(&state, vec![debt(&unit)]).await;
    let due_id = view.opening.expect("opening").lines[0]
        .due_id
        .clone()
        .expect("liability");
    let mut silent = correction(OpeningTarget::Cash, &unit, "1.00");
    silent.reason = "  ".to_string();
    let unchanged = correction(OpeningTarget::Cash, &unit, "1500.00");
    let reserve_above_money = correction(OpeningTarget::Reserve, &unit, "99999.00");
    for refused in [silent, unchanged, reserve_above_money] {
        let result = correct(&state, &caller, refused).await;
        assert!(
            matches!(result, Err(FinanceError::Invalid(_))),
            "{result:?}"
        );
    }
    state
        .inner
        .write()
        .await
        .dues
        .iter_mut()
        .find(|due| due.id == due_id)
        .expect("due")
        .paid_principal = d("800.00");
    let mut below = correction(OpeningTarget::Debt, &unit, "700.00");
    below.due_id = Some(due_id);
    let result = correct(&state, &caller, below).await;
    assert!(
        matches!(result, Err(FinanceError::Conflict(_))),
        "{result:?}"
    );
}

// covers: SC-07-28-08
#[tokio::test]
async fn the_year_snapshot_shows_opening_balances_separately() {
    let (state, unit) = new_site().await;
    let other = "second-flat".to_string();
    {
        let mut inner = state.inner.write().await;
        let mut second = inner
            .units
            .iter()
            .find(|flat| flat.id == unit)
            .cloned()
            .expect("flat");
        second.id = other.clone();
        second.unit_number += 1;
        inner.units.push(second);
    }
    let credit = OpeningLine {
        unit_id: other.clone(),
        kind: OpeningLineKind::Credit,
        period_key: None,
        due_date: None,
        principal: d("600.00"),
        late_fee: Decimal::ZERO,
        ..debt(&unit)
    };
    confirmed(&state, vec![debt(&unit), credit]).await;

    let pack = FiscalYearCloseService::new(&state)
        .preview(&manager("usr-site-manager-1"), 2026)
        .await
        .expect("snapshot");

    let block = pack.opening_balances.expect("opening block");
    assert_eq!(
        (block.cash, block.bank, block.receivables, block.credits),
        (d("1500.00"), d("42000.00"), d("990.00"), d("600.00"))
    );
    assert_eq!(
        (block.reserve, block.vendor_payables),
        (d("2000.00"), d("750.00"))
    );
    let row = |id: &str| {
        pack.units
            .iter()
            .find(|row| row.unit_id == id)
            .expect("unit row")
    };
    assert_eq!(row(&unit).opening_balance, d("990.00"));
    assert_eq!(row(&unit).accrued, Decimal::ZERO);
    assert_eq!(row(&other).opening_credit, d("600.00"));
    assert_eq!(row(&other).opening_balance, Decimal::ZERO);
}

// covers: SC-07-28-02, SC-07-28-06
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn confirming_in_postgres_posts_everything_and_blocks_earlier_months() {
    use sitepulse_backend::db::opening_balance_repository as repo;

    let db = crate::test_db::create("opening_balances").await;
    let client = db.owner.get().await.expect("test connection");
    client
        .batch_execute("TRUNCATE dues_periods, dues_liabilities, fiscal_years CASCADE")
        .await
        .expect("a site with no billing yet");
    let row = client
        .query_one(
            "SELECT u.site_id, u.id, u.owner_person_id FROM units u
              WHERE u.owner_person_id IS NOT NULL AND u.deleted_at IS NULL ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded owned flat");
    let (site, unit, owner): (i64, i64, i64) = (row.get(0), row.get(1), row.get(2));
    let site_id = site.to_string();
    let draft = SiteOpening {
        site_id: site_id.clone(),
        opening_date: day(2026, 5, 1),
        status: OpeningStatus::Draft,
        cash: d("1500.00"),
        bank: d("42000.00"),
        reserve: Decimal::ZERO,
        vendor_payables: Decimal::ZERO,
        // The credit comes first, so each line must be linked by its own row.
        lines: vec![
            OpeningLine {
                kind: OpeningLineKind::Credit,
                period_key: None,
                due_date: None,
                principal: d("600.00"),
                late_fee: Decimal::ZERO,
                ..debt(&unit.to_string())
            },
            debt(&unit.to_string()),
        ],
        confirmed_by: None,
        confirmed_at: None,
        corrections: Vec::new(),
    };
    repo::save_draft(Some(&db.pool), &draft)
        .await
        .expect("draft");

    let confirmed = repo::confirm(Some(&db.pool), &site_id, "manager@example.test")
        .await
        .expect("confirmation")
        .expect("stored in PostgreSQL");
    assert_eq!(confirmed.dues.len(), 1);
    assert_eq!(confirmed.dues[0].0.liable_person_id, Some(owner));

    let stored = client
        .query_one(
            "SELECT origin, delay_penalty, penalty_accrued_through, status, id
               FROM dues_liabilities WHERE unit_id=$1",
            &[&unit],
        )
        .await
        .expect("opening liability");
    assert_eq!(stored.get::<_, String>(0), "OPENING");
    assert_eq!(stored.get::<_, Decimal>(1), d("90.00"));
    assert_eq!(stored.get::<_, NaiveDate>(2), day(2026, 5, 1));
    assert_eq!(stored.get::<_, String>(3), "OVERDUE");
    assert_eq!(confirmed.dues[0].0.status, DebtStatus::Overdue);
    let links: Vec<(String, Option<i64>)> = client
        .query(
            "SELECT kind, due_id FROM site_opening_lines WHERE site_id=$1 ORDER BY id",
            &[&site],
        )
        .await
        .expect("opening lines")
        .iter()
        .map(|row| (row.get(0), row.get(1)))
        .collect();
    assert_eq!(
        links,
        [
            ("CREDIT".to_string(), None),
            ("DEBT".to_string(), Some(stored.get::<_, i64>(4))),
        ]
    );
    let year_start: NaiveDate = client
        .query_one(
            "SELECT start_date FROM fiscal_years WHERE site_id=$1",
            &[&site],
        )
        .await
        .expect("first year")
        .get(0);
    assert_eq!(year_start, day(2026, 5, 1));

    assert!(matches!(
        repo::confirm(Some(&db.pool), &site_id, "manager@example.test").await,
        Err(FinanceError::Conflict(_))
    ));
    assert!(matches!(
        repo::save_draft(Some(&db.pool), &draft).await,
        Err(FinanceError::Conflict(_))
    ));
    // OB-12: a correction changes the liability and is read back with the opening.
    let due_id = stored.get::<_, i64>(4);
    let request = CorrectOpeningRequest {
        target: OpeningTarget::Debt,
        unit_id: Some(unit.to_string()),
        debtor_type: Some(DebtorType::Owner),
        liable_person_id: None,
        due_id: Some(due_id.to_string()),
        period_key: None,
        due_date: None,
        amount: d("700.00"),
        late_fee: d("90.00"),
        reason: "Old books were misread".to_string(),
    };
    let state = sitepulse_backend::state::AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.openings = vec![confirmed.opening.clone()];
        inner.dues = vec![confirmed.dues[0].0.clone()];
        inner.units[0].id = unit.to_string();
        inner.units[0].site_id = site_id.clone();
    }
    let mut state = state;
    state.pool = Some(db.pool.clone());
    let mut caller = manager("usr-site-manager-1");
    caller.site_id = site_id.clone();
    let view = correct(&state, &caller, request).await.expect("correction");
    let written = view.opening.expect("opening").corrections;
    let principal: Decimal = client
        .query_one(
            "SELECT principal_amount FROM dues_liabilities WHERE id=$1",
            &[&due_id],
        )
        .await
        .expect("corrected liability")
        .get(0);
    assert_eq!((written.len(), principal), (1, d("700.00")));

    let early = client
        .execute(
            "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
             VALUES ($1, 'Nisan 2026', '2026-04', DATE '2026-04-15', 'ACTIVE')",
            &[&site],
        )
        .await;
    let refused = early.expect_err("April is before the opening date");
    assert_eq!(
        refused.code(),
        Some(&tokio_postgres::error::SqlState::CHECK_VIOLATION)
    );

    drop(client);
    let name = db.name.clone();
    drop(db.pool);
    drop(db.owner);
    db.admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop test database");
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn confirming_opening_credit_and_offsetting_keeps_integrity_view_clean() {
    use sitepulse_backend::db::opening_balance_repository as repo;

    let db = crate::test_db::create("opening_credit_offset").await;
    let client = db.owner.get().await.expect("test connection");
    client
        .batch_execute(
            "TRUNCATE dues_periods, dues_liabilities, fiscal_years, advance_balances, advance_ledger_entries CASCADE",
        )
        .await
        .expect("a site with no billing yet");
    let row = client
        .query_one(
            "SELECT u.site_id, u.id, u.owner_person_id FROM units u
              WHERE u.owner_person_id IS NOT NULL AND u.deleted_at IS NULL ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded owned flat");
    let (site, unit, owner): (i64, i64, i64) = (row.get(0), row.get(1), row.get(2));
    let site_id = site.to_string();
    let draft = SiteOpening {
        site_id: site_id.clone(),
        opening_date: day(2026, 5, 1),
        status: OpeningStatus::Draft,
        cash: Decimal::ZERO,
        bank: Decimal::ZERO,
        reserve: Decimal::ZERO,
        vendor_payables: Decimal::ZERO,
        lines: vec![OpeningLine {
            kind: OpeningLineKind::Credit,
            period_key: None,
            due_date: None,
            principal: d("300.00"),
            late_fee: Decimal::ZERO,
            ..debt(&unit.to_string())
        }],
        confirmed_by: None,
        confirmed_at: None,
        corrections: Vec::new(),
    };
    repo::save_draft(Some(&db.pool), &draft)
        .await
        .expect("draft");
    repo::confirm(Some(&db.pool), &site_id, "manager@example.test")
        .await
        .expect("confirmation")
        .expect("stored in PostgreSQL");

    let entry_person: Option<i64> = client
        .query_one(
            "SELECT person_id FROM advance_ledger_entries
              WHERE unit_id = $1 AND debtor_type = 'OWNER' AND entry_type = 'ADJUSTMENT_CREDIT'",
            &[&unit],
        )
        .await
        .expect("opening credit ledger row")
        .get(0);
    assert_eq!(entry_person, None);

    let violations_before: i64 = client
        .query_one(
            "SELECT COUNT(*) FROM v_integrity_violations WHERE check_name = 'advance_balance_vs_ledger'",
            &[],
        )
        .await
        .expect("integrity check before offset")
        .get(0);
    assert_eq!(violations_before, 0);

    // Bill a liability after the opening date and run the automatic advance offset.
    client
        .execute(
            "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
             VALUES ($1, 'Eylül 2026', '2026-09', DATE '2026-09-15', 'OPEN')",
            &[&site],
        )
        .await
        .expect("billing period");
    client
        .execute(
            "INSERT INTO dues_liabilities (unit_id, period, period_key, principal_amount, due_date, status, debtor_type, expense_type, liable_person_id)
             VALUES ($1, 'Eylül 2026', '2026-09', 500.00, DATE '2026-09-15', 'PENDING', 'OWNER', 'OPERATIONAL_DUES', $2)",
            &[&unit, &owner],
        )
        .await
        .expect("open liability");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload state from db");
    let summary = settle_advances(&state, OffsetScope::Site(&site_id))
        .await
        .expect("offset succeeds");
    assert_eq!(summary.total_offset, d("300.00"));

    let balance_after: Decimal = client
        .query_one(
            "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = 'OWNER'",
            &[&unit],
        )
        .await
        .expect("advance balance")
        .get(0);
    assert_eq!(balance_after, Decimal::ZERO);

    let violations_after: i64 = client
        .query_one("SELECT COUNT(*) FROM v_integrity_violations", &[])
        .await
        .expect("integrity check after offset")
        .get(0);
    assert_eq!(violations_after, 0);

    drop(client);
    let name = db.name.clone();
    drop(db.pool);
    drop(db.owner);
    db.admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop test database");
}

// covers: SC-07-28-20
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn confirming_a_debt_for_an_unowned_flat_names_the_flat() {
    use sitepulse_backend::db::opening_balance_repository as repo;

    let db = crate::test_db::create("opening_unowned").await;
    let client = db.owner.get().await.expect("test connection");
    client
        .batch_execute("TRUNCATE dues_periods, dues_liabilities, fiscal_years CASCADE")
        .await
        .expect("a site with no billing yet");
    let row = client
        .query_one(
            "SELECT u.site_id, u.id, CONCAT_WS(' ',
                    CASE WHEN LOWER(b.block_name) LIKE '%blok%' THEN b.block_name
                         ELSE b.block_name || ' Blok' END,
                    'D:' || u.unit_number)
               FROM units u LEFT JOIN blocks b ON b.id = u.block_id
              WHERE u.deleted_at IS NULL ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded flat");
    let (site, unit, label): (i64, i64, String) = (row.get(0), row.get(1), row.get(2));
    client
        .execute(
            "UPDATE units SET owner_person_id = NULL WHERE id = $1",
            &[&unit],
        )
        .await
        .expect("remove the owner");
    let draft = SiteOpening {
        site_id: site.to_string(),
        opening_date: day(2026, 5, 1),
        status: OpeningStatus::Draft,
        cash: Decimal::ZERO,
        bank: Decimal::ZERO,
        reserve: Decimal::ZERO,
        vendor_payables: Decimal::ZERO,
        lines: vec![debt(&unit.to_string())],
        confirmed_by: None,
        confirmed_at: None,
        corrections: Vec::new(),
    };
    repo::save_draft(Some(&db.pool), &draft)
        .await
        .expect("draft");

    let refused = repo::confirm(Some(&db.pool), &site.to_string(), "manager@example.test").await;

    let Some(FinanceError::Invalid(message)) = refused.err() else {
        panic!("expected an invalid-input refusal");
    };
    assert_eq!(
        message,
        format!("Flat {label} has no matching owner on record")
    );
}

// covers: SC-07-28-30
#[tokio::test]
async fn an_opening_debt_is_on_the_managers_overview_before_the_first_accrual() {
    let (state, unit) = new_site().await;
    confirmed(&state, vec![debt(&unit)]).await;
    let manager = state
        .inner
        .read()
        .await
        .users
        .iter()
        .find(|user| user.id == "usr-site-manager-1")
        .cloned()
        .expect("seeded manager");
    let token = sitepulse_backend::security::create(&state, &manager, None)
        .await
        .expect("session")
        .access_token;
    let response = tower::ServiceExt::oneshot(
        sitepulse_backend::app::build_router(state),
        axum::http::Request::get("/api/v1/site-admin/overview")
            .header("authorization", format!("Bearer {token}"))
            .body(axum::body::Body::empty())
            .expect("request"),
    )
    .await
    .expect("response");
    let bytes = axum::body::to_bytes(response.into_body(), 1 << 20)
        .await
        .expect("body");
    let overview: serde_json::Value = serde_json::from_slice(&bytes).expect("overview");

    let flat = overview["flats"]
        .as_array()
        .expect("flats")
        .iter()
        .find(|flat| flat["id"] == unit.as_str())
        .expect("the debtor's flat");
    let owed: Decimal = flat["open_debts_by_role"]["OWNER"]
        .as_str()
        .and_then(|amount| amount.parse().ok())
        .expect("owner debt");
    assert!(
        owed >= d("990.00"),
        "principal and opening late fee: {owed}"
    );
    assert!(!overview["available_periods"]
        .as_array()
        .expect("periods")
        .is_empty());
}
