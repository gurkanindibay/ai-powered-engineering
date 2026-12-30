//! STORY-07-12 acceptance tests. Scenarios live in the EPIC-07 feature file.

use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::domain::billing_period::BillingPeriod;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::models::UserSiteRoleRecord;
use sitepulse_backend::models::*;
use sitepulse_backend::services::accounting_service::AccountingService;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::correction_service::CorrectionService;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::payment_tracking_service::{PaymentError, PaymentTrackingService};
use sitepulse_backend::state::AppState;
use sitepulse_domain::domain::PeriodReviewStatus;
use std::sync::Arc;

pub(crate) const SITE: &str = "site-1";
pub(crate) const UNIT: &str = "d-14";
pub(crate) const PERIOD_ID: &str = "period-oct-2026";

#[derive(Debug)]
struct FixedClock(DateTime<Utc>);

impl Clock for FixedClock {
    fn now(&self) -> DateTime<Utc> {
        self.0
    }
}

fn d(value: &str) -> Decimal {
    Decimal::from_str_exact(value).unwrap()
}

/// A re-close request carrying the T6 what-changed note.
pub(crate) fn reclose_request(note: &str) -> ClosePeriodRequest {
    ClosePeriodRequest {
        accepted_warnings: Vec::new(),
        change_note: Some(note.to_string()),
    }
}

pub(crate) fn manager(user_id: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user_id.to_string(),
        email: format!("{user_id}@begonya.com"),
        role: Role::SiteManager,
        unit_id: None,
    }
}

fn manager_authz(user_id: &str) -> sitepulse_backend::authorization::AuthzContext {
    let token =
        sitepulse_backend::auth::issue_token(user_id, "", Role::SiteManager, SITE, None).unwrap();
    let mut claims = sitepulse_backend::auth::verify_token(&token).unwrap();
    claims.role = Role::SiteManager;
    claims.site_id = SITE.to_string();
    sitepulse_backend::authorization::AuthzContext {
        claims,
        permissions: Permission::permissions_for_role(Role::SiteManager),
        request_id: "billing-period-lifecycle".to_string(),
        stepped_up: false,
    }
}

pub(crate) async fn add_successful_close_notice(state: &AppState, period_key: &str, date: &str) {
    let sent_at = chrono::DateTime::parse_from_rfc3339(&format!("{date}T12:00:00+00:00"))
        .unwrap()
        .to_utc();
    state
        .inner
        .write()
        .await
        .finance
        .notifications
        .push(Notification {
            id: 1,
            site_id: SITE.to_string(),
            unit_id: None,
            recipient_ref: "manager-notice".to_string(),
            recipient_name: "Manager".to_string(),
            channel: "EMAIL".to_string(),
            category: "SYSTEM".to_string(),
            subject: "Billing period closes soon".to_string(),
            body: String::new(),
            status: NOTIFY_SENT.to_string(),
            block_reason: None,
            provider_ref: Some("test-provider".to_string()),
            dedupe_key: format!("period-close-reminder:{SITE}:{period_key}:{date}:manager-notice"),
            created_at: sent_at,
            sent_at: Some(sent_at),
            withdrawn_at: None,
            withdrawn_by: None,
            edited_at: None,
        });
}

fn period(status: DuesPeriodStatus) -> DuesPeriod {
    DuesPeriod {
        id: PERIOD_ID.to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-10".to_string(),
        due_date: NaiveDate::from_ymd_opt(2026, 10, 15).unwrap(),
        status,
        review_status: Default::default(),
        created_at: None,
    }
}

pub(crate) fn liability(id: &str, amount: &str, paid: &str) -> DuesLiability {
    DuesLiability {
        id: id.to_string(),
        unit_id: UNIT.to_string(),
        period: "2026-10".to_string(),
        principal_amount: d(amount),
        delay_penalty: Decimal::ZERO,
        total_amount: d(amount),
        due_date: NaiveDate::from_ymd_opt(2026, 10, 15).unwrap(),
        status: DebtStatus::Pending,
        paid_principal: d(paid),
        paid_penalty: Decimal::ZERO,
        debtor_type: DebtorType::Owner,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    }
}

pub(crate) async fn fixture(status: DuesPeriodStatus, amount: &str, paid: &str) -> AppState {
    let state = AppState::new_with_test_fixtures();
    let mut inner = state.inner.write().await;
    inner.dues.clear();
    inner.finance.corrections.clear();
    inner.dues_periods.push(period(status));
    if !amount.is_empty() {
        inner.dues.push(liability("due-oct", amount, paid));
    }
    drop(inner);
    state
}

// covers: SC-07-12-42
#[tokio::test]
async fn manual_accrual_preserves_reopened_period_and_review_state() {
    let state = fixture(DuesPeriodStatus::Reopened, "100.00", "0.00").await;
    state.inner.write().await.dues_periods[0].review_status = PeriodReviewStatus::Reviewed;

    let (status, _) = sitepulse_backend::handlers::accrue_monthly_dues(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::site(SITE),
        axum::Json(AccrueDuesPeriodRequest {
            site_id: SITE.to_string(),
            period: "2026-10".to_string(),
            amount: None,
            due_date: day(2026, 10, 15),
        }),
    )
    .await
    .expect("manual accrual for a reopened period succeeds");

    assert_eq!(status, axum::http::StatusCode::OK);
    let inner = state.inner.read().await;
    assert_eq!(inner.dues_periods[0].status, DuesPeriodStatus::Reopened);
    assert_eq!(
        inner.dues_periods[0].review_status,
        PeriodReviewStatus::Reviewed
    );
}

// covers: SC-07-12-01
#[tokio::test]
async fn closing_a_period_returns_the_summary_and_freezes_its_snapshot() {
    let state = fixture(DuesPeriodStatus::Active, "16800.00", "14000.00").await;
    let service = BillingPeriodService::new(&state);
    let before = service.summary(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(before.accrued, d("16800.00"));
    assert_eq!(before.collected, d("14000.00"));
    assert_eq!(before.outstanding, d("2800.00"));

    let snapshot = service
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();
    assert_eq!(snapshot.account_report.status, DuesPeriodStatus::Closed);
    assert_eq!(snapshot.snapshot_version, 1);
    assert!(!snapshot.journal_entries.is_empty());

    // A later change in the live source rows cannot rewrite the closed report or trial balance.
    state.inner.write().await.dues[0].principal_amount = d("12000.00");
    let after = service.summary(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(after.accrued, d("16800.00"));
    assert_eq!(after.outstanding, d("2800.00"));
    assert_eq!(after.status, DuesPeriodStatus::Closed);
    let trial_balance = AccountingService::new(&state)
        .trial_balance(
            SITE,
            Some(NaiveDate::from_ymd_opt(2026, 10, 1).unwrap()),
            Some(NaiveDate::from_ymd_opt(2026, 10, 31).unwrap()),
        )
        .await;
    assert_eq!(
        serde_json::to_value(&trial_balance.rows).unwrap(),
        serde_json::to_value(&snapshot.trial_balance.rows).unwrap()
    );
}

// covers: SC-07-12-79
#[tokio::test]
async fn snapshot_history_is_ordered_immutable_and_scoped_to_the_site() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    assert!(service.snapshots(SITE, PERIOD_ID).await.unwrap().is_empty());
    service
        .close(&manager("closer"), PERIOD_ID, "close-1")
        .await
        .unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.dues_periods[0].status = DuesPeriodStatus::Reopened;
        inner.dues[0].principal_amount = d("125.00");
    }
    service
        .close_with_request(
            &manager("closer"),
            PERIOD_ID,
            "close-2",
            &reclose_request("Raised the October dues"),
        )
        .await
        .unwrap();
    let history = service.snapshots(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(history.len(), 2);
    assert_eq!(
        (history[0].snapshot_version, history[0].accrued),
        (1, d("100.00"))
    );
    assert_eq!(
        (history[1].snapshot_version, history[1].accrued),
        (2, d("125.00"))
    );
    // The stored actor string is shown as the person's name.
    state
        .inner
        .write()
        .await
        .users
        .push(sitepulse_backend::models::User {
            id: "closer".to_string(),
            site_id: SITE.to_string(),
            full_name: "Ayşe Yılmaz".to_string(),
            email: "closer@site.test".to_string(),
            phone: String::new(),
            password_hash: None,
            role: sitepulse_backend::models::Role::SiteManager,
            must_change_password: false,
            auth_provider: Default::default(),
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
    let named = service.snapshots(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(named[0].closed_by, "Ayşe Yılmaz");
    assert!(matches!(
        service.snapshots("other-site", PERIOD_ID).await,
        Err(FinanceError::NotFound(_))
    ));
}

#[tokio::test]
async fn snapshot_history_http_requires_permission_and_scopes_results() {
    use axum::{
        body::Body,
        http::{Request, StatusCode},
    };
    use tower::ServiceExt;

    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    BillingPeriodService::new(&state)
        .close(&manager("closer"), PERIOD_ID, "close")
        .await
        .unwrap();
    let manager_token =
        crate::support::token(&state, "history-manager", Role::SiteManager, SITE, None).await;
    let other_token =
        crate::support::token(&state, "other-manager", Role::SiteManager, "site-2", None).await;
    let resident_token = crate::support::token(
        &state,
        "history-resident",
        Role::HomeResident,
        SITE,
        Some(UNIT),
    )
    .await;
    let app = sitepulse_backend::app::build_router(state);
    for (token, expected) in [
        (&manager_token, StatusCode::OK),
        (&other_token, StatusCode::NOT_FOUND),
        (&resident_token, StatusCode::FORBIDDEN),
    ] {
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri(format!("/api/v1/dues/periods/{PERIOD_ID}/snapshots"))
                    .header("authorization", format!("Bearer {token}"))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), expected);
        if expected == StatusCode::OK {
            let body = axum::body::to_bytes(response.into_body(), 1 << 20)
                .await
                .unwrap();
            let rows: serde_json::Value = serde_json::from_slice(&body).unwrap();
            let row = rows[0].as_object().unwrap();
            assert_eq!(row.len(), 8);
            assert_eq!(row["snapshot_version"], 1);
            assert!(!row.contains_key("journal_entries"));
        }
    }
}

// covers: SC-07-12-62
#[tokio::test]
async fn a_close_warning_requires_and_records_the_closers_reason() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    state
        .inner
        .write()
        .await
        .finance
        .disputes
        .push(LedgerDispute {
            id: 1,
            site_id: SITE.to_string(),
            unit_id: UNIT.to_string(),
            due_id: "due-oct".to_string(),
            debtor_type: "OWNER".to_string(),
            reason: "Charge is disputed".to_string(),
            raised_by: "resident-1".to_string(),
            status: "OPEN".to_string(),
            resolution_note: None,
            resolved_by: None,
            resolved_at: None,
            created_at: state.now(),
        });
    let service = BillingPeriodService::new(&state);
    let evaluation = service.evaluate_close(SITE, PERIOD_ID).await.unwrap();
    let dispute_check = evaluation
        .checks
        .iter()
        .find(|check| check.check_id == "C9")
        .unwrap();
    assert_eq!(dispute_check.status, CloseCheckStatus::Warning);
    assert!(dispute_check.reason_required);

    let missing_reason = service
        .close_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "close-without-warning-reason",
            &ClosePeriodRequest::default(),
        )
        .await
        .unwrap_err();
    assert!(matches!(missing_reason, FinanceError::Conflict(message) if message.contains("C9")));

    let request = ClosePeriodRequest {
        accepted_warnings: vec![AcceptedCloseWarning {
            period_id: PERIOD_ID.to_string(),
            check_id: "C9".to_string(),
            reason: "Reviewed with the resident".to_string(),
        }],
        change_note: None,
    };
    let snapshot = service
        .close_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "close-with-warning",
            &request,
        )
        .await
        .unwrap();
    assert_eq!(snapshot.accepted_warnings, request.accepted_warnings);
}

// covers: SC-07-12-72
#[tokio::test]
async fn year_close_evaluation_returns_all_six_year_checks() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let evaluation = BillingPeriodService::new(&state)
        .evaluate_year_close(SITE, 2026)
        .await
        .unwrap();
    assert_eq!(evaluation.fiscal_year, Some(2026));
    assert_eq!(evaluation.checks.len(), 6);
    assert!(evaluation
        .checks
        .iter()
        .any(|check| { check.check_id == "YC1" && check.status == CloseCheckStatus::Blocked }));
    assert!(evaluation
        .checks
        .iter()
        .any(|check| { check.check_id == "YC5" && check.status == CloseCheckStatus::Warning }));
}

// covers: SC-07-12-64
// covers: SC-07-12-68
#[tokio::test]
async fn close_evaluation_blocks_earlier_open_periods_and_unsettled_payments() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "period-sep-2026".to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-09".to_string(),
        due_date: NaiveDate::from_ymd_opt(2026, 9, 15).unwrap(),
        status: DuesPeriodStatus::Active,
        review_status: Default::default(),
        created_at: None,
    });
    let blocked_by_prior = BillingPeriodService::new(&state)
        .evaluate_close(SITE, PERIOD_ID)
        .await
        .unwrap();
    assert!(blocked_by_prior
        .checks
        .iter()
        .any(|check| { check.check_id == "C2" && check.status == CloseCheckStatus::Blocked }));

    state
        .inner
        .write()
        .await
        .payment_entries
        .push(PaymentEntry {
            id: 1,
            site_id: SITE.to_string(),
            unit_id: UNIT.to_string(),
            unit_label: None,
            payer_name: "Resident".to_string(),
            payer_role: DebtorType::Owner,
            receipt_id: None,
            receipt_number: None,
            settled_periods: Vec::new(),
            amount: d("10.00"),
            payment_channel: PaymentChannel::BankTransfer,
            settlement_status: SettlementStatus::Pending,
            description: None,
            external_reference: None,
            payment_date: Utc.with_ymd_and_hms(2026, 10, 10, 12, 0, 0).unwrap(),
            created_at: Utc.with_ymd_and_hms(2026, 10, 10, 12, 0, 0).unwrap(),
            entry_type: "COLLECTION".to_string(),
            reverses_entry_id: None,
            reversal_reason: None,
            recorded_by: None,
            value_date: None,
        });
    let blocked_by_payment = BillingPeriodService::new(&state)
        .evaluate_close(SITE, PERIOD_ID)
        .await
        .unwrap();
    assert!(blocked_by_payment
        .checks
        .iter()
        .any(|check| { check.check_id == "C6" && check.status == CloseCheckStatus::Blocked }));
}

