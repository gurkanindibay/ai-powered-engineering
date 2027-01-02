//! STORY-07-17 year close scenarios (Y2, YC1–YC6, FY-4, FY-7, UX-9).

use chrono::NaiveDate;
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::fiscal_year_close_service::FiscalYearCloseService;
use sitepulse_backend::state::AppState;
use sitepulse_domain::domain::{FiscalYearState, PeriodReviewStatus};

use crate::billing_period_lifecycle_tests::{fixture, liability, manager, PERIOD_ID, SITE, UNIT};

fn d(value: &str) -> Decimal {
    Decimal::from_str_exact(value).unwrap()
}

fn date(year: i32, month: u32, day: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(year, month, day).unwrap()
}

fn closed_month(year: i32, month: u32) -> DuesPeriod {
    DuesPeriod {
        id: format!("period-{year}-{month:02}"),
        site_id: SITE.to_string(),
        period_name: format!("{year}-{month:02}"),
        due_date: date(year, month, 15),
        status: DuesPeriodStatus::Closed,
        review_status: PeriodReviewStatus::Reviewed,
        created_at: None,
    }
}

/// Fiscal year 2026 waiting for Y2: every month closed and reviewed, one debt of
/// 100.00 with 40.00 settled from an advance.
async fn closing_year() -> AppState {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "40.00").await;
    let mut inner = state.inner.write().await;
    inner.payment_receipts.clear();
    inner.site_bank_accounts.clear();
    inner.capital_projects.clear();
    inner.dues_periods.retain(|period| period.id == PERIOD_ID);
    inner.dues_periods[0].review_status = PeriodReviewStatus::Reviewed;
    for month in (1..=12).filter(|month| *month != 10) {
        inner.dues_periods.push(closed_month(2026, month));
    }
    inner.fiscal_years.clear();
    inner.fiscal_years.push(FiscalYearRecord {
        id: "year-2026".to_string(),
        site_id: SITE.to_string(),
        year: 2026,
        start_month: 1,
        start_date: date(2026, 1, 1),
        end_date: date(2026, 12, 31),
        state: FiscalYearState::Closing,
        snapshot_voided: false,
        audit_signature_voided: false,
        rejection_flag: false,
    });
    drop(inner);
    state
}

/// A written reason for every warning the year currently raises.
async fn reasons_for_warnings(state: &AppState, year: i32) -> CloseFiscalYearRequest {
    let evaluation =
        sitepulse_backend::services::billing_period_service::BillingPeriodService::new(state)
            .evaluate_year_close(SITE, year)
            .await
            .unwrap();
    CloseFiscalYearRequest {
        accepted_warnings: evaluation
            .checks
            .iter()
            .filter(|check| check.status == CloseCheckStatus::Warning)
            .map(|check| AcceptedYearWarning {
                check_id: check.check_id.clone(),
                reason: "Agreed at the board meeting".to_string(),
            })
            .collect(),
    }
}

fn unit_row(snapshot: &FiscalYearSnapshot) -> &FiscalYearUnitBalance {
    snapshot
        .units
        .iter()
        .find(|unit| unit.unit_id == UNIT)
        .expect("the unit has a row")
}

async fn year_state(state: &AppState) -> FiscalYearState {
    state.inner.read().await.fiscal_years[0].state
}

// covers: SC-07-17-01
#[tokio::test]
async fn closing_the_year_freezes_the_figures_and_marks_the_year_closed() {
    let state = closing_year().await;
    let service = FiscalYearCloseService::new(&state);
    let request = reasons_for_warnings(&state, 2026).await;
    assert!(
        !request.accepted_warnings.is_empty(),
        "no budget draft: YC6 warns"
    );

    let snapshot = service
        .close(&manager("manager-close"), 2026, &request, "year-close")
        .await
        .unwrap();

    assert_eq!(snapshot.snapshot_version, 1);
    assert_eq!(snapshot.accepted_warnings, request.accepted_warnings);
    assert_eq!(snapshot.months.len(), 12);
    let unit = unit_row(&snapshot);
    assert_eq!(unit.accrued, d("100.00"));
    assert_eq!(unit.paid, d("40.00"));
    assert_eq!(
        unit.closing_balance,
        unit.accrued + unit.late_fees - unit.paid
    );
    assert!(snapshot
        .debtors
        .iter()
        .any(|debtor| debtor.unit_id == UNIT && debtor.balance == unit.closing_balance));
    assert!(snapshot
        .income
        .iter()
        .any(|line| line.account_code == "600" && line.amount == d("100.00")));
    assert_eq!(year_state(&state).await, FiscalYearState::Closed);

    // A later change to the live rows cannot rewrite the closed year.
    state.inner.write().await.dues[0].principal_amount = d("1.00");
    let detail = service.detail(SITE, 2026).await.unwrap();
    assert_eq!(detail.overview.snapshot_version, Some(1));
    assert_eq!(detail.overview.closed_month_count, 12);
    let stored = detail.snapshot.expect("stored snapshot");
    assert_eq!(unit_row(&stored).accrued, d("100.00"));
}

// covers: SC-07-17-02
#[tokio::test]
async fn an_open_month_blocks_the_year_close_with_rc10() {
    let state = closing_year().await;
    state.inner.write().await.dues_periods[1].status = DuesPeriodStatus::Active;

    let error = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &CloseFiscalYearRequest::default(),
            "year-close",
        )
        .await
        .unwrap_err();

    assert!(matches!(&error, FinanceError::Conflict(message)
        if message.contains("RC-10") && message.contains("YC1")));
    assert_eq!(year_state(&state).await, FiscalYearState::Closing);
    assert!(state.inner.read().await.fiscal_year_snapshots.is_empty());
}

// covers: SC-07-17-03
#[tokio::test]
async fn every_warning_needs_its_own_reason() {
    let state = closing_year().await;
    let service = FiscalYearCloseService::new(&state);
    let manager = manager("manager-close");

    let missing = service
        .close(&manager, 2026, &CloseFiscalYearRequest::default(), "r1")
        .await
        .unwrap_err();
    assert!(matches!(missing, FinanceError::Conflict(_)));

    let mut blank = reasons_for_warnings(&state, 2026).await;
    blank.accepted_warnings[0].reason = "  ".to_string();
    let blank = service
        .close(&manager, 2026, &blank, "r2")
        .await
        .unwrap_err();
    assert!(matches!(blank, FinanceError::Invalid(_)));

    let mut unrelated = reasons_for_warnings(&state, 2026).await;
    unrelated.accepted_warnings.push(AcceptedYearWarning {
        check_id: "YC1".to_string(),
        reason: "Not a warning".to_string(),
    });
    let unrelated = service
        .close(&manager, 2026, &unrelated, "r3")
        .await
        .unwrap_err();
    assert!(matches!(unrelated, FinanceError::Invalid(_)));
    assert_eq!(year_state(&state).await, FiscalYearState::Closing);
}

// covers: SC-07-17-04
#[tokio::test]
async fn a_year_starting_in_july_checks_its_own_twelve_months() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        for month in 1..=6 {
            inner.dues_periods.push(closed_month(2027, month));
        }
        let year = &mut inner.fiscal_years[0];
        year.year = 2027;
        year.start_month = 7;
        year.start_date = date(2026, 7, 1);
        year.end_date = date(2027, 6, 30);
        // An open month before the window belongs to the previous year.
        inner
            .dues_periods
            .iter_mut()
            .find(|period| period.period_name == "2026-03")
            .unwrap()
            .status = DuesPeriodStatus::Active;
    }
    let service = FiscalYearCloseService::new(&state);
    let request = reasons_for_warnings(&state, 2027).await;

    let snapshot = service
        .close(&manager("manager-close"), 2027, &request, "year-close")
        .await
        .unwrap();

    let months: Vec<_> = snapshot
        .months
        .iter()
        .map(|month| month.period_key.as_str())
        .collect();
    assert_eq!(months.len(), 12);
    assert_eq!(months.first(), Some(&"2026-07"));
    assert_eq!(months.last(), Some(&"2027-06"));
}

// covers: SC-07-17-05
#[tokio::test]
async fn an_unpaid_debt_of_an_earlier_year_is_the_opening_balance() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        let mut old = liability("due-2025", "30.00", "0.00");
        old.period = "2025-12".to_string();
        old.due_date = date(2025, 12, 15);
        old.penalty_accrued_through = Some(date(2025, 12, 31));
        inner.dues.push(old);
    }

    let preview = FiscalYearCloseService::new(&state)
        .preview(&manager("manager-close"), 2026)
        .await
        .unwrap();

    let unit = unit_row(&preview);
    assert_eq!(unit.opening_balance, d("30.00"));
    assert_eq!(
        unit.closing_balance,
        unit.opening_balance + unit.accrued + unit.late_fees + unit.adjustments - unit.paid
    );
    let debtor = preview
        .debtors
        .iter()
        .find(|debtor| debtor.unit_id == UNIT)
        .expect("debtor");
    assert_eq!(debtor.oldest_due_date, Some(date(2025, 12, 15)));
    assert_eq!(debtor.days_overdue, 381);
    // The preview stores nothing.
    assert_eq!(year_state(&state).await, FiscalYearState::Closing);
    assert!(state.inner.read().await.fiscal_year_snapshots.is_empty());
}

// covers: SC-07-17-06
#[tokio::test]
async fn only_staff_close_a_closing_year_and_only_once() {
    let state = closing_year().await;
    let service = FiscalYearCloseService::new(&state);
    let request = reasons_for_warnings(&state, 2026).await;
    let owner = Caller {
        role: Role::HomeOwner,
        ..manager("owner-1")
    };

    let forbidden = service
        .close(&owner, 2026, &request, "r1")
        .await
        .unwrap_err();
    assert!(matches!(forbidden, FinanceError::Forbidden(_)));

    service
        .close(&manager("manager-close"), 2026, &request, "r2")
        .await
        .unwrap();
    let again = service
        .close(&manager("manager-close"), 2026, &request, "r3")
        .await
        .unwrap_err();
    assert!(matches!(again, FinanceError::Conflict(_)));
    assert_eq!(state.inner.read().await.fiscal_year_snapshots.len(), 1);
}

// covers: SC-07-17-11
#[tokio::test]
async fn with_an_assigned_accountant_only_the_accountant_closes_the_year() {
    let state = closing_year().await;
    let accountant = Caller {
        role: Role::Accountant,
        ..manager("accountant-close")
    };
    state.inner.write().await.users.push(User {
        id: accountant.user_id.clone(),
        email: accountant.email.clone(),
        password_hash: None,
        auth_provider: AuthProvider::default(),
        google_sub: None,
        avatar_url: None,
        full_name: "Year Accountant".to_string(),
        phone: "5550000000".to_string(),
        role: Role::Accountant,
        site_id: SITE.to_string(),
        must_change_password: false,
        created_at: chrono::DateTime::UNIX_EPOCH,
        person_id: None,
    });
    crate::accountant_fixtures::record_agreements(&state).await;
    let service = FiscalYearCloseService::new(&state);
    let request = reasons_for_warnings(&state, 2026).await;

    service
        .preview(&manager("manager-close"), 2026)
        .await
        .unwrap();
    let refused = service
        .close(&manager("manager-close"), 2026, &request, "r1")
        .await
        .unwrap_err();
    assert!(matches!(refused, FinanceError::Forbidden(_)));
    assert_eq!(year_state(&state).await, FiscalYearState::Closing);

    service
        .close(&accountant, 2026, &request, "r2")
        .await
        .unwrap();
    assert_eq!(year_state(&state).await, FiscalYearState::Closed);
}

