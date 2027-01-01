use std::sync::Arc;

use axum::body::Body;
use axum::http::{Request, StatusCode};

use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::authorization::AuthzContext;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::models::{
    DebtStatus, DebtorType, DecidePaymentReassignmentRequest, DuesLiability, DuesPeriod,
    DuesPeriodSnapshot, DuesPeriodStatus, DuesPeriodSummary, DuesPeriodUnitSnapshot, ExpenseType,
    PaymentChannel, PaymentDesignation, Permission, RecordManualPaymentRequest,
    RequestPaymentReassignmentRequest, ReversePaymentRequest, Role, TrialBalance, REQUEST_APPROVED,
};
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::payment_tracking_service::{PaymentError, PaymentTrackingService};
use sitepulse_backend::state::AppState;
use tower::ServiceExt;

const SITE: &str = "site-1";
const UNIT_A: &str = "d-14";
const UNIT_B: &str = "d-15";

#[derive(Debug)]
struct FixedClock(DateTime<Utc>);

impl Clock for FixedClock {
    fn now(&self) -> DateTime<Utc> {
        self.0
    }
}

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

fn date(s: &str) -> NaiveDate {
    NaiveDate::parse_from_str(s, "%Y-%m-%d").unwrap()
}

fn manager_authz(user_id: &str) -> AuthzContext {
    let token =
        sitepulse_backend::auth::issue_token(user_id, "", Role::SiteManager, SITE, None).unwrap();
    let mut claims = sitepulse_backend::auth::verify_token(&token).unwrap();
    claims.role = Role::SiteManager;
    claims.site_id = SITE.to_string();
    AuthzContext {
        claims,
        permissions: Permission::permissions_for_role(Role::SiteManager),
        request_id: "payment-reassignment-test".to_string(),
        stepped_up: false,
    }
}