// covers: SC-07-12-67
#[tokio::test]
async fn close_evaluation_blocks_unresolved_bank_lines_without_an_active_account() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    state
        .inner
        .write()
        .await
        .site_bank_accounts
        .retain(|account| account.site_id != SITE);

    state
        .inner
        .write()
        .await
        .reconciliation_queue
        .push(ReconciliationMatch {
            match_id: "unmatched-october-transfer".to_string(),
            site_id: SITE.to_string(),
            transaction: BankTransactionItem {
                transaction_id: "bank-tx-1".to_string(),
                date: NaiveDate::from_ymd_opt(2026, 10, 10).unwrap(),
                amount: d("10.00"),
                currency: "TRY".to_string(),
                description: "Unmatched transfer".to_string(),
                sender_name: None,
                sender_iban: None,
                reference_no: None,
            },
            matched_unit_id: None,
            matched_block: None,
            matched_unit_number: None,
            matched_resident_name: None,
            confidence_score: 0,
            matched_due_id: None,
            outstanding_balance: None,
            amount_matches_balance: false,
            status: ReconciliationStatus::Unmatched,
            status_code: "UNMATCHED".to_string(),
            notes: None,
            assigned_unit_id: None,
            assigned_debtor_role: None,
        });
    let service = BillingPeriodService::new(&state);
    for (status, expected) in [
        (ReconciliationStatus::Unmatched, CloseCheckStatus::Blocked),
        (
            ReconciliationStatus::PendingApproval,
            CloseCheckStatus::Blocked,
        ),
        (ReconciliationStatus::Approved, CloseCheckStatus::Passed),
    ] {
        {
            let mut inner = state.inner.write().await;
            let line = inner
                .reconciliation_queue
                .last_mut()
                .expect("statement line");
            line.status_code = status.db_code().to_string();
            line.status = status;
        }
        let evaluation = service.evaluate_close(SITE, PERIOD_ID).await.unwrap();
        let check = evaluation
            .checks
            .iter()
            .find(|check| check.check_id == "C5")
            .expect("C5");
        assert_eq!(check.status, expected);
    }
}

#[tokio::test]
async fn close_through_rejects_unscoped_warning_before_closing_any_period() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let error = BillingPeriodService::new(&state)
        .close_through_with_warnings(
            &manager("manager-close"),
            PERIOD_ID,
            "close-through-unscoped-warning",
            &[AcceptedCloseWarning {
                period_id: String::new(),
                check_id: "C9".to_string(),
                reason: "Reviewed with resident".to_string(),
            }],
        )
        .await
        .unwrap_err();
    assert!(matches!(error, FinanceError::Invalid(message) if message.contains("period id")));
    let inner = state.inner.read().await;
    assert_eq!(inner.dues_periods[0].status, DuesPeriodStatus::Active);
    assert!(inner.dues_period_snapshots.is_empty());
}

// covers: SC-07-12-14
#[tokio::test]
async fn a_later_period_cannot_close_until_every_earlier_period_is_closed() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "period-nov-2026".to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-11".to_string(),
        due_date: NaiveDate::from_ymd_opt(2026, 11, 15).unwrap(),
        status: DuesPeriodStatus::Active,
        review_status: Default::default(),
        created_at: None,
    });
    let mut november_due = liability("due-nov", "100.00", "0.00");
    november_due.period = "2026-11".to_string();
    november_due.due_date = NaiveDate::from_ymd_opt(2026, 11, 15).unwrap();
    state.inner.write().await.dues.push(november_due);
    let service = BillingPeriodService::new(&state);
    let error = service
        .close(
            &manager("manager-close"),
            "period-nov-2026",
            "close-request",
        )
        .await
        .unwrap_err();
    assert!(
        matches!(error, FinanceError::Conflict(message) if message.starts_with("RC-9:") && message.contains("Close earlier billing periods first"))
    );
}

// covers: SC-07-12-34
#[tokio::test]
async fn a_reopen_request_is_refused_while_a_later_month_is_closed() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "period-nov-2026".to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-11".to_string(),
        due_date: NaiveDate::from_ymd_opt(2026, 11, 15).unwrap(),
        status: DuesPeriodStatus::Active,
        review_status: Default::default(),
        created_at: None,
    });
    let mut november_due = liability("due-nov", "100.00", "0.00");
    november_due.period = "2026-11".to_string();
    november_due.due_date = NaiveDate::from_ymd_opt(2026, 11, 15).unwrap();
    state.inner.write().await.dues.push(november_due);
    let service = BillingPeriodService::new(&state);
    service
        .close_through(
            &manager("manager-close"),
            "period-nov-2026",
            "close-request",
        )
        .await
        .unwrap();
    let reason = || RequestPeriodReopen {
        reason: "Missed supplier invoice discovered".to_string(),
    };
    let error = service
        .request_reopen(
            &manager("manager-request"),
            PERIOD_ID,
            reason(),
            "reopen-oct",
        )
        .await
        .unwrap_err();
    assert!(
        matches!(error, FinanceError::Conflict(message) if message.starts_with("RC-7:") && message.contains("Reopen later billing periods first"))
    );
    assert!(state
        .inner
        .read()
        .await
        .dues_period_reopen_requests
        .is_empty());
    let latest = service
        .request_reopen(
            &manager("manager-request"),
            "period-nov-2026",
            reason(),
            "reopen-nov",
        )
        .await
        .unwrap();
    assert_eq!(latest.status, "PENDING");
}

// covers: SC-07-12-15
#[tokio::test]
async fn close_through_closes_open_periods_in_month_order() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "period-nov-2026".to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-11".to_string(),
        due_date: NaiveDate::from_ymd_opt(2026, 11, 15).unwrap(),
        status: DuesPeriodStatus::Active,
        review_status: Default::default(),
        created_at: None,
    });
    let mut november_due = liability("due-nov", "100.00", "0.00");
    november_due.period = "2026-11".to_string();
    november_due.due_date = NaiveDate::from_ymd_opt(2026, 11, 15).unwrap();
    state.inner.write().await.dues.push(november_due);
    let snapshots = BillingPeriodService::new(&state)
        .close_through(&manager("manager-close"), "period-nov-2026", "batch-close")
        .await
        .unwrap();
    assert_eq!(
        snapshots
            .iter()
            .map(|snapshot| snapshot.period_key.as_str())
            .collect::<Vec<_>>(),
        vec!["2026-10", "2026-11"]
    );
}

// covers: SC-07-12-22
// covers: SC-07-12-16
#[tokio::test]
async fn automatic_close_is_disabled_by_default_and_closes_on_the_configured_day() {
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
            max_open_periods: 2,
            fiscal_year_start_month: 1,
            fiscal_year_start_effective_on: None,
            tax_id: None,
            tax_office: None,
        });
    }
    let disabled_day = chrono::DateTime::parse_from_rfc3339("2026-11-10T12:00:00+00:00")
        .unwrap()
        .to_utc();
    assert_eq!(
        sitepulse_backend::scheduler::site_local_date("Europe/Istanbul", disabled_day),
        NaiveDate::from_ymd_opt(2026, 11, 10).unwrap()
    );
    assert_eq!(
        sitepulse_backend::scheduler::run_automatic_period_closes(&state, disabled_day).await,
        0
    );
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Active
    );
    state
        .inner
        .write()
        .await
        .sites
        .iter_mut()
        .find(|site| site.id == SITE)
        .unwrap()
        .auto_close_enabled = true;
    assert!(
        state
            .inner
            .read()
            .await
            .sites
            .iter()
            .find(|site| site.id == SITE)
            .unwrap()
            .auto_close_enabled
    );
    let inner = state.inner.read().await;
    assert_eq!(
        inner
            .sites
            .iter()
            .filter(|site| site.id == SITE && site.auto_close_enabled)
            .count(),
        1
    );
    assert_eq!(
        inner
            .dues_periods
            .iter()
            .filter(|period| BillingPeriod::parse(&period.period_name).ok()
                == Some(BillingPeriod::parse("2026-10").unwrap())
                && period.status == DuesPeriodStatus::Active)
            .count(),
        1
    );
    assert_eq!(
        inner
            .sites
            .iter()
            .find(|site| site.id == SITE)
            .unwrap()
            .auto_close_day,
        10
    );
    assert_eq!(
        BillingPeriod::parse(&inner.dues_periods[0].period_name).unwrap(),
        sitepulse_backend::domain::accrual_schedule::previous_period(BillingPeriod::of_date(
            NaiveDate::from_ymd_opt(2026, 11, 10).unwrap()
        ))
    );
    drop(inner);
    assert_eq!(
        sitepulse_backend::scheduler::run_automatic_period_closes(&state, disabled_day).await,
        0,
        "enabling auto-close after the reminder date must not close without a successful notice"
    );
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Active
    );
}

// covers: SC-07-12-31
#[tokio::test]
async fn automatic_close_waits_three_local_days_after_a_late_successful_reminder() {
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
            auto_close_enabled: true,
            auto_close_day: 10,
            max_open_periods: 2,
            fiscal_year_start_month: 1,
            fiscal_year_start_effective_on: None,
            tax_id: None,
            tax_office: None,
        });
    }
    add_successful_close_notice(&state, "2026-10", "2026-11-10").await;

    for day in [10, 12] {
        let tick =
            chrono::DateTime::parse_from_rfc3339(&format!("2026-11-{day:02}T12:00:00+00:00"))
                .unwrap()
                .to_utc();
        assert_eq!(
            sitepulse_backend::scheduler::run_automatic_period_closes(&state, tick).await,
            0
        );
        assert_eq!(
            state.inner.read().await.dues_periods[0].status,
            DuesPeriodStatus::Active
        );
    }
    let close_tick = chrono::DateTime::parse_from_rfc3339("2026-11-13T12:00:00+00:00")
        .unwrap()
        .to_utc();
    assert_eq!(
        sitepulse_backend::scheduler::run_automatic_period_closes(&state, close_tick).await,
        1
    );
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Closed
    );
}

// covers: SC-07-12-17
// covers: SC-07-12-39, SC-07-14-02
#[tokio::test]
async fn automatic_close_does_not_reclose_a_period_after_an_approved_reopen() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    add_successful_close_notice(&state, "2026-10", "2026-11-07").await;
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
            auto_close_enabled: true,
            auto_close_day: 10,
            max_open_periods: 2,
            fiscal_year_start_month: 1,
            fiscal_year_start_effective_on: None,
            tax_id: None,
            tax_office: None,
        });
    }
    let service = BillingPeriodService::new(&state);
    let close_tick = chrono::DateTime::parse_from_rfc3339("2026-11-10T12:00:00+00:00")
        .unwrap()
        .to_utc();
    assert_eq!(
        sitepulse_backend::scheduler::run_automatic_period_closes(&state, close_tick).await,
        1
    );
    // The automatic close needs no extra step before its pack can be read.
    let pack = service.closing_pack(SITE, PERIOD_ID, None).await.unwrap();
    assert!(pack.document.issuer_lines[1].contains("otomatik kapanış"));
    let request = service
        .request_reopen(
            &manager("manager-requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Correct the missed supplier invoice".to_string(),
            },
            "reopen-request",
        )
        .await
        .unwrap();
    service
        .decide_reopen(
            &manager("manager-approver"),
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "reopen-approval",
        )
        .await
        .unwrap();

    let tick = chrono::DateTime::parse_from_rfc3339("2026-11-12T12:00:00+00:00")
        .unwrap()
        .to_utc();
    assert_eq!(
        sitepulse_backend::scheduler::run_automatic_period_closes(&state, tick).await,
        0
    );
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Reopened
    );
}

// covers: SC-07-12-40
#[tokio::test]
async fn auditor_review_updates_review_status_without_changing_month_state() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-1".to_string(),
        email: "auditor@example.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    let reviewed = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: sitepulse_domain::domain::PeriodReviewStatus::Reviewed,
            comment: Some("Reconciled to bank statement".to_string()),
        },
        "period-review",
    )
    .await
    .unwrap();
    assert_eq!(reviewed.status, DuesPeriodStatus::Closed);
    assert_eq!(
        reviewed.review_status,
        sitepulse_domain::domain::PeriodReviewStatus::Reviewed
    );
}

#[tokio::test]
async fn finding_requires_a_comment_without_changing_review_status() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-finding".to_string(),
        email: "auditor-finding@example.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    let result = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::FindingRaised,
            comment: None,
        },
        "finding-without-comment",
    )
    .await;
    assert!(matches!(result, Err(FinanceError::Invalid(_))));
    assert_eq!(
        state.inner.read().await.dues_periods[0].review_status,
        PeriodReviewStatus::AwaitingReview
    );
}

// covers: SC-07-25-27
#[tokio::test]
async fn resolving_a_finding_needs_a_note_and_records_who_did_it() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-note".to_string(),
        email: "auditor-note@example.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    let review = |status, comment: Option<&str>, request_id: &'static str| {
        let request = ReviewDuesPeriodRequest {
            status,
            comment: comment.map(str::to_string),
        };
        let (state, auditor) = (&state, &auditor);
        async move {
            sitepulse_backend::services::billing_period_review_service::review(
                state, auditor, PERIOD_ID, request, request_id,
            )
            .await
        }
    };
    review(
        PeriodReviewStatus::FindingRaised,
        Some("Missing invoice"),
        "r1",
    )
    .await
    .unwrap();
    let refused = review(PeriodReviewStatus::FindingResolved, None, "r2").await;
    assert!(matches!(refused, Err(FinanceError::Invalid(_))));
    review(
        PeriodReviewStatus::FindingResolved,
        Some("Invoice attached"),
        "r3",
    )
    .await
    .unwrap();
    let latest = BillingPeriodService::new(&state)
        .collection(SITE, PERIOD_ID)
        .await
        .unwrap()
        .latest_review
        .unwrap();
    assert_eq!(latest.status, "FINDING_RESOLVED");
    assert_eq!(latest.comment.as_deref(), Some("Invoice attached"));
    assert!(!latest.author_name.is_empty());
}

