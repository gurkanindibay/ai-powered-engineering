//! STORY-07-26 assembly decision capture: Y4 approval + T7 month lock cascade,
//! Y6 rejection + flag, and FY-5 locked-year reopen refusal (RC-8).

use chrono::NaiveDate;
use sitepulse_backend::domain::fiscal_year::FiscalYearState;
use sitepulse_backend::models::*;
use sitepulse_backend::services::assembly_service::AssemblyService;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::fiscal_year_assembly_service::{
    get_assembly_decision, record_assembly_decision,
};
use sitepulse_backend::services::fiscal_year_close_service::FiscalYearCloseService;
use sitepulse_backend::state::AppState;

use crate::billing_period_lifecycle_tests::{fixture, manager, SITE};

fn push_user(
    inner: &mut sitepulse_backend::state::AppStateInner,
    id: &str,
    role: Role,
    created_at: chrono::DateTime<chrono::Utc>,
) {
    inner.users.push(User {
        id: id.to_string(),
        site_id: SITE.to_string(),
        full_name: format!("User {id}"),
        email: format!("{id}@begonya.com"),
        phone: String::new(),
        password_hash: None,
        role,
        must_change_password: false,
        auth_provider: AuthProvider::Local,
        google_sub: None,
        avatar_url: None,
        created_at,
        person_id: None,
    });
}

