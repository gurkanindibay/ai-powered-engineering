use std::sync::Arc;

use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::domain::fiscal_year::FiscalYearState;
use sitepulse_backend::models::{
    AccountantDataAgreement, AuthProvider, ClosePeriodRequest, CommunicationConsent, DebtStatus,
    DebtorType, DecidePeriodReopen, DuesLiability, DuesPeriod, DuesPeriodReopenRequest,
    DuesPeriodStatus, ExpenseType, FiscalYearRecord, FiscalYearSettings, Notification,
    RequestPeriodReopen, Role, User, UserSiteRoleRecord, NOTIFY_BLOCKED, NOTIFY_SENT,
};
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::Caller;
use sitepulse_backend::services::fiscal_year_service;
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

fn auditor(user: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user.to_string(),
        email: format!("{user}@begonya.com"),
        role: Role::Auditor,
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
    assert_eq!(PeriodNotificationEvent::ALL.len(), 14);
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
    // Negative assertion: unit A's owner must NOT receive a PERIOD_CLOSED_STATEMENT for unit A.
    assert!(!notes.iter().any(|n| {
        n.unit_id.as_deref() == Some(UNIT_A)
            && n.recipient_ref == "usr-home-owner-1"
            && n.category == "PERIOD_CLOSED_STATEMENT"
    }));
    // Negative assertion: unit B's tenant (none / usr-tenant-14) receives nothing for unit B.
    assert!(!notes
        .iter()
        .any(|n| { n.unit_id.as_deref() == Some(UNIT_B) && n.recipient_ref == "usr-tenant-14" }));
    assert!(notes.iter().any(|n| {
        n.unit_id.as_deref() == Some(UNIT_B) && n.category == "PERIOD_CLOSED_STATEMENT"
    }));
    assert!(notes
        .iter()
        .filter(|n| n.category == "PERIOD_CLOSED_STATEMENT"
            || n.category == "KMK22_TENANT_OVERDUE_NOTICE")
        .all(|n| n.status == NOTIFY_SENT));
}

