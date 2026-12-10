use std::sync::Arc;

use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::models::{
    BulkTariffCorrectionRequest, DebtStatus, DebtorType, DecideRequest, DuesLiability, DuesPeriod,
    DuesPeriodStatus, ExpenseType, Role, CORRECTION_CREDIT_NOTE, CORRECTION_REISSUE,
    REQUEST_APPROVED, REQUEST_PENDING,
};
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::correction_service::CorrectionService;
use sitepulse_backend::services::finance_common::Caller;
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";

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
    state.clock = Arc::new(FixedClock(
        Utc.with_ymd_and_hms(2026, 12, 10, 12, 0, 0).unwrap(),
    ));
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
    if let Some(mut unit_b) = inner.units.iter().find(|u| u.id == "d-14").cloned() {
        unit_b.id = "d-15".to_string();
        unit_b.unit_number = 15;
        inner.units.push(unit_b);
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
    drop(inner);
    BillingPeriodService::new(&state)
        .close(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            "req-close-nov",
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

    let result = svc
        .request_bulk_tariff_correction(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            BulkTariffCorrectionRequest {
                house_type: None,
                new_amount: Some(d("1000.00")),
                reason: "November tariff should be 1000.00".to_string(),
            },
        )
        .await
        .unwrap();

    assert_eq!(result.period_key, "2026-11");
    assert_eq!(result.created_count, 2);
    assert!(result
        .corrections
        .iter()
        .all(|c| c.status == REQUEST_PENDING));
    assert!(result.corrections.iter().any(|c| c.due_id == "due-nov-14"
        && c.kind == CORRECTION_CREDIT_NOTE
        && c.amount == d("200.00")));
    assert!(result.corrections.iter().any(|c| c.due_id == "due-nov-15"
        && c.kind == CORRECTION_REISSUE
        && c.amount == d("1000.00")));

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
    // Closed snapshot stays untouched; replacement due posts in current open month (2026-12).
    assert_eq!(inner.dues_period_snapshots.len(), 1);
    assert!(inner.dues.iter().any(|due| due.unit_id == "d-15"
        && due.principal_amount == d("1000.00")
        && due.period.contains("2026")));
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
            },
        )
        .await
        .unwrap_err();
    assert!(err.to_string().contains("RC-3"));
}