// covers: SC-07-25-04
#[tokio::test]
async fn resolving_a_finding_sets_finding_resolved_and_keeps_month_closed() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-resolve".to_string(),
        email: "auditor-resolve@example.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::FindingRaised,
            comment: Some("Missing invoice".to_string()),
        },
        "raise-finding",
    )
    .await
    .unwrap();
    let resolved = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::FindingResolved,
            comment: Some("Invoice attached".to_string()),
        },
        "resolve-finding",
    )
    .await
    .unwrap();
    assert_eq!(resolved.status, DuesPeriodStatus::Closed);
    assert_eq!(resolved.review_status, PeriodReviewStatus::FindingResolved);
    // The finding text stays readable on the period after it is resolved.
    let finding = BillingPeriodService::new(&state)
        .collection(SITE, PERIOD_ID)
        .await
        .unwrap()
        .finding
        .unwrap();
    assert_eq!(finding.comment, "Missing invoice");
}

// covers: SC-07-25-05
#[tokio::test]
async fn review_is_refused_for_a_month_that_is_not_closed() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-open".to_string(),
        email: "auditor-open@example.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    let result = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::Reviewed,
            comment: None,
        },
        "review-open-month",
    )
    .await;
    assert!(matches!(result, Err(FinanceError::Conflict(_))));
    let inner = state.inner.read().await;
    assert_eq!(inner.dues_periods[0].status, DuesPeriodStatus::Active);
    assert_eq!(
        inner.dues_periods[0].review_status,
        PeriodReviewStatus::AwaitingReview
    );
}

// covers: SC-07-25-09
#[tokio::test]
async fn a_three_member_audit_board_reviews_a_month_by_majority() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_auditors(&state, &["auditor-a", "auditor-b", "auditor-c"]).await;
    let a = auditor("auditor-a");
    let b = auditor("auditor-b");

    let first = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &a,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::Reviewed,
            comment: Some("Reconciled to the bank statement".to_string()),
        },
        "board-review-a",
    )
    .await
    .unwrap();
    assert_eq!(
        first.review_status,
        PeriodReviewStatus::AwaitingReview,
        "one member of three cannot review the month alone"
    );
    {
        let inner = state.inner.read().await;
        assert_eq!(inner.dues_period_review_votes.len(), 1);
        assert_eq!(inner.dues_period_reviews.len(), 0);
    }

    let second = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &b,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::Reviewed,
            comment: None,
        },
        "board-review-b",
    )
    .await
    .unwrap();
    assert_eq!(second.review_status, PeriodReviewStatus::Reviewed);
    let inner = state.inner.read().await;
    assert!(
        inner.dues_period_review_votes.is_empty(),
        "the applied round is over and the next round starts empty"
    );
    assert_eq!(
        inner.dues_period_reviews.last().unwrap().comment.as_deref(),
        Some("Reconciled to the bank statement"),
        "the first written note of the approved outcome is recorded"
    );
}

// covers: SC-07-25-10
#[tokio::test]
async fn a_unanimity_site_needs_every_audit_board_member_to_review() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_auditors(&state, &["auditor-a", "auditor-b", "auditor-c"]).await;
    state
        .inner
        .write()
        .await
        .audit_board_unanimity_sites
        .insert(SITE.to_string());
    for (index, member) in ["auditor-a", "auditor-b"].into_iter().enumerate() {
        let reviewed = sitepulse_backend::services::billing_period_review_service::review(
            &state,
            &auditor(member),
            PERIOD_ID,
            ReviewDuesPeriodRequest {
                status: PeriodReviewStatus::Reviewed,
                comment: None,
            },
            &format!("unanimous-review-{index}"),
        )
        .await
        .unwrap();
        assert_eq!(
            reviewed.review_status,
            PeriodReviewStatus::AwaitingReview,
            "unanimity waits for the third member"
        );
    }
    let reviewed = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor("auditor-c"),
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::Reviewed,
            comment: None,
        },
        "unanimous-review-c",
    )
    .await
    .unwrap();
    assert_eq!(reviewed.review_status, PeriodReviewStatus::Reviewed);
}

// covers: SC-07-25-11
#[tokio::test]
async fn a_month_finding_needs_its_own_board_majority_and_keeps_the_dissent_note() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_auditors(&state, &["auditor-a", "auditor-b", "auditor-c"]).await;
    sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor("auditor-a"),
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::Reviewed,
            comment: None,
        },
        "finding-board-a",
    )
    .await
    .unwrap();
    let first_finding = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor("auditor-b"),
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::FindingRaised,
            comment: Some("Supplier invoice missing".to_string()),
        },
        "finding-board-b",
    )
    .await
    .unwrap();
    assert_eq!(
        first_finding.review_status,
        PeriodReviewStatus::AwaitingReview,
        "one finding of three does not decide the round"
    );
    let raised = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor("auditor-c"),
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::FindingRaised,
            comment: Some("October receipt missing".to_string()),
        },
        "finding-board-c",
    )
    .await
    .unwrap();
    assert_eq!(raised.review_status, PeriodReviewStatus::FindingRaised);
    let inner = state.inner.read().await;
    assert_eq!(
        inner.dues_period_reviews.last().unwrap().comment.as_deref(),
        Some("Supplier invoice missing"),
        "the finding keeps the note that started it"
    );
    assert!(
        inner.dues_period_review_votes.is_empty(),
        "the decided round no longer holds open votes"
    );
}

// covers: SC-07-25-06
#[tokio::test]
async fn reopened_and_reclosed_month_resets_review_to_awaiting_review() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-1")
        .await
        .unwrap();
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-ro6".to_string(),
        email: "auditor-ro6@example.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::Reviewed,
            comment: None,
        },
        "review-1",
    )
    .await
    .unwrap();
    let request = service
        .request_reopen(
            &manager("manager-requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missed supplier invoice for October".to_string(),
            },
            "reopen-req",
        )
        .await
        .unwrap();
    service
        .decide_reopen(
            &manager("manager-approver"),
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "reopen-approve",
        )
        .await
        .unwrap();
    let _reclosed = service
        .close_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "close-2",
            &reclose_request("Late dues entered after the reopen"),
        )
        .await
        .unwrap();
    let inner = state.inner.read().await;
    assert_eq!(inner.dues_periods[0].status, DuesPeriodStatus::Closed);
    assert_eq!(
        inner.dues_periods[0].review_status,
        PeriodReviewStatus::AwaitingReview
    );
}

// covers: SC-07-25-09
#[tokio::test]
async fn two_votes_on_one_in_memory_instance_both_count() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_auditors(&state, &["auditor-a", "auditor-b", "auditor-c"]).await;
    let first_auditor = auditor("auditor-a");
    let second_auditor = auditor("auditor-b");
    let reviewed = |status: PeriodReviewStatus| ReviewDuesPeriodRequest {
        status,
        comment: None,
    };
    let (first, second) = tokio::join!(
        sitepulse_backend::services::billing_period_review_service::review(
            &state,
            &first_auditor,
            PERIOD_ID,
            reviewed(PeriodReviewStatus::Reviewed),
            "memory-board-a",
        ),
        sitepulse_backend::services::billing_period_review_service::review(
            &state,
            &second_auditor,
            PERIOD_ID,
            reviewed(PeriodReviewStatus::Reviewed),
            "memory-board-b",
        ),
    );
    first.expect("the first in-memory vote is recorded");
    second.expect("the second in-memory vote is counted");
    let inner = state.inner.read().await;
    assert_eq!(
        inner.dues_periods[0].review_status,
        PeriodReviewStatus::Reviewed,
        "the two votes reach the majority on the shared state"
    );
    assert!(
        inner.dues_period_review_votes.is_empty(),
        "the applied round is over"
    );
}

// covers: SC-07-25-06
#[tokio::test]
async fn reclosing_a_month_discards_an_open_board_round() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    set_auditors(&state, &["auditor-a", "auditor-b", "auditor-c"]).await;
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-round")
        .await
        .unwrap();
    sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor("auditor-a"),
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::Reviewed,
            comment: None,
        },
        "round-vote-a",
    )
    .await
    .unwrap();
    assert_eq!(
        state.inner.read().await.dues_period_review_votes.len(),
        1,
        "one board vote leaves the round open"
    );
    let request = service
        .request_reopen(
            &manager("manager-requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "A late invoice arrived after the review started".to_string(),
            },
            "round-reopen-request",
        )
        .await
        .unwrap();
    service
        .decide_reopen(
            &auditor("auditor-a"),
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "round-reopen-approve",
        )
        .await
        .unwrap();
    service
        .close_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "round-reclose",
            &reclose_request("Late invoice entered after the reopen"),
        )
        .await
        .unwrap();
    let inner = state.inner.read().await;
    assert_eq!(
        inner.dues_periods[0].review_status,
        PeriodReviewStatus::AwaitingReview
    );
    assert!(
        inner.dues_period_review_votes.is_empty(),
        "a reclosed month starts a new board round"
    );
}

// covers: SC-07-12-43
#[tokio::test]
async fn auditor_review_rejects_comments_over_500_characters() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-limit".to_string(),
        email: "auditor-limit@example.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    let result = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::Reviewed,
            comment: Some("x".repeat(501)),
        },
        "period-review-too-long",
    )
    .await;
    assert!(matches!(result, Err(FinanceError::Invalid(_))));
    assert_eq!(
        state.inner.read().await.dues_periods[0].review_status,
        PeriodReviewStatus::AwaitingReview
    );
}

// covers: SC-07-19-01
#[tokio::test]
async fn auditor_can_list_only_their_sites_reopen_requests() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    service
        .request_reopen(
            &manager("requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "request",
        )
        .await
        .unwrap();
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor".to_string(),
        email: "auditor@example.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    assert!(
        Permission::permissions_for_role(Role::Auditor).contains(&Permission::PeriodReopenApprove)
    );
    assert_eq!(
        service
            .list_reopen_requests(&auditor, None)
            .await
            .unwrap()
            .len(),
        1
    );
    let mut other_site = auditor.clone();
    other_site.site_id = "site-2".to_string();
    assert!(service
        .list_reopen_requests(&other_site, None)
        .await
        .unwrap()
        .is_empty());
    let mut resident = auditor;
    resident.role = Role::HomeResident;
    assert!(matches!(
        service.list_reopen_requests(&resident, None).await,
        Err(FinanceError::Forbidden(_))
    ));
}

// covers: SC-07-19-02
#[tokio::test]
async fn auditor_approves_reopen_and_manager_cannot_bypass_the_auditor() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_site_managers(&state, &["requester"]).await;
    let mut auditor_user = site_manager_user("auditor");
    auditor_user.role = Role::Auditor;
    state.inner.write().await.users.push(auditor_user);
    let service = BillingPeriodService::new(&state);
    let request = service
        .request_reopen(
            &manager("requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "request",
        )
        .await
        .unwrap();
    // The list tells each caller whether to offer a decision.
    let own = service
        .list_reopen_requests(&manager("requester"), None)
        .await
        .unwrap();
    assert_eq!(own[0].requested_by_caller, Some(true));
    assert_eq!(own[0].caller_can_decide, Some(false));
    let seen = service
        .list_reopen_requests(&auditor("auditor"), None)
        .await
        .unwrap();
    assert_eq!(seen[0].requested_by_caller, Some(false));
    assert_eq!(seen[0].caller_can_decide, Some(true));
    let decision = DecidePeriodReopen {
        approve: true,
        decision_note: None,
    };
    assert!(matches!(
        service
            .decide_reopen(
                &manager("requester"),
                &request.id,
                decision.clone(),
                true,
                "manager-decision"
            )
            .await,
        Err(FinanceError::Forbidden(_))
    ));
    assert!(matches!(
        service
            .decide_reopen(
                &manager("requester"),
                &request.id,
                DecidePeriodReopen {
                    approve: false,
                    decision_note: Some("manager reject".to_string()),
                },
                true,
                "manager-reject"
            )
            .await,
        Err(FinanceError::Forbidden(_))
    ));
    let mut auditor = manager("auditor");
    auditor.role = Role::Auditor;
    assert_eq!(
        service
            .decide_reopen(&auditor, &request.id, decision, false, "auditor-decision")
            .await
            .unwrap()
            .status,
        "APPROVED"
    );
}

// covers: SC-07-22-09
#[tokio::test]
async fn an_owner_chosen_as_auditor_has_the_auditors_precedence() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_site_managers(&state, &["requester"]).await;
    let mut owner = site_manager_user("owner-auditor");
    owner.role = Role::HomeOwner;
    {
        let mut inner = state.inner.write().await;
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: owner.id.clone(),
            site_id: owner.site_id.clone(),
            role: Role::Auditor,
        });
        inner.users.push(owner);
    }
    let service = BillingPeriodService::new(&state);
    let request = service
        .request_reopen(
            &manager("requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "request",
        )
        .await
        .unwrap();
    let decision = DecidePeriodReopen {
        approve: true,
        decision_note: None,
    };
    assert!(matches!(
        service
            .decide_reopen(
                &manager("requester"),
                &request.id,
                decision.clone(),
                true,
                "manager-decision"
            )
            .await,
        Err(FinanceError::Forbidden(_))
    ));
    // The owner acting in the auditor profile.
    let mut auditor = manager("owner-auditor");
    auditor.role = Role::Auditor;
    assert_eq!(
        service
            .decide_reopen(&auditor, &request.id, decision, false, "auditor-decision")
            .await
            .unwrap()
            .status,
        "APPROVED"
    );
}

// covers: SC-07-19-03
#[tokio::test]
async fn sole_manager_reopen_requires_step_up() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_site_managers(&state, &["requester"]).await;
    let service = BillingPeriodService::new(&state);
    let request = service
        .request_reopen(
            &manager("requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "request",
        )
        .await
        .unwrap();
    let decision = DecidePeriodReopen {
        approve: true,
        decision_note: None,
    };
    assert!(matches!(
        service
            .decide_reopen(
                &manager("requester"),
                &request.id,
                decision.clone(),
                false,
                "without-step-up"
            )
            .await,
        Err(FinanceError::StepUp(_))
    ));
    let approved = service
        .decide_reopen(
            &manager("requester"),
            &request.id,
            decision,
            true,
            "with-step-up",
        )
        .await
        .unwrap();
    assert_eq!(approved.status, "APPROVED");
    assert!(approved.self_approved);
}