// covers: SC-07-17-07
#[tokio::test]
async fn closing_again_after_a_reopen_stores_the_next_version() {
    let state = closing_year().await;
    let service = FiscalYearCloseService::new(&state);
    let request = reasons_for_warnings(&state, 2026).await;
    service
        .close(&manager("manager-close"), 2026, &request, "r1")
        .await
        .unwrap();
    {
        // Y5 voids the snapshot; Y1 sends the ended year back to CLOSING.
        let mut inner = state.inner.write().await;
        inner.fiscal_years[0].state = FiscalYearState::Closing;
        inner.fiscal_years[0].snapshot_voided = true;
    }
    let voided = service.detail(SITE, 2026).await.unwrap();
    assert_eq!(voided.overview.snapshot_version, None);
    assert!(voided.snapshot.is_none());

    let second = service
        .close(&manager("manager-close"), 2026, &request, "r2")
        .await
        .unwrap();

    assert_eq!(second.snapshot_version, 2);
    assert_eq!(state.inner.read().await.fiscal_year_snapshots.len(), 2);
}

// covers: SC-07-21-04
#[tokio::test]
async fn the_timeline_adds_the_running_year_that_has_no_record_yet() {
    let state = closing_year().await;
    state.inner.write().await.dues_periods.push(DuesPeriod {
        status: DuesPeriodStatus::Active,
        ..closed_month(2027, 1)
    });
    let service = FiscalYearCloseService::new(&state);

    let stored = service.list(SITE).await;
    let timeline = service.timeline(SITE).await;

    assert_eq!(stored.len(), 1);
    let years: Vec<_> = timeline
        .iter()
        .map(|year| (year.fiscal_year, year.state))
        .collect();
    assert_eq!(
        years,
        vec![
            (2027, FiscalYearState::Open),
            (2026, FiscalYearState::Closing)
        ],
        "newest first"
    );
    assert_eq!(timeline[0].months.len(), 12);
}

// covers: SC-07-17-27
#[tokio::test]
async fn an_ended_open_year_starts_closing_on_request() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "40.00")
        .await
        .with_clock(crate::support::clock_at(2027, 1, 15));
    state.inner.write().await.fiscal_years.clear();
    let service = FiscalYearCloseService::new(&state);

    let before = service.timeline(SITE).await;
    assert_eq!(before[0].fiscal_year, 2026);
    assert_eq!(before[0].state, FiscalYearState::Open);

    let started = service
        .start_closing(&manager("manager-start"), 2026, "start-year")
        .await
        .unwrap();
    assert_eq!(started.state, FiscalYearState::Closing);
    assert_eq!(year_state(&state).await, FiscalYearState::Closing);

    let again = service
        .start_closing(&manager("manager-start"), 2026, "start-year-again")
        .await
        .unwrap();
    assert_eq!(again.state, FiscalYearState::Closing);

    state
        .inner
        .write()
        .await
        .dues_periods
        .push(closed_month(2027, 1));
    let future = service
        .start_closing(&manager("manager-start"), 2027, "start-future")
        .await;
    assert!(matches!(future, Err(FinanceError::Conflict(_))));
}

// covers: SC-07-17-29
#[tokio::test]
async fn start_closing_respects_a_pending_short_first_year_and_rejects_overlaps() {
    let short = fixture(DuesPeriodStatus::Closed, "100.00", "40.00")
        .await
        .with_clock(crate::support::clock_at(2027, 4, 15));
    {
        let mut inner = short.inner.write().await;
        inner.fiscal_years.clear();
        if let Some(site) = inner.sites.iter_mut().find(|site| site.id == SITE) {
            site.fiscal_year_start_month = 4;
            site.fiscal_year_start_effective_on = Some(date(2027, 1, 1));
        }
        inner.fiscal_years.push(FiscalYearRecord {
            id: "year-2026".to_string(),
            site_id: SITE.to_string(),
            year: 2026,
            start_month: 1,
            start_date: date(2026, 1, 1),
            end_date: date(2026, 12, 31),
            state: FiscalYearState::Closed,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
        inner.dues_periods.clear();
        inner.dues_periods.push(closed_month(2027, 2));
    }
    let started = FiscalYearCloseService::new(&short)
        .start_closing(&manager("manager-start"), 2027, "start-short")
        .await
        .unwrap();
    assert_eq!(started.fiscal_year, 2027);
    assert_eq!(started.start_date, date(2027, 1, 1));
    assert_eq!(started.end_date, date(2027, 3, 31));
    assert_eq!(started.state, FiscalYearState::Closing);
    assert!(short
        .inner
        .read()
        .await
        .sites
        .iter()
        .find(|site| site.id == SITE)
        .and_then(|site| site.fiscal_year_start_effective_on)
        .is_none());

    let overlap = fixture(DuesPeriodStatus::Closed, "100.00", "40.00")
        .await
        .with_clock(crate::support::clock_at(2027, 4, 15));
    {
        let mut inner = overlap.inner.write().await;
        inner.fiscal_years.clear();
        if let Some(site) = inner.sites.iter_mut().find(|site| site.id == SITE) {
            site.fiscal_year_start_month = 4;
            site.fiscal_year_start_effective_on = None;
        }
        inner.fiscal_years.push(FiscalYearRecord {
            id: "year-2026".to_string(),
            site_id: SITE.to_string(),
            year: 2026,
            start_month: 1,
            start_date: date(2026, 1, 1),
            end_date: date(2026, 12, 31),
            state: FiscalYearState::Closed,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
        inner.dues_periods.clear();
        inner.dues_periods.push(closed_month(2027, 2));
    }
    let error = FiscalYearCloseService::new(&overlap)
        .start_closing(&manager("manager-start"), 2027, "start-overlap")
        .await;
    assert!(matches!(error, Err(FinanceError::Conflict(_))));
    assert!(overlap
        .inner
        .read()
        .await
        .fiscal_years
        .iter()
        .all(|record| record.year != 2027));
}

// covers: SC-07-25-07
#[tokio::test]
async fn review_interval_defaults_to_quarterly() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        for period in &mut inner.dues_periods {
            if !matches!(
                period.period_name.as_str(),
                "2026-03" | "2026-06" | "2026-09" | "2026-12"
            ) {
                period.review_status = PeriodReviewStatus::AwaitingReview;
            }
        }
    }
    let billing_service =
        sitepulse_backend::services::billing_period_service::BillingPeriodService::new(&state);
    let evaluation = billing_service
        .evaluate_year_close(SITE, 2026)
        .await
        .unwrap();
    let yc5 = evaluation
        .checks
        .iter()
        .find(|check| check.check_id == "YC5")
        .expect("YC5");
    assert_eq!(yc5.status, CloseCheckStatus::Passed);

    {
        let mut inner = state.inner.write().await;
        for period in &mut inner.dues_periods {
            if period.period_name == "2026-03" {
                period.review_status = PeriodReviewStatus::AwaitingReview;
            }
        }
    }
    let evaluation = billing_service
        .evaluate_year_close(SITE, 2026)
        .await
        .unwrap();
    let yc5 = evaluation
        .checks
        .iter()
        .find(|check| check.check_id == "YC5")
        .expect("YC5");
    assert_eq!(yc5.status, CloseCheckStatus::Warning);
}

// covers: SC-07-25-08
#[tokio::test]
async fn year_close_uses_configured_monthly_review_interval() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.auditor_review_intervals.insert(SITE.to_string(), 1);
        for period in &mut inner.dues_periods {
            if period.period_name == "2026-02" {
                period.review_status = PeriodReviewStatus::AwaitingReview;
            }
        }
    }
    let billing_service =
        sitepulse_backend::services::billing_period_service::BillingPeriodService::new(&state);
    let evaluation = billing_service
        .evaluate_year_close(SITE, 2026)
        .await
        .unwrap();
    let yc5 = evaluation
        .checks
        .iter()
        .find(|check| check.check_id == "YC5")
        .expect("YC5");
    assert_eq!(yc5.status, CloseCheckStatus::Warning);

    let service = FiscalYearCloseService::new(&state);
    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = service
        .close(&manager("manager-close"), 2026, &request, "close-yc5")
        .await
        .unwrap();
    assert!(snapshot
        .audit_report
        .expect("audit report")
        .findings
        .iter()
        .any(|finding| {
            finding.check_id == "YC5"
                && finding.period_key.as_deref() == Some("2026-02")
                && finding.severity == "WARNING"
        }));
}

#[tokio::test]
async fn year_end_pack_marks_resolved_findings_as_resolved() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues_periods[0].review_status = PeriodReviewStatus::FindingResolved;
        inner.dues_period_reviews.push(DuesPeriodReviewRecord {
            reviewer_id: "auditor".to_string(),
            site_id: SITE.to_string(),
            period_id: PERIOD_ID.to_string(),
            status: PeriodReviewStatus::FindingRaised.as_str().to_string(),
            comment: Some("Missing invoice".to_string()),
            reviewed_at: chrono::DateTime::from_timestamp(100, 0).unwrap(),
        });
        inner.dues_period_reviews.push(DuesPeriodReviewRecord {
            reviewer_id: "auditor".to_string(),
            site_id: SITE.to_string(),
            period_id: PERIOD_ID.to_string(),
            status: PeriodReviewStatus::FindingResolved.as_str().to_string(),
            comment: Some("Invoice attached".to_string()),
            reviewed_at: chrono::DateTime::from_timestamp(200, 0).unwrap(),
        });
    }
    let service = FiscalYearCloseService::new(&state);
    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = service
        .close(&manager("manager-close"), 2026, &request, "close-resolved")
        .await
        .unwrap();
    assert!(snapshot
        .audit_report
        .expect("audit report")
        .findings
        .iter()
        .any(|finding| {
            finding.check_id == "T3"
                && finding.severity == "RESOLVED"
                && finding.message == "Missing invoice"
                && finding.reason.as_deref() == Some("Invoice attached")
        }));
}

// ---- YC3: every active bank account's year-end balance against its statement ----

fn bank_account(id: &str, name: &str) -> SiteBankAccount {
    SiteBankAccount {
        id: id.to_string(),
        site_id: SITE.to_string(),
        bank_code: "KUVEYT_TURK".to_string(),
        bank_name: name.to_string(),
        iban: format!("TR00-{id}"),
        account_holder: "Site".to_string(),
        statement_format: BankStatementFormat::Excel,
        is_active: true,
        configured_by: None,
        created_at: chrono::DateTime::UNIX_EPOCH,
        updated_at: chrono::DateTime::UNIX_EPOCH,
    }
}

fn statement_run(id: i64, account: &str, closing: &str) -> BankReconciliationRun {
    BankReconciliationRun {
        id,
        site_id: SITE.to_string(),
        business_date: date(2026, 12, 31),
        bank_movement: Decimal::ZERO,
        ledger_movement: Decimal::ZERO,
        difference: Decimal::ZERO,
        bank_closing_balance: Some(d(closing)),
        site_bank_account_id: Some(account.to_string()),
        details: serde_json::json!({}),
        run_by: "test".to_string(),
        created_at: chrono::DateTime::UNIX_EPOCH,
    }
}

async fn yc3(state: &AppState) -> CloseCheckResult {
    sitepulse_backend::services::billing_period_service::BillingPeriodService::new(state)
        .evaluate_year_close(SITE, 2026)
        .await
        .unwrap()
        .checks
        .into_iter()
        .find(|check| check.check_id == "YC3")
        .expect("YC3")
}

#[tokio::test]
async fn yc3_passes_when_every_account_statement_matches_the_ledger() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .site_bank_accounts
            .push(bank_account("a1", "Bank One"));
        inner
            .site_bank_accounts
            .push(bank_account("a2", "Bank Two"));
        inner
            .finance
            .bank_reconciliations
            .push(statement_run(1, "a1", "0.00"));
        inner
            .finance
            .bank_reconciliations
            .push(statement_run(2, "a2", "0.00"));
    }
    assert_eq!(yc3(&state).await.status, CloseCheckStatus::Passed);
}