async fn setup_two_period_fixture(clock_at: DateTime<Utc>) -> AppState {
    let mut state = AppState::new_with_test_fixtures();
    state.clock = Arc::new(FixedClock(clock_at));
    let mut inner = state.inner.write().await;
    inner.dues.clear();
    inner.payment_entries.clear();
    inner.payment_receipts.clear();
    inner.advance_balances.clear();
    if let Some(mut unit_b) = inner.units.iter().find(|u| u.id == UNIT_A).cloned() {
        unit_b.id = UNIT_B.to_string();
        unit_b.unit_number = 15;
        inner.units.push(unit_b);
    }
    inner.dues_periods = vec![
        DuesPeriod {
            id: "per-2026-11".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-11".to_string(),
            due_date: date("2026-11-25"),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            created_at: Some(Utc.with_ymd_and_hms(2026, 11, 1, 9, 0, 0).unwrap()),
        },
        DuesPeriod {
            id: "per-2026-12".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-12".to_string(),
            due_date: date("2026-12-25"),
            status: DuesPeriodStatus::Active,
            review_status: Default::default(),
            created_at: Some(Utc.with_ymd_and_hms(2026, 12, 1, 9, 0, 0).unwrap()),
        },
    ];
    let closed_at = Utc.with_ymd_and_hms(2026, 12, 2, 12, 0, 0).unwrap();
    inner.dues_period_snapshots = vec![DuesPeriodSnapshot {
        site_id: SITE.to_string(),
        period_id: "per-2026-11".to_string(),
        period_key: "2026-11".to_string(),
        accrued: d("1500.00"),
        collected: d("1500.00"),
        outstanding: Decimal::ZERO,
        corrections: Decimal::ZERO,
        per_unit: vec![DuesPeriodUnitSnapshot {
            unit_id: UNIT_A.to_string(),
            accrued: d("1500.00"),
            late_fees: Decimal::ZERO,
            collected: d("1500.00"),
            outstanding: Decimal::ZERO,
        }],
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
            period_id: "per-2026-11".to_string(),
            period_key: "2026-11".to_string(),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            accrued: d("1500.00"),
            collected: d("1500.00"),
            outstanding: Decimal::ZERO,
            corrections: Decimal::ZERO,
            uncharged_units: None,
            per_unit: Vec::new(),
        },
        journal_entries: Vec::new(),
        snapshot_version: 1,
        closed_by: "usr-site-manager-1".to_string(),
        closed_at,
        accepted_warnings: Vec::new(),
        change_note: None,
    }];
    inner.dues.push(DuesLiability {
        id: "due-nov-a".to_string(),
        unit_id: UNIT_A.to_string(),
        period: "2026-11".to_string(),
        principal_amount: d("1500.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1500.00"),
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        due_date: date("2026-11-25"),
        status: DebtStatus::Pending,
        expense_type: ExpenseType::OperationalDues,
        debtor_type: DebtorType::Owner,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    inner.dues.push(DuesLiability {
        id: "due-dec-b".to_string(),
        unit_id: UNIT_B.to_string(),
        period: "2026-12".to_string(),
        principal_amount: d("1500.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1500.00"),
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        due_date: date("2026-12-25"),
        status: DebtStatus::Pending,
        expense_type: ExpenseType::OperationalDues,
        debtor_type: DebtorType::Owner,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    drop(inner);
    state
}

/// Moves November between open and closed, so a payment can be recorded before the close.
async fn set_november_status(state: &AppState, status: DuesPeriodStatus) {
    state.inner.write().await.dues_periods[0].status = status;
}

// covers: SC-07-12-89
#[tokio::test]
async fn reversing_closed_month_payment_reopens_debts_lowers_since_close_and_preserves_snapshot() {
    let paid_before_close = Utc.with_ymd_and_hms(2026, 11, 20, 12, 0, 0).unwrap();
    let mut state = setup_two_period_fixture(paid_before_close).await;
    let payments = PaymentTrackingService::new(state.clone());

    set_november_status(&state, DuesPeriodStatus::Active).await;
    let receipt = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("1500.00"),
            payer_name: "Owner A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(paid_before_close),
            ..Default::default()
        })
        .await
        .unwrap();
    set_november_status(&state, DuesPeriodStatus::Closed).await;

    // Advance clock to December (after 2026-11 close on 2026-12-02) and reverse.
    let reverse_at = Utc.with_ymd_and_hms(2026, 12, 10, 10, 0, 0).unwrap();
    state.clock = Arc::new(FixedClock(reverse_at));
    let payments = PaymentTrackingService::new(state.clone());
    let reversal = payments
        .reverse_payment(
            ReversePaymentRequest {
                site_id: Some(SITE.to_string()),
                receipt: receipt.receipt_number.clone(),
                reason: "Reversed in open December".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap();

    assert_eq!(
        reversal.reversal_receipt.issued_at.date_naive(),
        reverse_at.date_naive()
    );

    let inner = state.inner.read().await;
    let due_nov = inner.dues.iter().find(|d| d.id == "due-nov-a").unwrap();
    assert_eq!(due_nov.paid_principal, Decimal::ZERO);
    assert_ne!(due_nov.status, DebtStatus::Paid);
    assert_eq!(inner.dues_period_snapshots[0].collected, d("1500.00"));
    drop(inner);

    let collection = BillingPeriodService::new(&state)
        .collection(SITE, "per-2026-11")
        .await
        .unwrap();
    assert_eq!(collection.collected_by_close, d("1500.00"));
    assert_eq!(collection.collected_after_close, d("-1500.00"));
    assert_eq!(collection.current_outstanding, d("1500.00"));
}

// covers: SC-07-12-90
#[tokio::test]
async fn payment_reassignment_requires_four_eyes_and_posts_reversal_and_new_payment_today() {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    {
        let mut inner = state.inner.write().await;
        inner.users.push(sitepulse_backend::models::User {
            id: "usr-site-manager-2".to_string(),
            site_id: SITE.to_string(),
            full_name: "Second Manager".to_string(),
            email: "mgr2@example.com".to_string(),
            phone: String::new(),
            password_hash: Some("h".to_string()),
            role: Role::SiteManager,
            must_change_password: false,
            auth_provider: sitepulse_backend::models::AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
    }
    let payments = PaymentTrackingService::new(state.clone());

    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("1500.00"),
            payer_name: "Owner B mistakenly posted to A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();

    let req = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: original.receipt_number.clone(),
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: Some("Owner B".to_string()),
                target_due_ids: vec![],
                reason: "Bank payment belonged to unit B".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap();

    let self_approve = payments
        .decide_payment_reassignment(
            SITE,
            &req.id,
            DecidePaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                approve: true,
                decision_note: None,
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap_err();
    assert!(matches!(self_approve, PaymentError::Conflict(_)));

    let approved = payments
        .decide_payment_reassignment(
            SITE,
            &req.id,
            DecidePaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                approve: true,
                decision_note: Some("Verified bank slip".to_string()),
            },
            &manager_authz("usr-site-manager-2"),
        )
        .await
        .unwrap();
    assert_eq!(approved.status, REQUEST_APPROVED);
    assert!(approved.reversal_receipt_number.is_some());
    assert!(approved.replacement_receipt_number.is_some());

    let inner = state.inner.read().await;
    let due_a = inner.dues.iter().find(|d| d.id == "due-nov-a").unwrap();
    let due_b = inner.dues.iter().find(|d| d.id == "due-dec-b").unwrap();
    assert_eq!(due_a.paid_principal, Decimal::ZERO);
    assert_eq!(due_b.paid_principal, d("1500.00"));
    assert_eq!(due_b.status, DebtStatus::Paid);
}

// covers: SC-07-12-91
#[tokio::test]
async fn reassignment_settles_chosen_debts_first_then_fifo_late_fee_before_principal_across_closed_months(
) {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.push(DuesLiability {
            id: "due-nov-b".to_string(),
            unit_id: UNIT_B.to_string(),
            period: "2026-11".to_string(),
            principal_amount: d("1000.00"),
            delay_penalty: d("100.00"),
            total_amount: d("1100.00"),
            paid_principal: Decimal::ZERO,
            paid_penalty: Decimal::ZERO,
            due_date: date("2026-11-15"),
            status: DebtStatus::Overdue,
            expense_type: ExpenseType::OperationalDues,
            debtor_type: DebtorType::Owner,
            penalty_accrued_through: Some(now.date_naive()),
            grace_days: 0,
            effective_due_date: None,
            liable_person_id: None,
        });
    }
    let payments = PaymentTrackingService::new(state.clone());
    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("500.00"),
            payer_name: "Owner A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();

    // Without designated due_ids: FIFO settles oldest closed-month debt (due-nov-b) with penalty first.
    let req = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: original.receipt_number.clone(),
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: None,
                target_due_ids: vec![],
                reason: "FIFO across closed month".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap();
    payments
        .decide_payment_reassignment(
            SITE,
            &req.id,
            DecidePaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                approve: true,
                decision_note: None,
            },
            &manager_authz("usr-site-manager-2"),
        )
        .await
        .unwrap();

    let inner = state.inner.read().await;
    let nov_b = inner.dues.iter().find(|d| d.id == "due-nov-b").unwrap();
    assert_eq!(nov_b.paid_penalty, d("100.00"));
    assert_eq!(nov_b.paid_principal, d("400.00"));
    drop(inner);

    // With designated due_id: chosen debt (due-dec-b) is settled even if older debt exists.
    let second = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("300.00"),
            payer_name: "Owner A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            designation: Some(PaymentDesignation {
                due_ids: vec!["due-nov-a".to_string()],
                ..Default::default()
            }),
            ..Default::default()
        })
        .await
        .unwrap();
    let req2 = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: second.receipt_number.clone(),
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: None,
                target_due_ids: vec!["due-dec-b".to_string()],
                reason: "Chosen debt".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap();
    payments
        .decide_payment_reassignment(
            SITE,
            &req2.id,
            DecidePaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                approve: true,
                decision_note: None,
            },
            &manager_authz("usr-site-manager-2"),
        )
        .await
        .unwrap();

    let inner = state.inner.read().await;
    let dec_b = inner.dues.iter().find(|d| d.id == "due-dec-b").unwrap();
    assert_eq!(dec_b.paid_principal, d("300.00"));
}