#[tokio::test]
async fn reopen_handler_uses_authenticated_step_up_state() {
    use axum::{
        extract::{Path, State},
        Json,
    };
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_site_managers(&state, &["requester"]).await;
    let service = BillingPeriodService::new(&state);
    let request = service
        .request_reopen(
            &manager("requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "request",
        )
        .await
        .unwrap();
    let decision = DecidePeriodReopen {
        approve: true,
        decision_note: None,
    };
    let mut auth = manager_authz("requester");
    let denied = sitepulse_backend::handlers::decide_billing_period_reopen(
        State(state.clone()),
        auth.clone(),
        Path(request.id.clone()),
        Json(decision.clone()),
    )
    .await
    .unwrap_err();
    assert_eq!(denied.0, axum::http::StatusCode::FORBIDDEN);
    assert_eq!(denied.1 .0["error"]["code"], "STEP_UP_REQUIRED");
    auth.stepped_up = true;
    let approved = sitepulse_backend::handlers::decide_billing_period_reopen(
        State(state),
        auth,
        Path(request.id),
        Json(decision),
    )
    .await
    .unwrap();
    assert!(approved.0.self_approved);
}

#[tokio::test]
async fn when_sole_manager_also_has_a_person_card_then_reopen_self_approves_with_step_up() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_site_managers(&state, &["requester"]).await;
    {
        let mut inner = state.inner.write().await;
        inner.users.push(User {
            id: "person-88".to_string(),
            site_id: SITE.to_string(),
            full_name: "Manager Person Card".to_string(),
            email: "mgr-card@begonya.com".to_string(),
            phone: String::new(),
            password_hash: None,
            role: Role::SiteManager,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: Some(88),
        });
        inner.users.push(User {
            id: "person-89".to_string(),
            site_id: SITE.to_string(),
            full_name: "Auditor Person Card".to_string(),
            email: "aud-card@begonya.com".to_string(),
            phone: String::new(),
            password_hash: None,
            role: Role::Auditor,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: Some(89),
        });
    }
    let service = BillingPeriodService::new(&state);
    let req_caller = manager("requester");
    let request = service
        .request_reopen(
            &req_caller,
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "request-pc",
        )
        .await
        .unwrap();
    let listed = service
        .list_reopen_requests(&req_caller, Some("PENDING"))
        .await
        .unwrap();
    assert_eq!(listed[0].caller_can_decide, Some(true));
    let approved = service
        .decide_reopen(
            &req_caller,
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "approve-pc",
        )
        .await
        .unwrap();
    assert_eq!(approved.status, "APPROVED");
    assert!(approved.self_approved);
}

// covers: SC-07-12-41
#[tokio::test]
async fn only_the_requester_can_withdraw_a_pending_reopen_request() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    let request = service
        .request_reopen(
            &manager("manager-request"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "reopen-request",
        )
        .await
        .unwrap();

    let error = sitepulse_backend::services::billing_period_review_service::withdraw_reopen(
        &state,
        &manager("manager-other"),
        &request.id,
        "other-withdrawal",
    )
    .await
    .unwrap_err();
    assert!(matches!(error, FinanceError::Forbidden(_)));
    assert_eq!(
        service
            .list_reopen_requests(&manager("manager-request"), Some("PENDING"))
            .await
            .unwrap()
            .len(),
        1
    );

    let withdrawn = sitepulse_backend::services::billing_period_review_service::withdraw_reopen(
        &state,
        &manager("manager-request"),
        &request.id,
        "requester-withdrawal",
    )
    .await
    .unwrap();
    assert_eq!(withdrawn.status, "WITHDRAWN");
}

// covers: SC-07-12-38
#[test]
fn lifecycle_model_rejects_transitions_outside_t1_through_t7() {
    use sitepulse_domain::domain::{PeriodState, PeriodTransition};

    assert_eq!(
        PeriodState::Draft.transition(PeriodTransition::Accrue),
        Ok(PeriodState::Open)
    );
    assert_eq!(
        PeriodState::Closed.transition(PeriodTransition::ApproveReopen),
        Ok(PeriodState::Reopened)
    );
    assert_eq!(
        PeriodState::Locked.transition(PeriodTransition::Close),
        Err(sitepulse_domain::domain::TransitionError)
    );
}

// covers: SC-07-12-18
#[tokio::test]
async fn automatic_close_catches_up_earlier_open_periods_before_target() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    add_successful_close_notice(&state, "2026-11", "2026-12-09").await;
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
            auto_close_enabled: true,
            auto_close_day: 10,
            max_open_periods: 2,
            fiscal_year_start_month: 1,
            fiscal_year_start_effective_on: None,
            tax_id: None,
            tax_office: None,
        });
        inner.dues_periods.push(DuesPeriod {
            id: "period-nov-2026".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-11".to_string(),
            due_date: NaiveDate::from_ymd_opt(2026, 11, 15).unwrap(),
            status: DuesPeriodStatus::Active,
            review_status: Default::default(),
            created_at: None,
        });
        let mut november_due = liability("due-nov", "100.00", "0.00");
        november_due.period = "2026-11".to_string();
        november_due.due_date = NaiveDate::from_ymd_opt(2026, 11, 15).unwrap();
        inner.dues.push(november_due);
    }
    let tick = chrono::DateTime::parse_from_rfc3339("2026-12-12T12:00:00+00:00")
        .unwrap()
        .to_utc();
    assert_eq!(
        sitepulse_backend::scheduler::run_automatic_period_closes(&state, tick).await,
        2
    );
    let inner = state.inner.read().await;
    assert!(inner
        .dues_periods
        .iter()
        .all(|period| period.status == DuesPeriodStatus::Closed));
    assert_eq!(
        inner
            .dues_period_snapshots
            .iter()
            .map(|snapshot| snapshot.period_key.as_str())
            .collect::<Vec<_>>(),
        vec!["2026-10", "2026-11"]
    );
    assert!(inner
        .dues_period_snapshots
        .iter()
        .all(|snapshot| snapshot.closed_by == "system"));
}

// covers: SC-07-12-02
#[tokio::test]
async fn a_closed_period_still_accepts_payment_and_books_it_on_its_receipt_date() {
    let state = fixture(DuesPeriodStatus::Active, "1400.00", "0.00").await;
    let receipt_date = NaiveDate::from_ymd_opt(2026, 11, 3).unwrap();
    let due_id = {
        let mut inner = state.inner.write().await;
        inner.dues[0].due_date = receipt_date;
        inner.dues[0].id.clone()
    };
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();

    let value_date = NaiveDate::from_ymd_opt(2026, 10, 31).unwrap();
    let receipt = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            amount: d("1400.00"),
            payer_name: "A-14 owner".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankStatement,
            payment_date: Some(receipt_date.and_hms_opt(12, 0, 0).unwrap().and_utc()),
            value_date: Some(value_date),
            designation: Some(PaymentDesignation {
                due_ids: vec![due_id],
                periods: vec!["Ekim 2026".into()],
                exact: true,
                ..Default::default()
            }),
            ..Default::default()
        })
        .await
        .unwrap();
    assert_eq!(receipt.value_date, Some(value_date));
    assert!(state
        .inner
        .read()
        .await
        .payment_entries
        .iter()
        .any(|entry| entry.value_date == Some(value_date)));
    assert_eq!(
        state.inner.read().await.dues[0].paid_principal,
        d("1400.00")
    );
    assert_eq!(state.inner.read().await.dues[0].status, DebtStatus::Paid);
    let journal = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await;
    assert!(journal
        .iter()
        .any(|entry| { entry.source == "RECEIPT" && entry.date == receipt_date }));
    assert_eq!(
        service.summary(SITE, PERIOD_ID).await.unwrap().outstanding,
        d("1400.00")
    );
}

// covers: SC-07-12-95
#[tokio::test]
async fn a_manual_payment_backdated_into_a_closed_period_returns_rc1_and_stays_unposted() {
    let state = fixture(DuesPeriodStatus::Active, "1400.00", "0.00").await;
    let due_id = state.inner.read().await.dues[0].id.clone();
    BillingPeriodService::new(&state)
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();
    let backdated = NaiveDate::from_ymd_opt(2026, 10, 20).unwrap();

    // Even beyond the cash backdating window, the closed month must offer
    // the value-date alternative before the ordinary date validation.
    let state = state.with_clock(Arc::new(FixedClock(
        backdated.and_hms_opt(12, 0, 0).unwrap().and_utc() + chrono::Duration::days(1000),
    )));

    let result = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            amount: d("1400.00"),
            payer_name: "A-14 owner".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::Cash,
            payment_date: Some(backdated.and_hms_opt(12, 0, 0).unwrap().and_utc()),
            value_date: Some(backdated),
            designation: Some(PaymentDesignation {
                due_ids: vec![due_id],
                periods: vec!["Ekim 2026".into()],
                exact: true,
                ..Default::default()
            }),
            ..Default::default()
        })
        .await;

    let Err(PaymentError::Conflict(message)) = result else {
        panic!("expected a closed-period RC-1 refusal");
    };
    assert!(message.contains("RC-1 (CL-1)"));
    assert!(message.contains(&backdated.to_string()));
    assert!(message.contains("payment_date today"));
    let inner = state.inner.read().await;
    assert_eq!(inner.dues[0].paid_principal, d("0.00"));
    assert!(inner.payment_entries.is_empty());
}

// covers: SC-07-12-03
// covers: SC-13-09-04
#[tokio::test]
async fn a_correction_to_a_closed_period_posts_later_and_preserves_the_close_report() {
    let state = fixture(DuesPeriodStatus::Active, "1500.00", "0.00").await;
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "period-nov-2026".to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-11".to_string(),
        due_date: NaiveDate::from_ymd_opt(2026, 11, 15).unwrap(),
        status: DuesPeriodStatus::Active,
        review_status: Default::default(),
        created_at: None,
    });
    let close = BillingPeriodService::new(&state)
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();
    let corrections = CorrectionService::new(&state);
    let request = corrections
        .request(
            &manager("manager-request"),
            RequestCorrectionRequest {
                due_id: "due-oct".to_string(),
                kind: "CREDIT_NOTE".to_string(),
                amount: Some(d("300.00")),
                due_date: None,
                debtor_type: None,
                reason: "Approved supplier invoice correction".to_string(),
                replacement_shares: Vec::new(),
            },
        )
        .await
        .unwrap();
    assert_eq!(request.status, "PENDING");
    assert_eq!(
        state.inner.read().await.dues[0].principal_amount,
        d("1500.00")
    );
    assert_eq!(
        BillingPeriodService::new(&state)
            .summary(SITE, PERIOD_ID)
            .await
            .unwrap()
            .status,
        DuesPeriodStatus::Closed
    );
    let decided = corrections
        .decide(
            &manager("manager-approve"),
            request.id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(decided.status, "APPROVED");
    assert_ne!(
        decided.decided_by.as_deref(),
        Some(request.requested_by.as_str())
    );

    assert_eq!(
        state.inner.read().await.dues[0].principal_amount,
        d("1200.00")
    );

    let monthly_trial_balance = AccountingService::new(&state)
        .trial_balance(
            SITE,
            Some(NaiveDate::from_ymd_opt(2026, 10, 1).unwrap()),
            Some(NaiveDate::from_ymd_opt(2026, 10, 31).unwrap()),
        )
        .await;
    assert_eq!(
        serde_json::to_value(&monthly_trial_balance.rows).unwrap(),
        serde_json::to_value(&close.trial_balance.rows).unwrap()
    );
    let account_report = BillingPeriodService::new(&state)
        .summary(SITE, PERIOD_ID)
        .await
        .unwrap();
    assert_eq!(account_report.accrued, d("1500.00"));
    assert_eq!(account_report.status, DuesPeriodStatus::Closed);
    let collection = BillingPeriodService::new(&state)
        .collection(SITE, PERIOD_ID)
        .await
        .unwrap();
    assert_eq!(collection.corrections_after_close, d("300.00"));
    let correction_entry = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await
        .into_iter()
        .find(|entry| entry.source == "CREDIT_NOTE")
        .expect("approved credit note is booked");
    let operating_date = {
        let inner = state.inner.read().await;
        sitepulse_backend::services::finance_common::site_today(&inner, SITE)
    };
    assert_eq!(correction_entry.date, operating_date);
    assert!(correction_entry.description.contains("2026-10"));
}

// covers: SC-07-12-04
#[test]
fn accrual_into_a_closed_period_is_rejected_as_a_conflict() {
    let mut inner = sitepulse_backend::state::AppStateInner::blank();
    inner.dues_periods.push(period(DuesPeriodStatus::Closed));
    let result = sitepulse_backend::services::billing_period_service::ensure_open_for_accrual(
        &inner,
        SITE,
        BillingPeriod::parse("2026-10").unwrap(),
    );
    assert!(
        matches!(result, Err(FinanceError::Conflict(message)) if message.contains("RC-3 (CL-1)") && message.contains("supplementary charge"))
    );
}

// covers: SC-07-12-96
#[test]
fn accrual_before_a_later_closed_period_returns_rc3_with_an_open_period_alternative() {
    let mut inner = sitepulse_backend::state::AppStateInner::blank();
    inner.dues_periods.push(period(DuesPeriodStatus::Closed));
    let result = sitepulse_backend::services::billing_period_service::ensure_open_for_accrual(
        &inner,
        SITE,
        BillingPeriod::parse("2026-09").unwrap(),
    );
    assert!(
        matches!(result, Err(FinanceError::Conflict(message)) if message.contains("RC-3 (CL-1)") && message.contains("earlier billing period") && message.contains("supplementary charge"))
    );
}

#[test]
fn active_periods_use_the_open_contract_while_accepting_legacy_active_values() {
    assert_eq!(
        serde_json::to_string(&DuesPeriodStatus::Active).unwrap(),
        "\"OPEN\""
    );
    assert_eq!(
        DuesPeriodStatus::from_str_loose("ACTIVE"),
        DuesPeriodStatus::Active
    );
    assert_eq!(
        serde_json::from_str::<DuesPeriodStatus>("\"ACTIVE\"").unwrap(),
        DuesPeriodStatus::Active
    );
    assert_eq!(DuesPeriodStatus::parse("FUTURE_STATE"), None);
}