// covers: SC-07-12-74
#[tokio::test]
async fn yc3_names_an_account_without_a_year_end_statement() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .site_bank_accounts
            .push(bank_account("a1", "Bank One"));
        inner
            .site_bank_accounts
            .push(bank_account("a2", "Bank Two"));
        inner
            .finance
            .bank_reconciliations
            .push(statement_run(1, "a1", "0.00"));
    }
    let check = yc3(&state).await;
    assert_eq!(check.status, CloseCheckStatus::Blocked);
    assert!(check.message.contains("Bank Two") && !check.message.contains("Bank One"));
    assert_eq!(check.accounts, vec!["Bank Two (TR00-a2)".to_string()]);
}

// covers: SC-07-12-74
#[tokio::test]
async fn yc3_blocks_when_the_statement_differs_from_the_ledger() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .site_bank_accounts
            .push(bank_account("a1", "Bank One"));
        inner
            .finance
            .bank_reconciliations
            .push(statement_run(1, "a1", "25.00"));
    }
    let check = yc3(&state).await;
    assert_eq!(check.status, CloseCheckStatus::Blocked);
    assert!(check.message.contains("Bank One") && check.message.contains("25.00"));
}

#[tokio::test]
async fn a_reconciliation_run_for_an_unknown_account_is_refused() {
    let state = closing_year().await;
    let result =
        sitepulse_backend::services::bank_matching_service::BankMatchingService::new(&state)
            .daily_reconciliation(
                &manager("user-1"),
                DailyReconciliationRequest {
                    business_date: date(2026, 12, 31),
                    bank_closing_balance: Some(Decimal::ZERO),
                    site_bank_account_id: Some("nope".to_string()),
                    balance_only: false,
                    lines: vec![],
                },
            )
            .await;
    assert!(
        matches!(&result, Err(FinanceError::Invalid(message)) if message.contains("site_bank_account_id"))
    );
}

// covers: SC-07-17-12
#[tokio::test]
async fn year_end_statements_list_an_account_configured_on_the_site_clock() {
    let state = closing_year()
        .await
        .with_clock(crate::support::clock_at(2026, 11, 19));
    let configured =
        sitepulse_backend::services::site_bank_account_service::SiteBankAccountService::new(
            state.clone(),
        )
        .configure_account(
            SITE,
            ConfigureBankAccountRequest {
                bank_code: "KUVEYT_TURK".to_string(),
                iban: "TR190020500009863791600001".to_string(),
                account_holder: "Begonya Sitesi".to_string(),
                configured_by: None,
            },
        )
        .await
        .unwrap();

    let sheet =
        sitepulse_backend::services::bank_matching_service::BankMatchingService::new(&state)
            .year_end_statements(SITE, 2026)
            .await
            .unwrap();

    assert_eq!(
        sheet
            .accounts
            .iter()
            .map(|account| account.iban.as_str())
            .collect::<Vec<_>>(),
        vec![configured.iban.as_str()]
    );
}

// covers: SC-07-17-12
#[tokio::test]
async fn year_end_statements_list_every_active_account_with_its_recorded_balance() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .site_bank_accounts
            .push(bank_account("a1", "Bank One"));
        inner
            .site_bank_accounts
            .push(bank_account("a2", "Bank Two"));
        inner
            .finance
            .bank_reconciliations
            .push(statement_run(1, "a2", "12.50"));
    }

    let sheet =
        sitepulse_backend::services::bank_matching_service::BankMatchingService::new(&state)
            .year_end_statements(SITE, 2026)
            .await
            .unwrap();

    assert_eq!(sheet.business_date, date(2026, 12, 31));
    assert!(sheet.ledger_balance.is_some());
    let balances: Vec<_> = sheet
        .accounts
        .iter()
        .map(|account| (account.id.as_str(), account.closing_balance))
        .collect();
    assert_eq!(balances, vec![("a1", None), ("a2", Some(d("12.50")))]);
}

#[tokio::test]
async fn close_checks_for_fiscal_year_returns_unique_year_checks_without_duplication() {
    let state = closing_year().await;
    let evaluation = sitepulse_backend::services::BillingPeriodService::new(&state)
        .evaluate_close_checks(SITE, None, Some(2026))
        .await
        .expect("fiscal year close checks");
    let ids: Vec<_> = evaluation
        .checks
        .iter()
        .map(|c| c.check_id.as_str())
        .collect();
    assert_eq!(ids, vec!["YC1", "YC2", "YC3", "YC4", "YC5", "YC6"]);
}

#[tokio::test]
async fn a_balance_only_run_reports_no_ledger_mismatch() {
    let state = closing_year().await;
    state
        .inner
        .write()
        .await
        .site_bank_accounts
        .push(bank_account("a1", "Bank One"));

    let run = sitepulse_backend::services::bank_matching_service::BankMatchingService::new(&state)
        .daily_reconciliation(
            &manager("user-1"),
            DailyReconciliationRequest {
                business_date: date(2026, 12, 31),
                bank_closing_balance: Some(d("10.00")),
                site_bank_account_id: Some("a1".to_string()),
                balance_only: true,
                lines: vec![],
            },
        )
        .await
        .unwrap();

    assert_eq!(run.difference, Decimal::ZERO);
    assert_eq!(run.ledger_movement, Decimal::ZERO);
    assert_eq!(run.details["balance_only"], true);
    assert_eq!(run.bank_closing_balance, Some(d("10.00")));
}

fn utc(year: i32, month: u32, day: u32, hour: u32) -> chrono::DateTime<chrono::Utc> {
    date(year, month, day)
        .and_hms_opt(hour, 0, 0)
        .expect("time")
        .and_utc()
}

// covers: SC-07-17-15
#[tokio::test]
async fn yc3_skips_an_account_first_entered_after_the_year_end() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        let mut account = bank_account("a1", "Bank One");
        account.created_at = utc(2027, 1, 10, 12);
        inner.site_bank_accounts.push(account);
    }
    assert_eq!(yc3(&state).await.status, CloseCheckStatus::Passed);
}

// covers: SC-07-17-16
#[tokio::test]
async fn yc3_uses_the_site_local_date_of_a_replacement() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        // 22:00 UTC on 31 December is 1 January in Istanbul: still held at year end.
        let mut held = bank_account("a1", "Held Bank");
        held.is_active = false;
        held.updated_at = utc(2026, 12, 31, 22);
        let mut gone = bank_account("a2", "Gone Bank");
        gone.is_active = false;
        gone.updated_at = utc(2026, 12, 30, 12);
        inner.site_bank_accounts.push(held);
        inner.site_bank_accounts.push(gone);
    }
    let check = yc3(&state).await;
    assert_eq!(check.accounts, vec!["Held Bank (TR00-a1)".to_string()]);

    let refused =
        sitepulse_backend::services::bank_matching_service::BankMatchingService::new(&state)
            .daily_reconciliation(
                &manager("user-1"),
                DailyReconciliationRequest {
                    business_date: date(2026, 12, 31),
                    bank_closing_balance: Some(Decimal::ZERO),
                    site_bank_account_id: Some("a2".to_string()),
                    balance_only: true,
                    lines: vec![],
                },
            )
            .await;
    let message = refused.expect_err("not held at year end").to_string();
    assert!(
        message.contains("not an account of this site on that date"),
        "{message}"
    );
}

// ---- YC2, YC4, YC5 and YC6, each against the clean closing year ----

async fn year_check_of(state: &AppState, check_id: &str) -> CloseCheckResult {
    sitepulse_backend::services::billing_period_service::BillingPeriodService::new(state)
        .evaluate_year_close(SITE, 2026)
        .await
        .unwrap()
        .checks
        .into_iter()
        .find(|check| check.check_id == check_id)
        .unwrap_or_else(|| panic!("{check_id} is missing"))
}