// covers: SC-07-12-92
#[tokio::test]
async fn reassignment_enforces_single_debtor_type_and_credits_overpayment_to_target_advance() {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    let payments = PaymentTrackingService::new(state.clone());

    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("2000.00"),
            payer_name: "Owner A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();

    // DP-4: mixing Tenant target role with an Owner due_id is refused.
    let mixed = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: original.receipt_number.clone(),
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Tenant,
                target_payer_name: Some("Tenant B".to_string()),
                target_due_ids: vec!["due-dec-b".to_string()],
                reason: "Wrong debtor type".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap_err();
    assert!(mixed.to_string().contains("DP-4"));

    // DP-5 / PY-1: reassigning 2000.00 to Unit B (which owes 1500.00) credits 500.00 to Unit B Owner advance.
    let valid = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: original.receipt_number.clone(),
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: Some("Owner B".to_string()),
                target_due_ids: vec![],
                reason: "Overpayment stays with target owner".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap();
    payments
        .decide_payment_reassignment(
            SITE,
            &valid.id,
            DecidePaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                approve: true,
                decision_note: None,
            },
            &manager_authz("usr-site-manager-2"),
        )
        .await
        .unwrap();

    let inner = state.inner.read().await;
    assert_eq!(inner.available_advance_of(UNIT_B, "OWNER"), d("500.00"));
    assert_eq!(inner.available_advance_of(UNIT_B, "TENANT"), Decimal::ZERO);
}