pub(crate) async fn audited_year_fixture(year_state: FiscalYearState) -> AppState {
    let state = fixture(DuesPeriodStatus::Closed, "200.00", "0.00").await;
    let now = state.now();
    {
        let mut inner = state.inner.write().await;
        inner.fiscal_years.push(FiscalYearRecord {
            id: "fy-2026".to_string(),
            site_id: SITE.to_string(),
            year: 2026,
            start_month: 1,
            start_date: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            end_date: NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
            state: year_state,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
        for month in 1..=12 {
            let key = format!("2026-{month:02}");
            if !inner
                .dues_periods
                .iter()
                .any(|p| p.site_id == SITE && p.period_name == key)
            {
                inner.dues_periods.push(DuesPeriod {
                    id: format!("p-{key}"),
                    site_id: SITE.to_string(),
                    period_name: key,
                    status: DuesPeriodStatus::Closed,
                    review_status: sitepulse_domain::domain::PeriodReviewStatus::Reviewed,
                    due_date: NaiveDate::from_ymd_opt(2026, month, 20).unwrap(),
                    created_at: Some(now),
                });
            }
        }
        push_user(&mut inner, "mgr-1", Role::SiteManager, now);
        push_user(&mut inner, "acc-1", Role::Accountant, now);
        push_user(&mut inner, "aud-1", Role::Auditor, now);
        push_user(&mut inner, "own-1", Role::HomeOwner, now);
    }
    state
}

/// A release for every manager accountable for 2026 (TM-5).
pub(crate) async fn release_managers(state: &AppState) -> Vec<ManagerReleaseDecision> {
    sitepulse_backend::services::management_term_service::accountable(state, SITE, 2026)
        .await
        .unwrap()
        .into_iter()
        .filter(|term| term.role == Role::SiteManager)
        .map(|term| ManagerReleaseDecision {
            manager_user_id: term.user_id,
            released: true,
        })
        .collect()
}

async fn add_accountable_manager(state: &AppState) {
    state
        .inner
        .write()
        .await
        .management_terms
        .push(ManagementTermRecord {
            site_id: SITE.to_string(),
            user_id: "mgr-1".into(),
            role: Role::SiteManager,
            starts_on: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            ends_before: None,
            decision_ref: "earlier election".into(),
        });
}

#[tokio::test]
async fn assembly_election_requires_role_grant_and_step_up() {
    use axum::{
        body::to_bytes,
        extract::{Path, State},
        response::IntoResponse,
        Json,
    };
    use sitepulse_backend::{
        authorization::AuthzContext, handlers::record_fiscal_year_assembly_decision,
    };
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    let token =
        sitepulse_backend::auth::issue_token("mgr-1", "", Role::SiteManager, SITE, None).unwrap();
    let mut claims = sitepulse_backend::auth::verify_token(&token).unwrap();
    claims.site_id = SITE.to_string();
    claims.role = Role::SiteManager;
    let mut ctx = AuthzContext {
        claims,
        permissions: vec![Permission::GovernanceManage],
        request_id: "auth-test".into(),
        stepped_up: false,
    };
    let request = RecordFiscalYearAssemblyDecisionRequest {
        outcome: AssemblyDecisionOutcome::Rejected,
        decision_id: None,
        decided_on: None,
        call_number: Some(1),
        title: None,
        text: None,
        notes: None,
        manager_releases: vec![],
        election: Some(AssemblyElection {
            manager_user_ids: vec!["own-1".into()],
            auditor_user_ids: vec![],
            handover_days: None,
        }),
        budget: None,
    };
    let forbidden = record_fiscal_year_assembly_decision(
        State(state.clone()),
        ctx.clone(),
        Path(2026),
        Json(request.clone()),
    )
    .await
    .unwrap_err()
    .into_response();
    assert_eq!(forbidden.status(), axum::http::StatusCode::FORBIDDEN);
    ctx.permissions.push(Permission::RoleGrant);
    let step_up =
        record_fiscal_year_assembly_decision(State(state.clone()), ctx, Path(2026), Json(request))
            .await
            .unwrap_err()
            .into_response();
    assert_eq!(step_up.status(), axum::http::StatusCode::FORBIDDEN);
    let body = to_bytes(step_up.into_body(), usize::MAX).await.unwrap();
    let json: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(json["error"]["code"], "STEP_UP_REQUIRED");
    assert!(state
        .inner
        .read()
        .await
        .fiscal_year_assembly_decisions
        .is_empty());
}

// covers: SC-07-26-13
#[tokio::test]
async fn site_without_recorded_terms_releases_the_managers_in_office() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    let mut request = RecordFiscalYearAssemblyDecisionRequest {
        outcome: AssemblyDecisionOutcome::Approved,
        decision_id: None,
        decided_on: Some(NaiveDate::from_ymd_opt(2026, 12, 10).unwrap()),
        call_number: Some(1),
        title: None,
        text: None,
        notes: None,
        manager_releases: vec![],
        election: Some(AssemblyElection {
            manager_user_ids: vec!["own-1".into()],
            auditor_user_ids: vec![],
            handover_days: None,
        }),
        budget: None,
    };
    assert!(matches!(
        record_assembly_decision(&state, &manager("mgr-1"), 2026, request.clone(), "no-ibra").await,
        Err(FinanceError::Invalid(_))
    ));
    assert!(state
        .inner
        .read()
        .await
        .fiscal_year_assembly_decisions
        .is_empty());

    let in_office = release_managers(&state).await;
    request.manager_releases = in_office.clone();
    let record = record_assembly_decision(&state, &manager("mgr-1"), 2026, request, "first-terms")
        .await
        .expect("the first election is recorded with the decision");
    assert_eq!(record.manager_releases, in_office);
    assert!(state
        .inner
        .read()
        .await
        .management_terms
        .iter()
        .any(|term| term.user_id == "own-1"));
}

#[tokio::test]
async fn refused_release_prevents_approval_and_year_lock() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    add_accountable_manager(&state).await;
    let request = RecordFiscalYearAssemblyDecisionRequest {
        outcome: AssemblyDecisionOutcome::Approved,
        decision_id: None,
        decided_on: Some(NaiveDate::from_ymd_opt(2026, 12, 10).unwrap()),
        call_number: Some(1),
        title: None,
        text: None,
        notes: None,
        manager_releases: vec![ManagerReleaseDecision {
            manager_user_id: "mgr-1".into(),
            released: false,
        }],
        election: None,
        budget: None,
    };
    assert!(matches!(
        record_assembly_decision(&state, &manager("mgr-1"), 2026, request, "refused-release").await,
        Err(FinanceError::Conflict(_))
    ));
    let inner = state.inner.read().await;
    assert!(inner.fiscal_year_assembly_decisions.is_empty());
    assert_eq!(
        inner
            .fiscal_years
            .iter()
            .find(|year| year.year == 2026)
            .unwrap()
            .state,
        FiscalYearState::Audited
    );
}