// covers: SC-07-12-73
#[tokio::test]
async fn yc2_blocks_while_a_reopen_request_is_pending() {
    let state = closing_year().await;
    assert_eq!(
        year_check_of(&state, "YC2").await.status,
        CloseCheckStatus::Passed
    );

    state.inner.write().await.dues_period_reopen_requests.push(
        serde_json::from_value(serde_json::json!({
            "id": "reopen-1", "site_id": SITE, "period_id": "period-2026-03",
            "reason": "Late supplier invoice", "additional_period_ids": [],
            "requested_by": "manager", "requested_at": "2027-01-05T00:00:00Z",
            "status": "PENDING", "self_approved": false
        }))
        .expect("reopen request"),
    );
    assert_eq!(
        year_check_of(&state, "YC2").await.status,
        CloseCheckStatus::Blocked
    );
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_blocks_when_a_capital_project_balance_disagrees() {
    let state = closing_year().await;
    assert_eq!(
        year_check_of(&state, "YC4").await.status,
        CloseCheckStatus::Passed
    );

    let project: CapitalProject = serde_json::from_value(serde_json::json!({
        "id": "project-roof", "site_id": SITE, "title": "Roof", "category": "ROOF_WATERPROOFING",
        "total_budget": "1000.00", "allocation_basis": "EQUAL_PER_UNIT",
        "target_start_date": "2026-03-01", "status": "ACTIVE", "collected_amount": "100.00",
        "disbursed_amount": "0.00", "remaining_fund_balance": "50.00",
        "total_units_count": 1, "installments_count": 1
    }))
    .expect("capital project");
    state.inner.write().await.capital_projects.push(project);
    assert_eq!(
        year_check_of(&state, "YC4").await.status,
        CloseCheckStatus::Blocked
    );
}

// covers: SC-07-12-76
#[tokio::test]
async fn accepting_yc5_records_the_reason_and_lists_the_missing_review() {
    let state = closing_year().await;
    for period in &mut state.inner.write().await.dues_periods {
        if ["2026-01", "2026-02", "2026-03"].contains(&period.period_name.as_str()) {
            period.review_status = PeriodReviewStatus::AwaitingReview;
        }
    }
    assert_eq!(
        year_check_of(&state, "YC5").await.status,
        CloseCheckStatus::Warning
    );
    let request = reasons_for_warnings(&state, 2026).await;

    let snapshot = FiscalYearCloseService::new(&state)
        .close(&manager("manager-close"), 2026, &request, "yc5-close")
        .await
        .unwrap();

    assert!(snapshot
        .accepted_warnings
        .iter()
        .any(|warning| warning.check_id == "YC5" && !warning.reason.is_empty()));
    assert!(snapshot
        .audit_report
        .expect("audit report")
        .findings
        .iter()
        .any(
            |finding| finding.check_id == "YC5" && finding.period_key.as_deref() == Some("2026-03")
        ));
}

fn next_year_budget(status: &str) -> OperatingBudget {
    serde_json::from_value(serde_json::json!({
        "id": "budget-2027", "site_id": SITE, "fiscal_year": 2027,
        "period_start": "2027-01-01", "period_end": "2027-12-31", "status": status,
        "baseline_annual_amount": "1200.00", "total_annual_amount": "1200.00",
        "created_by": "manager", "created_at": "2026-12-01T00:00:00Z",
        "lines": [], "unit_shares": [], "service_records": [], "objections": []
    }))
    .expect("budget")
}

// covers: SC-07-12-77
#[tokio::test]
async fn yc6_warns_until_the_next_years_budget_draft_exists() {
    let state = closing_year().await;
    state.inner.write().await.operating_budgets.clear();
    let check = year_check_of(&state, "YC6").await;
    assert_eq!(check.status, CloseCheckStatus::Warning);
    assert!(check.reason_required);

    state
        .inner
        .write()
        .await
        .operating_budgets
        .push(next_year_budget(BUDGET_DRAFT));
    assert_eq!(
        year_check_of(&state, "YC6").await.status,
        CloseCheckStatus::Passed
    );
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_blocks_when_the_reserve_fund_is_overdrawn() {
    let state = closing_year().await;
    assert_eq!(
        year_check_of(&state, "YC4").await.status,
        CloseCheckStatus::Passed
    );

    // A balanced entry that takes more out of the reserve than was ever put in.
    {
        let mut inner = state.inner.write().await;
        inner.finance.journal_entries.push(
            serde_json::from_value(serde_json::json!({
                "id": 900, "site_id": SITE, "entry_date": "2026-10-10", "kind": "MANUAL",
                "description": "Reserve overdraw", "created_by": "manager",
                "created_at": "2026-10-10T00:00:00Z"
            }))
            .expect("journal entry"),
        );
        for (id, account, debit, credit) in [
            (
                901,
                sitepulse_backend::domain::double_entry::RESERVE_FUND,
                "500000.00",
                "0.00",
            ),
            (
                902,
                sitepulse_backend::domain::double_entry::BANK,
                "0.00",
                "500000.00",
            ),
        ] {
            inner.finance.journal_lines.push(
                serde_json::from_value(serde_json::json!({
                    "id": id, "entry_id": 900, "account_code": account,
                    "debit": debit, "credit": credit
                }))
                .expect("journal line"),
            );
        }
    }
    assert_eq!(
        year_check_of(&state, "YC4").await.status,
        CloseCheckStatus::Blocked
    );
}

// covers: SC-07-12-77
#[tokio::test]
async fn yc6_accepts_every_live_next_year_budget_status_and_no_other() {
    let state = closing_year().await;
    for (status, expected) in [
        (BUDGET_DRAFT, CloseCheckStatus::Passed),
        (BUDGET_INTERIM, CloseCheckStatus::Passed),
        (BUDGET_APPROVED, CloseCheckStatus::Passed),
        (BUDGET_FINAL, CloseCheckStatus::Passed),
        (BUDGET_REJECTED, CloseCheckStatus::Warning),
        (BUDGET_SUPERSEDED, CloseCheckStatus::Warning),
    ] {
        {
            let mut inner = state.inner.write().await;
            inner.operating_budgets.clear();
            inner.operating_budgets.push(next_year_budget(status));
        }
        assert_eq!(
            year_check_of(&state, "YC6").await.status,
            expected,
            "{status}"
        );
    }
}

async fn yc4(state: &AppState) -> CloseCheckResult {
    sitepulse_backend::services::billing_period_service::BillingPeriodService::new(state)
        .evaluate_year_close(SITE, 2026)
        .await
        .unwrap()
        .checks
        .into_iter()
        .find(|check| check.check_id == "YC4")
        .expect("YC4")
}

async fn post_journal(state: &AppState, kind: &str, debit: &str, credit: &str) {
    let line = |account: &str, debit: Decimal, credit: Decimal| JournalLineInput {
        account_code: account.to_string(),
        debit,
        credit,
    };
    sitepulse_backend::services::accounting_service::AccountingService::new(state)
        .create_journal_entry(
            &manager("user-1"),
            CreateJournalEntryRequest {
                entry_date: Some(date(2026, 12, 1)),
                kind: Some(kind.to_string()),
                description: "Year-end tie-out entry".to_string(),
                lines: vec![
                    line(debit, d("50.00"), Decimal::ZERO),
                    line(credit, Decimal::ZERO, d("50.00")),
                ],
            },
        )
        .await
        .expect("journal entry");
}

/// A "Roof" project whose record says it collected `recorded` while its only
/// installment due was paid 100.00.
async fn with_roof_project(state: &AppState, recorded: &str) {
    let mut inner = state.inner.write().await;
    let mut due = liability("due-roof", "100.00", "100.00");
    due.period = "Roof: Taksit 1/1".to_string();
    due.expense_type = ExpenseType::CapitalDues;
    inner.dues.push(due);
    inner.capital_projects.push(CapitalProject {
        id: "cproj-roof".to_string(),
        site_id: SITE.to_string(),
        title: "Roof".to_string(),
        category: CapitalProjectCategory::Elevator,
        description: None,
        total_budget: d("100.00"),
        allocation_basis: AllocationBasis::ByLandShare,
        target_start_date: date(2026, 1, 1),
        target_completion_date: None,
        contractor_name: None,
        contractor_tax_no: None,
        contractor_iban: None,
        contract_amount: None,
        status: CapitalProjectStatus::Active,
        collected_amount: d(recorded),
        disbursed_amount: Decimal::ZERO,
        remaining_fund_balance: d(recorded),
        total_units_count: 1,
        installments_count: 1,
        created_at: None,
        created_by: None,
        decision_reference: None,
        cancel_reason: None,
    });
    inner
        .capital_due_links
        .insert("due-roof".to_string(), "cproj-roof".to_string());
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_passes_when_projects_and_reserve_agree_with_the_ledger() {
    let state = closing_year().await;
    with_roof_project(&state, "100.00").await;
    post_journal(&state, "RESERVE_ALLOCATION", "690", "549").await;
    let check = yc4(&state).await;
    assert_eq!(check.status, CloseCheckStatus::Passed, "{}", check.message);
    assert!(check.accounts.is_empty());
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_names_a_project_whose_record_differs_from_the_ledger() {
    let state = closing_year().await;
    with_roof_project(&state, "130.00").await;
    let check = yc4(&state).await;
    assert_eq!(check.status, CloseCheckStatus::Blocked);
    assert_eq!(
        check.accounts,
        ["Roof: kayıtta tahsilat ₺130,00, ödeme ₺0,00; defterde tahsilat ₺100,00, ödeme ₺0,00"]
    );
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_names_reserve_postings_outside_the_reserve_entries() {
    let state = closing_year().await;
    post_journal(&state, "GENERAL", "690", "549").await;
    let check = yc4(&state).await;
    assert_eq!(check.status, CloseCheckStatus::Blocked);
    assert_eq!(
        check.accounts,
        ["Yedek akçe: defter ₺50,00, yedek akçe kayıtları ₺0,00"]
    );
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_names_capital_expenditure_that_belongs_to_no_project() {
    let state = closing_year().await;
    post_journal(&state, "GENERAL", "770.90", "102").await;
    let check = yc4(&state).await;
    assert_eq!(check.status, CloseCheckStatus::Blocked);
    assert_eq!(
        check.accounts,
        ["Bir projeye bağlı olmayan demirbaş gideri: ₺50,00"]
    );
}

/// Pays `amount` to the contractor of the project `id`, on 10 December.
async fn pay_contractor(state: &AppState, id: &str, amount: &str) {
    let mut inner = state.inner.write().await;
    let project = inner
        .capital_projects
        .iter_mut()
        .find(|project| project.id == id)
        .expect("project");
    project.disbursed_amount += d(amount);
    inner
        .capital_disbursements
        .push(CapitalContractorDisbursement {
            id: format!("cdis-{id}"),
            project_id: id.to_string(),
            milestone_name: "Final".to_string(),
            invoice_number: None,
            amount: d(amount),
            disbursement_date: date(2026, 12, 10),
            recipient_name: "Contractor".to_string(),
            recipient_iban: "TR00".to_string(),
            payment_reference: None,
            disbursement_method: DisbursementMethod::BankTransfer,
            notes: None,
            created_at: None,
            authorized_by: None,
        });
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_passes_with_a_contractor_payment_in_the_ledger() {
    let state = closing_year().await;
    with_roof_project(&state, "100.00").await;
    pay_contractor(&state, "cproj-roof", "70.00").await;
    let check = yc4(&state).await;
    assert_eq!(
        check.status,
        CloseCheckStatus::Passed,
        "{:?}",
        check.accounts
    );
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_passes_for_two_projects_that_share_a_title() {
    let state = closing_year().await;
    with_roof_project(&state, "100.00").await;
    {
        let mut inner = state.inner.write().await;
        let mut second = inner.capital_projects[0].clone();
        second.id = "cproj-roof-2".to_string();
        second.collected_amount = d("60.00");
        inner.capital_projects.push(second);
        let mut due = liability("due-roof-2", "60.00", "60.00");
        due.period = "Roof: Taksit 2/2".to_string();
        due.expense_type = ExpenseType::CapitalDues;
        inner.dues.push(due);
        inner
            .capital_due_links
            .insert("due-roof-2".to_string(), "cproj-roof-2".to_string());
    }
    let check = yc4(&state).await;
    assert_eq!(
        check.status,
        CloseCheckStatus::Passed,
        "{:?}",
        check.accounts
    );
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_names_a_payment_missing_from_a_closed_month_journal() {
    let state = closing_year().await;
    with_roof_project(&state, "100.00").await;
    // December is closed with a journal captured before the payment was known.
    state
        .inner
        .write()
        .await
        .dues_period_snapshots
        .push(empty_closing_record("period-2026-12", "2026-12"));
    pay_contractor(&state, "cproj-roof", "70.00").await;
    let check = yc4(&state).await;
    assert_eq!(
        check.accounts,
        ["Deftere işlenmemiş yüklenici ödemesi (Roof): ₺70,00"]
    );
}

// covers: SC-07-12-75
#[tokio::test]
async fn yc4_ignores_a_cancelled_capital_due() {
    let state = closing_year().await;
    with_roof_project(&state, "100.00").await;
    {
        let mut inner = state.inner.write().await;
        let mut due = liability("due-roof-void", "100.00", "40.00");
        due.period = "Roof: Taksit 9/9".to_string();
        due.expense_type = ExpenseType::CapitalDues;
        due.status = DebtStatus::Cancelled;
        inner.dues.push(due);
    }
    let check = yc4(&state).await;
    assert_eq!(
        check.status,
        CloseCheckStatus::Passed,
        "{:?}",
        check.accounts
    );
}

fn empty_closing_record(period_id: &str, key: &str) -> DuesPeriodSnapshot {
    DuesPeriodSnapshot {
        site_id: SITE.to_string(),
        period_id: period_id.to_string(),
        period_key: key.to_string(),
        accrued: Decimal::ZERO,
        collected: Decimal::ZERO,
        outstanding: Decimal::ZERO,
        corrections: Decimal::ZERO,
        per_unit: Vec::new(),
        trial_balance: TrialBalance {
            site_id: SITE.to_string(),
            from: None,
            to: None,
            rows: Vec::new(),
            total_debit: Decimal::ZERO,
            total_credit: Decimal::ZERO,
            balanced: true,
        },
        account_report: DuesPeriodSummary {
            period_id: period_id.to_string(),
            period_key: key.to_string(),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            accrued: Decimal::ZERO,
            collected: Decimal::ZERO,
            outstanding: Decimal::ZERO,
            corrections: Decimal::ZERO,
            uncharged_units: None,
            per_unit: Vec::new(),
        },
        journal_entries: Vec::new(),
        snapshot_version: 1,
        closed_by: "system".to_string(),
        closed_at: chrono::DateTime::UNIX_EPOCH,
        accepted_warnings: Vec::new(),
        change_note: None,
    }
}

// covers: SC-07-17-19
#[tokio::test]
async fn a_newer_rejected_budget_does_not_replace_the_approved_one_in_the_pack() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.operating_budgets.clear();
        inner
            .operating_budgets
            .push(next_year_budget(BUDGET_APPROVED));
        let mut rejected = next_year_budget(BUDGET_REJECTED);
        rejected.id = "budget-2027-rejected".to_string();
        rejected.created_at += chrono::Duration::days(1);
        inner.operating_budgets.push(rejected);
    }
    assert_eq!(
        year_check_of(&state, "YC6").await.status,
        CloseCheckStatus::Passed
    );

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(&manager("manager-close"), 2026, &request, "pack-budget")
        .await
        .unwrap();
    assert_eq!(
        snapshot.next_year_budget.expect("pack budget").budget_id,
        "budget-2027"
    );
}

/// #1814: debt carried into the statement is as of year end, without the late
/// fee booked afterwards.
#[tokio::test]
async fn carried_debt_leaves_out_late_fees_charged_after_year_end() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        let mut old = liability("due-2025", "30.00", "0.00");
        old.period = "2025-12".to_string();
        old.due_date = date(2025, 12, 15);
        old.delay_penalty = d("5.00");
        old.penalty_accrued_through = Some(date(2027, 1, 10));
        inner.dues.push(old);
    }

    let preview = FiscalYearCloseService::new(&state)
        .preview(&manager("manager-close"), 2026)
        .await
        .unwrap();

    let debt = unit_row(&preview)
        .carried_forward_debts
        .iter()
        .find(|debt| debt.due_id == "due-2025")
        .expect("carried debt");
    assert_eq!(debt.remaining_amount, d("30.00"));
}

#[tokio::test]
async fn december_dues_with_january_due_date_are_included_in_the_closed_year() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        let mut dec_due = liability("due-2026-12-jan-due", "250.00", "0.00");
        dec_due.period = "2026-12".to_string();
        dec_due.due_date = date(2027, 1, 20);
        dec_due.liable_person_id = Some(777);
        inner.dues.push(dec_due);
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-dec-jan-due",
        )
        .await
        .unwrap();

    assert_eq!(snapshot.total_income, d("250.00"));
    assert_eq!(unit_row(&snapshot).accrued, d("250.00"));
    assert_eq!(unit_row(&snapshot).closing_balance, d("250.00"));
    let person = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 777)
        .expect("person balance includes December due with January due date");
    assert_eq!(person.charges, d("250.00"));
    assert_eq!(person.closing_balance, d("250.00"));
}

#[tokio::test]
async fn pre_system_quarters_do_not_trigger_yc5_warning() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        // Site started billing in November 2026; earlier months are pre-system.
        inner
            .dues_periods
            .retain(|p| matches!(p.period_name.as_str(), "2026-11" | "2026-12"));
        for p in &mut inner.dues_periods {
            p.status = DuesPeriodStatus::Closed;
            p.review_status = PeriodReviewStatus::Reviewed;
        }
    }

    let yc5 = year_check_of(&state, "YC5").await;
    assert_eq!(yc5.status, CloseCheckStatus::Passed);
}