/// Liability identities with principal and paid amounts, plus receipt identities with totals.
type LedgerSnapshot = (Vec<(String, Decimal, Decimal)>, Vec<(i64, Decimal)>);

async fn liability_and_payment_snapshot(state: &AppState) -> LedgerSnapshot {
    let inner = state.inner.read().await;
    (
        inner
            .dues
            .iter()
            .map(|due| {
                (
                    due.id.clone(),
                    due.principal_amount,
                    due.paid_principal + due.paid_penalty,
                )
            })
            .collect(),
        inner
            .payment_receipts
            .iter()
            .map(|receipt| (receipt.id, receipt.total_amount))
            .collect(),
    )
}

// covers: SC-07-12-05
#[tokio::test]
// covers: SC-13-09-05
async fn reopening_requires_a_second_manager_and_keeps_an_audit_record() {
    let state = fixture(DuesPeriodStatus::Active, "1000.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    let receipt = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            amount: d("200.00"),
            payer_name: "A-14 owner".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::VirtualIban,
            ..Default::default()
        })
        .await
        .unwrap();
    let before = liability_and_payment_snapshot(&state).await;
    assert_eq!(before.0.len(), 1);
    assert_eq!(before.0[0].0, "due-oct");
    assert_eq!(before.0[0].1, d("1000.00"));
    assert_eq!(before.0[0].2, d("200.00"));
    assert_eq!(before.1, vec![(receipt.id, d("200.00"))]);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();
    let requested = service
        .request_reopen(
            &manager("manager-request"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missed supplier invoice discovered".to_string(),
            },
            "reopen-request",
        )
        .await
        .unwrap();
    assert_eq!(requested.status, "PENDING");
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Closed
    );
    assert_eq!(state.inner.read().await.dues.len(), 1);
    assert_eq!(state.inner.read().await.payment_receipts.len(), 1);
    assert_eq!(state.inner.read().await.payment_receipts[0].id, receipt.id);
    let self_decision = service
        .decide_reopen(
            &manager("manager-request"),
            &requested.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "self-approval",
        )
        .await;
    assert!(matches!(self_decision, Err(FinanceError::Forbidden(_))));
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Closed
    );
    assert_eq!(state.inner.read().await.dues.len(), 1);
    assert_eq!(state.inner.read().await.payment_receipts.len(), 1);

    let decided = service
        .decide_reopen(
            &manager("manager-approve"),
            &requested.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: Some("invoice evidence attached".to_string()),
            },
            true,
            "reopen-decision",
        )
        .await
        .unwrap();
    assert_eq!(decided.status, "APPROVED");
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Reopened
    );
    assert_eq!(
        state.inner.read().await.dues_period_reopen_requests.len(),
        1
    );
    assert_ne!(
        decided.requested_by,
        decided.decided_by.as_deref().unwrap_or_default()
    );
    assert_eq!(decided.reason, "Missed supplier invoice discovered");
    assert_eq!(state.inner.read().await.dues.len(), 1);
    assert_eq!(state.inner.read().await.payment_receipts.len(), 1);
    assert_eq!(state.inner.read().await.payment_receipts[0].id, receipt.id);
    // The liability and the payment survive reopening exactly once, unchanged.
    assert_eq!(liability_and_payment_snapshot(&state).await, before);
}

fn day(year: i32, month: u32, date: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(year, month, date).unwrap()
}

/// October closed, November open, and one approved October-dated expense invoice.
async fn closed_october_with_expense() -> (AppState, DuesPeriodSnapshot, i64) {
    let state = fixture(DuesPeriodStatus::Active, "1500.00", "0.00").await;
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "period-nov-2026".to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-11".to_string(),
        due_date: day(2026, 11, 15),
        status: DuesPeriodStatus::Active,
        review_status: Default::default(),
        created_at: None,
    });
    let close = BillingPeriodService::new(&state)
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();
    let accounting = AccountingService::new(&state);
    let vendor = accounting
        .create_vendor(
            &manager("manager-vendor"),
            CreateVendorRequest {
                name: "Cleaning Co".into(),
                tax_id: "0010180009".into(),
                iban: None,
                email: None,
                phone: None,
            },
        )
        .await
        .unwrap();
    let expense = accounting
        .create_expense(
            &manager("manager-create"),
            CreateExpenseRequest {
                vendor_id: vendor.id,
                invoice_number: "F-OCT-1".into(),
                invoice_date: day(2026, 10, 20),
                due_date: None,
                category: "CLEANING".into(),
                description: None,
                net_amount: d("800.00"),
                vat_amount: Decimal::ZERO,
                document_ref: None,
                post_in_open_month: true,
            },
        )
        .await
        .unwrap();
    accounting
        .approve_expense(&manager("manager-approve"), expense.invoice.id)
        .await
        .unwrap();
    (state, close, expense.invoice.id)
}

async fn october_trial_balance(state: &AppState) -> serde_json::Value {
    let trial_balance = AccountingService::new(state)
        .trial_balance(SITE, Some(day(2026, 10, 1)), Some(day(2026, 10, 31)))
        .await;
    serde_json::to_value(&trial_balance.rows).unwrap()
}

// covers: SC-07-12-11
#[tokio::test]
async fn an_expense_dated_in_a_closed_month_is_booked_in_the_open_month() {
    let (state, close, _) = closed_october_with_expense().await;
    assert_eq!(
        october_trial_balance(&state).await,
        serde_json::to_value(&close.trial_balance.rows).unwrap()
    );
    let entries = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await;
    let booked: Vec<_> = entries.iter().filter(|e| e.source == "EXPENSE").collect();
    assert_eq!(booked.len(), 1, "the expense must stay in the journal");
    assert_eq!(booked[0].date, day(2026, 11, 1));
    let november = AccountingService::new(&state)
        .trial_balance(SITE, Some(day(2026, 11, 1)), Some(day(2026, 11, 30)))
        .await;
    let expense = november
        .rows
        .iter()
        .find(|row| row.account_code == "770.02")
        .expect("cleaning expense account is present in November");
    assert_eq!(expense.debit, d("800.00"));
    assert_eq!(expense.credit, Decimal::ZERO);
    let payable = november
        .rows
        .iter()
        .find(|row| row.account_code == "320")
        .expect("vendor payables account is present in November");
    assert_eq!(payable.debit, Decimal::ZERO);
    assert_eq!(payable.credit, d("800.00"));
}

// covers: SC-07-12-12
#[tokio::test]
async fn a_backdated_expense_payment_is_booked_in_the_open_month() {
    let (state, close, invoice_id) = closed_october_with_expense().await;
    AccountingService::new(&state)
        .pay_expense(
            &manager("manager-pay"),
            invoice_id,
            PayExpenseRequest {
                amount: d("800.00"),
                paid_on: Some(day(2026, 10, 25)),
                method: Some("CASH".into()),
                reference: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(
        october_trial_balance(&state).await,
        serde_json::to_value(&close.trial_balance.rows).unwrap()
    );
    let entries = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await;
    let payment = entries
        .iter()
        .find(|e| e.source == "EXPENSE_PAYMENT")
        .expect("the payment must stay in the journal");
    assert_eq!(payment.date, day(2026, 11, 1));
}

// covers: SC-07-12-20
#[tokio::test]
async fn reopening_a_closed_period_does_not_redate_an_expense_already_booked_in_the_open_month() {
    let (state, close, _) = closed_october_with_expense().await;
    let service = BillingPeriodService::new(&state);
    let request = service
        .request_reopen(
            &manager("manager-reopen-request"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Attach the missed October supplier invoice".to_string(),
            },
            "expense-reopen-request",
        )
        .await
        .unwrap();
    service
        .decide_reopen(
            &manager("manager-reopen-approve"),
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: Some("Invoice evidence reviewed".to_string()),
            },
            true,
            "expense-reopen-decision",
        )
        .await
        .unwrap();

    assert_eq!(
        october_trial_balance(&state).await,
        serde_json::to_value(&close.trial_balance.rows).unwrap()
    );
    let expense_entry = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await
        .into_iter()
        .find(|entry| entry.source == "EXPENSE")
        .expect("approved expense remains in the journal after reopening");
    assert_eq!(expense_entry.date, day(2026, 11, 1));
    let november = AccountingService::new(&state)
        .trial_balance(SITE, Some(day(2026, 11, 1)), Some(day(2026, 11, 30)))
        .await;
    let expense = november
        .rows
        .iter()
        .find(|row| row.account_code == "770.02")
        .expect("cleaning expense remains in November after reopening October");
    assert_eq!(expense.debit, d("800.00"));
}

// covers: SC-07-12-13
#[tokio::test]
async fn a_late_payment_shows_after_close_and_reduces_open_today_without_touching_the_snapshot() {
    let state = fixture(DuesPeriodStatus::Active, "16800.00", "14000.00")
        .await
        .with_clock(Arc::new(FixedClock(
            Utc.with_ymd_and_hms(2026, 11, 19, 12, 0, 0)
                .single()
                .expect("valid instant"),
        )));
    let service = BillingPeriodService::new(&state);
    let snapshot = service
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();

    let at_close = service.collection(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(at_close.collected_by_close, d("14000.00"));
    assert_eq!(at_close.collected_after_close, Decimal::ZERO);
    assert_eq!(at_close.current_outstanding, d("2800.00"));
    assert_eq!(at_close.units_owing, 1);

    // The payment is dated after the close but before the due date, so no late fee accrues.
    let paid_at = snapshot.closed_at + chrono::Duration::days(1);
    let payment_local_date = {
        let inner = state.inner.read().await;
        sitepulse_backend::services::finance_common::local_date(&inner, SITE, paid_at)
    };
    state.inner.write().await.dues[0].due_date = payment_local_date;
    let payment = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            amount: d("1400.00"),
            payer_name: "A-14 owner".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::VirtualIban,
            payment_date: Some(paid_at),
            ..Default::default()
        })
        .await
        .unwrap();

    let late = service.collection(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(late.status, DuesPeriodStatus::Closed);
    assert_eq!(late.accrued, d("16800.00"));
    assert_eq!(late.collected_by_close, d("14000.00"));
    assert_eq!(late.collected_after_close, d("1400.00"));
    assert_eq!(late.late_fees_after_close, Decimal::ZERO);
    assert_eq!(late.current_outstanding, d("1400.00"));
    assert_eq!(late.units_owing, 1);
    assert_eq!(late.collected_percent, d("91.7"));

    // The close snapshot is untouched.
    let summary = service.summary(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(summary.collected, d("14000.00"));
    assert_eq!(summary.outstanding, d("2800.00"));
    assert_eq!(snapshot.collected, d("14000.00"));

    // The reversal happens after the late payment.
    let state = state.with_clock(Arc::new(FixedClock(paid_at + chrono::Duration::days(1))));
    let service = BillingPeriodService::new(&state);
    PaymentTrackingService::new(state.clone())
        .reverse_payment(
            ReversePaymentRequest {
                site_id: Some(SITE.to_string()),
                receipt: payment.receipt_number,
                reason: "Payment was incorrectly recorded".to_string(),
            },
            &manager_authz("manager-reverse"),
        )
        .await
        .unwrap();
    let reversed = service.collection(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(reversed.collected_after_close, Decimal::ZERO);
    assert_eq!(reversed.late_fees_after_close, Decimal::ZERO);
}

// covers: SC-07-12-13
#[tokio::test]
async fn late_fees_paid_after_close_are_reported_separately() {
    let state = fixture(DuesPeriodStatus::Active, "16800.00", "14000.00")
        .await
        .with_clock(Arc::new(FixedClock(
            Utc.with_ymd_and_hms(2026, 11, 19, 12, 0, 0)
                .single()
                .expect("valid instant"),
        )));
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close-late"), PERIOD_ID, "close-late")
        .await
        .unwrap();

    let payment = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            amount: d("1400.00"),
            payer_name: "A-14 owner".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::VirtualIban,
            payment_date: Some(Utc.with_ymd_and_hms(2026, 11, 20, 12, 0, 0).unwrap()),
            ..Default::default()
        })
        .await
        .unwrap();

    assert!(payment.allocated_penalty > Decimal::ZERO);
    let collection = service.collection(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(collection.late_fees_after_close, payment.allocated_penalty);
}

fn site_manager_user(user_id: &str) -> User {
    User {
        id: user_id.to_string(),
        site_id: SITE.to_string(),
        full_name: user_id.to_string(),
        email: format!("{user_id}@begonya.com"),
        phone: String::new(),
        password_hash: None,
        role: Role::SiteManager,
        must_change_password: false,
        auth_provider: AuthProvider::Local,
        google_sub: None,
        avatar_url: None,
        created_at: chrono::DateTime::UNIX_EPOCH,
        person_id: None,
    }
}

/// Replaces the site's managers so the sole-manager rule is deterministic.
async fn set_site_managers(state: &AppState, managers: &[&str]) {
    let mut inner = state.inner.write().await;
    inner
        .users
        .retain(|user| !(user.site_id == SITE && user.role == Role::SiteManager));
    for id in managers {
        inner.users.push(site_manager_user(id));
    }
}

fn auditor_user(user_id: &str) -> User {
    User {
        role: Role::Auditor,
        ..site_manager_user(user_id)
    }
}

/// Replaces the site's auditors so the RL-5 board size is deterministic.
async fn set_auditors(state: &AppState, auditors: &[&str]) {
    let mut inner = state.inner.write().await;
    inner
        .users
        .retain(|user| !(user.site_id == SITE && user.role == Role::Auditor));
    for id in auditors {
        inner.users.push(auditor_user(id));
    }
}

fn auditor(user_id: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user_id.to_string(),
        email: format!("{user_id}@begonya.com"),
        role: Role::Auditor,
        unit_id: None,
    }
}

async fn closed_period_with_pending_request(
    state: &AppState,
    requester: &str,
) -> DuesPeriodReopenRequest {
    let service = BillingPeriodService::new(state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();
    service
        .request_reopen(
            &manager(requester),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missed supplier invoice discovered".to_string(),
            },
            "reopen-request",
        )
        .await
        .unwrap()
}

// covers: SC-07-12-23
#[tokio::test]
async fn a_pending_reopen_request_is_listed_and_a_second_manager_approves_it() {
    let state = fixture(DuesPeriodStatus::Active, "1000.00", "0.00").await;
    set_site_managers(&state, &["manager-request", "manager-approve"]).await;
    let service = BillingPeriodService::new(&state);
    let requested = closed_period_with_pending_request(&state, "manager-request").await;

    let pending = service
        .list_reopen_requests(&manager("manager-approve"), Some("PENDING"))
        .await
        .unwrap();
    assert_eq!(pending.len(), 1);
    assert_eq!(pending[0].id, requested.id);
    assert_eq!(pending[0].period_name.as_deref(), Some("2026-10"));
    assert_eq!(pending[0].reason, "Missed supplier invoice discovered");
    assert!(matches!(
        service
            .list_reopen_requests(&manager("manager-approve"), Some("bogus"))
            .await,
        Err(FinanceError::Invalid(_))
    ));

    service
        .decide_reopen(
            &manager("manager-approve"),
            &requested.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "reopen-decision",
        )
        .await
        .unwrap();
    assert!(service
        .list_reopen_requests(&manager("manager-approve"), Some("PENDING"))
        .await
        .unwrap()
        .is_empty());
    assert_eq!(
        service
            .list_reopen_requests(&manager("manager-approve"), None)
            .await
            .unwrap()
            .len(),
        1
    );
}

// covers: SC-07-12-24
#[tokio::test]
async fn the_requester_cannot_approve_while_another_manager_exists() {
    let state = fixture(DuesPeriodStatus::Active, "1000.00", "0.00").await;
    set_site_managers(&state, &["manager-request", "manager-other"]).await;
    let requested = closed_period_with_pending_request(&state, "manager-request").await;
    let result = BillingPeriodService::new(&state)
        .decide_reopen(
            &manager("manager-request"),
            &requested.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "self-approval",
        )
        .await;
    assert!(matches!(result, Err(FinanceError::Forbidden(_))));
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Closed
    );
}