// covers: SC-07-26-07
// covers: SC-07-26-08
#[tokio::test]
async fn rejected_year_records_the_election_in_the_same_operation() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    add_accountable_manager(&state).await;
    let request = RecordFiscalYearAssemblyDecisionRequest {
        outcome: AssemblyDecisionOutcome::Rejected,
        decision_id: None,
        decided_on: Some(NaiveDate::from_ymd_opt(2026, 12, 10).unwrap()),
        call_number: Some(1),
        title: None,
        text: None,
        notes: None,
        manager_releases: vec![ManagerReleaseDecision {
            manager_user_id: "mgr-1".into(),
            released: false,
        }],
        election: Some(AssemblyElection {
            manager_user_ids: vec!["own-1".into()],
            auditor_user_ids: vec![],
            handover_days: None,
        }),
        budget: None,
    };
    let record = record_assembly_decision(&state, &manager("mgr-1"), 2026, request, "election")
        .await
        .expect("decision and election recorded");
    let terms = sitepulse_backend::services::management_term_service::site_terms(&state, SITE)
        .await
        .unwrap();
    assert!(terms.iter().any(|term| term.user_id == "own-1"
        && term.role == Role::SiteManager
        && term
            .decision_ref
            .contains(&record.decision_number.to_string())));
    let inner = state.inner.read().await;
    let year = inner
        .fiscal_years
        .iter()
        .find(|year| year.year == 2026)
        .unwrap();
    assert_eq!(year.state, FiscalYearState::Audited);
    assert!(year.rejection_flag);
}

#[tokio::test]
async fn invalid_election_does_not_record_or_lock_the_year() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    add_accountable_manager(&state).await;
    let request = RecordFiscalYearAssemblyDecisionRequest {
        outcome: AssemblyDecisionOutcome::Approved,
        decision_id: None,
        decided_on: Some(NaiveDate::from_ymd_opt(2026, 12, 10).unwrap()),
        call_number: Some(1),
        title: None,
        text: None,
        notes: None,
        manager_releases: vec![ManagerReleaseDecision {
            manager_user_id: "mgr-1".into(),
            released: true,
        }],
        election: Some(AssemblyElection {
            manager_user_ids: vec!["unknown".into()],
            auditor_user_ids: vec![],
            handover_days: None,
        }),
        budget: None,
    };
    assert!(matches!(
        record_assembly_decision(&state, &manager("mgr-1"), 2026, request, "bad-election").await,
        Err(FinanceError::NotFound(_))
    ));
    let inner = state.inner.read().await;
    assert!(inner.fiscal_year_assembly_decisions.is_empty());
    assert_eq!(
        inner
            .fiscal_years
            .iter()
            .find(|year| year.year == 2026)
            .unwrap()
            .state,
        FiscalYearState::Audited
    );
}