fn test_receipt(
    id: i64,
    payer_person_id: Option<i64>,
    payer_role: DebtorType,
    issued_at: &str,
    allocated_advance: Decimal,
) -> PaymentReceipt {
    PaymentReceipt {
        id,
        site_id: SITE.to_string(),
        unit_id: UNIT.to_string(),
        unit_label: Some("A Blok D:1".to_string()),
        payer_person_id,
        on_behalf_of_person_id: None,
        receipt_number: format!("TAH-2026-{id:06}"),
        sequence_number: id,
        payer_name: "Resident".to_string(),
        payer_role,
        on_behalf_of_name: None,
        on_behalf_of_role: None,
        total_amount: allocated_advance,
        payment_channel: PaymentChannel::BankTransfer,
        channel_reference: None,
        allocated_principal: Decimal::ZERO,
        allocated_penalty: Decimal::ZERO,
        allocated_advance,
        allocation_breakdown: Vec::new(),
        is_rent_offset_eligible: false,
        legal_statutory_note: None,
        verification_hash: format!("hash-{id}"),
        issued_at: chrono::DateTime::parse_from_rfc3339(issued_at)
            .unwrap()
            .with_timezone(&chrono::Utc),
        value_date: None,
        receipt_type: LEDGER_KIND_COLLECTION.to_string(),
        reverses_receipt_id: None,
        advance_debtor_type: Some(payer_role.as_str().to_string()),
        issuer_name: None,
        issuer_address: None,
        issuer_tax_id: None,
        issuer_tax_office: None,
    }
}

#[tokio::test]
async fn december_due_with_january_due_date_appears_in_debtors_with_zero_overdue_days() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        let mut dec_due = liability("due-2026-12-jan-due", "250.00", "0.00");
        dec_due.period = "2026-12".to_string();
        dec_due.due_date = date(2027, 1, 20);
        dec_due.liable_person_id = Some(777);
        inner.dues.push(dec_due);
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-dec-jan-debtors",
        )
        .await
        .unwrap();

    let debtor = snapshot
        .debtors
        .iter()
        .find(|row| row.unit_id == UNIT)
        .expect("December due with January due date appears in debtors");
    assert_eq!(debtor.balance, d("250.00"));
    assert_eq!(debtor.oldest_due_date, Some(date(2027, 1, 20)));
    assert_eq!(debtor.days_overdue, 0);
}

#[tokio::test]
async fn person_balances_unexplained_offset_resolves_liable_holder_and_unit_role_advance() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.payment_receipts.clear();

        // Owner advance credited under payer_person_id = 9002 (e.g. a co-payer),
        // plus an isolated TENANT advance under 9003 that must not be touched.
        inner.payment_receipts.push(test_receipt(
            1,
            Some(9002),
            DebtorType::Owner,
            "2026-11-10T10:00:00Z",
            d("100.00"),
        ));
        inner.payment_receipts.push(test_receipt(
            2,
            Some(9003),
            DebtorType::Tenant,
            "2026-11-10T10:00:00Z",
            d("80.00"),
        ));

        // Due #1 has liable_person_id = 9001 (differs from advance holder 9002)
        // and an unexplained payment of 40.00 (no matching receipt allocation).
        let mut owner_due = liability("due-owner-offset", "100.00", "40.00");
        owner_due.period = "2026-12".to_string();
        owner_due.due_date = date(2026, 12, 15);
        owner_due.debtor_type = DebtorType::Owner;
        owner_due.liable_person_id = Some(9001);
        inner.dues.push(owner_due);

        // Due #2 has no liable_person_id and no due_debtors entry, so it falls
        // back to the unit holder (9004) / unit+role pool for its 25.00 offset.
        if let Some(unit) = inner.units.iter_mut().find(|u| u.id == UNIT) {
            unit.owner_user_id = Some("person-9004".to_string());
        }
        let mut fallback_due = liability("due-owner-fallback", "50.00", "25.00");
        fallback_due.period = "2026-12".to_string();
        fallback_due.due_date = date(2026, 12, 15);
        fallback_due.debtor_type = DebtorType::Owner;
        fallback_due.liable_person_id = None;
        inner.dues.push(fallback_due);
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-offset-keys",
        )
        .await
        .unwrap();

    let owner_advance = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 9002 && p.debtor_type == "OWNER")
        .expect("payer advance row");
    assert_eq!(owner_advance.advance_balance, d("35.00"));

    let tenant_advance = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 9003 && p.debtor_type == "TENANT")
        .expect("tenant advance row");
    assert_eq!(tenant_advance.advance_balance, d("80.00"));

    // covers: SC-07-20-16
    let view = sitepulse_backend::services::fiscal_year_pack_service::unit_year_statement(
        &state, SITE, 2026, UNIT,
    )
    .await
    .unwrap();
    assert_eq!(view.advance_balance, d("115.00"));
}

#[tokio::test]
async fn receipt_with_issued_at_and_value_date_across_year_end_causes_no_phantom_offset() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.payment_receipts.clear();

        // Due 1 settled by a receipt whose value_date is Dec 29 2026 (in-year)
        // while issued_at is Jan 3 2027 (after year end).
        let mut due_jan_issued = liability("due-jan-issued", "100.00", "100.00");
        due_jan_issued.period = "2026-12".to_string();
        due_jan_issued.due_date = date(2026, 12, 15);
        due_jan_issued.status = DebtStatus::Paid;
        due_jan_issued.liable_person_id = Some(9101);
        inner.dues.push(due_jan_issued);

        // Due 2 settled by a receipt whose issued_at is Dec 29 2026 (in-year)
        // while value_date is Jan 3 2027 (after year end), plus 200.00 advance.
        let mut due_dec_issued = liability("due-dec-issued", "50.00", "50.00");
        due_dec_issued.period = "2026-12".to_string();
        due_dec_issued.due_date = date(2026, 12, 15);
        due_dec_issued.status = DebtStatus::Paid;
        due_dec_issued.liable_person_id = Some(9101);
        inner.dues.push(due_dec_issued);

        let mut jan_receipt = test_receipt(
            10,
            Some(9101),
            DebtorType::Owner,
            "2027-01-03T10:00:00Z",
            Decimal::ZERO,
        );
        jan_receipt.value_date = Some(date(2026, 12, 29));
        jan_receipt.allocated_principal = d("100.00");
        jan_receipt.total_amount = d("100.00");
        jan_receipt.allocation_breakdown = vec![AllocationBreakdownItem {
            due_id: Some("due-jan-issued".to_string()),
            period: "2026-12".to_string(),
            expense_type: ExpenseType::OperationalDues,
            principal_paid: d("100.00"),
            penalty_paid: Decimal::ZERO,
        }];
        inner.payment_receipts.push(jan_receipt);

        let mut dec_receipt = test_receipt(
            11,
            Some(9101),
            DebtorType::Owner,
            "2026-12-29T10:00:00Z",
            d("200.00"),
        );
        dec_receipt.value_date = Some(date(2027, 1, 3));
        dec_receipt.allocated_principal = d("50.00");
        dec_receipt.total_amount = d("250.00");
        dec_receipt.allocation_breakdown = vec![AllocationBreakdownItem {
            due_id: Some("due-dec-issued".to_string()),
            period: "2026-12".to_string(),
            expense_type: ExpenseType::OperationalDues,
            principal_paid: d("50.00"),
            penalty_paid: Decimal::ZERO,
        }];
        inner.payment_receipts.push(dec_receipt);
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-value-date-straddle",
        )
        .await
        .unwrap();

    let person = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 9101)
        .expect("person balance row");
    assert_eq!(person.paid, d("50.00"));
    assert_eq!(person.closing_balance, d("100.00"));
    assert_eq!(person.advance_balance, d("200.00"));
}

#[tokio::test]
async fn year_end_figures_include_late_fee_accrued_before_first_daily_row() {
    use sitepulse_backend::services::late_fee_service::plan_accruals;

    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.finance.late_fee_accruals.clear();

        let make_preexisting_due =
            |id: &str, period: &str, due_date: NaiveDate, person_id: i64, pre_fee: &str| {
                let fee = d(pre_fee);
                let mut due = liability(id, "1500.00", "0.00");
                due.period = period.to_string();
                due.due_date = due_date;
                due.debtor_type = DebtorType::Tenant;
                due.status = DebtStatus::Overdue;
                due.delay_penalty = fee;
                due.total_amount = d("1500.00") + fee;
                due.penalty_accrued_through = Some(date(2026, 11, 19));
                due.liable_person_id = Some(person_id);
                let first = LateFeeAccrual {
                    id: 0,
                    site_id: SITE.to_string(),
                    due_id: id.to_string(),
                    accrual_date: date(2026, 11, 19),
                    booked_on: None,
                    outstanding_principal: d("1500.00"),
                    segment_start: due_date,
                    segment_base: Decimal::ZERO,
                    cumulative_fee: fee,
                    daily_amount: d("2.50"),
                };
                (due, first)
            };

        let mut next_id = 1_i64;
        for (mut due, mut first) in [
            make_preexisting_due(
                "due-2026-09",
                "Eylül 2026",
                date(2026, 9, 10),
                9301,
                "175.00",
            ),
            make_preexisting_due("due-2025-12", "2025-12", date(2025, 12, 10), 9302, "860.00"),
        ] {
            first.id = next_id;
            next_id += 1;
            let mut rows = vec![first];
            let mut day = date(2026, 11, 19);
            while day < date(2027, 1, 15) {
                day = day.succ_opt().unwrap();
                let (mut new_rows, updated) =
                    plan_accruals(SITE, &due, rows.last(), day).expect("daily accrual");
                for row in &mut new_rows {
                    row.id = next_id;
                    next_id += 1;
                }
                rows.extend(new_rows);
                due = updated;
            }
            inner.dues.push(due);
            inner.finance.late_fee_accruals.extend(rows);
        }
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-pre-row-late-fee",
        )
        .await
        .unwrap();

    // due-2026-09: 175.00 (70 days through 2026-11-19) + 42 x 2.50 = 280.00.
    // due-2025-12: 860.00 (344 days through 2026-11-19) + 42 x 2.50 = 965.00.
    // The 15 days in Jan 2027 (37.50 each) are excluded from 2026.
    assert_eq!(snapshot.total_income, d("2745.00"));
    assert_eq!(unit_row(&snapshot).late_fees, d("1245.00"));
    let tenant_2026 = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 9301)
        .expect("2026 tenant balance");
    assert_eq!(tenant_2026.late_fees, d("280.00"));
    assert_eq!(tenant_2026.closing_balance, d("1780.00"));

    let carried = unit_row(&snapshot)
        .carried_forward_debts
        .iter()
        .find(|debt| debt.due_id == "due-2025-12")
        .expect("carried 2025 debt");
    assert_eq!(carried.remaining_amount, d("2465.00"));
}