// covers: SC-07-12-93
#[tokio::test]
async fn editing_payment_dated_in_closed_month_is_refused_with_rc_6() {
    let closed_date = Utc.with_ymd_and_hms(2026, 11, 20, 12, 0, 0).unwrap();
    let state = setup_two_period_fixture(closed_date).await;
    let payments = PaymentTrackingService::new(state.clone());

    set_november_status(&state, DuesPeriodStatus::Active).await;
    let receipt = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("500.00"),
            payer_name: "Owner A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::Cash,
            payment_date: Some(closed_date),
            ..Default::default()
        })
        .await
        .unwrap();
    set_november_status(&state, DuesPeriodStatus::Closed).await;

    let err = payments
        .reject_closed_month_payment_edit(SITE, &receipt.receipt_number)
        .await
        .unwrap_err();
    assert_eq!(
        err.to_string(),
        "RC-6: Bu ödeme kapalı bir aya ait. Ters kayıt ve bugünün tarihiyle yeni ödeme oluşturulabilir."
    );
}

// covers: SC-07-12-94
#[tokio::test]
async fn reversal_is_blocked_while_leaver_advance_is_reserved_for_exit_settlement() {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    let payments = PaymentTrackingService::new(state.clone());

    let receipt = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("2000.00"),
            payer_name: "Owner A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();

    // Reserve the 500.00 leaver advance for a pending four-eyes exit settlement (LV-3).
    state
        .inner
        .write()
        .await
        .reserve_exit_advance(UNIT_A, "OWNER", d("500.00"));

    let blocked = payments
        .reverse_payment(
            ReversePaymentRequest {
                site_id: Some(SITE.to_string()),
                receipt: receipt.receipt_number.clone(),
                reason: "Attempt reverse while exit settlement pending".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap_err();
    assert!(matches!(blocked, PaymentError::Conflict(_)));

    // Once reservation is released, reversal succeeds.
    state
        .inner
        .write()
        .await
        .release_exit_advance_reservation(UNIT_A, "OWNER", d("500.00"));
    payments
        .reverse_payment(
            ReversePaymentRequest {
                site_id: Some(SITE.to_string()),
                receipt: receipt.receipt_number,
                reason: "Exit settlement rejected, now reverse".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap();
}

// covers: SC-07-11-10
#[tokio::test]
async fn sole_manager_self_approves_payment_reassignment_with_step_up() {
    let clock_at = Utc.with_ymd_and_hms(2026, 12, 10, 10, 0, 0).unwrap();
    let state = setup_two_period_fixture(clock_at).await;
    {
        let mut inner = state.inner.write().await;
        inner
            .users
            .retain(|u| u.role != Role::SiteManager && u.role != Role::Accountant);
        inner.users.push(sitepulse_backend::models::User {
            id: "solo-mgr".to_string(),
            site_id: SITE.to_string(),
            full_name: "Solo Manager".to_string(),
            email: "solo-mgr@example.com".to_string(),
            phone: String::new(),
            password_hash: Some("h".to_string()),
            role: Role::SiteManager,
            must_change_password: false,
            auth_provider: sitepulse_backend::models::AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
    }
    let payments = PaymentTrackingService::new(state.clone());
    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("500.00"),
            payer_name: "Owner A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            description: Some("Initial payment".to_string()),
            payment_date: None,
            designation: None,
            ..Default::default()
        })
        .await
        .unwrap();

    let mut auth = manager_authz("solo-mgr");
    let req = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: original.receipt_number.clone(),
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: Some("Owner B".to_string()),
                target_due_ids: vec![],
                reason: "Wrong unit on bank transfer".to_string(),
            },
            &auth,
        )
        .await
        .unwrap();

    let without_step_up = payments
        .decide_payment_reassignment(
            SITE,
            &req.id,
            DecidePaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                approve: true,
                decision_note: None,
            },
            &auth,
        )
        .await
        .unwrap_err();
    assert!(matches!(without_step_up, PaymentError::StepUp(_)));
    let (status, axum::Json(err_json)) = sitepulse_backend::handlers::decide_payment_reassignment(
        axum::extract::State(state.clone()),
        auth.clone(),
        axum::extract::Path(req.id.clone()),
        axum::Json(DecidePaymentReassignmentRequest {
            site_id: Some(SITE.to_string()),
            approve: true,
            decision_note: None,
        }),
    )
    .await
    .unwrap_err();
    assert_eq!(status, axum::http::StatusCode::FORBIDDEN);
    assert_eq!(err_json["error"]["code"], "STEP_UP_REQUIRED");

    auth.stepped_up = true;
    let approved = payments
        .decide_payment_reassignment(
            SITE,
            &req.id,
            DecidePaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                approve: true,
                decision_note: Some("Verified bank slip".to_string()),
            },
            &auth,
        )
        .await
        .unwrap();
    assert_eq!(approved.status, REQUEST_APPROVED);
    assert!(approved.self_approved);

    {
        let mut inner = state.inner.write().await;
        inner
            .fiscal_years
            .push(sitepulse_backend::models::FiscalYearRecord {
                id: "fy-2026".to_string(),
                site_id: SITE.to_string(),
                year: 2026,
                start_month: 1,
                start_date: date("2026-01-01"),
                end_date: date("2026-12-31"),
                state: sitepulse_backend::domain::fiscal_year::FiscalYearState::Closing,
                snapshot_voided: false,
                audit_signature_voided: false,
                rejection_flag: false,
            });
    }
    let snapshot = sitepulse_backend::services::fiscal_year_pack_service::capture_year_snapshot(
        &state,
        SITE,
        2026,
        "solo-mgr",
        state.now(),
        sitepulse_backend::models::FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();
    assert!(snapshot
        .adjustments_and_reopens
        .iter()
        .any(|e| e.reference_id == approved.id && e.self_approved));
}

#[tokio::test]
async fn reassignment_failure_leaves_original_payment_and_request_unchanged() {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    let payments = PaymentTrackingService::new(state.clone());
    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("500.00"),
            payer_name: "Payer".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();
    let request = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: original.receipt_number.clone(),
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: Some("Payer".to_string()),
                reason: "Wrong unit".to_string(),
                ..Default::default()
            },
            &manager_authz("requester"),
        )
        .await
        .unwrap();
    state.inner.write().await.units.retain(|u| u.id != UNIT_B);
    let result = payments
        .decide_payment_reassignment(
            SITE,
            &request.id,
            DecidePaymentReassignmentRequest {
                approve: true,
                ..Default::default()
            },
            &manager_authz("approver"),
        )
        .await;
    assert!(matches!(
        result,
        Err(PaymentError::NotFound(ref message)) if message.contains("Daire bulunamadı")
    ));
    let inner = state.inner.read().await;
    assert_eq!(inner.payment_receipts.len(), 1);
    assert_eq!(inner.payment_entries.len(), 1);
    assert_eq!(
        inner
            .dues
            .iter()
            .find(|d| d.id == "due-nov-a")
            .unwrap()
            .paid_principal,
        original.allocated_principal
    );
    assert_eq!(inner.finance.payment_reassignments[0].status, "PENDING");
}

