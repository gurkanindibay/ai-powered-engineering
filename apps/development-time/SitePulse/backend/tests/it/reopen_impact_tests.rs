//! RO-7 / RO-1 / RC-7 (issue 1108): reopen impact preview and a single request
//! covering a month and its later closed months.

use chrono::{DateTime, NaiveDate, Utc};
use sitepulse_backend::models::{
    DecidePeriodReopen, DuesPeriod, DuesPeriodStatus, Notification, RequestPeriodReopen, Role,
    DEFAULT_REOPEN_IMPACT_THRESHOLD, NOTIFY_SENT,
};
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";

fn manager(user: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user.to_string(),
        email: format!("{user}@begonya.com"),
        role: Role::SiteManager,
        unit_id: None,
    }
}

fn period(key: &str, month: u32, status: DuesPeriodStatus) -> DuesPeriod {
    DuesPeriod {
        id: format!("per-{key}"),
        site_id: SITE.to_string(),
        period_name: key.to_string(),
        due_date: NaiveDate::from_ymd_opt(2026, month, 15).unwrap(),
        status,
        review_status: Default::default(),
        created_at: None,
    }
}

fn sent_at() -> DateTime<Utc> {
    DateTime::from_timestamp(1_790_000_000, 0).unwrap()
}

fn statement(unit_id: &str, key: &str, id: i64) -> Notification {
    Notification {
        id,
        site_id: SITE.to_string(),
        unit_id: Some(unit_id.to_string()),
        recipient_ref: format!("owner-{unit_id}"),
        recipient_name: "Owner".to_string(),
        channel: "PUSH".to_string(),
        category: "PERIOD_CLOSED_STATEMENT".to_string(),
        subject: format!("{key} statement"),
        body: String::new(),
        status: NOTIFY_SENT.to_string(),
        block_reason: None,
        provider_ref: None,
        dedupe_key: format!("PERIOD_CLOSED_STATEMENT:{key}:v1:owner:{unit_id}"),
        created_at: sent_at(),
        sent_at: Some(sent_at()),
        withdrawn_at: None,
        withdrawn_by: None,
        edited_at: None,
    }
}

async fn state_with_closed_months(unit_count: usize) -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.fiscal_years.clear();
        inner.dues_periods = vec![
            period("2026-10", 10, DuesPeriodStatus::Active),
            period("2026-11", 11, DuesPeriodStatus::Closed),
            period("2026-12", 12, DuesPeriodStatus::Closed),
        ];
        let template = inner
            .units
            .iter()
            .find(|unit| unit.site_id == SITE)
            .cloned()
            .expect("fixture unit");
        inner.units.retain(|unit| unit.site_id != SITE);
        inner.finance.notifications.clear();
        for index in 0..unit_count {
            let mut unit = template.clone();
            unit.id = format!("impact-unit-{index}");
            unit.unit_number = i32::try_from(index).unwrap() + 1;
            inner.finance.notifications.push(statement(
                &unit.id,
                "2026-11",
                i64::try_from(index).unwrap() + 1,
            ));
            inner.units.push(unit);
        }
    }
    state
}

// covers: SC-07-19-07
#[tokio::test]
async fn reopen_preview_lists_units_with_sent_statements_and_never_blocks() {
    let state = state_with_closed_months(3).await;
    let svc = BillingPeriodService::new(&state);
    let preview = svc
        .reopen_impact(&manager("usr-site-manager-1"), "per-2026-11", false)
        .await
        .unwrap();
    assert_eq!(preview.affected_unit_count, 3);
    assert_eq!(preview.affected_units.len(), 3);
    assert_eq!(preview.threshold, DEFAULT_REOPEN_IMPACT_THRESHOLD);
    assert!(!preview.exceeds_threshold);
    assert!(!preview.reason_required);
    assert!(!preview.suggest_adjustment);
    // November has a later closed month, so the preview names it (RC-7).
    assert_eq!(preview.later_closed_periods.len(), 1);
    assert_eq!(preview.later_closed_periods[0].period_key, "2026-12");
    assert_eq!(preview.covered_periods.len(), 1);
}

// covers: SC-07-19-07
#[tokio::test]
async fn reopen_preview_warns_above_threshold_but_the_request_is_still_accepted() {
    let state = state_with_closed_months(11).await;
    let svc = BillingPeriodService::new(&state);
    let preview = svc
        .reopen_impact(&manager("usr-site-manager-1"), "per-2026-12", false)
        .await
        .unwrap();
    // December has no sent statements here, so nothing is affected.
    assert_eq!(preview.affected_unit_count, 0);
    let preview = svc
        .reopen_impact(&manager("usr-site-manager-1"), "per-2026-11", true)
        .await
        .unwrap();
    assert_eq!(preview.affected_unit_count, 11);
    assert!(preview.exceeds_threshold);
    assert!(preview.reason_required);
    assert!(preview.suggest_adjustment);
    assert_eq!(preview.covered_periods.len(), 2);
    // A written reason is what the warning asks for; the request is never blocked.
    let request = svc
        .request_reopen_with_later_months(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            RequestPeriodReopen {
                reason: "Eleven units need a corrected statement".to_string(),
            },
            "req-impact-11",
        )
        .await
        .unwrap();
    assert_eq!(request.status, "PENDING");
}