#[tokio::test]
async fn year_end_advance_balance_subtracts_approved_exit_payouts_in_year() {
    let make_payout =
        |id: i64, site_id: &str, beneficiary: &str, amount: &str, status: &str, decided: &str| {
            AdvanceExitSettlement {
                id,
                site_id: site_id.to_string(),
                unit_id: UNIT.to_string(),
                unit_label: String::new(),
                request_key: format!("exit-{id}"),
                kind: "PAYOUT".to_string(),
                source_debtor: "TENANT".to_string(),
                target_debtor: None,
                amount: d(amount),
                beneficiary_name: "Departed Tenant".to_string(),
                beneficiary_person_id: Some(beneficiary.to_string()),
                note: None,
                requested_by: "manager".to_string(),
                status: status.to_string(),
                decided_by: Some("approver".to_string()),
                decided_at: Some(
                    chrono::DateTime::parse_from_rfc3339(decided)
                        .unwrap()
                        .with_timezone(&chrono::Utc),
                ),
                decision_note: None,
                payment_reference: Some(format!("PAY-{id}")),
                self_approved: false,
                created_at: chrono::DateTime::parse_from_rfc3339("2026-12-01T10:00:00Z")
                    .unwrap()
                    .with_timezone(&chrono::Utc),
            }
        };

    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.payment_receipts.clear();
        // Departed tenant (9401) had a 500.00 advance fully refunded before year end.
        inner.payment_receipts.push(test_receipt(
            21,
            Some(9401),
            DebtorType::Tenant,
            "2026-11-01T10:00:00Z",
            d("500.00"),
        ));
        // Owner (9403) advance must stay untouched by tenant payouts.
        inner.payment_receipts.push(test_receipt(
            23,
            Some(9403),
            DebtorType::Owner,
            "2026-11-10T10:00:00Z",
            d("200.00"),
        ));
        // Tenant (9404) advance with only pending, foreign-site, and post-year-end payouts.
        inner.payment_receipts.push(test_receipt(
            24,
            Some(9404),
            DebtorType::Tenant,
            "2026-11-12T10:00:00Z",
            d("300.00"),
        ));

        inner.finance.exit_payouts.extend([
            make_payout(
                1,
                SITE,
                "9401",
                "500.00",
                "APPROVED",
                "2026-12-29T12:00:00Z",
            ),
            make_payout(3, SITE, "9404", "100.00", "PENDING", "2026-12-20T12:00:00Z"),
            make_payout(
                4,
                "site-other",
                "9404",
                "100.00",
                "APPROVED",
                "2026-12-20T12:00:00Z",
            ),
            make_payout(
                5,
                SITE,
                "9404",
                "100.00",
                "APPROVED",
                "2027-01-05T12:00:00Z",
            ),
        ]);
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-exit-payouts",
        )
        .await
        .unwrap();

    assert!(snapshot.person_balances.iter().all(|p| p.person_id != 9401));
    let owner = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 9403 && p.debtor_type == "OWNER")
        .expect("owner advance row");
    assert_eq!(owner.advance_balance, d("200.00"));
    let remaining_tenant = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 9404 && p.debtor_type == "TENANT")
        .expect("tenant advance not yet paid out at year end");
    assert_eq!(remaining_tenant.advance_balance, d("300.00"));

    let view = sitepulse_backend::services::fiscal_year_pack_service::unit_year_statement(
        &state, SITE, 2026, UNIT,
    )
    .await
    .unwrap();
    assert_eq!(view.advance_balance, d("500.00"));
}

#[tokio::test]
async fn year_end_advance_balance_clears_co_payer_receipt_on_exit_payout() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.payment_receipts.clear();
        // Co-payer tenant receipt (9409) cleared by exit payout naming beneficiary 9402.
        inner.payment_receipts.push(test_receipt(
            22,
            Some(9409),
            DebtorType::Tenant,
            "2026-11-05T10:00:00Z",
            d("120.00"),
        ));
        inner.finance.exit_payouts.push(AdvanceExitSettlement {
            id: 2,
            site_id: SITE.to_string(),
            unit_id: UNIT.to_string(),
            unit_label: String::new(),
            request_key: "exit-copayer".to_string(),
            kind: "PAYOUT".to_string(),
            source_debtor: "TENANT".to_string(),
            target_debtor: None,
            amount: d("120.00"),
            beneficiary_name: "Departed Tenant".to_string(),
            beneficiary_person_id: Some("9402".to_string()),
            note: None,
            requested_by: "manager".to_string(),
            status: "APPROVED".to_string(),
            decided_by: Some("approver".to_string()),
            decided_at: Some(
                chrono::DateTime::parse_from_rfc3339("2026-12-20T12:00:00Z")
                    .unwrap()
                    .with_timezone(&chrono::Utc),
            ),
            decision_note: None,
            payment_reference: Some("PAY-2".to_string()),
            self_approved: false,
            created_at: chrono::DateTime::parse_from_rfc3339("2026-12-01T10:00:00Z")
                .unwrap()
                .with_timezone(&chrono::Utc),
        });
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-exit-payout-copayer",
        )
        .await
        .unwrap();

    assert!(snapshot.person_balances.is_empty());
    let view = sitepulse_backend::services::fiscal_year_pack_service::unit_year_statement(
        &state, SITE, 2026, UNIT,
    )
    .await
    .unwrap();
    assert_eq!(view.advance_balance, Decimal::ZERO);
}

// covers: SC-07-20-20
#[tokio::test]
async fn a_cancellation_decided_after_year_end_keeps_the_years_payment_and_balance() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        // 50.00 with a 5.00 late fee booked in the year; 20.00 of it paid before year end.
        let mut part_paid = liability("due-part-paid", "50.00", "0.00");
        part_paid.period = "2026-11".to_string();
        part_paid.due_date = date(2026, 11, 15);
        part_paid.delay_penalty = d("5.00");
        part_paid.penalty_accrued_through = Some(date(2026, 12, 15));
        part_paid.paid_principal = d("15.00");
        part_paid.paid_penalty = d("5.00");
        // An unpaid debt of the year before, cancelled at the same time.
        let mut carried = liability("due-carried", "40.00", "0.00");
        carried.period = "2025-11".to_string();
        carried.due_date = date(2025, 11, 15);
        for mut due in [part_paid, carried] {
            due.status = DebtStatus::Cancelled;
            due.liable_person_id = Some(777);
            inner.dues.push(due);
        }
        let mut receipt = test_receipt(
            1,
            Some(777),
            DebtorType::Owner,
            "2026-12-20T09:00:00Z",
            Decimal::ZERO,
        );
        receipt.total_amount = d("20.00");
        receipt.allocated_principal = d("15.00");
        receipt.allocated_penalty = d("5.00");
        receipt.allocation_breakdown = vec![serde_json::from_value(serde_json::json!({
            "due_id": "due-part-paid", "period": "2026-11",
            "expense_type": ExpenseType::OperationalDues,
            "principal_paid": "15.00", "penalty_paid": "5.00", "total_paid": "20.00",
        }))
        .unwrap()];
        inner.payment_receipts.push(receipt);
        for (id, due_id, before, fee) in [
            (1, "due-part-paid", "50.00", "5.00"),
            (2, "due-carried", "40.00", "0.00"),
        ] {
            let correction = serde_json::from_value(serde_json::json!({
                "id": id, "site_id": SITE, "unit_id": UNIT, "due_id": due_id,
                "period": "2026-11", "debtor_type": "OWNER", "kind": CORRECTION_CANCEL,
                "amount": before, "reason": "Billing error", "requested_by": "manager",
                "requested_at": "2027-01-10T09:00:00Z", "status": REQUEST_APPROVED,
                "decided_at": "2027-01-10T10:00:00Z", "principal_before": before,
                "penalty_before": fee, "penalty_reversed": fee,
            }))
            .unwrap();
            inner.finance.corrections.push(correction);
        }
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(&manager("manager-close"), 2026, &request, "close-later")
        .await
        .unwrap();

    let staff = unit_row(&snapshot);
    assert_eq!(
        (staff.opening_balance, staff.accrued, staff.late_fees),
        (d("40.00"), d("50.00"), d("5.00"))
    );
    assert_eq!(staff.adjustments, Decimal::ZERO);
    assert_eq!(staff.paid, d("20.00"));
    assert_eq!(staff.closing_balance, d("75.00"));
    assert_eq!(staff.carried_forward_debts.len(), 1);
    assert_eq!(staff.carried_forward_debts[0].remaining_amount, d("40.00"));
    let person = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 777)
        .expect("the liable person has a year line");
    assert_eq!(
        (person.opening_balance, person.charges, person.late_fees),
        (staff.opening_balance, staff.accrued, staff.late_fees)
    );
    assert_eq!(person.adjustments, staff.adjustments);
    assert_eq!(person.paid, staff.paid);
    assert_eq!(person.closing_balance, staff.closing_balance);
    assert_eq!(person.advance_balance, Decimal::ZERO);
    assert_eq!(snapshot.debtors[0].balance, d("75.00"));
    assert_eq!(
        snapshot.debtors[0].oldest_due_date,
        Some(date(2025, 11, 15))
    );
}

// covers: SC-07-20-18
#[tokio::test]
async fn a_residents_year_lines_match_the_staff_lines_after_a_credit_note_and_a_cancellation() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        // 250.00 accrued, then 10.00 credited with 0.08 of its late fee.
        let mut credited = liability("due-credited", "240.00", "0.00");
        credited.period = "2026-10".to_string();
        credited.due_date = date(2026, 10, 15);
        credited.delay_penalty = d("3.00");
        credited.penalty_accrued_through = Some(date(2026, 11, 30));
        // Settled, so no late fee is evaluated on top for the day the test runs.
        credited.status = DebtStatus::Paid;
        credited.paid_principal = d("240.00");
        credited.paid_penalty = d("3.00");
        credited.liable_person_id = Some(777);
        let mut cancelled = liability("due-cancelled", "50.00", "0.00");
        cancelled.period = "2026-11".to_string();
        cancelled.due_date = date(2026, 11, 15);
        cancelled.status = DebtStatus::Cancelled;
        cancelled.liable_person_id = Some(777);
        inner.dues.push(credited);
        inner.dues.push(cancelled);
        for (id, due_id, kind, amount, before, fee) in [
            (
                1,
                "due-credited",
                CORRECTION_CREDIT_NOTE,
                "10.00",
                "250.00",
                "0.08",
            ),
            (
                2,
                "due-cancelled",
                CORRECTION_CANCEL,
                "50.00",
                "50.00",
                "0.00",
            ),
        ] {
            let correction = serde_json::from_value(serde_json::json!({
                "id": id, "site_id": SITE, "unit_id": UNIT, "due_id": due_id,
                "period": "2026-10", "debtor_type": "OWNER", "kind": kind,
                "amount": amount, "reason": "Billing error", "requested_by": "manager",
                "requested_at": "2026-12-01T09:00:00Z", "status": REQUEST_APPROVED,
                "decided_at": "2026-12-01T10:00:00Z", "principal_before": before,
                "penalty_before": "0.00", "penalty_reversed": fee,
            }))
            .unwrap();
            inner.finance.corrections.push(correction);
        }
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(&manager("manager-close"), 2026, &request, "close-adjusted")
        .await
        .unwrap();

    let staff = unit_row(&snapshot);
    let person = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 777)
        .expect("the liable person has a year line");
    assert_eq!(person.charges, d("300.00"));
    assert_eq!(person.late_fees, d("3.08"));
    assert_eq!(person.adjustments, d("-60.08"));
    assert_eq!(person.closing_balance, Decimal::ZERO);
    assert_eq!(
        (person.charges, person.late_fees, person.adjustments),
        (staff.accrued, staff.late_fees, staff.adjustments)
    );
    assert_eq!(person.closing_balance, staff.closing_balance);
}

