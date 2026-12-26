use axum::response::IntoResponse;
use chrono::{NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::domain::period_refusal::{PeriodRefusal, PeriodRefusalCode};
use sitepulse_backend::error::AppError;
use sitepulse_backend::handlers::process_bank_incoming_webhook;
use sitepulse_backend::models::{
    BankIncomingWebhookRequest, CreateExpenseRequest, DebtStatus, DebtorType, DuesLiability,
    DuesPeriod, DuesPeriodSnapshot, DuesPeriodStatus, DuesPeriodSummary, ExpenseType, Role,
    TransferOwnershipRequest, TrialBalance, Vendor,
};
use sitepulse_backend::services::accounting_service::AccountingService;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::{
    guard_unit_delete_or_merge, local_date, reject_closed_month_debt_edit,
    reject_closed_month_occupancy_or_sale, Caller, FinanceError,
};
use sitepulse_backend::services::late_fee_service::plan_accruals;
use sitepulse_backend::services::payment_tracking_service::{PaymentError, PaymentTrackingService};
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";
const UNIT: &str = "d-14";

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

fn date(s: &str) -> NaiveDate {
    NaiveDate::parse_from_str(s, "%Y-%m-%d").unwrap()
}

fn manager(user: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user.to_string(),
        email: format!("{user}@begonya.com"),
        role: Role::SiteManager,
        unit_id: None,
    }
}