#[tokio::test]
async fn concurrent_reassignment_approvals_commit_only_once() {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    let payments = PaymentTrackingService::new(state.clone());
    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("500.00"),
            payer_name: "Payer".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();
    let request = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: original.receipt_number,
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: Some("Payer".to_string()),
                reason: "Wrong unit".to_string(),
                ..Default::default()
            },
            &manager_authz("requester"),
        )
        .await
        .unwrap();
    let decision = DecidePaymentReassignmentRequest {
        approve: true,
        ..Default::default()
    };
    let auth = manager_authz("approver");
    let (first, second) = tokio::join!(
        payments.decide_payment_reassignment(SITE, &request.id, decision.clone(), &auth),
        payments.decide_payment_reassignment(SITE, &request.id, decision, &auth),
    );
    assert_ne!(first.is_ok(), second.is_ok());
    let inner = state.inner.read().await;
    assert_eq!(inner.payment_receipts.len(), 3);
    assert_eq!(inner.payment_entries.len(), 3);
    assert_eq!(
        inner.finance.payment_reassignments[0].status,
        REQUEST_APPROVED
    );
}

// covers: SC-09-09-10
#[tokio::test]
async fn a_reassignment_whose_advance_was_already_used_is_refused_at_request() {
    let now = Utc.with_ymd_and_hms(2026, 12, 15, 10, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    let payments = PaymentTrackingService::new(state.clone());
    // 4000.00 pays the unit's debt and leaves an advance.
    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("4000.00"),
            payer_name: "Owner B mistakenly posted to A".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();
    assert!(original.allocated_advance > Decimal::ZERO);
    state
        .inner
        .write()
        .await
        .adjust_advance(UNIT_A, "OWNER", -original.allocated_advance);

    let refused = payments
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(SITE.to_string()),
                receipt: original.receipt_number.clone(),
                target_unit_id: UNIT_B.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: Some("Owner B".to_string()),
                target_due_ids: vec![],
                reason: "Bank payment belonged to unit B".to_string(),
            },
            &manager_authz("usr-site-manager-1"),
        )
        .await
        .unwrap_err();

    assert!(
        matches!(&refused, PaymentError::Conflict(message) if message.contains("aktarılamaz")),
        "{refused:?}"
    );
    assert!(state
        .inner
        .read()
        .await
        .finance
        .payment_reassignments
        .is_empty());
}