#[tokio::test]
async fn a_residents_lines_match_the_staff_lines_for_a_part_paid_debt_cancelled_after_year_end() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        let mut cancelled = liability("due-cancelled-later", "50.00", "0.00");
        cancelled.period = "2026-11".to_string();
        cancelled.due_date = date(2026, 11, 15);
        cancelled.status = DebtStatus::Cancelled;
        cancelled.paid_principal = d("20.00");
        cancelled.liable_person_id = Some(777);
        inner.dues.push(cancelled);

        let mut receipt = test_receipt(
            1,
            Some(777),
            DebtorType::Owner,
            "2026-11-20T09:00:00Z",
            Decimal::ZERO,
        );
        receipt.total_amount = d("20.00");
        receipt.allocated_principal = d("20.00");
        receipt.allocation_breakdown = vec![serde_json::from_value(serde_json::json!({
            "due_id": "due-cancelled-later", "period": "2026-11", "expense_type": ExpenseType::OperationalDues,
            "principal_paid": "20.00", "penalty_paid": "0.00", "total_paid": "20.00",
        }))
        .unwrap()];
        inner.payment_receipts.push(receipt);

        let correction = serde_json::from_value(serde_json::json!({
            "id": 1, "site_id": SITE, "unit_id": UNIT, "due_id": "due-cancelled-later",
            "period": "2026-11", "debtor_type": "OWNER", "kind": CORRECTION_CANCEL,
            "amount": "50.00", "reason": "Billing error", "requested_by": "manager",
            "requested_at": "2027-01-10T09:00:00Z", "status": REQUEST_APPROVED,
            "decided_at": "2027-01-10T10:00:00Z", "principal_before": "50.00",
            "penalty_before": "0.00", "penalty_reversed": "0.00",
        }))
        .unwrap();
        inner.finance.corrections.push(correction);
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-cancelled-later",
        )
        .await
        .unwrap();

    let staff = unit_row(&snapshot);
    let person = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 777)
        .expect("the liable person has a year line");
    assert_eq!(person.charges, staff.accrued);
    assert_eq!(person.adjustments, staff.adjustments);
    assert_eq!(person.paid, staff.paid);
    assert_eq!(person.closing_balance, staff.closing_balance);
}

// covers: SC-07-20-21
#[tokio::test]
async fn a_residents_advance_includes_the_payment_of_a_debt_cancelled_within_the_year() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        let mut cancelled = liability("due-cancelled-within", "50.00", "0.00");
        cancelled.period = "2026-11".to_string();
        cancelled.due_date = date(2026, 11, 15);
        cancelled.status = DebtStatus::Cancelled;
        cancelled.paid_principal = d("20.00");
        cancelled.liable_person_id = Some(777);
        inner.dues.push(cancelled);

        let mut receipt = test_receipt(
            1,
            Some(777),
            DebtorType::Owner,
            "2026-11-20T09:00:00Z",
            Decimal::ZERO,
        );
        receipt.total_amount = d("20.00");
        receipt.allocated_principal = d("20.00");
        receipt.allocation_breakdown = vec![serde_json::from_value(serde_json::json!({
            "due_id": "due-cancelled-within", "period": "2026-11",
            "expense_type": ExpenseType::OperationalDues,
            "principal_paid": "20.00", "penalty_paid": "0.00", "total_paid": "20.00",
        }))
        .unwrap()];
        inner.payment_receipts.push(receipt);

        let correction = serde_json::from_value(serde_json::json!({
            "id": 1, "site_id": SITE, "unit_id": UNIT, "due_id": "due-cancelled-within",
            "period": "2026-11", "debtor_type": "OWNER", "kind": CORRECTION_CANCEL,
            "amount": "50.00", "reason": "Billing error", "requested_by": "manager",
            "requested_at": "2026-12-01T09:00:00Z", "status": REQUEST_APPROVED,
            "decided_at": "2026-12-01T10:00:00Z", "principal_before": "50.00",
            "penalty_before": "0.00", "penalty_reversed": "0.00", "advance_credited": "20.00",
        }))
        .unwrap();
        inner.finance.corrections.push(correction);
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-cancelled-within",
        )
        .await
        .unwrap();

    let person = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 777)
        .expect("the liable person has a year line");
    assert_eq!(person.paid, Decimal::ZERO);
    assert_eq!(person.closing_balance, Decimal::ZERO);
    assert_eq!(person.advance_balance, d("20.00"));
}

// covers: SC-07-20-22
#[tokio::test]
async fn the_year_lines_of_a_cancelled_debt_keep_its_earlier_credit_note_and_write_off() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        // 250.00 accrued, 10.00 credited, 40.00 written off, then cancelled.
        let mut cancelled = liability("due-reduced-cancelled", "200.00", "0.00");
        cancelled.period = "2026-11".to_string();
        cancelled.due_date = date(2026, 11, 15);
        cancelled.status = DebtStatus::Cancelled;
        cancelled.liable_person_id = Some(777);
        inner.dues.push(cancelled);
        for (id, kind, amount, before) in [
            (1, CORRECTION_CREDIT_NOTE, "10.00", "250.00"),
            (2, CORRECTION_CANCEL, "200.00", "200.00"),
        ] {
            let correction = serde_json::from_value(serde_json::json!({
                "id": id, "site_id": SITE, "unit_id": UNIT, "due_id": "due-reduced-cancelled",
                "period": "2026-11", "debtor_type": "OWNER", "kind": kind,
                "amount": amount, "reason": "Billing error", "requested_by": "manager",
                "requested_at": "2026-12-01T09:00:00Z", "status": REQUEST_APPROVED,
                "decided_at": "2026-12-01T10:00:00Z", "principal_before": before,
                "penalty_before": "0.00", "penalty_reversed": "0.00",
            }))
            .unwrap();
            inner.finance.corrections.push(correction);
        }
        let write_off = serde_json::from_value(serde_json::json!({
            "id": 1, "site_id": SITE, "unit_id": UNIT, "due_id": "due-reduced-cancelled",
            "kind": "PRINCIPAL_WRITE_OFF", "amount": "40.00", "reason": "Waived by the board",
            "source": "MANUAL", "requested_by": "manager",
            "requested_at": "2026-11-20T09:00:00Z", "status": REQUEST_APPROVED,
            "decided_at": "2026-11-20T10:00:00Z",
        }))
        .unwrap();
        inner.finance.adjustments.push(write_off);
    }

    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(&manager("manager-close"), 2026, &request, "close-reduced")
        .await
        .unwrap();

    let staff = unit_row(&snapshot);
    let person = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 777)
        .expect("the liable person has a year line");
    // The write-off stays as revenue against its expense; nothing else does.
    assert_eq!(
        (snapshot.total_income, snapshot.total_expense),
        (d("40.00"), d("40.00"))
    );
    assert_eq!(snapshot.unassigned_receivables, Decimal::ZERO);
    assert_eq!(staff.accrued, d("250.00"));
    assert_eq!(staff.adjustments, d("-250.00"));
    assert_eq!(staff.closing_balance, Decimal::ZERO);
    assert_eq!(
        (person.charges, person.adjustments, person.closing_balance),
        (staff.accrued, staff.adjustments, staff.closing_balance)
    );
}

#[tokio::test]
async fn when_an_exit_advance_refund_is_approved_then_the_ledger_debits_340_and_credits_102() {
    let parse_utc = |raw: &str| {
        chrono::DateTime::parse_from_rfc3339(raw)
            .unwrap()
            .with_timezone(&chrono::Utc)
    };
    let payout = |id: i64,
                  site_id: &str,
                  kind: &str,
                  status: &str,
                  amount: &str,
                  decided: Option<&str>,
                  created: &str,
                  payment_ref: Option<&str>| AdvanceExitSettlement {
        id,
        site_id: site_id.to_string(),
        unit_id: UNIT.to_string(),
        unit_label: String::new(),
        request_key: format!("exit-gl-{id}"),
        kind: kind.to_string(),
        source_debtor: "TENANT".to_string(),
        target_debtor: (kind == "TRANSFER").then(|| "OWNER".to_string()),
        amount: d(amount),
        beneficiary_name: "Departed Tenant".to_string(),
        beneficiary_person_id: Some("9401".to_string()),
        note: None,
        requested_by: "manager".to_string(),
        status: status.to_string(),
        decided_by: decided.map(|_| "accountant".to_string()),
        decided_at: decided.map(parse_utc),
        decision_note: None,
        payment_reference: payment_ref.map(str::to_string),
        self_approved: false,
        created_at: parse_utc(created),
    };

    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.dues_periods.clear();
        inner.payment_receipts.clear();
        // 500.00 + 200.00 + 50.00 received into bank as tenant advances in November 2026.
        inner.payment_receipts.push(test_receipt(
            31,
            Some(9401),
            DebtorType::Tenant,
            "2026-11-01T10:00:00Z",
            d("750.00"),
        ));
        inner.finance.exit_payouts.extend([
            // Approved in-year payout: reduces 340 and 102 on 2026-12-20.
            payout(
                10,
                SITE,
                "PAYOUT",
                REQUEST_APPROVED,
                "500.00",
                Some("2026-12-20T10:00:00Z"),
                "2026-12-18T10:00:00Z",
                Some("REF-500"),
            ),
            // 2026-12-31T22:30:00Z is 2027-01-01 in Europe/Istanbul (+03:00).
            payout(
                11,
                SITE,
                "PAYOUT",
                REQUEST_APPROVED,
                "200.00",
                Some("2026-12-31T22:30:00Z"),
                "2026-12-30T10:00:00Z",
                None,
            ),
            // Missing decided_at falls back to created_at.
            payout(
                12,
                SITE,
                "PAYOUT",
                REQUEST_APPROVED,
                "50.00",
                None,
                "2026-12-22T10:00:00Z",
                Some("   "),
            ),
            // Ignored rows: pending, transfer, foreign site, zero amount.
            payout(
                13,
                SITE,
                "PAYOUT",
                REQUEST_PENDING,
                "99.00",
                Some("2026-12-20T10:00:00Z"),
                "2026-12-20T10:00:00Z",
                Some("REF-PENDING"),
            ),
            payout(
                14,
                SITE,
                "TRANSFER",
                REQUEST_APPROVED,
                "88.00",
                Some("2026-12-20T10:00:00Z"),
                "2026-12-20T10:00:00Z",
                None,
            ),
            payout(
                15,
                "site-other",
                "PAYOUT",
                REQUEST_APPROVED,
                "77.00",
                Some("2026-12-20T10:00:00Z"),
                "2026-12-20T10:00:00Z",
                Some("REF-OTHER"),
            ),
            payout(
                16,
                SITE,
                "PAYOUT",
                REQUEST_APPROVED,
                "0.00",
                Some("2026-12-20T10:00:00Z"),
                "2026-12-20T10:00:00Z",
                Some("REF-ZERO"),
            ),
        ]);
    }

    let accounting =
        sitepulse_backend::services::accounting_service::AccountingService::new(&state);
    let journal = accounting.journal(SITE, None, None).await;
    let exits: Vec<_> = journal
        .iter()
        .filter(|entry| entry.source == "EXIT_PAYOUT")
        .collect();
    assert_eq!(exits.len(), 3);
    assert_eq!(exits[0].reference, "EXIT-SETTLEMENT-10");
    assert_eq!(exits[0].date, date(2026, 12, 20));
    assert_eq!(exits[0].unit_id.as_deref(), Some(UNIT));
    assert!(exits[0].description.contains("REF-500"));
    assert_eq!(exits[0].lines.len(), 2);
    assert_eq!(exits[0].lines[0].account_code, "340");
    assert_eq!(exits[0].lines[0].debit, d("500.00"));
    assert_eq!(exits[0].lines[1].account_code, "102");
    assert_eq!(exits[0].lines[1].credit, d("500.00"));
    assert_eq!(exits[1].reference, "EXIT-SETTLEMENT-12");
    assert_eq!(exits[1].date, date(2026, 12, 22));
    assert!(!exits[1].description.ends_with(" · "));
    assert_eq!(exits[2].reference, "EXIT-SETTLEMENT-11");
    assert_eq!(exits[2].date, date(2027, 1, 1));

    let bank_2026 = accounting
        .bank_ledger_balance(SITE, date(2026, 12, 31))
        .await;
    assert_eq!(bank_2026, d("200.00"));
    let bank_2027 = accounting.bank_ledger_balance(SITE, date(2027, 1, 1)).await;
    assert_eq!(bank_2027, Decimal::ZERO);

    let tb_2026 = accounting
        .trial_balance(SITE, None, Some(date(2026, 12, 31)))
        .await;
    assert!(tb_2026.balanced);
    let advances_2026 = tb_2026
        .rows
        .iter()
        .find(|row| row.account_code == "340")
        .unwrap()
        .balance;
    assert_eq!(advances_2026, d("200.00"));

    let report_2026 = accounting.account_report(SITE, 2026).await.unwrap();
    assert!(report_2026.trial_balance_balanced);
    assert_eq!(report_2026.closing_cash, d("200.00"));
    assert_eq!(report_2026.advances_held, d("200.00"));

    let tb_all = accounting.trial_balance(SITE, None, None).await;
    assert!(tb_all.balanced);
    assert_eq!(
        tb_all
            .rows
            .iter()
            .find(|row| row.account_code == "340")
            .unwrap()
            .balance,
        Decimal::ZERO
    );
    assert_eq!(
        tb_all
            .rows
            .iter()
            .find(|row| row.account_code == "102")
            .unwrap()
            .balance,
        Decimal::ZERO
    );

    // Closed-month snapshot replay preserves the EXIT_PAYOUT source code.
    let dec_entry = exits[0].clone();
    {
        let mut inner = state.inner.write().await;
        inner.dues_periods.push(closed_month(2026, 12));
        inner.dues_period_snapshots.push(DuesPeriodSnapshot {
            site_id: SITE.to_string(),
            period_id: "period-2026-12".to_string(),
            period_key: "2026-12".to_string(),
            accrued: Decimal::ZERO,
            collected: Decimal::ZERO,
            outstanding: Decimal::ZERO,
            corrections: Decimal::ZERO,
            per_unit: Vec::new(),
            trial_balance: tb_2026,
            account_report: DuesPeriodSummary {
                period_id: "period-2026-12".to_string(),
                period_key: "2026-12".to_string(),
                status: DuesPeriodStatus::Closed,
                review_status: PeriodReviewStatus::Reviewed,
                accrued: Decimal::ZERO,
                collected: Decimal::ZERO,
                outstanding: Decimal::ZERO,
                corrections: Decimal::ZERO,
                per_unit: Vec::new(),
                uncharged_units: None,
            },
            journal_entries: vec![dec_entry],
            snapshot_version: 1,
            closed_by: "manager".to_string(),
            closed_at: parse_utc("2027-01-02T09:00:00Z"),
            accepted_warnings: Vec::new(),
            change_note: None,
        });
    }
    let replayed = accounting
        .journal(SITE, Some(date(2026, 12, 1)), Some(date(2026, 12, 31)))
        .await;
    assert_eq!(replayed.len(), 1);
    assert_eq!(replayed[0].source, "EXIT_PAYOUT");
    assert_eq!(replayed[0].unit_id.as_deref(), Some(UNIT));
}