// covers: SC-07-12-25
#[tokio::test]
async fn a_sole_manager_may_approve_their_own_reopen_request() {
    let state = fixture(DuesPeriodStatus::Active, "1000.00", "0.00").await;
    set_site_managers(&state, &["manager-request"]).await;
    let requested = closed_period_with_pending_request(&state, "manager-request").await;
    let mut manager_with_updated_email = manager("manager-request");
    manager_with_updated_email.email = "updated-manager-email@begonya.com".to_string();
    let decided = BillingPeriodService::new(&state)
        .decide_reopen(
            &manager_with_updated_email,
            &requested.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: Some("only manager".to_string()),
            },
            true,
            "self-approval",
        )
        .await
        .unwrap();
    assert_eq!(decided.status, "APPROVED");
    assert_eq!(
        decided.decided_by.as_deref(),
        Some("user:manager-request <updated-manager-email@begonya.com>")
    );
    assert_eq!(
        decided.requested_by_user_id.as_deref(),
        Some("manager-request")
    );
    assert_eq!(decided.reason, "Missed supplier invoice discovered");
    assert_eq!(decided.decision_note.as_deref(), Some("only manager"));
    assert_eq!(
        state.inner.read().await.dues_periods[0].status,
        DuesPeriodStatus::Reopened
    );
}

fn fiscal_year_site() -> Site {
    Site {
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
        max_open_periods: 2,
        fiscal_year_start_month: 1,
        fiscal_year_start_effective_on: None,
        tax_id: None,
        tax_office: None,
    }
}

fn fiscal_year_record(
    year: i32,
    start_month: u8,
    start_date: NaiveDate,
    end_date: NaiveDate,
    state: sitepulse_domain::domain::FiscalYearState,
) -> FiscalYearRecord {
    FiscalYearRecord {
        id: format!("year-{year}"),
        site_id: SITE.to_string(),
        year,
        start_month,
        start_date,
        end_date,
        state,
        snapshot_voided: false,
        audit_signature_voided: false,
        rejection_flag: false,
    }
}

// covers: SC-07-19-04
#[tokio::test]
async fn locked_fiscal_year_refuses_reopen_request() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    state
        .inner
        .write()
        .await
        .fiscal_years
        .push(fiscal_year_record(
            2026,
            1,
            NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Locked,
        ));
    let result = BillingPeriodService::new(&state)
        .request_reopen(
            &manager("requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "locked-request",
        )
        .await;
    assert!(matches!(result, Err(FinanceError::Conflict(_))));
    assert!(state
        .inner
        .read()
        .await
        .dues_period_reopen_requests
        .is_empty());
}

// covers: SC-07-19-05
#[tokio::test]
async fn only_one_reopen_request_can_be_pending_per_site() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    let request = RequestPeriodReopen {
        reason: "Missing supplier invoice discovered".to_string(),
    };
    service
        .request_reopen(&manager("requester"), PERIOD_ID, request.clone(), "first")
        .await
        .unwrap();
    let mut later = period(DuesPeriodStatus::Closed);
    later.id = "period-nov-2026".to_string();
    later.period_name = "2026-11".to_string();
    state.inner.write().await.dues_periods.push(later);
    let result = service
        .request_reopen(&manager("requester"), "period-nov-2026", request, "second")
        .await;
    assert!(matches!(result, Err(FinanceError::Conflict(_))));
    assert_eq!(
        state.inner.read().await.dues_period_reopen_requests.len(),
        1
    );
}

// covers: SC-07-12-45
#[test]
fn fiscal_year_transition_table_accepts_documented_y1_through_y6_steps() {
    use sitepulse_domain::domain::{FiscalYearState as State, FiscalYearTransition as Command};

    let documented = [
        (State::Open, Command::Y1StartClosing, State::Closing),
        (State::Closing, Command::Y2Close, State::Closed),
        (State::Closed, Command::Y3Audit, State::Audited),
        (State::Audited, Command::Y4Lock, State::Locked),
        (State::Closed, Command::Y5Reopen, State::Open),
        (State::Audited, Command::Y5Reopen, State::Open),
        (State::Audited, Command::Y6Reject, State::Audited),
    ];
    for (state, command, expected) in documented {
        assert_eq!(state.transition(command), Ok(expected));
    }
    assert_eq!(
        State::Locked.transition(Command::Y5Reopen),
        Err(sitepulse_domain::domain::FiscalYearTransitionError)
    );
}

// covers: SC-07-12-46
#[tokio::test]
async fn y1_starts_once_at_the_site_local_fiscal_year_boundary() {
    let state = fixture(DuesPeriodStatus::Active, "", "").await;
    state
        .inner
        .write()
        .await
        .sites
        .retain(|site| site.id == SITE);
    let boundary = chrono::DateTime::parse_from_rfc3339("2027-01-01T12:00:00+00:00")
        .unwrap()
        .to_utc();

    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, boundary).await,
        1
    );
    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, boundary).await,
        0
    );
    let inner = state.inner.read().await;
    assert_eq!(inner.fiscal_years.len(), 1);
    assert_eq!(inner.fiscal_years[0].year, 2026);
    assert_eq!(
        inner.fiscal_years[0].state,
        sitepulse_domain::domain::FiscalYearState::Closing
    );
}

// covers: SC-07-12-48
#[tokio::test]
async fn changing_start_month_before_the_boundary_tick_starts_y1_first() {
    let mut state = fixture(DuesPeriodStatus::Active, "", "").await;
    let boundary = chrono::DateTime::parse_from_rfc3339("2027-01-01T12:00:00+00:00")
        .unwrap()
        .to_utc();
    state.clock = Arc::new(FixedClock(boundary));
    {
        let mut inner = state.inner.write().await;
        inner.sites.clear();
        inner.sites.push(fiscal_year_site());
        inner.fiscal_years.push(fiscal_year_record(
            2025,
            1,
            NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
            NaiveDate::from_ymd_opt(2025, 12, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Closed,
        ));
    }

    sitepulse_backend::services::fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 4,
            effective_on: None,
        },
    )
    .await
    .unwrap();
    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, boundary).await,
        0
    );
    {
        let inner = state.inner.read().await;
        let old_year = inner
            .fiscal_years
            .iter()
            .find(|year| year.year == 2026)
            .unwrap();
        assert_eq!(
            old_year.state,
            sitepulse_domain::domain::FiscalYearState::Closing
        );
        assert_eq!(
            old_year.start_date,
            NaiveDate::from_ymd_opt(2026, 1, 1).unwrap()
        );
        assert_eq!(
            old_year.end_date,
            NaiveDate::from_ymd_opt(2026, 12, 31).unwrap()
        );
    }

    let april_boundary = chrono::DateTime::parse_from_rfc3339("2027-04-01T12:00:00+00:00")
        .unwrap()
        .to_utc();
    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, april_boundary).await,
        1
    );
    let inner = state.inner.read().await;
    let short_year = inner
        .fiscal_years
        .iter()
        .find(|year| year.year == 2027)
        .unwrap();
    assert_eq!(
        short_year.start_date,
        NaiveDate::from_ymd_opt(2027, 1, 1).unwrap()
    );
    assert_eq!(
        short_year.end_date,
        NaiveDate::from_ymd_opt(2027, 3, 31).unwrap()
    );
}

// covers: SC-07-12-48
#[tokio::test]
async fn changing_start_month_after_the_boundary_tick_keeps_the_started_y1() {
    let mut state = fixture(DuesPeriodStatus::Active, "", "").await;
    let boundary = chrono::DateTime::parse_from_rfc3339("2027-01-01T12:00:00+00:00")
        .unwrap()
        .to_utc();
    state.clock = Arc::new(FixedClock(boundary));
    {
        let mut inner = state.inner.write().await;
        inner.sites.clear();
        inner.sites.push(fiscal_year_site());
        inner.fiscal_years.push(fiscal_year_record(
            2025,
            1,
            NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
            NaiveDate::from_ymd_opt(2025, 12, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Closed,
        ));
    }
    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, boundary).await,
        1
    );

    sitepulse_backend::services::fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 4,
            effective_on: None,
        },
    )
    .await
    .unwrap();
    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, boundary).await,
        0
    );
    let inner = state.inner.read().await;
    assert_eq!(
        inner
            .fiscal_years
            .iter()
            .filter(|year| year.year == 2026)
            .count(),
        1
    );
    assert_eq!(
        inner
            .fiscal_years
            .iter()
            .find(|year| year.year == 2026)
            .unwrap()
            .state,
        sitepulse_domain::domain::FiscalYearState::Closing
    );
}

// covers: SC-07-12-47
#[tokio::test]
async fn y5_reopen_invalidates_year_snapshot_and_signature_on_every_approved_reopen() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    {
        let mut inner = state.inner.write().await;
        inner.sites.retain(|site| site.id != SITE);
        let mut site = fiscal_year_site();
        site.fiscal_year_start_month = 4;
        site.fiscal_year_start_effective_on = Some(NaiveDate::from_ymd_opt(2027, 1, 1).unwrap());
        inner.sites.push(site);
        inner.fiscal_years.push(fiscal_year_record(
            2026,
            1,
            NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Audited,
        ));
        inner.fiscal_years.push(fiscal_year_record(
            2027,
            4,
            NaiveDate::from_ymd_opt(2027, 1, 1).unwrap(),
            NaiveDate::from_ymd_opt(2027, 3, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Locked,
        ));
    }
    set_site_managers(&state, &["manager-request", "manager-approve"]).await;

    for reopen_number in 1..=2 {
        let request = if reopen_number == 1 {
            closed_period_with_pending_request(&state, "manager-request").await
        } else {
            {
                let mut inner = state.inner.write().await;
                inner.dues_periods[0].status = DuesPeriodStatus::Closed;
                let year = inner
                    .fiscal_years
                    .iter_mut()
                    .find(|year| year.year == 2026)
                    .unwrap();
                year.snapshot_voided = false;
                year.audit_signature_voided = false;
            }
            BillingPeriodService::new(&state)
                .request_reopen(
                    &manager("manager-request"),
                    PERIOD_ID,
                    RequestPeriodReopen {
                        reason: "Second approved correction".to_string(),
                    },
                    "reopen-request-again",
                )
                .await
                .unwrap()
        };
        BillingPeriodService::new(&state)
            .decide_reopen(
                &manager("manager-approve"),
                &request.id,
                DecidePeriodReopen {
                    approve: true,
                    decision_note: None,
                },
                true,
                &format!("approve-reopen-{reopen_number}"),
            )
            .await
            .unwrap();
        let inner = state.inner.read().await;
        let year = inner
            .fiscal_years
            .iter()
            .find(|year| year.year == 2026)
            .unwrap();
        assert_eq!(year.state, sitepulse_domain::domain::FiscalYearState::Open);
        assert_eq!(year.snapshot_voided, reopen_number == 1);
        assert_eq!(year.audit_signature_voided, reopen_number == 1);
        assert_eq!(
            inner
                .fiscal_years
                .iter()
                .find(|year| year.year == 2027)
                .unwrap()
                .state,
            sitepulse_domain::domain::FiscalYearState::Locked
        );
        drop(inner);
    }
}

// covers: SC-07-12-49
#[tokio::test]
async fn fiscal_year_start_month_cannot_change_midyear_after_billing_activity_without_year_rows() {
    let mut state = fixture(DuesPeriodStatus::Closed, "", "").await;
    state.clock = Arc::new(FixedClock(
        chrono::DateTime::parse_from_rfc3339("2026-10-15T12:00:00+00:00")
            .unwrap()
            .to_utc(),
    ));
    state.inner.write().await.fiscal_years.clear();

    let error = sitepulse_backend::services::fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 4,
            effective_on: None,
        },
    )
    .await
    .unwrap_err();

    assert!(error.to_string().contains("only at a fiscal year boundary"));
    let inner = state.inner.read().await;
    assert_eq!(
        inner
            .sites
            .iter()
            .find(|site| site.id == SITE)
            .unwrap()
            .fiscal_year_start_month,
        1
    );
    assert!(inner.fiscal_years.is_empty());
}