// covers: SC-02-04-04
#[tokio::test]
async fn t2_close_blocks_debt_carrying_statement_when_recipient_opted_out() {
    let state = setup_close_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner.finance.consents.push(CommunicationConsent {
            id: 1,
            site_id: SITE.to_string(),
            user_ref: "usr-tenant-14".to_string(),
            channel: "PUSH".to_string(),
            granted: false,
            updated_at: Utc.with_ymd_and_hms(2026, 11, 1, 9, 0, 0).unwrap(),
        });
    }
    let svc = BillingPeriodService::new(&state);
    svc.close(
        &manager("usr-site-manager-1"),
        "per-2026-11",
        "req-close-optout",
    )
    .await
    .unwrap();

    let inner = state.inner.read().await;
    let tenant_note = inner
        .finance
        .notifications
        .iter()
        .find(|n| n.unit_id.as_deref() == Some(UNIT_A) && n.recipient_ref == "usr-tenant-14")
        .expect("tenant notification row should be recorded as BLOCKED");
    assert_eq!(tenant_note.status, NOTIFY_BLOCKED);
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
        &auditor("usr-auditor-1"),
        &req.id,
        DecidePeriodReopen {
            approve: true,
            decision_note: None,
        },
        false,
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

    svc.close_with_request(
        &manager("usr-site-manager-1"),
        "per-2026-11",
        "req-close-2",
        &ClosePeriodRequest {
            accepted_warnings: Vec::new(),
            change_note: Some("Corrected the November dues".to_string()),
        },
    )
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
        &auditor("usr-auditor-1"),
        &req.id,
        DecidePeriodReopen {
            approve: true,
            decision_note: Some("Approved by second manager".to_string()),
        },
        false,
        "req-decide-2",
    )
    .await
    .unwrap();

    let inner = state.inner.read().await;
    let notes = &inner.finance.notifications;
    let categories: Vec<&str> = notes.iter().map(|n| n.category.as_str()).collect();
    assert!(categories.contains(&"PERIOD_REOPEN_REQUESTED"));
    assert!(categories.contains(&"PERIOD_REOPEN_APPROVED"));
    assert!(categories.contains(&"FISCAL_YEAR_REOPENED"));
    // Negative assertion: requester must not receive REOPEN_REQUESTED ("Auditor, or the other manager").
    assert!(!notes.iter().any(|n| {
        n.category == "PERIOD_REOPEN_REQUESTED" && n.recipient_ref == "usr-site-manager-1"
    }));
    assert!(notes.iter().any(|n| {
        n.category == "PERIOD_REOPEN_REQUESTED" && n.recipient_ref == "usr-auditor-1"
    }));
    // Requester notification uses resolved full_name rather than raw id.
    let approved_requester = notes
        .iter()
        .find(|n| n.category == "PERIOD_REOPEN_APPROVED" && n.recipient_ref == "usr-site-manager-1")
        .expect("requester approval notice");
    assert_ne!(approved_requester.recipient_name, "usr-site-manager-1");
    drop(inner);

    // Re-close, reset fiscal year to Closed, and reopen a second time in the same year -> Y5 notice must not be deduped away.
    svc.close_with_request(
        &manager("usr-site-manager-1"),
        "per-2026-11",
        "req-close-y5-2",
        &ClosePeriodRequest {
            accepted_warnings: Vec::new(),
            change_note: Some("Second November correction".to_string()),
        },
    )
    .await
    .unwrap();
    {
        let mut inner = state.inner.write().await;
        if let Some(fy) = inner.fiscal_years.iter_mut().find(|f| f.year == 2026) {
            fy.state = FiscalYearState::Closed;
        }
    }
    let req2 = svc
        .request_reopen(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            RequestPeriodReopen {
                reason: "Second reopen in same year".to_string(),
            },
            "req-reopen-3",
        )
        .await
        .unwrap();
    svc.decide_reopen(
        &auditor("usr-auditor-1"),
        &req2.id,
        DecidePeriodReopen {
            approve: true,
            decision_note: None,
        },
        false,
        "req-decide-3",
    )
    .await
    .unwrap();

    let inner = state.inner.read().await;
    let y5_count = inner
        .finance
        .notifications
        .iter()
        .filter(|n| n.category == "FISCAL_YEAR_REOPENED" && n.recipient_ref == "usr-auditor-1")
        .count();
    assert_eq!(y5_count, 2, "each Y5 reopen must emit a distinct notice");
}

// covers: SC-02-04-06
#[tokio::test]
async fn y1_save_settings_sends_closing_started_notification() {
    let mut state = setup_close_fixture().await;
    state.clock = Arc::new(FixedClock(
        Utc.with_ymd_and_hms(2027, 1, 1, 9, 0, 0).unwrap(),
    ));
    {
        let mut inner = state.inner.write().await;
        inner.fiscal_years.clear();
        if let Some(site) = inner.sites.iter_mut().find(|s| s.id == SITE) {
            site.fiscal_year_start_month = 1;
            site.fiscal_year_start_effective_on = None;
        }
    }
    fiscal_year_service::save_settings(
        &state,
        SITE,
        FiscalYearSettings {
            start_month: 3,
            effective_on: None,
        },
    )
    .await
    .unwrap();

    let inner = state.inner.read().await;
    assert!(inner
        .finance
        .notifications
        .iter()
        .any(|n| n.category == "FISCAL_YEAR_CLOSING_STARTED"));
    assert!(!inner.finance.notifications.iter().any(|n| {
        n.category == "FISCAL_YEAR_CLOSING_STARTED" && n.recipient_ref == "usr-home-owner-1"
    }));
}