#[tokio::test]
async fn when_a_cancelled_december_liability_is_retained_then_journal_dates_and_active_reports_stay_accurate(
) {
    let state = closing_year().await;
    let today = {
        let mut inner = state.inner.write().await;
        let today = sitepulse_backend::services::finance_common::site_today(&inner, SITE);
        inner.dues.clear();
        inner.dues_periods.clear();
        inner.payment_receipts.clear();

        let mut cancelled = liability("due-dec-cancelled", "1260.92", "0.00");
        cancelled.period = "2026-12".to_string();
        cancelled.due_date = date(2026, 12, 15);
        cancelled.status = DebtStatus::Cancelled;
        cancelled.paid_principal = d("500.00");
        cancelled.liable_person_id = Some(777);
        inner.dues.push(cancelled);

        let mut active = liability("due-active-current", "100.00", "0.00");
        active.period = format!(
            "{}-{:02}",
            chrono::Datelike::year(&today),
            chrono::Datelike::month(&today)
        );
        active.due_date = today;
        active.status = DebtStatus::Paid;
        active.paid_principal = d("100.00");
        active.total_amount = Decimal::ZERO;
        inner
            .dues_budget_basis
            .insert(active.id.clone(), "budget-1".to_string());
        inner.dues.push(active);

        let mut cancelled_current = liability("due-cancelled-current", "900.00", "0.00");
        cancelled_current.period = format!(
            "{}-{:02}",
            chrono::Datelike::year(&today),
            chrono::Datelike::month(&today)
        );
        cancelled_current.due_date = today;
        cancelled_current.status = DebtStatus::Cancelled;
        cancelled_current.total_amount = Decimal::ZERO;
        inner.dues.push(cancelled_current);

        let correction = serde_json::from_value(serde_json::json!({
            "id": 91, "site_id": SITE, "unit_id": UNIT, "due_id": "due-dec-cancelled",
            "period": "2026-12", "debtor_type": "OWNER", "kind": CORRECTION_CANCEL,
            "amount": "1260.92", "reason": "Cancelled in January", "requested_by": "manager",
            "requested_at": "2027-01-02T09:00:00Z", "status": REQUEST_APPROVED,
            "decided_at": "2027-01-02T10:00:00Z", "principal_before": "1260.92",
            "penalty_before": "0.00", "paid_before": "500.00",
            "penalty_reversed": "0.00", "advance_credited": "500.00",
        }))
        .unwrap();
        inner.finance.corrections.push(correction);

        let created_at = chrono::DateTime::parse_from_rfc3339("2026-12-01T10:00:00Z")
            .unwrap()
            .with_timezone(&chrono::Utc);
        inner.finance.companies.push(ManagementCompany {
            id: 50,
            name: "Test Mgmt".to_string(),
            tax_id: "1234567890".to_string(),
            tax_office: "Kadıköy".to_string(),
            address: None,
            created_at,
        });
        inner.finance.company_sites.push(ManagementCompanySite {
            id: 51,
            company_id: 50,
            site_id: SITE.to_string(),
            monthly_fee: d("1000.00"),
            vat_rate: d("20.00"),
            active: true,
        });
        today
    };

    let journal = sitepulse_backend::services::accounting_service::AccountingService::new(&state)
        .journal(SITE, None, None)
        .await;
    let accrual = journal
        .iter()
        .find(|entry| entry.source == "ACCRUAL" && entry.reference == "due-dec-cancelled")
        .expect("retained cancelled liability produces its original accrual");
    assert_eq!(accrual.date, date(2026, 12, 15));
    let cancel = journal
        .iter()
        .find(|entry| entry.source == "CANCELLATION" && entry.reference == "KOR-91")
        .expect("cancellation reversal entry exists");
    assert_eq!(cancel.date, date(2027, 1, 2));

    let compliance =
        sitepulse_backend::services::budget_compliance_service::BudgetComplianceService::new(
            &state,
        )
        .legal_basis(SITE)
        .await;
    assert_eq!(compliance.operational_liabilities, 1);
    assert_eq!(compliance.with_legal_basis, 1);
    assert_eq!(compliance.coverage_percent, Some(d("100.00")));

    let analytics = {
        let inner = state.inner.read().await;
        sitepulse_backend::services::analytics_service::collection_analytics_with_house_types(
            &inner,
            SITE,
            1,
            today,
            &[],
        )
    };
    assert_eq!(analytics.months[0].principal_due, d("100.00"));
    assert_eq!(analytics.months[0].settled, d("100.00"));

    let admin = Caller {
        role: Role::SaasAdmin,
        ..manager("saas-admin")
    };
    let summary = sitepulse_backend::services::portfolio_service::PortfolioService::new(&state)
        .summary(&admin, 50)
        .await
        .unwrap();
    assert_eq!(
        summary.sites[0].collection_rate_this_month,
        Some(d("100.00"))
    );
}

// covers: SC-07-20-23
#[tokio::test]
async fn resident_and_staff_classify_entered_opening_fee_as_opening_balance() {
    let state = closing_year().await;
    {
        let mut inner = state.inner.write().await;
        let mut due = liability("opening-due", "500.00", "0.00");
        due.period = "2025-12".to_string();
        due.due_date = date(2025, 12, 15);
        due.delay_penalty = d("35.00");
        due.penalty_accrued_through = Some(date(2026, 1, 10));
        due.liable_person_id = Some(777);
        due.status = DebtStatus::Paid;
        due.paid_principal = d("500.00");
        due.paid_penalty = d("35.00");
        due.total_amount = Decimal::ZERO;
        inner.dues.clear();
        inner.dues.push(due);
        let mut receipt = test_receipt(
            1,
            Some(777),
            DebtorType::Owner,
            "2026-01-10T12:00:00Z",
            Decimal::ZERO,
        );
        receipt.total_amount = d("535.00");
        receipt.allocated_principal = d("500.00");
        receipt.allocated_penalty = d("35.00");
        receipt.allocation_breakdown = vec![serde_json::from_value(serde_json::json!({
            "due_id": "opening-due", "period": "2025-12",
            "expense_type": ExpenseType::OperationalDues,
            "principal_paid": "500.00", "penalty_paid": "35.00", "total_paid": "535.00"
        }))
        .unwrap()];
        inner.payment_receipts.push(receipt);
        inner.openings.push(SiteOpening {
            site_id: SITE.to_string(),
            opening_date: date(2026, 1, 1),
            status: OpeningStatus::Confirmed,
            cash: Decimal::ZERO,
            bank: Decimal::ZERO,
            reserve: Decimal::ZERO,
            vendor_payables: Decimal::ZERO,
            lines: vec![OpeningLine {
                unit_id: UNIT.to_string(),
                debtor_type: DebtorType::Owner,
                liable_person_id: Some(777),
                kind: OpeningLineKind::Debt,
                period_key: Some("2025-12".to_string()),
                due_date: Some(date(2025, 12, 15)),
                principal: d("500.00"),
                late_fee: d("25.00"),
                note: None,
                due_id: Some("opening-due".to_string()),
                line_id: None,
            }],
            confirmed_by: None,
            confirmed_at: None,
            corrections: Vec::new(),
        });
        inner.finance.late_fee_accruals.push(LateFeeAccrual {
            id: 1,
            site_id: SITE.to_string(),
            due_id: "opening-due".to_string(),
            accrual_date: date(2026, 1, 10),
            booked_on: None,
            outstanding_principal: d("500.00"),
            segment_start: date(2026, 1, 1),
            segment_base: Decimal::ZERO,
            cumulative_fee: d("35.00"),
            daily_amount: d("10.00"),
        });
    }
    let request = reasons_for_warnings(&state, 2026).await;
    let snapshot = FiscalYearCloseService::new(&state)
        .close(
            &manager("manager-close"),
            2026,
            &request,
            "close-opening-fee",
        )
        .await
        .unwrap();
    let staff = unit_row(&snapshot);
    let person = snapshot
        .person_balances
        .iter()
        .find(|p| p.person_id == 777)
        .unwrap();
    assert_eq!(
        (staff.opening_balance, staff.late_fees),
        (d("525.00"), d("10.00"))
    );
    assert_eq!(
        (person.opening_balance, person.late_fees),
        (staff.opening_balance, staff.late_fees)
    );
    assert_eq!(person.closing_balance, staff.closing_balance);
}