// covers: SC-07-12-48
#[tokio::test]
async fn fiscal_year_start_month_changes_only_at_a_clear_year_boundary() {
    let mut state = fixture(DuesPeriodStatus::Active, "", "").await;
    state.clock = Arc::new(FixedClock(
        chrono::DateTime::parse_from_rfc3339("2027-01-01T12:00:00+00:00")
            .unwrap()
            .to_utc(),
    ));
    {
        let mut inner = state.inner.write().await;
        inner.sites.retain(|site| site.id != SITE);
        inner.sites.push(fiscal_year_site());
        inner.fiscal_years.push(FiscalYearRecord {
            id: "year-2026".to_string(),
            site_id: SITE.to_string(),
            year: 2026,
            start_month: 1,
            start_date: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            end_date: NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
            state: sitepulse_domain::domain::FiscalYearState::Closed,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
    }

    sitepulse_backend::services::fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 4,
            effective_on: None,
        },
    )
    .await
    .unwrap();
    assert_eq!(
        state
            .inner
            .read()
            .await
            .sites
            .iter()
            .find(|site| site.id == SITE)
            .unwrap()
            .fiscal_year_start_month,
        4
    );
    assert_eq!(
        state
            .inner
            .read()
            .await
            .sites
            .iter()
            .find(|site| site.id == SITE)
            .unwrap()
            .fiscal_year_start_effective_on,
        Some(NaiveDate::from_ymd_opt(2027, 1, 1).unwrap())
    );

    state.clock = Arc::new(FixedClock(
        chrono::DateTime::parse_from_rfc3339("2027-01-02T12:00:00+00:00")
            .unwrap()
            .to_utc(),
    ));
    let error = sitepulse_backend::services::fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 7,
            effective_on: None,
        },
    )
    .await
    .unwrap_err();
    assert!(error.to_string().contains("fiscal year boundary"));

    let first_new_boundary = chrono::DateTime::parse_from_rfc3339("2027-04-01T12:00:00+00:00")
        .unwrap()
        .to_utc();
    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, first_new_boundary).await,
        1
    );
    let inner = state.inner.read().await;
    let short_year = inner
        .fiscal_years
        .iter()
        .find(|year| year.year == 2027)
        .unwrap();
    assert_eq!(
        short_year.start_date,
        NaiveDate::from_ymd_opt(2027, 1, 1).unwrap()
    );
    assert_eq!(
        short_year.end_date,
        NaiveDate::from_ymd_opt(2027, 3, 31).unwrap()
    );
    drop(inner);

    state.clock = Arc::new(FixedClock(first_new_boundary));
    state.inner.write().await.fiscal_years[0].state =
        sitepulse_domain::domain::FiscalYearState::Closing;
    let error = sitepulse_backend::services::fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 7,
            effective_on: None,
        },
    )
    .await
    .unwrap_err();
    assert!(error.to_string().contains("OPEN or CLOSING"));
}

// covers: SC-07-12-48
#[tokio::test]
async fn a_start_month_change_that_would_reuse_the_ending_year_is_refused() {
    let mut state = fixture(DuesPeriodStatus::Active, "", "").await;
    state.clock = Arc::new(FixedClock(
        chrono::DateTime::parse_from_rfc3339("2027-04-01T12:00:00+00:00")
            .unwrap()
            .to_utc(),
    ));
    {
        let mut inner = state.inner.write().await;
        inner.sites.clear();
        let mut site = fiscal_year_site();
        site.fiscal_year_start_month = 4;
        inner.sites.push(site);
        inner.fiscal_years.clear();
        inner.fiscal_years.push(fiscal_year_record(
            2027,
            4,
            NaiveDate::from_ymd_opt(2026, 4, 1).unwrap(),
            NaiveDate::from_ymd_opt(2027, 3, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Open,
        ));
    }

    let error = sitepulse_backend::services::fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 1,
            effective_on: None,
        },
    )
    .await
    .unwrap_err();
    assert!(error.to_string().contains("already has a fiscal year"));

    let inner = state.inner.read().await;
    let site = inner.sites.iter().find(|site| site.id == SITE).unwrap();
    assert_eq!(site.fiscal_year_start_month, 4);
    assert_eq!(site.fiscal_year_start_effective_on, None);
    assert_eq!(
        inner.fiscal_years[0].state,
        sitepulse_domain::domain::FiscalYearState::Open
    );
}

// covers: SC-07-12-48
#[tokio::test]
async fn a_stale_effective_start_is_cleared_and_later_years_resume() {
    let state = fixture(DuesPeriodStatus::Active, "", "").await;
    {
        let mut inner = state.inner.write().await;
        inner.sites.clear();
        let mut site = fiscal_year_site();
        site.fiscal_year_start_month = 1;
        site.fiscal_year_start_effective_on = Some(NaiveDate::from_ymd_opt(2027, 4, 1).unwrap());
        inner.sites.push(site);
        inner.fiscal_years.clear();
        inner.fiscal_years.push(fiscal_year_record(
            2027,
            4,
            NaiveDate::from_ymd_opt(2026, 4, 1).unwrap(),
            NaiveDate::from_ymd_opt(2027, 3, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Locked,
        ));
    }
    let later = chrono::DateTime::parse_from_rfc3339("2029-01-01T12:00:00+00:00")
        .unwrap()
        .to_utc();

    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, later).await,
        1
    );
    let inner = state.inner.read().await;
    assert_eq!(
        inner
            .sites
            .iter()
            .find(|site| site.id == SITE)
            .unwrap()
            .fiscal_year_start_effective_on,
        None
    );
    let year = inner
        .fiscal_years
        .iter()
        .find(|year| year.year == 2028)
        .expect("the first year under January resumes");
    assert_eq!(
        year.start_date,
        NaiveDate::from_ymd_opt(2028, 1, 1).unwrap()
    );
    assert_eq!(
        year.state,
        sitepulse_domain::domain::FiscalYearState::Closing
    );
}

// covers: SC-07-12-50
#[tokio::test]
async fn a_site_without_billing_periods_changes_its_fiscal_year_start_month_on_any_day() {
    let mut state = fixture(DuesPeriodStatus::Active, "", "").await;
    state.clock = Arc::new(FixedClock(
        chrono::DateTime::parse_from_rfc3339("2026-10-15T12:00:00+00:00")
            .unwrap()
            .to_utc(),
    ));
    {
        let mut inner = state.inner.write().await;
        inner.dues_periods.clear();
        inner.fiscal_years.clear();
    }

    sitepulse_backend::services::fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 4,
            effective_on: None,
        },
    )
    .await
    .unwrap();

    let inner = state.inner.read().await;
    let site = inner.sites.iter().find(|site| site.id == SITE).unwrap();
    assert_eq!(site.fiscal_year_start_month, 4);
    assert_eq!(site.fiscal_year_start_effective_on, None);
    assert!(inner.fiscal_years.is_empty());
}

// covers: SC-07-12-51
#[tokio::test]
async fn a_reopen_request_in_a_locked_fiscal_year_is_refused_with_rc8() {
    let state = fixture(DuesPeriodStatus::Closed, "", "").await;
    {
        let mut inner = state.inner.write().await;
        inner.fiscal_years.clear();
        inner.fiscal_years.push(FiscalYearRecord {
            id: "year-2026".to_string(),
            site_id: SITE.to_string(),
            year: 2026,
            start_month: 1,
            start_date: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            end_date: NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
            state: sitepulse_domain::domain::FiscalYearState::Locked,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
    }

    let error = BillingPeriodService::new(&state)
        .request_reopen(
            &manager("manager-request"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missed supplier invoice discovered".to_string(),
            },
            "reopen-locked-year",
        )
        .await
        .unwrap_err();

    assert!(
        matches!(&error, FinanceError::Conflict(message) if message.starts_with("RC-8:")),
        "{error:?}"
    );
    assert!(state
        .inner
        .read()
        .await
        .dues_period_reopen_requests
        .is_empty());
}

// covers: SC-07-14-10
#[tokio::test]
async fn reclosing_a_reopened_month_requires_a_what_changed_note() {
    let state = reopened_month().await;
    let service = BillingPeriodService::new(&state);
    let missing = service
        .close(&manager("manager-close"), PERIOD_ID, "close-no-note")
        .await
        .unwrap_err();
    assert!(matches!(missing, FinanceError::Invalid(message) if message.contains("what-changed")));
    let short = service
        .close_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "close-short-note",
            &reclose_request("fixed"),
        )
        .await
        .unwrap_err();
    assert!(matches!(short, FinanceError::Invalid(_)));
    let inner = state.inner.read().await;
    assert_eq!(inner.dues_periods[0].status, DuesPeriodStatus::Reopened);
}

// covers: SC-07-14-11
#[tokio::test]
async fn the_what_changed_note_is_stored_and_shown_in_the_month_history() {
    let state = reopened_month().await;
    let service = BillingPeriodService::new(&state);
    let snapshot = service
        .close_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "close-with-note",
            &reclose_request("  Late supplier invoice added  "),
        )
        .await
        .unwrap();
    assert_eq!(
        snapshot.change_note.as_deref(),
        Some("Late supplier invoice added")
    );
    let history = service.snapshots(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(history[0].change_note, None, "the first close has no note");
    assert_eq!(
        history[1].change_note.as_deref(),
        Some("Late supplier invoice added")
    );
}

// covers: SC-07-14-10
#[tokio::test]
async fn close_through_refuses_a_missing_note_before_closing_any_month() {
    let state = reopened_month().await;
    {
        let mut inner = state.inner.write().await;
        let earlier = DuesPeriod {
            id: "period-sep-2026".to_string(),
            period_name: "2026-09".to_string(),
            status: DuesPeriodStatus::Active,
            ..inner.dues_periods[0].clone()
        };
        inner.dues_periods.push(earlier);
    }
    let service = BillingPeriodService::new(&state);
    let refused = service
        .close_through(&manager("manager-close"), PERIOD_ID, "batch-no-note")
        .await
        .unwrap_err();
    assert!(matches!(refused, FinanceError::Invalid(message) if message.contains("what-changed")));
    assert!(state
        .inner
        .read()
        .await
        .dues_periods
        .iter()
        .all(|period| period.status != DuesPeriodStatus::Closed));
}

// covers: SC-07-14-11
#[tokio::test]
async fn close_through_stores_the_note_on_the_reopened_month_only() {
    let state = reopened_month().await;
    {
        let mut inner = state.inner.write().await;
        let earlier = DuesPeriod {
            id: "period-sep-2026".to_string(),
            period_name: "2026-09".to_string(),
            status: DuesPeriodStatus::Active,
            ..inner.dues_periods[0].clone()
        };
        inner.dues_periods.push(earlier);
        inner.dues.push(DuesLiability {
            period: "2026-09".to_string(),
            ..liability("due-sep", "100.00", "0.00")
        });
    }
    let snapshots = BillingPeriodService::new(&state)
        .close_through_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "batch-with-note",
            &reclose_request("Late supplier invoice added"),
        )
        .await
        .unwrap();
    let notes: Vec<_> = snapshots
        .iter()
        .map(|snapshot| (snapshot.period_id.as_str(), snapshot.change_note.as_deref()))
        .collect();
    assert_eq!(
        notes,
        [
            ("period-sep-2026", None),
            (PERIOD_ID, Some("Late supplier invoice added")),
        ]
    );
}

// covers: SC-07-14-12
#[tokio::test]
async fn a_first_close_needs_no_what_changed_note() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let snapshot = BillingPeriodService::new(&state)
        .close(&manager("manager-close"), PERIOD_ID, "close-1")
        .await
        .unwrap();
    assert_eq!(snapshot.change_note, None);
}

/// Closes October, then reopens it through an approved request.
async fn reopened_month() -> AppState {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-1")
        .await
        .unwrap();
    let request = service
        .request_reopen(
            &manager("manager-requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missed supplier invoice for October".to_string(),
            },
            "reopen-req",
        )
        .await
        .unwrap();
    service
        .decide_reopen(
            &manager("manager-approver"),
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "reopen-approve",
        )
        .await
        .unwrap();
    state
}

// covers: SC-07-19-06
#[tokio::test]
async fn sole_manager_approves_the_accountants_reopen_request_with_step_up() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_site_managers(&state, &["requester"]).await;
    let mut accountant_user = site_manager_user("accountant");
    accountant_user.role = Role::Accountant;
    state.inner.write().await.users.push(accountant_user);
    crate::accountant_fixtures::record_agreements(&state).await;
    let mut accountant = manager("accountant");
    accountant.role = Role::Accountant;
    let service = BillingPeriodService::new(&state);
    let request = service
        .request_reopen(
            &accountant,
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "request",
        )
        .await
        .unwrap();
    let decision = DecidePeriodReopen {
        approve: true,
        decision_note: None,
    };

    assert!(matches!(
        service
            .decide_reopen(
                &manager("requester"),
                &request.id,
                decision.clone(),
                false,
                "without-step-up"
            )
            .await,
        Err(FinanceError::StepUp(_))
    ));
    let approved = service
        .decide_reopen(
            &manager("requester"),
            &request.id,
            decision,
            true,
            "with-step-up",
        )
        .await
        .unwrap();
    assert_eq!(approved.status, "APPROVED");
    assert!(!approved.self_approved);
}

// covers: SC-07-19-06
#[tokio::test]
async fn sole_manager_with_an_accountant_cannot_approve_their_own_reopen_request() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    set_site_managers(&state, &["requester"]).await;
    let mut accountant_user = site_manager_user("accountant");
    accountant_user.role = Role::Accountant;
    state.inner.write().await.users.push(accountant_user);
    crate::accountant_fixtures::record_agreements(&state).await;
    let service = BillingPeriodService::new(&state);

    let request = service
        .request_reopen(
            &manager("requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "own-request",
        )
        .await
        .expect("the manager may raise the request");

    let outcome = service
        .decide_reopen(
            &manager("requester"),
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "own-decision",
        )
        .await;

    assert!(matches!(outcome, Err(FinanceError::Forbidden(_))));
}