// covers: SC-07-19-08
#[tokio::test]
async fn one_request_reopens_a_month_and_its_later_closed_months() {
    let state = state_with_closed_months(2).await;
    let svc = BillingPeriodService::new(&state);
    let reason = || RequestPeriodReopen {
        reason: "Both months need the same correction".to_string(),
    };
    let err = svc
        .request_reopen(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            reason(),
            "req-single",
        )
        .await
        .unwrap_err();
    assert!(matches!(err, FinanceError::Conflict(ref msg) if msg.starts_with("RC-7:")));

    let request = svc
        .request_reopen_with_later_months(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            reason(),
            "req-together",
        )
        .await
        .unwrap();
    assert_eq!(request.period_id, "per-2026-11");
    assert_eq!(
        request.additional_period_ids,
        vec!["per-2026-12".to_string()]
    );

    svc.decide_reopen(
        &manager("usr-site-manager-2"),
        &request.id,
        DecidePeriodReopen {
            approve: true,
            decision_note: None,
        },
        true,
        "req-together-decide",
    )
    .await
    .unwrap();
    let inner = state.inner.read().await;
    for id in ["per-2026-11", "per-2026-12"] {
        let status = inner
            .dues_periods
            .iter()
            .find(|p| p.id == id)
            .unwrap()
            .status;
        assert_eq!(status, DuesPeriodStatus::Reopened, "{id}");
    }
}

// covers: SC-07-19-08
#[tokio::test]
async fn approval_is_refused_and_the_request_stays_pending_when_a_covered_month_changed() {
    let state = state_with_closed_months(1).await;
    let svc = BillingPeriodService::new(&state);
    let request = svc
        .request_reopen_with_later_months(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            RequestPeriodReopen {
                reason: "Both months need the same correction".to_string(),
            },
            "req-changed",
        )
        .await
        .unwrap();
    state
        .inner
        .write()
        .await
        .dues_periods
        .iter_mut()
        .find(|p| p.id == "per-2026-12")
        .unwrap()
        .status = DuesPeriodStatus::Locked;
    let err = svc
        .decide_reopen(
            &manager("usr-site-manager-2"),
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "req-changed-decide",
        )
        .await
        .unwrap_err();
    assert!(matches!(err, FinanceError::Conflict(_)));
    let inner = state.inner.read().await;
    let stored = inner
        .dues_period_reopen_requests
        .iter()
        .find(|r| r.id == request.id)
        .unwrap();
    assert_eq!(stored.status, "PENDING");
    let anchor = inner
        .dues_periods
        .iter()
        .find(|p| p.id == "per-2026-11")
        .unwrap();
    assert_eq!(anchor.status, DuesPeriodStatus::Closed);
}

// covers: SC-07-19-14
#[tokio::test]
async fn rejecting_needs_a_reason_and_the_list_names_the_requester() {
    let state = state_with_closed_months(1).await;
    let requester = manager("usr-site-manager-1");
    {
        let mut inner = state.inner.write().await;
        let mut user = inner.users[0].clone();
        user.id.clone_from(&requester.user_id);
        user.site_id.clone_from(&requester.site_id);
        user.full_name = "Ayşe Yılmaz".to_string();
        user.role = Role::SiteManager;
        inner.users.retain(|u| u.id != requester.user_id);
        let mut decider = user.clone();
        decider.id = "usr-site-manager-2".to_string();
        decider.full_name = "Second Manager".to_string();
        inner.users.retain(|u| u.id != decider.id);
        inner.users.push(user);
        inner.users.push(decider);
    }
    let svc = BillingPeriodService::new(&state);
    let request = svc
        .request_reopen_with_later_months(
            &requester,
            "per-2026-11",
            RequestPeriodReopen {
                reason: "Both months need the same correction".to_string(),
            },
            "req-named",
        )
        .await
        .unwrap();
    let reject = |note: Option<&str>| DecidePeriodReopen {
        approve: false,
        decision_note: note.map(str::to_string),
    };
    let err = svc
        .decide_reopen(
            &manager("usr-site-manager-2"),
            &request.id,
            reject(Some("  ")),
            true,
            "r1",
        )
        .await
        .unwrap_err();
    assert!(matches!(err, FinanceError::Invalid(_)), "{err:?}");
    let decided = svc
        .decide_reopen(
            &manager("usr-site-manager-2"),
            &request.id,
            reject(Some("Invoice is already booked")),
            true,
            "r2",
        )
        .await
        .unwrap();
    assert_eq!(
        decided.decision_note.as_deref(),
        Some("Invoice is already booked")
    );
    let listed = svc.list_reopen_requests(&requester, None).await.unwrap();
    assert_eq!(listed[0].status, "REJECTED");
    assert_eq!(listed[0].decided_by.as_deref(), Some("Second Manager"));
    assert_eq!(listed[0].requested_by_name.as_deref(), Some("Ayşe Yılmaz"));
    assert_eq!(listed[0].requested_by_role.as_deref(), Some("SITE_MANAGER"));
}
