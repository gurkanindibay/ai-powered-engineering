use chrono::NaiveDate;
use sitepulse_backend::domain::billing_period::BillingPeriod;
use sitepulse_backend::domain::fiscal_year::FiscalYearState;
use sitepulse_backend::domain::period_refusal::PeriodRefusalCode;
use sitepulse_backend::models::{
    DecidePeriodReopen, DuesPeriod, DuesPeriodStatus, FiscalYearRecord, RequestPeriodReopen, Role,
};
use sitepulse_backend::services::billing_period_service::{
    ensure_open_for_accrual, BillingPeriodService,
};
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

// covers: SC-07-12-59
#[test]
fn refusal_catalogue_covers_rc_1_through_rc_10() {
    assert_eq!(PeriodRefusalCode::ALL.len(), 10);
    for code in PeriodRefusalCode::ALL {
        assert!(!code.rule_id().is_empty());
        let formatted = code.format_conflict("Test");
        assert_eq!(
            PeriodRefusalCode::extract_from_message(&formatted),
            Some(code)
        );
    }
}

// covers: SC-07-12-60
#[tokio::test]
async fn backend_period_refusals_carry_canonical_rc_codes() {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.dues_periods = vec![
            DuesPeriod {
                id: "per-2026-10".to_string(),
                site_id: SITE.to_string(),
                period_name: "2026-10".to_string(),
                due_date: NaiveDate::from_ymd_opt(2026, 10, 15).unwrap(),
                status: DuesPeriodStatus::Active,
                review_status: Default::default(),
                created_at: None,
            },
            DuesPeriod {
                id: "per-2026-11".to_string(),
                site_id: SITE.to_string(),
                period_name: "2026-11".to_string(),
                due_date: NaiveDate::from_ymd_opt(2026, 11, 15).unwrap(),
                status: DuesPeriodStatus::Closed,
                review_status: Default::default(),
                created_at: None,
            },
            DuesPeriod {
                id: "per-2026-12".to_string(),
                site_id: SITE.to_string(),
                period_name: "2026-12".to_string(),
                due_date: NaiveDate::from_ymd_opt(2026, 12, 15).unwrap(),
                status: DuesPeriodStatus::Closed,
                review_status: Default::default(),
                created_at: None,
            },
        ];
        inner.fiscal_years = vec![FiscalYearRecord {
            id: "fy-2025".to_string(),
            site_id: SITE.to_string(),
            year: 2025,
            start_month: 1,
            start_date: NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
            end_date: NaiveDate::from_ymd_opt(2025, 12, 31).unwrap(),
            state: FiscalYearState::Locked,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        }];
    }

    // RC-3: Closed period accrual refusal
    {
        let inner = state.inner.read().await;
        let err = ensure_open_for_accrual(&inner, SITE, BillingPeriod::new(2026, 11).unwrap())
            .unwrap_err();
        assert!(matches!(
            err,
            FinanceError::Conflict(ref msg)
                if PeriodRefusalCode::extract_from_message(msg) == Some(PeriodRefusalCode::Rc3)
        ));
    }

    // RC-7: Reopen when a later month is closed
    let svc = BillingPeriodService::new(&state);
    let err_rc7 = svc
        .request_reopen(
            &manager("usr-site-manager-1"),
            "per-2026-11",
            RequestPeriodReopen {
                reason: "Need November reopened to adjust accrual".to_string(),
            },
            "req-rc7",
        )
        .await
        .unwrap_err();
    assert!(matches!(err_rc7, FinanceError::Conflict(ref msg) if msg.starts_with("RC-7:")));

    // RC-8: Reopen in a locked fiscal year
    {
        let mut inner = state.inner.write().await;
        inner.dues_periods.push(DuesPeriod {
            id: "per-2025-12".to_string(),
            site_id: SITE.to_string(),
            period_name: "2025-12".to_string(),
            due_date: NaiveDate::from_ymd_opt(2025, 12, 15).unwrap(),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            created_at: None,
        });
        inner
            .dues_periods
            .retain(|p| p.id != "per-2026-11" && p.id != "per-2026-12");
        // The year is locked only after the request, to reach the approval check.
        inner.fiscal_years[0].state = FiscalYearState::Audited;
    }
    let reopen_req = svc
        .request_reopen(
            &manager("usr-site-manager-1"),
            "per-2025-12",
            RequestPeriodReopen {
                reason: "Attempting to reopen a locked fiscal year".to_string(),
            },
            "req-rc8",
        )
        .await
        .unwrap();
    state.inner.write().await.fiscal_years[0].state = FiscalYearState::Locked;
    let err_rc8 = svc
        .decide_reopen(
            &manager("usr-site-manager-2"),
            &reopen_req.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "req-rc8-decide",
        )
        .await
        .unwrap_err();
    assert!(matches!(err_rc8, FinanceError::Conflict(ref msg) if msg.starts_with("RC-8:")));
}
