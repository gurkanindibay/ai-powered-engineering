use std::sync::Arc;

use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::domain::fiscal_year::FiscalYearState;
use sitepulse_backend::models::{
    DebtStatus, DebtorType, DecidePeriodReopen, DuesLiability, DuesPeriod, DuesPeriodStatus,
    ExpenseType, FiscalYearRecord, RequestPeriodReopen, Role,
};
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::Caller;
use sitepulse_backend::services::period_notification_service::{
    PeriodNotificationEvent, PeriodNotificationRole,
};
use sitepulse_backend::state::AppState;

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

fn manager(user: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user.to_string(),
        email: format!("{user}@begonya.com"),
        role: Role::SiteManager,
        unit_id: None,
    }
}

async fn setup_close_fixture() -> AppState {
    let mut state = AppState::new_with_test_fixtures();
    state.clock = Arc::new(FixedClock(
        Utc.with_ymd_and_hms(2026, 12, 5, 12, 0, 0).unwrap(),
    ));
    let mut inner = state.inner.write().await;
    inner.dues.clear();
    inner.finance.notifications.clear();
    inner.dues_periods = vec![DuesPeriod {
        id: "per-2026-11".to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-11".to_string(),
        due_date: date("2026-11-15"),
        status: DuesPeriodStatus::Active,
        review_status: Default::default(),
        created_at: Some(Utc.with_ymd_and_hms(2026, 11, 1, 9, 0, 0).unwrap()),
    }];
    if let Some(mut unit_b) = inner.units.iter().find(|u| u.id == UNIT_A).cloned() {
        unit_b.id = UNIT_B.to_string();
        unit_b.unit_number = 15;
        unit_b.tenant_user_id = None;
        inner.units.push(unit_b);
    }
    if let Some(unit_a) = inner.units.iter_mut().find(|u| u.id == UNIT_A) {
        unit_a.tenant_user_id = Some("usr-tenant-14".to_string());
    }
    if let Some(mut tenant_user) = inner
        .users
        .iter()
        .find(|u| u.id == "usr-home-owner-1")
        .cloned()
    {
        tenant_user.id = "usr-tenant-14".to_string();
        tenant_user.role = Role::HomeResident;
        tenant_user.full_name = "Kiracı 14".to_string();
        inner.users.push(tenant_user);
    }
    if let Some(mut auditor) = inner
        .users
        .iter()
        .find(|u| u.id == "usr-site-manager-1")
        .cloned()
    {
        auditor.id = "usr-auditor-1".to_string();
        auditor.role = Role::Auditor;
        auditor.full_name = "Denetçi 1".to_string();
        inner.users.push(auditor);
    }
    inner.dues.push(DuesLiability {
        id: "due-nov-a-tenant".to_string(),
        unit_id: UNIT_A.to_string(),
        period: "2026-11".to_string(),
        principal_amount: d("1000.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1000.00"),
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        due_date: date("2026-11-15"),
        status: DebtStatus::Overdue,
        expense_type: ExpenseType::OperationalDues,
        debtor_type: DebtorType::Tenant,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    inner.dues.push(DuesLiability {
        id: "due-nov-b-owner".to_string(),
        unit_id: UNIT_B.to_string(),
        period: "2026-11".to_string(),
        principal_amount: d("1500.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1500.00"),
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
    state
}

// covers: SC-02-04-03
#[test]
fn nt1_covers_every_row_of_both_notification_tables() {
    assert_eq!(PeriodNotificationEvent::ALL.len(), 15);
    for event in PeriodNotificationEvent::ALL {
        assert!(!event.expected_roles().is_empty());
        assert!(!event.category().is_empty());
    }
    assert_eq!(
        PeriodNotificationEvent::YearLocked.expected_roles(),
        &[
            PeriodNotificationRole::Owner,
            PeriodNotificationRole::Accountant,
            PeriodNotificationRole::Auditor,
            PeriodNotificationRole::SiteManager,
        ]
    );
}

// covers: SC-02-04-04
#[tokio::test]
async fn t2_close_sends_monthly_statements_per_debtor_and_kmk22_overdue_notice() {
    let state = setup_close_fixture().await;
    let svc = BillingPeriodService::new(&state);
    svc.close(&manager("usr-site-manager-1"), "per-2026-11", "req-close-1")
        .await
        .unwrap();

    let inner = state.inner.read().await;
    let notes = &inner.finance.notifications;
    assert!(notes
        .iter()
        .any(|n| n.recipient_ref == "usr-auditor-1" && n.category == "PERIOD_CLOSED_STATEMENT"));
    assert!(notes.iter().any(
        |n| n.recipient_ref == "usr-site-manager-1" && n.category == "PERIOD_CLOSED_STATEMENT"
    ));
    assert!(notes.iter().any(|n| {
        n.unit_id.as_deref() == Some(UNIT_A)
            && n.recipient_ref == "usr-tenant-14"
            && n.category == "PERIOD_CLOSED_STATEMENT"
    }));
    // Rented unit A's owner has 0 owner debt and overdue tenant debt -> KMK 22 notice only.
    assert!(notes.iter().any(|n| {
        n.unit_id.as_deref() == Some(UNIT_A) && n.category == "KMK22_TENANT_OVERDUE_NOTICE"
    }));
    assert!(notes.iter().any(|n| {
        n.unit_id.as_deref() == Some(UNIT_B) && n.category == "PERIOD_CLOSED_STATEMENT"
    }));
}

// covers: SC-02-04-05
#[tokio::test]
async fn t6_reclose_sends_revised_statements_only_for_changed_units() {
    let state = setup_close_fixture().await;
    let svc = BillingPeriodService::new(&state);
    svc.close(&manager("usr-site-manager-1"), "per-2026-11", "req-close-1")
        .await
        .unwrap();

    let req = svc
        .request_reopen(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            RequestPeriodReopen {
                reason: "Adjust unit B liability after close".to_string(),
            },
            "req-reopen-1",
        )
        .await
        .unwrap();
    svc.decide_reopen(
        &manager("usr-site-manager-2"),
        &req.id,
        DecidePeriodReopen {
            approve: true,
            decision_note: None,
        },
        "req-decide-1",
    )
    .await
    .unwrap();

    // Mutate only UNIT_B; leave UNIT_A unchanged.
    {
        let mut inner = state.inner.write().await;
        if let Some(due_b) = inner.dues.iter_mut().find(|d| d.id == "due-nov-b-owner") {
            due_b.principal_amount = d("1750.00");
            due_b.total_amount = d("1750.00");
        }
    }

    svc.close(&manager("usr-site-manager-1"), "per-2026-11", "req-close-2")
        .await
        .unwrap();

    let inner = state.inner.read().await;
    let revised: Vec<_> = inner
        .finance
        .notifications
        .iter()
        .filter(|n| n.category == "PERIOD_RECLOSED_REVISED_STATEMENT")
        .collect();
    assert!(revised.iter().any(|n| n.unit_id.as_deref() == Some(UNIT_B)));
    assert!(!revised.iter().any(|n| n.unit_id.as_deref() == Some(UNIT_A)));
}

// covers: SC-02-04-06
#[tokio::test]
async fn nt1_reopen_and_y5_year_reopen_notify_listed_roles() {
    let state = setup_close_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner.fiscal_years = vec![FiscalYearRecord {
            id: "fy-2026".to_string(),
            site_id: SITE.to_string(),
            year: 2026,
            start_month: 1,
            start_date: date("2026-01-01"),
            end_date: date("2026-12-31"),
            state: FiscalYearState::Closed,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        }];
    }
    let svc = BillingPeriodService::new(&state);
    svc.close(&manager("usr-site-manager-1"), "per-2026-11", "req-close-1")
        .await
        .unwrap();
    let req = svc
        .request_reopen(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            RequestPeriodReopen {
                reason: "Correct November statement figures".to_string(),
            },
            "req-reopen-2",
        )
        .await
        .unwrap();
    svc.decide_reopen(
        &manager("usr-site-manager-2"),
        &req.id,
        DecidePeriodReopen {
            approve: true,
            decision_note: Some("Approved by second manager".to_string()),
        },
        "req-decide-2",
    )
    .await
    .unwrap();

    let inner = state.inner.read().await;
    let categories: Vec<&str> = inner
        .finance
        .notifications
        .iter()
        .map(|n| n.category.as_str())
        .collect();
    assert!(categories.contains(&"PERIOD_REOPEN_REQUESTED"));
    assert!(categories.contains(&"PERIOD_REOPEN_APPROVED"));
    assert!(categories.contains(&"FISCAL_YEAR_REOPENED"));
}