// covers: SC-07-26-07
#[tokio::test]
async fn assembly_records_individual_accountable_manager_release_votes() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    {
        let mut inner = state.inner.write().await;
        for id in ["mgr-1", "own-1"] {
            inner.management_terms.push(ManagementTermRecord {
                site_id: SITE.to_string(),
                user_id: id.to_string(),
                role: Role::SiteManager,
                starts_on: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
                ends_before: None,
                decision_ref: "previous election".to_string(),
            });
        }
    }
    let mut request = RecordFiscalYearAssemblyDecisionRequest {
        outcome: AssemblyDecisionOutcome::Rejected,
        decision_id: None,
        decided_on: Some(NaiveDate::from_ymd_opt(2026, 12, 10).unwrap()),
        call_number: Some(1),
        title: None,
        text: None,
        notes: None,
        manager_releases: vec![ManagerReleaseDecision {
            manager_user_id: "mgr-1".into(),
            released: false,
        }],
        election: None,
        budget: None,
    };
    let mut missing = request.clone();
    missing.manager_releases.clear();
    assert!(matches!(
        record_assembly_decision(&state, &manager("mgr-1"), 2026, missing, "missing").await,
        Err(FinanceError::Invalid(_))
    ));
    assert!(matches!(
        record_assembly_decision(
            &state,
            &manager("mgr-1"),
            2026,
            request.clone(),
            "incomplete"
        )
        .await,
        Err(FinanceError::Invalid(_))
    ));
    let mut duplicate = request.clone();
    duplicate
        .manager_releases
        .push(duplicate.manager_releases[0].clone());
    assert!(matches!(
        record_assembly_decision(&state, &manager("mgr-1"), 2026, duplicate, "duplicate").await,
        Err(FinanceError::Invalid(_))
    ));
    let mut outsider = request.clone();
    outsider.manager_releases.push(ManagerReleaseDecision {
        manager_user_id: "aud-1".into(),
        released: true,
    });
    assert!(matches!(
        record_assembly_decision(&state, &manager("mgr-1"), 2026, outsider, "outsider").await,
        Err(FinanceError::Invalid(_))
    ));
    request.manager_releases.push(ManagerReleaseDecision {
        manager_user_id: "own-1".into(),
        released: true,
    });
    let recorded = record_assembly_decision(&state, &manager("mgr-1"), 2026, request, "complete")
        .await
        .expect("individual votes recorded");
    assert_eq!(recorded.manager_releases.len(), 2);
    assert!(!recorded.manager_releases[0].released);
    assert!(recorded.manager_releases[1].released);
    let loaded = get_assembly_decision(&state, SITE, 2026)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(loaded.manager_releases, recorded.manager_releases);
}

// covers: SC-07-26-08
#[tokio::test]
async fn y6_rejected_accounts_do_not_prevent_election_of_new_management() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    let recorded = record_assembly_decision(
        &state,
        &manager("mgr-1"),
        2026,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Rejected,
            decision_id: None,
            decided_on: Some(NaiveDate::from_ymd_opt(2026, 12, 10).unwrap()),
            call_number: Some(1),
            title: None,
            text: None,
            notes: None,
            manager_releases: release_managers(&state).await,
            election: None,
            budget: None,
        },
        "req-y6-election",
    )
    .await
    .expect("rejection recorded");
    let options =
        sitepulse_backend::services::management_term_service::election_options(&state, SITE).await;
    assert!(options
        .decisions
        .iter()
        .any(|decision| decision.decision_id == recorded.decision_id));
    let election = RecordElectionRequest {
        decision_id: recorded.decision_id,
        manager_user_ids: vec!["own-1".to_string()],
        auditor_user_ids: vec![],
        handover_days: None,
    };
    let terms = sitepulse_backend::services::management_term_service::record_election(
        &state,
        &manager("mgr-1"),
        election,
    )
    .await
    .expect("election recorded despite rejection of accounts");
    assert!(terms.terms.iter().any(|term| term.user_id == "own-1"
        && term.role == Role::SiteManager
        && term
            .decision_ref
            .contains(&recorded.decision_number.to_string())));
    let inner = state.inner.read().await;
    let year = inner.fiscal_years.iter().find(|y| y.year == 2026).unwrap();
    assert_eq!(year.state, FiscalYearState::Audited);
    assert!(year.rejection_flag);
}