// covers: SC-07-27-08
#[tokio::test]
async fn reassignment_preview_is_scoped_read_only_and_matches_approval() {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    {
        let mut inner = state.inner.write().await;
        let mut older = inner
            .dues
            .iter()
            .find(|d| d.id == "due-dec-b")
            .unwrap()
            .clone();
        older.id = "due-nov-b".into();
        older.period = "2026-11".into();
        older.due_date = date("2026-11-15");
        older.principal_amount = d("1000.00");
        older.delay_penalty = d("100.00");
        older.total_amount = d("1100.00");
        older.penalty_accrued_through = Some(now.date_naive());
        inner.dues.push(older);
        let mut foreign = inner.units.iter().find(|u| u.id == UNIT_B).unwrap().clone();
        foreign.id = "foreign-unit".into();
        foreign.site_id = "site-2".into();
        inner.units.push(foreign);
        let mut foreign_due = inner
            .dues
            .iter()
            .find(|d| d.id == "due-dec-b")
            .unwrap()
            .clone();
        foreign_due.id = "foreign-due".into();
        foreign_due.unit_id = "foreign-unit".into();
        inner.dues.push(foreign_due);
    }
    let payments = PaymentTrackingService::new(state.clone());
    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.into()),
            unit_id: UNIT_A.into(),
            amount: d("1700.00"),
            payer_name: "Owner A".into(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();
    let request = RequestPaymentReassignmentRequest {
        site_id: Some(SITE.into()),
        receipt: original.receipt_number.clone(),
        target_unit_id: UNIT_B.into(),
        target_payer_role: DebtorType::Owner,
        target_payer_name: None,
        target_due_ids: vec!["due-dec-b".into()],
        reason: "Wrong unit".into(),
    };
    let auth = manager_authz("usr-site-manager-1");
    let mut unprivileged = auth.clone();
    unprivileged
        .permissions
        .retain(|p| *p != Permission::PaymentReverse);
    assert!(matches!(
        payments
            .preview_payment_reassignment(request.clone(), &unprivileged)
            .await,
        Err(PaymentError::Forbidden(_))
    ));
    let mut foreign_site = request.clone();
    foreign_site.site_id = Some("site-2".into());
    assert!(matches!(
        payments
            .preview_payment_reassignment(foreign_site, &auth)
            .await,
        Err(PaymentError::Forbidden(_))
    ));
    let mut foreign_payload = request.clone();
    foreign_payload.site_id = Some("site-2".into());
    let (status, axum::Json(body)) = sitepulse_backend::handlers::preview_payment_reassignment(
        axum::extract::State(state.clone()),
        auth.clone(),
        axum::Json(foreign_payload),
    )
    .await
    .unwrap_err();
    assert_eq!(status, axum::http::StatusCode::FORBIDDEN);
    assert_eq!(body["code"], "FORBIDDEN");
    let mut foreign_target = request.clone();
    foreign_target.target_unit_id = "foreign-unit".into();
    assert!(matches!(
        payments
            .preview_payment_reassignment(foreign_target, &auth)
            .await,
        Err(PaymentError::NotFound(_))
    ));
    let mut foreign_due = request.clone();
    foreign_due.target_due_ids = vec!["foreign-due".into()];
    assert!(matches!(
        payments
            .preview_payment_reassignment(foreign_due, &auth)
            .await,
        Err(PaymentError::NotFound(_))
    ));
    let mut wrong_role = request.clone();
    wrong_role.target_payer_role = DebtorType::Tenant;
    assert!(matches!(
        payments
            .preview_payment_reassignment(wrong_role, &auth)
            .await,
        Err(PaymentError::Invalid(_))
    ));
    let (receipt_count, entry_count, due_state) = {
        let inner = state.inner.read().await;
        (
            inner.payment_receipts.len(),
            inner.payment_entries.len(),
            serde_json::to_value(&inner.dues).unwrap(),
        )
    };
    let preview = payments
        .preview_payment_reassignment(request.clone(), &auth)
        .await
        .unwrap();
    assert!(preview.may_change);
    let dec = preview
        .allocation
        .items
        .iter()
        .find(|i| i.due_id == "due-dec-b")
        .unwrap();
    let nov = preview
        .allocation
        .items
        .iter()
        .find(|i| i.due_id == "due-nov-b")
        .unwrap();
    assert_eq!(dec.applied_principal, d("1500.00"));
    assert_eq!(nov.applied_penalty, d("100.00"));
    assert_eq!(nov.applied_principal, d("100.00"));
    assert_eq!(preview.allocation.advance, Decimal::ZERO);
    {
        let inner = state.inner.read().await;
        assert_eq!(inner.payment_receipts.len(), receipt_count);
        assert_eq!(inner.payment_entries.len(), entry_count);
        assert_eq!(serde_json::to_value(&inner.dues).unwrap(), due_state);
        assert!(inner.finance.payment_reassignments.is_empty());
    }
    let pending = payments
        .request_payment_reassignment(request.clone(), &auth)
        .await
        .unwrap();
    payments
        .decide_payment_reassignment(
            SITE,
            &pending.id,
            DecidePaymentReassignmentRequest {
                site_id: Some(SITE.into()),
                approve: true,
                decision_note: None,
            },
            &manager_authz("usr-site-manager-2"),
        )
        .await
        .unwrap();
    assert!(matches!(
        payments.preview_payment_reassignment(request, &auth).await,
        Err(PaymentError::Conflict(_))
    ));
    let inner = state.inner.read().await;
    let dec_due = inner.dues.iter().find(|d| d.id == "due-dec-b").unwrap();
    let nov_due = inner.dues.iter().find(|d| d.id == "due-nov-b").unwrap();
    assert_eq!(dec_due.paid_principal, dec.applied_principal);
    assert_eq!(nov_due.paid_principal, nov.applied_principal);
    assert_eq!(nov_due.paid_penalty, nov.applied_penalty);
}