async fn setup_closed_nov_open_dec() -> AppState {
    let state = AppState::new_with_test_fixtures();
    let mut inner = state.inner.write().await;
    inner.dues.clear();
    inner.finance.expenses.clear();
    inner.finance.vendors.clear();
    inner.payment_entries.clear();
    inner.payment_receipts.clear();
    inner.reconciliation_queue.clear();
    inner.dues_periods = vec![
        DuesPeriod {
            id: "per-2026-11".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-11".to_string(),
            due_date: date("2026-11-15"),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            created_at: Some(Utc.with_ymd_and_hms(2026, 11, 1, 9, 0, 0).unwrap()),
        },
        DuesPeriod {
            id: "per-2026-12".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-12".to_string(),
            due_date: date("2026-12-15"),
            status: DuesPeriodStatus::Active,
            review_status: Default::default(),
            created_at: Some(Utc.with_ymd_and_hms(2026, 12, 1, 9, 0, 0).unwrap()),
        },
    ];
    let closed_at = Utc.with_ymd_and_hms(2026, 12, 1, 12, 0, 0).unwrap();
    inner.dues_period_snapshots = vec![DuesPeriodSnapshot {
        site_id: SITE.to_string(),
        period_id: "per-2026-11".to_string(),
        period_key: "2026-11".to_string(),
        accrued: d("1000.00"),
        collected: Decimal::ZERO,
        outstanding: d("1000.00"),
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
            period_id: "per-2026-11".to_string(),
            period_key: "2026-11".to_string(),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            accrued: d("1000.00"),
            collected: Decimal::ZERO,
            outstanding: d("1000.00"),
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
        id: "due-nov-1".to_string(),
        unit_id: UNIT.to_string(),
        period: "2026-11".to_string(),
        principal_amount: d("1000.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1000.00"),
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        due_date: date("2026-11-15"),
        status: DebtStatus::Overdue,
        expense_type: ExpenseType::OperationalDues,
        debtor_type: DebtorType::Owner,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    inner.finance.vendors.push(Vendor {
        id: 1,
        site_id: SITE.to_string(),
        name: "Test Vendor".to_string(),
        tax_id: "1234567890".to_string(),
        iban: None,
        email: None,
        phone: None,
        active: true,
        created_at: Utc.with_ymd_and_hms(2026, 11, 1, 9, 0, 0).unwrap(),
    });
    drop(inner);
    state
}

// covers: SC-07-12-58
// covers: SC-07-12-54
#[tokio::test]
async fn closed_month_allows_late_fee_accrual_and_reading_without_changing_snapshot() {
    let state = setup_closed_nov_open_dec().await;
    {
        let inner = state.inner.read().await;
        let due = &inner.dues[0];
        let (rows, updated) = plan_accruals(SITE, due, None, date("2026-12-05")).unwrap();
        assert!(!rows.is_empty());
        assert!(updated.delay_penalty > Decimal::ZERO);
        assert_eq!(inner.dues_period_snapshots[0].outstanding, d("1000.00"));
    }
    let summary = BillingPeriodService::new(&state)
        .summary(SITE, "per-2026-11")
        .await
        .unwrap();
    assert_eq!(summary.outstanding, d("1000.00"));
    assert_eq!(summary.status, DuesPeriodStatus::Closed);
}

// covers: SC-07-12-21
#[tokio::test]
async fn expense_dated_in_closed_month_is_refused_with_rc_2_unless_posted_in_open_month() {
    let state = setup_closed_nov_open_dec().await;
    let svc = AccountingService::new(&state);

    let refused = svc
        .create_expense(
            &manager("usr-site-manager-1"),
            CreateExpenseRequest {
                vendor_id: 1,
                invoice_number: "INV-NOV-1".to_string(),
                invoice_date: date("2026-11-20"),
                due_date: None,
                category: "CLEANING".to_string(),
                description: Some("November cleaning".to_string()),
                net_amount: d("500.00"),
                vat_amount: Decimal::ZERO,
                document_ref: None,
                post_in_open_month: false,
            },
        )
        .await
        .unwrap_err();
    assert!(matches!(refused, FinanceError::Conflict(ref m) if m.starts_with("RC-2:")));

    let accepted = svc
        .create_expense(
            &manager("usr-site-manager-1"),
            CreateExpenseRequest {
                vendor_id: 1,
                invoice_number: "INV-NOV-1".to_string(),
                invoice_date: date("2026-11-20"),
                due_date: None,
                category: "CLEANING".to_string(),
                description: Some("November cleaning".to_string()),
                net_amount: d("500.00"),
                vat_amount: Decimal::ZERO,
                document_ref: None,
                post_in_open_month: true,
            },
        )
        .await
        .unwrap();
    assert_eq!(accepted.invoice.invoice_date, date("2026-11-20"));
    assert_eq!(accepted.invoice.booked_on, Some(date("2026-12-01")));
}

// covers: SC-07-12-52
// covers: SC-07-12-53
#[tokio::test]
async fn closed_month_debt_edit_and_occupancy_sale_are_refused_with_rc_4_and_rc_5() {
    let state = setup_closed_nov_open_dec().await;
    let inner = state.inner.read().await;

    let err_rc4 = reject_closed_month_debt_edit(&inner, SITE, "due-nov-1").unwrap_err();
    assert!(matches!(err_rc4, FinanceError::Conflict(ref m) if m.starts_with("RC-4:")));

    let err_rc5 =
        reject_closed_month_occupancy_or_sale(&inner, SITE, date("2026-11-15"), UNIT).unwrap_err();
    assert!(matches!(err_rc5, FinanceError::Conflict(ref m) if m.starts_with("RC-5:")));
    let owner_before = inner
        .units
        .iter()
        .find(|u| u.id == UNIT)
        .and_then(|u| u.owner_user_id.clone());
    drop(inner);

    let sale_err = PaymentTrackingService::new(state.clone())
        .transfer_ownership(TransferOwnershipRequest {
            new_owner: None,
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            new_owner_person_id: None,
            new_owner_name: "Buyer B".to_string(),
            new_owner_national_id: None,
            new_owner_email: Some("buyer@begonya.com".to_string()),
            new_owner_phone: None,
            transfer_date: Some(date("2026-11-15")),
            new_owner_moves_in: false,
            seller_pays_override_reason: None,
            notes: None,
        })
        .await
        .unwrap_err();
    assert!(matches!(sale_err, PaymentError::Conflict(ref m) if m.starts_with("RC-5:")));
    let inner = state.inner.read().await;
    assert_eq!(
        inner
            .units
            .iter()
            .find(|u| u.id == UNIT)
            .and_then(|u| u.owner_user_id.clone()),
        owner_before
    );
    assert_eq!(inner.dues_period_snapshots[0].outstanding, d("1000.00"));
}

// covers: SC-07-12-55
#[tokio::test]
async fn unit_delete_or_merge_refused_while_open_debt_exists_in_non_locked_period() {
    let state = setup_closed_nov_open_dec().await;
    {
        let inner = state.inner.read().await;
        let err = guard_unit_delete_or_merge(&inner, SITE, UNIT).unwrap_err();
        assert!(matches!(err, FinanceError::Conflict(ref m) if m.contains("EC-16")));
    }

    // Once the period is LOCKED, EC-16 allows deletion/merge.
    state.inner.write().await.dues_periods[0].status = DuesPeriodStatus::Locked;
    let inner = state.inner.read().await;
    guard_unit_delete_or_merge(&inner, SITE, UNIT).unwrap();
}

// covers: SC-07-12-56
#[tokio::test]
async fn bank_webhook_retains_optional_value_date_while_booking_today() {
    let state = setup_closed_nov_open_dec().await;
    let virtual_iban = {
        let inner = state.inner.read().await;
        inner
            .units
            .iter()
            .find(|u| u.id == UNIT)
            .and_then(|u| u.virtual_iban.clone())
            .unwrap()
    };

    let (status, json_resp) = process_bank_incoming_webhook(
        state.clone(),
        BankIncomingWebhookRequest {
            transaction_id: "TX-EC1-1019".to_string(),
            virtual_iban,
            amount: d("1000.00"),
            currency: Some("TRY".to_string()),
            sender_name: Some("Owner A".to_string()),
            sender_iban: None,
            description: Some("2026-11 aidat".to_string()),
            value_date: Some(date("2026-11-28")),
            signature: None,
        },
    )
    .await
    .unwrap();
    assert_eq!(status, axum::http::StatusCode::OK);
    assert_eq!(json_resp.0.matched_unit_id, UNIT);

    let inner = state.inner.read().await;
    let entry = inner.payment_entries.last().unwrap();
    assert_eq!(entry.value_date, Some(date("2026-11-28")));
    let today = local_date(&inner, SITE, state.clock.now());
    assert_eq!(local_date(&inner, SITE, entry.payment_date), today);
}

// covers: SC-07-12-57
#[test]
fn structured_period_refusal_formats_rule_and_alternative() {
    let refusal = PeriodRefusal::new(
        PeriodRefusalCode::Rc2,
        "Billing period 2026-11 is closed",
        "post_in_open_month true",
    );
    let msg = refusal.to_conflict_message();
    assert_eq!(
        PeriodRefusalCode::extract_from_message(&msg),
        Some(PeriodRefusalCode::Rc2)
    );
    assert!(msg.contains("CL-1"));
    assert!(msg.contains("Alternative: post_in_open_month true"));

    let err = AppError::from(FinanceError::Conflict(msg));
    let response = err.into_response();
    assert_eq!(response.status(), axum::http::StatusCode::CONFLICT);
}