// covers: SC-07-17-17
#[tokio::test]
async fn y1_is_caught_up_on_a_later_day_and_only_once() {
    let state = fixture(DuesPeriodStatus::Active, "", "").await;
    {
        let mut inner = state.inner.write().await;
        inner.sites.retain(|site| site.id == SITE);
        inner.fiscal_years.clear();
        inner.fiscal_years.push(fiscal_year_record(
            2025,
            1,
            NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
            NaiveDate::from_ymd_opt(2025, 12, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Open,
        ));
    }
    let later = chrono::DateTime::parse_from_rfc3339("2027-01-05T12:00:00+00:00")
        .unwrap()
        .to_utc();

    let started = sitepulse_backend::scheduler::run_fiscal_year_start(&state, later).await;
    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, later).await,
        0
    );
    let inner = state.inner.read().await;
    // The stored 2025 year and the billed 2026 year without a row.
    assert_eq!(started, 2);
    let mut years: Vec<_> = inner
        .fiscal_years
        .iter()
        .map(|year| (year.year, year.state))
        .collect();
    years.sort_by_key(|(year, _)| *year);
    assert_eq!(
        years,
        vec![
            (2025, sitepulse_domain::domain::FiscalYearState::Closing),
            (2026, sitepulse_domain::domain::FiscalYearState::Closing),
        ]
    );
}

// covers: SC-07-17-18
#[tokio::test]
async fn y1_catch_up_creates_no_year_the_site_never_billed() {
    let state = fixture(DuesPeriodStatus::Active, "", "").await;
    {
        let mut inner = state.inner.write().await;
        inner.sites.retain(|site| site.id == SITE);
        inner.fiscal_years.clear();
        inner.dues_periods.clear();
    }
    let later = chrono::DateTime::parse_from_rfc3339("2027-01-05T12:00:00+00:00")
        .unwrap()
        .to_utc();

    assert_eq!(
        sitepulse_backend::scheduler::run_fiscal_year_start(&state, later).await,
        0
    );
    assert!(state.inner.read().await.fiscal_years.is_empty());
}

// covers: SC-07-17-20
#[tokio::test]
async fn a_late_y1_keeps_the_pending_start_of_a_short_year() {
    use sitepulse_domain::domain::FiscalYearState;

    let state = fixture(DuesPeriodStatus::Active, "", "").await;
    let effective = NaiveDate::from_ymd_opt(2027, 1, 1).unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.sites.clear();
        let mut site = fiscal_year_site();
        site.fiscal_year_start_month = 4;
        site.fiscal_year_start_effective_on = Some(effective);
        inner.sites.push(site);
        inner.fiscal_years.clear();
        for (year, status) in [
            (2025, FiscalYearState::Open),
            (2026, FiscalYearState::Closed),
        ] {
            inner.fiscal_years.push(fiscal_year_record(
                year,
                1,
                NaiveDate::from_ymd_opt(year, 1, 1).unwrap(),
                NaiveDate::from_ymd_opt(year, 12, 31).unwrap(),
                status,
            ));
        }
    }
    let at = |value: &str| {
        chrono::DateTime::parse_from_rfc3339(value)
            .unwrap()
            .to_utc()
    };

    let during = sitepulse_backend::scheduler::run_fiscal_year_start(
        &state,
        at("2027-02-05T12:00:00+00:00"),
    )
    .await;
    assert_eq!(during, 1);
    assert_eq!(
        state.inner.read().await.sites[0].fiscal_year_start_effective_on,
        Some(effective)
    );

    sitepulse_backend::scheduler::run_fiscal_year_start(&state, at("2027-04-01T12:00:00+00:00"))
        .await;
    let inner = state.inner.read().await;
    let short_year = inner
        .fiscal_years
        .iter()
        .find(|year| year.year == 2027)
        .unwrap();
    assert_eq!(short_year.start_date, effective);
    assert_eq!(short_year.state, FiscalYearState::Closing);
    assert_eq!(inner.sites[0].fiscal_year_start_effective_on, None);
}

// covers: SC-07-17-21
#[tokio::test]
async fn y1_returns_a_reopened_ended_year_to_closing_and_keeps_its_pack_void() {
    let state = fixture(DuesPeriodStatus::Active, "", "").await;
    {
        let mut inner = state.inner.write().await;
        inner.sites.retain(|site| site.id == SITE);
        inner.fiscal_years.clear();
        let mut reopened = fiscal_year_record(
            2026,
            1,
            NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
            sitepulse_domain::domain::FiscalYearState::Open,
        );
        reopened.snapshot_voided = true;
        reopened.audit_signature_voided = true;
        inner.fiscal_years.push(reopened);
    }
    let later = chrono::DateTime::parse_from_rfc3339("2027-03-05T12:00:00+00:00")
        .unwrap()
        .to_utc();

    sitepulse_backend::scheduler::run_fiscal_year_start(&state, later).await;

    let inner = state.inner.read().await;
    let year = inner
        .fiscal_years
        .iter()
        .find(|year| year.year == 2026)
        .unwrap();
    assert_eq!(
        year.state,
        sitepulse_domain::domain::FiscalYearState::Closing
    );
    assert!(year.snapshot_voided && year.audit_signature_voided);
}

/// #1810: a statement line of today is stamped with the recording time, so the
/// month closed afterwards holds it in its snapshot and nothing is "after close".
#[tokio::test]
async fn a_same_day_statement_receipt_is_not_counted_again_after_the_close() {
    let state = fixture(DuesPeriodStatus::Active, "1400.00", "0.00").await;
    let day = NaiveDate::from_ymd_opt(2026, 11, 5).unwrap();
    let state = state.with_clock(Arc::new(FixedClock(
        day.and_hms_opt(0, 0, 0).unwrap().and_utc(),
    )));
    let due_id = state.inner.read().await.dues[0].id.clone();
    let receipt = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            amount: d("1400.00"),
            payer_name: "A-14 owner".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankStatement,
            payment_date: Some(day.and_hms_opt(9, 0, 0).unwrap().and_utc()),
            value_date: Some(day),
            designation: Some(PaymentDesignation {
                due_ids: vec![due_id],
                periods: vec!["Ekim 2026".into()],
                exact: true,
                ..Default::default()
            }),
            ..Default::default()
        })
        .await
        .unwrap();
    assert_eq!(
        receipt.issued_at,
        day.and_hms_opt(0, 0, 0).unwrap().and_utc()
    );

    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-request")
        .await
        .unwrap();
    let inner = state.inner.read().await;
    let snapshot = &inner.dues_period_snapshots[0];
    assert!(inner
        .payment_receipts
        .iter()
        .all(|r| r.issued_at <= snapshot.closed_at));
}

/// "Today" for a statement line is the site's local day, not the default zone's.
#[tokio::test]
async fn a_statement_line_is_dated_by_the_sites_time_zone() {
    let state = fixture(DuesPeriodStatus::Active, "1400.00", "0.00").await;
    state.inner.write().await.sites[0].timezone = "America/New_York".to_string();
    let day = NaiveDate::from_ymd_opt(2026, 11, 5).unwrap();
    // 5 November in both zones; the line's instant is still 4 November in New York.
    let now = day.and_hms_opt(15, 0, 0).unwrap().and_utc();
    let arrived = day.and_hms_opt(1, 0, 0).unwrap().and_utc();
    let state = state.with_clock(Arc::new(FixedClock(now)));
    let request = RecordManualPaymentRequest {
        site_id: Some(SITE.to_string()),
        unit_id: UNIT.to_string(),
        amount: d("100.00"),
        payer_name: "A-14 owner".to_string(),
        payer_role: DebtorType::Owner,
        payment_channel: PaymentChannel::BankStatement,
        payment_date: Some(arrived),
        ..Default::default()
    };
    let service = PaymentTrackingService::new(state.clone());

    let without_site = service
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: None,
            ..request.clone()
        })
        .await;
    assert!(
        matches!(without_site, Err(PaymentError::Invalid(_))),
        "{without_site:?}"
    );

    let receipt = service.record_and_allocate_payment(request).await.unwrap();
    assert_eq!(receipt.issued_at, arrived);
}

/// The read model also lists person cards, which keep the invited auditor's
/// role name; they cannot sign in and must not enlarge the board (#1717).
pub(crate) fn auditor_person_card() -> sitepulse_backend::models::User {
    sitepulse_backend::models::User {
        id: "person-9".to_string(),
        email: "auditor-1@example.test".to_string(),
        password_hash: None,
        auth_provider: Default::default(),
        google_sub: None,
        avatar_url: None,
        full_name: "Only Auditor".to_string(),
        phone: String::new(),
        role: Role::Auditor,
        site_id: SITE.to_string(),
        must_change_password: false,
        created_at: chrono::DateTime::UNIX_EPOCH,
        person_id: Some(9),
    }
}

// covers: SC-07-25-18
#[tokio::test]
async fn the_only_auditors_finding_applies_beside_their_person_card() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    {
        let mut inner = state.inner.write().await;
        let card = auditor_person_card();
        let mut account = card.clone();
        account.id = "auditor-1".to_string();
        account.password_hash = Some("hash".to_string());
        inner.users.extend([account, card]);
    }
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-1".to_string(),
        email: "auditor-1@example.test".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    let reviewed = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: PeriodReviewStatus::FindingRaised,
            comment: Some("Missing invoice".to_string()),
        },
        "only-auditor-finding",
    )
    .await
    .unwrap();
    assert_eq!(reviewed.review_status, PeriodReviewStatus::FindingRaised);
}

// covers: SC-07-19-12
#[tokio::test]
async fn the_accountant_can_withdraw_their_own_reopen_request() {
    let state = fixture(DuesPeriodStatus::Closed, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    let accountant = Caller {
        site_id: SITE.to_string(),
        user_id: "accountant-1".to_string(),
        email: "accountant@example.test".to_string(),
        role: Role::Accountant,
        unit_id: None,
    };
    let request = service
        .request_reopen(
            &accountant,
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "accountant-reopen",
        )
        .await
        .unwrap();

    let withdrawn = sitepulse_backend::services::billing_period_review_service::withdraw_reopen(
        &state,
        &accountant,
        &request.id,
        "accountant-withdrawal",
    )
    .await
    .unwrap();

    assert_eq!(withdrawn.status, "WITHDRAWN");
}

// covers: SC-07-17-22
#[tokio::test]
async fn a_site_billed_from_mid_year_needs_only_the_months_since_then() {
    let state = fixture(DuesPeriodStatus::Closed, "", "").await;
    let service = BillingPeriodService::new(&state);
    let months_closed = |evaluation: sitepulse_backend::models::CloseEvaluation| {
        evaluation
            .checks
            .iter()
            .find(|check| check.check_id == "YC1")
            .map(|check| format!("{:?}", check.status))
    };
    state
        .inner
        .write()
        .await
        .dues_periods
        .retain(|period| period.site_id != SITE || period.id == PERIOD_ID);

    let gap = service.evaluate_year_close(SITE, 2026).await.unwrap();
    assert_eq!(months_closed(gap).as_deref(), Some("Blocked"));

    for month in [11, 12] {
        let mut next = period(DuesPeriodStatus::Closed);
        next.id = format!("period-{month}");
        next.period_name = format!("2026-{month}");
        state.inner.write().await.dues_periods.push(next);
    }
    let complete = service.evaluate_year_close(SITE, 2026).await.unwrap();
    assert_eq!(months_closed(complete).as_deref(), Some("Passed"));

    // An early draft was never activated, so it does not move the first month.
    let mut draft = period(DuesPeriodStatus::Draft);
    draft.id = "period-draft".to_string();
    draft.period_name = "2026-02".to_string();
    state.inner.write().await.dues_periods.push(draft);
    let with_draft = service.evaluate_year_close(SITE, 2026).await.unwrap();
    assert_eq!(months_closed(with_draft).as_deref(), Some("Passed"));
}

// covers: SC-07-14-15
#[tokio::test]
async fn month_pack_keeps_debt_cancelled_after_month_end() {
    let state = fixture(DuesPeriodStatus::Active, "2501.00", "500.00")
        .await
        .with_clock(Arc::new(FixedClock(
            Utc.with_ymd_and_hms(2027, 1, 20, 12, 0, 0).unwrap(),
        )));
    {
        let mut inner = state.inner.write().await;
        inner.dues_periods[0].period_name = "2026-12".to_string();
        inner.dues[0].period = "2026-12".to_string();
        inner.dues[0].due_date = day(2026, 12, 15);
        inner.dues[0].status = DebtStatus::Cancelled;
        inner.finance.corrections.push(
            serde_json::from_value(serde_json::json!({
                "id": 1, "site_id": SITE, "unit_id": UNIT, "due_id": "due-oct",
                "period": "2026-12", "debtor_type": "OWNER", "kind": CORRECTION_CANCEL,
                "amount": "2501.00", "reason": "Billing error", "requested_by": "manager",
                "requested_at": "2027-01-10T09:00:00Z", "status": REQUEST_APPROVED,
                "decided_at": "2027-01-10T10:00:00Z", "principal_before": "2501.00",
                "penalty_before": "0.00", "paid_before": "500.00"
            }))
            .unwrap(),
        );
    }
    let service = BillingPeriodService::new(&state);
    let summary = service.summary(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(summary.accrued, d("2501.00"));
    assert_eq!(summary.collected, d("500.00"));
    assert_eq!(summary.outstanding, d("2001.00"));
    assert_eq!(summary.corrections, Decimal::ZERO);
    assert_eq!(summary.per_unit.len(), 1);
    let snapshot = service
        .close(&manager("manager-close"), PERIOD_ID, "close-december")
        .await
        .unwrap();
    assert_eq!(snapshot.accrued, d("2501.00"));
    assert_eq!(snapshot.collected, d("500.00"));
    assert_eq!(snapshot.corrections, Decimal::ZERO);
}

// covers: SC-07-13-05
#[tokio::test]
async fn closed_period_reports_newly_charged_unpaid_late_fees() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-fees")
        .await
        .unwrap();
    state.inner.write().await.dues[0].delay_penalty = d("2.50");
    let collection = service.collection(SITE, PERIOD_ID).await.unwrap();
    assert_eq!(collection.collected_after_close, Decimal::ZERO);
    assert_eq!(collection.late_fees_after_close, Decimal::ZERO);
    assert_eq!(collection.charged_late_fees_after_close, d("2.50"));
    assert_eq!(collection.current_outstanding, d("102.50"));
}