// covers: SC-02-04-05
#[tokio::test]
async fn t6_reclose_sends_zero_balance_revised_statement_when_paid_to_zero() {
    let state = setup_close_fixture().await;
    let svc = BillingPeriodService::new(&state);
    svc.close(
        &manager("usr-site-manager-1"),
        "per-2026-11",
        "req-close-zero-1",
    )
    .await
    .unwrap();
    let req = svc
        .request_reopen(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            RequestPeriodReopen {
                reason: "Pay unit B down to zero".to_string(),
            },
            "req-reopen-zero-1",
        )
        .await
        .unwrap();
    svc.decide_reopen(
        &auditor("usr-auditor-1"),
        &req.id,
        DecidePeriodReopen {
            approve: true,
            decision_note: None,
        },
        false,
        "req-decide-zero-1",
    )
    .await
    .unwrap();

    // Pay UNIT_B down to zero; leave UNIT_A unchanged.
    {
        let mut inner = state.inner.write().await;
        if let Some(due_b) = inner.dues.iter_mut().find(|d| d.id == "due-nov-b-owner") {
            due_b.paid_principal = due_b.principal_amount;
            due_b.status = DebtStatus::Paid;
        }
    }

    svc.close_with_request(
        &manager("usr-site-manager-1"),
        "per-2026-11",
        "req-close-zero-2",
        &ClosePeriodRequest {
            accepted_warnings: Vec::new(),
            change_note: Some("Unit B paid down to zero".to_string()),
        },
    )
    .await
    .unwrap();

    let inner = state.inner.read().await;
    assert!(inner.finance.notifications.iter().any(|n| {
        n.unit_id.as_deref() == Some(UNIT_B)
            && n.category == "PERIOD_RECLOSED_REVISED_STATEMENT"
            && n.body.contains("0.00")
    }));
    assert!(!inner.finance.notifications.iter().any(|n| {
        n.unit_id.as_deref() == Some(UNIT_A) && n.category == "PERIOD_RECLOSED_REVISED_STATEMENT"
    }));
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn db_deliver_prepared_notifications_persists_rows_in_postgresql() {
    let test_db = crate::test_db::create("period_notifications").await;
    let pool = test_db.pool.clone();
    let owner = test_db.owner.clone();
    let state = AppState::with_pool(Some(pool.clone()));
    {
        let mut inner = state.inner.write().await;
        sitepulse_backend::services::state_sync::load_all_from_db(&pool, &mut inner)
            .await
            .unwrap();
    }
    let site_id = {
        let inner = state.inner.read().await;
        inner.sites.first().expect("seeded site").id.clone()
    };
    let planned = {
        let inner = state.inner.read().await;
        sitepulse_backend::services::period_notification_service::prepare_role_notifications(
            &inner,
            &site_id,
            PeriodNotificationEvent::YearClosingStarted,
            sitepulse_backend::services::period_notification_service::RoleNotificationPayload {
                today: chrono::NaiveDate::from_ymd_opt(2027, 1, 15).expect("valid date"),
                reference_key: "db-test-2026",
                subject: "2026 mali yılı kapanış sürecine girdi",
                body: "DB persistence test",
                requester_ref: None,
                closer_ref: None,
            },
        )
    };
    assert!(!planned.is_empty());
    sitepulse_backend::services::period_notification_service::deliver_prepared_notifications(
        &state, planned,
    )
    .await;

    let conn = owner.get().await.unwrap();
    let count: i64 = conn
        .query_one(
            "SELECT COUNT(*) FROM notifications WHERE category = 'FISCAL_YEAR_CLOSING_STARTED'",
            &[],
        )
        .await
        .unwrap()
        .get(0);
    assert!(
        count >= 1,
        "expected persisted notification row in PostgreSQL"
    );
}

// covers: SC-02-04-08
#[tokio::test]
async fn cl6_reminders_go_to_accountant_closer_and_repeat_daily_when_overdue() {
    use chrono::TimeZone;
    let state = setup_close_fixture().await;
    {
        let mut inner = state.inner.write().await;
        if let Some(site) = inner.sites.iter_mut().find(|s| s.id == SITE) {
            site.auto_close_enabled = true;
            site.auto_close_day = 10;
        }
        inner.users.push(User {
            id: "usr-acc-1".to_string(),
            site_id: SITE.to_string(),
            full_name: "Site Accountant".to_string(),
            email: "acc@begonya.com".to_string(),
            phone: String::new(),
            password_hash: Some("h".to_string()),
            role: Role::Accountant,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: "usr-acc-1".to_string(),
            site_id: SITE.to_string(),
            role: Role::Accountant,
        });
        inner
            .accountant_data_agreements
            .push(AccountantDataAgreement {
                user_id: "usr-acc-1".to_string(),
                site_id: SITE.to_string(),
                signed_on: chrono::NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
                reference: "DPA-TEST".to_string(),
            });
    }

    // 3 days before day 10 -> 2026-12-07: sends 3-day reminder to the accountant closer only.
    let day7 = chrono::Utc.with_ymd_and_hms(2026, 12, 7, 9, 0, 0).unwrap();
    sitepulse_backend::scheduler::run_automatic_period_closes(&state, day7).await;
    {
        let inner = state.inner.read().await;
        let reminders: Vec<_> = inner
            .finance
            .notifications
            .iter()
            .filter(|n| n.category == "PERIOD_CLOSE_DEADLINE")
            .collect();
        assert_eq!(reminders.len(), 1);
        assert_eq!(reminders[0].recipient_ref, "usr-acc-1");
    }

    // Day 11 (overdue) and Day 12 (next day): daily overdue reminder to the accountant closer.
    // Turn off auto-close so the period stays open and triggers daily overdue reminders.
    {
        let mut inner = state.inner.write().await;
        if let Some(site) = inner.sites.iter_mut().find(|s| s.id == SITE) {
            site.auto_close_enabled = false;
        }
    }
    let day11 = chrono::Utc.with_ymd_and_hms(2026, 12, 11, 9, 0, 0).unwrap();
    sitepulse_backend::scheduler::run_automatic_period_closes(&state, day11).await;
    let day12 = chrono::Utc.with_ymd_and_hms(2026, 12, 12, 9, 0, 0).unwrap();
    sitepulse_backend::scheduler::run_automatic_period_closes(&state, day12).await;

    let jan2 = chrono::Utc.with_ymd_and_hms(2027, 1, 2, 9, 0, 0).unwrap();
    sitepulse_backend::scheduler::run_automatic_period_closes(&state, jan2).await;

    let inner = state.inner.read().await;
    let overdue_for_acc: Vec<_> = inner
        .finance
        .notifications
        .iter()
        .filter(|n| {
            n.category == "PERIOD_CLOSE_DEADLINE"
                && n.recipient_ref == "usr-acc-1"
                && n.dedupe_key.contains(":overdue:")
        })
        .collect();
    assert_eq!(overdue_for_acc.len(), 3);
}

// covers: SC-02-04-09
#[tokio::test]
async fn ro4_ec14_reopened_month_sends_daily_reminder_to_closer() {
    use chrono::TimeZone;
    let state = setup_close_fixture().await;
    {
        let mut inner = state.inner.write().await;
        if let Some(p) = inner
            .dues_periods
            .iter_mut()
            .find(|p| p.id == "per-2026-11")
        {
            p.status = DuesPeriodStatus::Reopened;
        }
    }

    let day1 = chrono::Utc.with_ymd_and_hms(2026, 12, 5, 9, 0, 0).unwrap();
    let day2 = chrono::Utc.with_ymd_and_hms(2026, 12, 6, 9, 0, 0).unwrap();
    sitepulse_backend::scheduler::run_automatic_period_closes(&state, day1).await;
    // Running twice on day 1 deduplicates; running on day 2 sends a second daily reminder.
    sitepulse_backend::scheduler::run_automatic_period_closes(&state, day1).await;
    sitepulse_backend::scheduler::run_automatic_period_closes(&state, day2).await;

    let inner = state.inner.read().await;
    let reopened_notices: Vec<_> = inner
        .finance
        .notifications
        .iter()
        .filter(|n| n.category == "PERIOD_CLOSE_DEADLINE" && n.dedupe_key.contains(":reopened:"))
        .collect();
    assert_eq!(reopened_notices.len(), 2);
    assert!(reopened_notices
        .iter()
        .all(|n| n.recipient_ref == "usr-site-manager-1"));
}

// covers: SC-02-04-10
#[tokio::test]
async fn auto_close_failure_notice_lists_failing_checks() {
    use chrono::TimeZone;
    let state = setup_close_fixture().await;
    {
        let mut inner = state.inner.write().await;
        if let Some(site) = inner.sites.iter_mut().find(|s| s.id == SITE) {
            site.auto_close_enabled = true;
            site.auto_close_day = 10;
        }
        // Seed a 3-day-old close reminder so day 10 attempts auto-close, and add an
        // unallocated collection (C2 blocker) so auto-close fails.
        inner.finance.notifications.push(Notification {
            id: 9001,
            site_id: SITE.to_string(),
            unit_id: None,
            recipient_ref: "usr-site-manager-1".to_string(),
            recipient_name: "Site Manager".to_string(),
            channel: "PUSH".to_string(),
            category: "PERIOD_CLOSE_DEADLINE".to_string(),
            subject: "Billing period closes soon".to_string(),
            body: "3-day notice".to_string(),
            dedupe_key: format!("period-close-reminder:{SITE}:2026-11:2026-12-07:mgr"),
            status: NOTIFY_SENT.to_string(),
            block_reason: None,
            provider_ref: None,
            created_at: chrono::Utc.with_ymd_and_hms(2026, 12, 7, 9, 0, 0).unwrap(),
            sent_at: Some(chrono::Utc.with_ymd_and_hms(2026, 12, 7, 9, 0, 0).unwrap()),
            withdrawn_at: None,
            withdrawn_by: None,
            edited_at: None,
        });
        // Add a closed earlier period and a pending reopen request (C4 blocker) on it so auto-close fails.
        inner.dues_periods.push(DuesPeriod {
            id: "per-2026-10".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-10".to_string(),
            due_date: date("2026-10-15"),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            created_at: Some(Utc.with_ymd_and_hms(2026, 10, 1, 9, 0, 0).unwrap()),
        });
        inner
            .dues_period_reopen_requests
            .push(DuesPeriodReopenRequest {
                id: "reopen-block-1".to_string(),
                site_id: SITE.to_string(),
                period_id: "per-2026-10".to_string(),
                period_name: Some("2026-10".to_string()),
                reason: "Pending reopen blocks C4".to_string(),
                requested_by: "usr-site-manager-1".to_string(),
                requested_by_user_id: Some("usr-site-manager-1".to_string()),
                requested_at: chrono::Utc.with_ymd_and_hms(2026, 12, 6, 9, 0, 0).unwrap(),
                status: "PENDING".to_string(),
                decided_by: None,
                decided_at: None,
                decision_note: None,
                self_approved: false,
                requested_by_caller: None,
                caller_can_decide: None,
                requested_by_name: None,
                requested_by_role: None,
                additional_period_ids: vec![],
            });
    }

    let day10 = chrono::Utc.with_ymd_and_hms(2026, 12, 10, 9, 0, 0).unwrap();
    let closed = sitepulse_backend::scheduler::run_automatic_period_closes(&state, day10).await;
    assert_eq!(closed, 0);

    let inner = state.inner.read().await;
    let failure_notice = inner
        .finance
        .notifications
        .iter()
        .find(|n| n.category == "PERIOD_AUTO_CLOSE_FAILED")
        .expect("AutoCloseFailed notification");
    assert!(
        failure_notice.body.contains("C4"),
        "expected failing check C4 in body, got: {}",
        failure_notice.body
    );
}
