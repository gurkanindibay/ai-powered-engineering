use chrono::{NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::models::{
    BulkTariffCorrectionRequest, DebtStatus, DebtorType, DecideRequest, DuesLiability, DuesPeriod,
    DuesPeriodStatus, ExpenseType, RequestCorrectionRequest, Role, CORRECTION_CREDIT_NOTE,
    CORRECTION_REISSUE, REQUEST_APPROVED, REQUEST_PENDING,
};
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::correction_service::CorrectionService;
use sitepulse_backend::services::finance_common::Caller;
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";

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

async fn setup_bulk_tariff_fixture() -> AppState {
    let mut state = AppState::new_with_test_fixtures();
    state.clock = crate::support::clock_at(2026, 12, 10);
    let mut inner = state.inner.write().await;
    inner.dues.clear();
    inner.finance.corrections.clear();
    inner.dues_periods = vec![
        DuesPeriod {
            id: "per-2026-11".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-11".to_string(),
            due_date: date("2026-11-15"),
            status: DuesPeriodStatus::Active,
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
    for (idx, uid) in [(15, "d-15"), (16, "d-16"), (17, "d-17")] {
        if let Some(mut unit) = inner.units.iter().find(|u| u.id == "d-14").cloned() {
            unit.id = uid.to_string();
            unit.unit_number = idx;
            inner.units.push(unit);
        }
    }
    inner.dues.push(DuesLiability {
        id: "due-nov-14".to_string(),
        unit_id: "d-14".to_string(),
        period: "2026-11".to_string(),
        principal_amount: d("1200.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1200.00"),
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        due_date: date("2026-11-15"),
        status: DebtStatus::Pending,
        expense_type: ExpenseType::OperationalDues,
        debtor_type: DebtorType::Owner,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    inner.dues.push(DuesLiability {
        id: "due-nov-15".to_string(),
        unit_id: "d-15".to_string(),
        period: "2026-11".to_string(),
        principal_amount: d("800.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("800.00"),
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        due_date: date("2026-11-15"),
        status: DebtStatus::Pending,
        expense_type: ExpenseType::OperationalDues,
        debtor_type: DebtorType::Owner,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    // Paid liability: must be skipped cleanly rather than creating an un-approvable REISSUE.
    inner.dues.push(DuesLiability {
        id: "due-nov-16-paid".to_string(),
        unit_id: "d-16".to_string(),
        period: "2026-11".to_string(),
        principal_amount: d("1200.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1200.00"),
        paid_principal: d("1200.00"),
        paid_penalty: Decimal::ZERO,
        due_date: date("2026-11-15"),
        status: DebtStatus::Paid,
        expense_type: ExpenseType::OperationalDues,
        debtor_type: DebtorType::Owner,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    // Pre-existing pending correction liability: must be skipped without aborting the batch.
    inner.dues.push(DuesLiability {
        id: "due-nov-17-pending".to_string(),
        unit_id: "d-17".to_string(),
        period: "2026-11".to_string(),
        principal_amount: d("1200.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1200.00"),
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        due_date: date("2026-11-15"),
        status: DebtStatus::Pending,
        expense_type: ExpenseType::OperationalDues,
        debtor_type: DebtorType::Owner,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    drop(inner);
    BillingPeriodService::new(&state)
        .close(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            "req-close-nov",
        )
        .await
        .unwrap();
    // Create a pending correction on due-nov-17-pending before the bulk run.
    CorrectionService::new(&state)
        .request(
            &manager("usr-site-manager-1"),
            RequestCorrectionRequest {
                due_id: "due-nov-17-pending".to_string(),
                kind: CORRECTION_CREDIT_NOTE.to_string(),
                amount: Some(d("100.00")),
                due_date: None,
                debtor_type: None,
                replacement_shares: Vec::new(),
                reason: "Existing pending correction".to_string(),
            },
        )
        .await
        .unwrap();
    state
}

// covers: SC-07-11-06
#[tokio::test]
async fn ec6_bulk_tariff_correction_creates_four_eyes_requests_and_posts_in_open_month() {
    let state = setup_bulk_tariff_fixture().await;
    let svc = CorrectionService::new(&state);

    let snapshot_before = {
        let inner = state.inner.read().await;
        let snap = inner.dues_period_snapshots.first().unwrap();
        (
            snap.accrued,
            snap.collected,
            snap.outstanding,
            snap.corrections,
            snap.per_unit.len(),
        )
    };

    let preview = svc
        .request_bulk_tariff_correction(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            BulkTariffCorrectionRequest {
                house_type: None,
                new_amount: Some(d("1000.00")),
                reason: "Preview only".to_string(),
                dry_run: true,
            },
        )
        .await
        .unwrap();
    assert_eq!(preview.preview.len(), 2);
    assert_eq!(preview.created_count, 0);
    assert!(preview.preview.iter().all(|p| p.new_amount == d("1000.00")));

    let result = svc
        .request_bulk_tariff_correction(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            BulkTariffCorrectionRequest {
                house_type: None,
                new_amount: Some(d("1000.00")),
                reason: "November tariff should be 1000.00".to_string(),
                dry_run: false,
            },
        )
        .await
        .unwrap();

    assert_eq!(result.period_key, "2026-11");
    assert_eq!(result.created_count, 2);
    assert_eq!(result.skipped_count, 2);
    let paid = result
        .skipped
        .iter()
        .find(|s| s.due_id == "due-nov-16-paid")
        .expect("paid liability is skipped");
    assert_eq!(paid.unit_label, "A Blok D:16");
    assert!(paid.reason.contains("Borç tamamen ödendi"));
    assert!(paid.reason.contains("veya açık ayda ek borç"));
    assert!(!paid.reason.contains("PAID"));
    assert!(!paid.reason.contains("CR-"));
    let pending = result
        .skipped
        .iter()
        .find(|s| s.due_id == "due-nov-17-pending")
        .expect("pending correction liability is skipped");
    assert_eq!(pending.unit_label, "A Blok D:17");
    assert!(pending.reason.contains("onay bekleyen bir düzeltme var"));
    assert!(!pending.reason.contains("waiting for approval"));
    assert!(result
        .corrections
        .iter()
        .all(|c| c.status == REQUEST_PENDING));
    assert!(result.corrections.iter().any(|c| {
        c.due_id == "due-nov-14" && c.kind == CORRECTION_CREDIT_NOTE && c.amount == d("200.00")
    }));
    assert!(result.corrections.iter().any(|c| {
        c.due_id == "due-nov-15" && c.kind == CORRECTION_REISSUE && c.amount == d("1000.00")
    }));

    // Second manager approves both (four-eyes).
    for corr in &result.corrections {
        let decided = svc
            .decide(
                &manager("usr-site-manager-2"),
                corr.id,
                DecideRequest {
                    approve: true,
                    note: Some("Approved bulk tariff correction".to_string()),
                },
            )
            .await
            .unwrap();
        assert_eq!(decided.status, REQUEST_APPROVED);
    }

    let inner = state.inner.read().await;
    // Closed snapshot stays untouched (count and frozen figures unchanged).
    assert_eq!(inner.dues_period_snapshots.len(), 1);
    let snap = inner.dues_period_snapshots.first().unwrap();
    assert_eq!(
        (
            snap.accrued,
            snap.collected,
            snap.outstanding,
            snap.corrections,
            snap.per_unit.len(),
        ),
        snapshot_before
    );
    // Original Nov liability is CANCELLED with its closed period ("2026-11") unchanged.
    let orig_15 = inner.dues.iter().find(|d| d.id == "due-nov-15").unwrap();
    assert_eq!(orig_15.status, DebtStatus::Cancelled);
    assert_eq!(orig_15.period, "2026-11");
    // Re-issued replacement posts in the current open month ("Aralık 2026") with open month's due date.
    assert!(inner.dues.iter().any(|due| {
        due.unit_id == "d-15"
            && due.principal_amount == d("1000.00")
            && due.period == "Aralık 2026"
            && due.due_date == date("2026-12-15")
    }));
}

// covers: SC-07-11-06
#[tokio::test]
async fn ec6_bulk_tariff_correction_rejects_open_period_and_requires_open_target_period() {
    let state = setup_bulk_tariff_fixture().await;
    let svc = CorrectionService::new(&state);

    let err = svc
        .request_bulk_tariff_correction(
            &manager("usr-site-manager-1"),
            "per-2026-12",
            BulkTariffCorrectionRequest {
                house_type: None,
                new_amount: Some(d("1000.00")),
                reason: "Attempt on open period".to_string(),
                dry_run: false,
            },
        )
        .await
        .unwrap_err();
    assert!(err.to_string().contains("closed"));

    // Mark 2026-12 closed too so no open period remains -> RC-3 refusal.
    {
        let mut inner = state.inner.write().await;
        if let Some(dec) = inner
            .dues_periods
            .iter_mut()
            .find(|p| p.id == "per-2026-12")
        {
            dec.status = DuesPeriodStatus::Closed;
        }
    }
    let err = svc
        .request_bulk_tariff_correction(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            BulkTariffCorrectionRequest {
                house_type: None,
                new_amount: Some(d("1000.00")),
                reason: "No open period available".to_string(),
                dry_run: false,
            },
        )
        .await
        .unwrap_err();
    assert!(err.to_string().contains("RC-3"));
}