// covers: SC-07-26-01
// covers: SC-07-26-02
// covers: SC-07-26-03
#[tokio::test]
async fn y4_assembly_approval_locks_year_cascades_t7_and_blocks_reopen_rc8() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    let decided_on = NaiveDate::from_ymd_opt(2026, 12, 10).unwrap();

    let recorded = record_assembly_decision(
        &state,
        &manager("mgr-1"),
        2026,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Approved,
            decision_id: None,
            decided_on: Some(decided_on),
            call_number: Some(1),
            title: None,
            text: None,
            notes: Some("Unanimous approval by assembly".to_string()),
            manager_releases: release_managers(&state).await,
            election: None,
            budget: None,
        },
        "req-y4-1",
    )
    .await
    .expect("Y4 approval should succeed");

    assert_eq!(recorded.outcome, AssemblyDecisionOutcome::Approved);
    assert_eq!(recorded.decision_number, 1);

    {
        let mut inner = state.inner.write().await;
        let mut person = inner
            .users
            .iter()
            .find(|u| u.id == "mgr-1")
            .unwrap()
            .clone();
        person.id = "person-16".into();
        person.full_name = "Former Auditor".into();
        inner.users.push(person);
        let decision = inner.fiscal_year_assembly_decisions.last_mut().unwrap();
        decision.manager_releases.push(ManagerReleaseDecision {
            manager_user_id: "person-16".into(),
            released: true,
        });
        decision.manager_releases.push(ManagerReleaseDecision {
            manager_user_id: "missing".into(),
            released: false,
        });
    }
    let overview = FiscalYearCloseService::new(&state)
        .detail(SITE, 2026)
        .await
        .expect("detail");
    assert_eq!(
        overview
            .overview
            .release_names
            .get("person-16")
            .map(String::as_str),
        Some("Former Auditor")
    );
    assert!(!overview.overview.release_names.contains_key("missing"));
    assert_eq!(overview.overview.state, FiscalYearState::Locked);
    assert!(!overview.overview.rejection_flag);
    assert_eq!(
        overview
            .overview
            .assembly_decision
            .as_ref()
            .map(|d| d.decision_id),
        Some(recorded.decision_id)
    );

    let inner = state.inner.read().await;
    let year_periods: Vec<_> = inner
        .dues_periods
        .iter()
        .filter(|p| p.site_id == SITE && p.period_name.starts_with("2026-"))
        .collect();
    assert_eq!(year_periods.len(), 12);
    assert!(year_periods
        .iter()
        .all(|p| p.status == DuesPeriodStatus::Locked));
    assert!(inner
        .finance
        .decisions
        .iter()
        .any(|d| d.id == recorded.decision_id && d.outcome == "ACCEPTED"));
    assert!(inner
        .finance
        .notifications
        .iter()
        .any(|n| n.category == "FISCAL_YEAR_LOCKED"));
    let period_id = year_periods[0].id.clone();
    drop(inner);

    let reopen_err = BillingPeriodService::new(&state)
        .request_reopen(
            &manager("mgr-1"),
            &period_id,
            RequestPeriodReopen {
                reason: "Late adjustment for vendor invoice".to_string(),
            },
            "req-rc8",
        )
        .await
        .expect_err("FY-5 must refuse reopen of a locked year");
    match reopen_err {
        FinanceError::Conflict(msg) => assert!(msg.contains("RC-8"), "got {msg}"),
        other => panic!("expected Conflict(RC-8), got {other:?}"),
    }
}

// covers: SC-07-26-01
#[tokio::test]
async fn y4_assembly_approval_links_existing_decisions_book_entry() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    let decided_on = NaiveDate::from_ymd_opt(2026, 12, 10).unwrap();
    let book_entry = AssemblyService::new(&state)
        .record_decision(
            &manager("mgr-1"),
            RecordDecisionRequest {
                decided_on,
                title: "2026 yılı ibra kararı".to_string(),
                text: "Yönetim kurulu ibra edildi.".to_string(),
                outcome: Some("ACCEPTED".to_string()),
                linked_budget_id: None,
                attachment_ref: None,
            },
        )
        .await
        .expect("decisions book entry");

    let recorded = record_assembly_decision(
        &state,
        &manager("mgr-1"),
        2026,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Approved,
            decision_id: Some(book_entry.id),
            decided_on: None,
            call_number: Some(2),
            title: None,
            text: None,
            notes: None,
            manager_releases: release_managers(&state).await,
            election: None,
            budget: None,
        },
        "req-y4-link",
    )
    .await
    .expect("linked Y4 approval");

    assert_eq!(recorded.decision_id, book_entry.id);
    assert_eq!(recorded.decision_number, book_entry.decision_number);
    assert_eq!(recorded.call_number, 2);

    let fetched = get_assembly_decision(&state, SITE, 2026)
        .await
        .expect("get assembly decision");
    assert_eq!(fetched.map(|d| d.decision_id), Some(book_entry.id));
}