// covers: SC-09-09-13
#[tokio::test]
async fn reassignment_preview_needs_no_step_up_and_accepts_an_empty_reason() {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    let original = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("500.00"),
            payer_name: "Payer".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();
    let manager = sitepulse_backend::security::user(&state, "usr-site-manager-1")
        .await
        .expect("manager");
    let credentials = sitepulse_backend::security::create(&state, &manager, None)
        .await
        .expect("session");
    let body = serde_json::json!({
        "site_id": SITE,
        "receipt": original.receipt_number,
        "target_unit_id": UNIT_B,
        "target_payer_role": "OWNER",
        "target_payer_name": "Target",
        "reason": ""
    });
    let response = sitepulse_backend::app::build_router(state.clone())
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/payments/reassignments/preview")
                .header("content-type", "application/json")
                .header(
                    "authorization",
                    format!("Bearer {}", credentials.access_token),
                )
                .body(Body::from(body.to_string()))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);

    let request_body = serde_json::json!({
        "site_id": SITE,
        "receipt": original.receipt_number,
        "target_unit_id": UNIT_B,
        "target_payer_role": "OWNER",
        "target_payer_name": "Target",
        "reason": "Wrong flat"
    });
    let denied = sitepulse_backend::app::build_router(state)
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/payments/reassignments")
                .header("content-type", "application/json")
                .header(
                    "authorization",
                    format!("Bearer {}", credentials.access_token),
                )
                .body(Body::from(request_body.to_string()))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(denied.status(), StatusCode::FORBIDDEN);
}

// covers: SC-09-09-90
#[tokio::test]
async fn a_second_request_on_one_receipt_says_one_is_already_pending() {
    let now = Utc.with_ymd_and_hms(2026, 12, 10, 11, 0, 0).unwrap();
    let state = setup_two_period_fixture(now).await;
    let payments = PaymentTrackingService::new(state.clone());
    let original = payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT_A.to_string(),
            amount: d("500.00"),
            payer_name: "Payer".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            payment_date: Some(now),
            ..Default::default()
        })
        .await
        .unwrap();
    let request = RequestPaymentReassignmentRequest {
        site_id: Some(SITE.to_string()),
        receipt: original.receipt_number,
        target_unit_id: UNIT_B.to_string(),
        target_payer_role: DebtorType::Owner,
        target_payer_name: Some("Payer".to_string()),
        reason: "Wrong unit".to_string(),
        ..Default::default()
    };
    payments
        .request_payment_reassignment(request.clone(), &manager_authz("requester"))
        .await
        .unwrap();

    let refused = payments
        .request_payment_reassignment(request, &manager_authz("requester"))
        .await
        .unwrap_err();
    assert!(
        matches!(&refused, PaymentError::Conflict(message) if message.contains("zaten var")),
        "{refused:?}"
    );
}