// covers: SC-07-26-04
// covers: SC-07-26-05
#[tokio::test]
async fn y6_assembly_rejection_flags_audited_year_and_y5_clears_flag() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    let decided_on = NaiveDate::from_ymd_opt(2026, 12, 10).unwrap();

    let rejected = record_assembly_decision(
        &state,
        &manager("mgr-1"),
        2026,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Rejected,
            decision_id: None,
            decided_on: Some(decided_on),
            call_number: Some(1),
            title: None,
            text: None,
            notes: Some("Expense receipts missing".to_string()),
            manager_releases: release_managers(&state).await,
            election: None,
            budget: None,
        },
        "req-y6-1",
    )
    .await
    .expect("Y6 rejection should succeed");

    assert_eq!(rejected.outcome, AssemblyDecisionOutcome::Rejected);

    let detail = FiscalYearCloseService::new(&state)
        .detail(SITE, 2026)
        .await
        .expect("detail");
    assert_eq!(detail.overview.state, FiscalYearState::Audited);
    assert!(detail.overview.rejection_flag);

    {
        let inner = state.inner.read().await;
        assert!(inner
            .dues_periods
            .iter()
            .filter(|p| p.site_id == SITE && p.period_name.starts_with("2026-"))
            .all(|p| p.status == DuesPeriodStatus::Closed));
        assert!(inner
            .finance
            .notifications
            .iter()
            .any(|n| n.category == "FISCAL_YEAR_ASSEMBLY_REJECTED"));
    }

    let period_id = {
        let inner = state.inner.read().await;
        inner
            .dues_periods
            .iter()
            .find(|p| p.site_id == SITE && p.period_name == "2026-12")
            .unwrap()
            .id
            .clone()
    };
    let reopen_req = BillingPeriodService::new(&state)
        .request_reopen(
            &manager("mgr-1"),
            &period_id,
            RequestPeriodReopen {
                reason: "Fix rejected expense".to_string(),
            },
            "req-reopen-y6",
        )
        .await
        .expect("reopen request");
    let auditor = Caller {
        site_id: SITE.to_string(),
        user_id: "aud-1".to_string(),
        email: "aud-1@begonya.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    BillingPeriodService::new(&state)
        .decide_reopen(
            &auditor,
            &reopen_req.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: Some("Approved after Y6 rejection".to_string()),
            },
            false,
            "req-reopen-decide",
        )
        .await
        .expect("Y5 reopen approval");

    let after_y5 = FiscalYearCloseService::new(&state)
        .detail(SITE, 2026)
        .await
        .expect("detail after Y5");
    assert_eq!(after_y5.overview.state, FiscalYearState::Open);
    assert!(!after_y5.overview.rejection_flag);
}

// covers: SC-07-26-06
#[tokio::test]
async fn y4_y6_refuses_non_manager_and_non_audited_states() {
    let state = audited_year_fixture(FiscalYearState::Closed).await;
    let accountant = Caller {
        site_id: SITE.to_string(),
        user_id: "acc-1".to_string(),
        email: "acc-1@begonya.com".to_string(),
        role: Role::Accountant,
        unit_id: None,
    };

    let role_err = record_assembly_decision(
        &state,
        &accountant,
        2026,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Approved,
            decision_id: None,
            decided_on: None,
            call_number: None,
            title: None,
            text: None,
            notes: None,
            manager_releases: release_managers(&state).await,
            election: None,
            budget: None,
        },
        "req-role-err",
    )
    .await
    .expect_err("accountant cannot record assembly decision");
    assert!(matches!(role_err, FinanceError::Forbidden(_)));

    let state_err = record_assembly_decision(
        &state,
        &manager("mgr-1"),
        2026,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Approved,
            decision_id: None,
            decided_on: None,
            call_number: None,
            title: None,
            text: None,
            notes: None,
            manager_releases: release_managers(&state).await,
            election: None,
            budget: None,
        },
        "req-state-err",
    )
    .await
    .expect_err("CLOSED year cannot record assembly decision");
    assert!(matches!(state_err, FinanceError::Conflict(_)));
}
