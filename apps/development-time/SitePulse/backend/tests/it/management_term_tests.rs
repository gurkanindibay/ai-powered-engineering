//! Management terms from the assembly record (#1007, TM-1–TM-4, TM-7, TM-10, TM-12).

use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
};
use chrono::{Datelike, Days, Months, NaiveDate};
use serde_json::{json, Value};
use sitepulse_backend::{
    domain::{fiscal_year::FiscalYearState, FinanceError},
    models::{
        AssemblyDecisionOutcome, AuthProvider, FiscalYearRecord, RecordDecisionRequest,
        RecordFiscalYearAssemblyDecisionRequest, Role, User,
    },
    services::{
        assembly_service::AssemblyService, finance_common::Caller,
        fiscal_year_assembly_service::record_assembly_decision, management_term_service as terms,
        notification_service::NotificationService, profile_service,
    },
    state::AppState,
};
use tower::ServiceExt;

use crate::billing_period_lifecycle_tests::{fixture, SITE};

fn account(id: &str, role: Role) -> User {
    User {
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
        created_at: "2020-01-01T00:00:00Z".parse().expect("fixed instant"),
        person_id: None,
    }
}

pub(crate) async fn site() -> AppState {
    let state = fixture(
        sitepulse_backend::models::DuesPeriodStatus::Closed,
        "200.00",
        "0.00",
    )
    .await;
    let mut inner = state.inner.write().await;
    inner.users.retain(|u| u.site_id != SITE);
    for (id, role) in [
        ("old-mgr", Role::SiteManager),
        ("old-aud", Role::Auditor),
        ("new-mgr", Role::HomeResident),
        ("new-aud", Role::HomeResident),
    ] {
        inner.users.push(account(id, role));
    }
    drop(inner);
    state
}

pub(crate) fn chair(user: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user.to_string(),
        email: format!("{user}@begonya.com"),
        role: Role::SiteManager,
        unit_id: None,
    }
}

pub(crate) async fn elect(
    state: &AppState,
    on: NaiveDate,
    managers: &[&str],
    auditors: &[&str],
) -> Result<(), FinanceError> {
    let decision = AssemblyService::new(state)
        .record_decision(
            &chair("old-mgr"),
            serde_json::from_value::<RecordDecisionRequest>(json!({
                "title": "Yönetici ve denetçi seçimi",
                "text": "Genel kurul seçimi",
                "decided_on": on,
            }))
            .expect("decision request"),
        )
        .await
        .expect("decision recorded");
    let request = serde_json::from_value(json!({
        "decision_id": decision.id,
        "manager_user_ids": managers,
        "auditor_user_ids": auditors,
    }))
    .expect("election request");
    terms::record_election(state, &chair("old-mgr"), request)
        .await
        .map(|_| ())
}

pub(crate) async fn roles_of(state: &AppState, id: &str) -> Vec<Role> {
    let user = state
        .inner
        .read()
        .await
        .users
        .iter()
        .find(|u| u.id == id)
        .cloned()
        .expect("user");
    profile_service::held_profiles(state, &user)
        .await
        .expect("profiles")
        .into_iter()
        .map(|p| p.role)
        .collect()
}

pub(crate) async fn today(state: &AppState) -> NaiveDate {
    state.clock.today_in("Europe/Istanbul")
}

// covers: SC-11-12-24
#[tokio::test]
async fn election_options_exclude_synthetic_duplicates_and_superseded_decisions() {
    let state = site().await;
    let date = today(&state).await;
    let previous = date.pred_opt().expect("previous date");
    let decision = |on| {
        serde_json::from_value::<RecordDecisionRequest>(json!({
            "title": "Election", "text": "Election decision", "decided_on": on
        }))
        .expect("decision request")
    };
    AssemblyService::new(&state)
        .record_decision(
            &chair("old-mgr"),
            decision(previous.pred_opt().expect("older date")),
        )
        .await
        .expect("previous decision");
    elect(&state, previous, &["new-mgr"], &["new-aud"])
        .await
        .expect("election");
    let newer = AssemblyService::new(&state)
        .record_decision(&chair("old-mgr"), decision(date))
        .await
        .expect("newer decision");
    {
        let mut inner = state.inner.write().await;
        inner.users.push(account("person-16", Role::HomeResident));
        inner.users.push(account("new-mgr", Role::HomeResident));
    }
    let options = terms::election_options(&state, SITE).await;
    assert_eq!(options.decisions.len(), 1);
    assert_eq!(options.decisions[0].decision_id, newer.id);
    assert!(!options.candidates.iter().any(|c| c.user_id == "person-16"));
    assert_eq!(
        options
            .candidates
            .iter()
            .filter(|c| c.user_id == "new-mgr")
            .count(),
        1
    );
}

#[tokio::test]
async fn auditor_election_preserves_decisions_available_for_manager() {
    let state = site().await;
    elect(&state, today(&state).await, &[], &["new-aud"])
        .await
        .expect("auditor election");
    let options = terms::election_options(&state, SITE).await;
    assert_eq!(options.decisions.len(), 1);
}

#[tokio::test]
async fn ordinary_rejected_decision_cannot_elect_management() {
    let state = site().await;
    let decision = AssemblyService::new(&state)
        .record_decision(
            &chair("old-mgr"),
            serde_json::from_value(json!({
                "title": "Election",
                "text": "The election was rejected",
                "decided_on": today(&state).await,
                "outcome": "REJECTED"
            }))
            .expect("decision request"),
        )
        .await
        .expect("decision recorded");
    let request = serde_json::from_value(json!({
        "decision_id": decision.id,
        "manager_user_ids": ["new-mgr"]
    }))
    .expect("election request");
    let options = terms::election_options(&state, SITE).await;
    assert!(!options
        .decisions
        .iter()
        .any(|option| option.decision_id == decision.id));
    let result = terms::record_election(&state, &chair("old-mgr"), request).await;
    assert!(matches!(result, Err(FinanceError::Conflict(_))));
    assert!(terms::site_terms(&state, SITE).await.unwrap().is_empty());
}

/// A date inside last fiscal year, so that year was served by the old holders.
async fn this_january(state: &AppState) -> NaiveDate {
    NaiveDate::from_ymd_opt(today(state).await.year(), 1, 1).unwrap()
}

// covers: SC-11-12-03
#[tokio::test]
async fn election_dates_move_access_without_a_manual_step() {
    let state = site().await;
    let tomorrow = today(&state).await.checked_add_days(Days::new(1)).unwrap();
    // The decisions book cannot hold a future date, so the term is set directly.
    elect(&state, today(&state).await, &["new-mgr"], &["new-aud"])
        .await
        .expect("election");
    {
        let mut inner = state.inner.write().await;
        for term in &mut inner.management_terms {
            if term.ends_before.is_some() {
                term.ends_before = Some(tomorrow);
            } else {
                term.starts_on = tomorrow;
            }
        }
    }
    assert!(!roles_of(&state, "new-mgr")
        .await
        .contains(&Role::SiteManager));
    assert!(roles_of(&state, "old-mgr")
        .await
        .contains(&Role::SiteManager));

    let mut inner = state.inner.write().await;
    for term in &mut inner.management_terms {
        if term.ends_before.is_some() {
            term.ends_before = Some(tomorrow.pred_opt().unwrap());
        } else {
            term.starts_on = tomorrow.pred_opt().unwrap();
        }
    }
    drop(inner);
    assert!(roles_of(&state, "new-mgr")
        .await
        .contains(&Role::SiteManager));
    assert!(roles_of(&state, "new-aud").await.contains(&Role::Auditor));
}

// covers: SC-11-12-02
#[tokio::test]
async fn fiscal_year_lists_who_was_accountable_and_when() {
    let state = site().await;
    let handover = this_january(&state).await;
    elect(&state, handover, &["new-mgr"], &["new-aud"])
        .await
        .expect("election");
    let last_year = terms::accountable(&state, SITE, handover.year() - 1)
        .await
        .expect("accountable");
    let ids: Vec<_> = last_year.iter().map(|t| t.user_id.as_str()).collect();
    assert!(ids.contains(&"old-mgr") && ids.contains(&"old-aud"));
    assert!(!ids.contains(&"new-mgr"));
    assert!(last_year.iter().all(|t| t.to < handover));
}

// covers: SC-11-12-04
#[tokio::test]
async fn outgoing_manager_keeps_only_the_unlocked_year_they_served() {
    let state = site().await;
    let handover = this_january(&state).await;
    elect(&state, handover, &["new-mgr"], &[])
        .await
        .expect("election");
    let served = handover.year() - 1;
    let years = |state: AppState| async move {
        terms::describe(&state, SITE).await.expect("terms");
        roles_of(&state, "old-mgr").await
    };
    assert!(years(state.clone()).await.contains(&Role::SiteManager));

    let token = crate::support::token(&state, "old-mgr", Role::SiteManager, SITE, None).await;
    let app = sitepulse_backend::app::build_router(state.clone());
    let status = |path: String| {
        let app = app.clone();
        let token = token.clone();
        async move {
            app.oneshot(
                Request::builder()
                    .uri(path)
                    .header("Authorization", format!("Bearer {token}"))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap()
            .status()
        }
    };
    assert_ne!(
        status(format!("/api/v1/fiscal-years/{served}")).await,
        StatusCode::FORBIDDEN
    );
    for path in [
        format!("/api/v1/fiscal-years/{}", served + 1),
        "/api/v1/management-terms".to_string(),
        "/api/v1/site-admin/persons".to_string(),
    ] {
        assert_eq!(status(path).await, StatusCode::FORBIDDEN);
    }

    // Locking every served year ends the access.
    let mut inner = state.inner.write().await;
    for number in 2019..=served {
        inner
            .fiscal_years
            .push(sitepulse_backend::models::FiscalYearRecord {
                id: format!("fy-{number}"),
                site_id: SITE.to_string(),
                year: number,
                start_month: 1,
                start_date: NaiveDate::from_ymd_opt(number, 1, 1).unwrap(),
                end_date: NaiveDate::from_ymd_opt(number, 12, 31).unwrap(),
                state: sitepulse_backend::domain::FiscalYearState::Locked,
                snapshot_voided: false,
                audit_signature_voided: false,
                rejection_flag: false,
            });
    }
    drop(inner);
    // The seat stays for the handover until it is acknowledged (#1010).
    assert!(roles_of(&state, "old-mgr")
        .await
        .contains(&Role::SiteManager));
    let handover =
        sitepulse_backend::services::management_handover_service::list(&state, &chair("old-mgr"))
            .await
            .expect("handovers")
            .handovers[0]
            .handover
            .id;
    sitepulse_backend::services::management_handover_service::acknowledge(
        &state,
        &chair("old-mgr"),
        handover,
    )
    .await
    .expect("acknowledged");
    assert!(!roles_of(&state, "old-mgr")
        .await
        .contains(&Role::SiteManager));
}

// covers: SC-11-12-05
#[tokio::test]
async fn only_the_auditor_who_served_the_year_may_sign_it() {
    let state = site().await;
    let handover = this_january(&state).await;
    elect(&state, handover, &[], &["new-aud"])
        .await
        .expect("election");
    assert!(roles_of(&state, "old-aud").await.contains(&Role::Auditor));
    let app = sitepulse_backend::app::build_router(state.clone());
    let sign = |token: String| {
        let app = app.clone();
        let year = handover.year() - 1;
        async move {
            let response = app
                .oneshot(
                    Request::builder()
                        .method("POST")
                        .uri(format!("/api/v1/fiscal-years/{year}/audit-report/sign"))
                        .header("Authorization", format!("Bearer {token}"))
                        .header("content-type", "application/json")
                        .body(Body::from(r#"{"vote":"APPROVE"}"#))
                        .unwrap(),
                )
                .await
                .unwrap();
            let status = response.status();
            let body = to_bytes(response.into_body(), 4096).await.unwrap();
            (
                status,
                serde_json::from_slice::<Value>(&body).unwrap_or_default(),
            )
        }
    };
    let new = crate::support::token(&state, "new-aud", Role::Auditor, SITE, None).await;
    let (status, body) = sign(new).await;
    assert_eq!(status, StatusCode::FORBIDDEN, "{body}");
    // The old auditor passes the term check; this fixture has no closed year to sign.
    let old = crate::support::token(&state, "old-aud", Role::Auditor, SITE, None).await;
    let (status, body) = sign(old).await;
    assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
}

// covers: SC-11-12-06
#[tokio::test]
async fn re_election_starts_a_new_term_and_keeps_access() {
    let state = site().await;
    elect(&state, this_january(&state).await, &["old-mgr"], &[])
        .await
        .expect("election");
    let recorded = terms::site_terms(&state, SITE).await.expect("terms");
    assert_eq!(recorded.len(), 2);
    assert!(roles_of(&state, "old-mgr")
        .await
        .contains(&Role::SiteManager));
    assert!(matches!(
        elect(&state, this_january(&state).await, &["new-mgr"], &[]).await,
        Err(FinanceError::Conflict(_))
    ));
}

// covers: SC-11-12-07
#[tokio::test]
async fn management_stays_in_office_with_a_warning_when_no_assembly_is_held() {
    #[derive(Debug)]
    struct FixedClock(chrono::DateTime<chrono::Utc>);
    impl sitepulse_backend::domain::clock::Clock for FixedClock {
        fn now(&self) -> chrono::DateTime<chrono::Utc> {
            self.0
        }
    }
    let state = site().await.with_clock(std::sync::Arc::new(FixedClock(
        "2024-06-15T12:00:00Z".parse().unwrap(),
    )));
    let long_ago = today(&state)
        .await
        .checked_sub_months(Months::new(15))
        .unwrap();
    elect(&state, long_ago, &["new-mgr"], &["new-aud"])
        .await
        .expect("election");
    let described = terms::describe(&state, SITE).await.expect("terms");
    assert!(described.assembly_overdue);
    assert_eq!(described.warning.as_deref(), Some("ASSEMBLY_OVERDUE"));
    assert!(roles_of(&state, "new-mgr")
        .await
        .contains(&Role::SiteManager));

    terms::set_term_years(&state, SITE, 2)
        .await
        .expect("setting");
    assert!(
        !terms::describe(&state, SITE)
            .await
            .expect("terms")
            .assembly_overdue
    );
}

// covers: SC-11-12-09
#[tokio::test]
async fn term_length_defaults_to_one_year_and_allows_two() {
    let state = site().await;
    assert_eq!(terms::term_years(&state, SITE).await.expect("years"), 1);
    assert!(matches!(
        terms::set_term_years(&state, SITE, 3).await,
        Err(FinanceError::Invalid(_))
    ));
}

#[tokio::test]
async fn assembly_deadline_uses_fiscal_year_and_requires_a_cited_override() {
    use sitepulse_backend::models::AssemblyScheduleSettings;
    let state = site().await;
    let year = today(&state).await.year();
    elect(
        &state,
        NaiveDate::from_ymd_opt(year, 1, 1).unwrap(),
        &["new-mgr"],
        &[],
    )
    .await
    .expect("election");
    let initial = terms::describe(&state, SITE).await.unwrap();
    assert_eq!(
        initial.assembly_deadline,
        NaiveDate::from_ymd_opt(year + 1, 1, 31)
    );
    assert!(matches!(
        terms::set_assembly_schedule(
            &state,
            SITE,
            AssemblyScheduleSettings {
                plan_month: Some(3),
                plan_article: None,
            }
        )
        .await,
        Err(FinanceError::Invalid(_))
    ));
    terms::set_assembly_schedule(
        &state,
        SITE,
        AssemblyScheduleSettings {
            plan_month: Some(3),
            plan_article: Some("Article 12".into()),
        },
    )
    .await
    .unwrap();
    let revised = terms::describe(&state, SITE).await.unwrap();
    assert_eq!(
        revised.assembly_deadline,
        NaiveDate::from_ymd_opt(year + 1, 3, 31)
    );
    assert_eq!(
        revised.assembly_schedule.plan_article.as_deref(),
        Some("Article 12")
    );
    terms::set_assembly_schedule(&state, SITE, AssemblyScheduleSettings::default())
        .await
        .unwrap();
    assert_eq!(
        terms::describe(&state, SITE)
            .await
            .unwrap()
            .assembly_deadline,
        initial.assembly_deadline
    );
}

#[tokio::test]
async fn an_open_term_counts_for_every_later_fiscal_year() {
    let state = site().await;
    let long_ago = today(&state)
        .await
        .checked_sub_months(Months::new(48))
        .unwrap();
    elect(&state, long_ago, &[], &["new-aud"])
        .await
        .expect("election");
    let last_year = terms::accountable(&state, SITE, today(&state).await.year() - 1)
        .await
        .expect("accountable");
    assert_eq!(last_year.len(), 1);
    assert_eq!(last_year[0].user_id, "new-aud");
}

#[tokio::test]
async fn one_person_cannot_manage_and_audit() {
    let state = site().await;
    assert!(matches!(
        elect(&state, today(&state).await, &["old-aud"], &[]).await,
        Err(FinanceError::Conflict(_))
    ));
}

// covers: SC-11-12-08
#[tokio::test]
async fn a_two_year_term_has_each_fiscal_year_approved_on_its_own() {
    let state = site().await;
    terms::set_term_years(&state, SITE, 2)
        .await
        .expect("setting");
    let first = this_january(&state).await.year() - 1;
    let start = NaiveDate::from_ymd_opt(first, 1, 1).unwrap();
    elect(&state, start, &["new-mgr"], &["new-aud"])
        .await
        .expect("election");
    {
        let mut inner = state.inner.write().await;
        for year in [first, first + 1] {
            inner.fiscal_years.push(FiscalYearRecord {
                id: format!("fy-{year}"),
                site_id: SITE.to_string(),
                year,
                start_month: 1,
                start_date: NaiveDate::from_ymd_opt(year, 1, 1).unwrap(),
                end_date: NaiveDate::from_ymd_opt(year, 12, 31).unwrap(),
                state: FiscalYearState::Audited,
                snapshot_voided: false,
                audit_signature_voided: false,
                rejection_flag: false,
            });
        }
    }
    for year in [first, first + 1] {
        let accountable = terms::accountable(&state, SITE, year)
            .await
            .expect("accountable");
        assert!(
            accountable
                .iter()
                .any(|a| a.user_id == "new-mgr" && a.to.year() == year),
            "{accountable:?}"
        );
    }

    let approve = |year: i32| {
        let state = state.clone();
        async move {
            let decided_on = today(&state).await;
            let mut managers: Vec<String> = terms::accountable(&state, SITE, year)
                .await
                .expect("accountable managers")
                .into_iter()
                .filter(|term| term.role == Role::SiteManager)
                .map(|term| term.user_id)
                .collect();
            managers.sort();
            managers.dedup();
            record_assembly_decision(
                &state,
                &chair("new-mgr"),
                year,
                RecordFiscalYearAssemblyDecisionRequest {
                    outcome: AssemblyDecisionOutcome::Approved,
                    decision_id: None,
                    decided_on: Some(decided_on),
                    call_number: Some(1),
                    title: None,
                    text: None,
                    notes: None,
                    manager_releases: managers
                        .into_iter()
                        .map(
                            |manager_user_id| sitepulse_backend::models::ManagerReleaseDecision {
                                manager_user_id,
                                released: true,
                            },
                        )
                        .collect(),
                    election: None,
                    budget: None,
                },
                &format!("req-{year}"),
            )
            .await
            .expect("assembly approval");
        }
    };
    let states = || async {
        state
            .inner
            .read()
            .await
            .fiscal_years
            .iter()
            .filter(|y| y.site_id == SITE && (first..=first + 1).contains(&y.year))
            .map(|y| y.state)
            .collect::<Vec<_>>()
    };
    approve(first).await;
    assert_eq!(
        states().await,
        [FiscalYearState::Locked, FiscalYearState::Audited]
    );
    approve(first + 1).await;
    assert_eq!(
        states().await,
        [FiscalYearState::Locked, FiscalYearState::Locked]
    );
}

// covers: SC-11-12-03
#[tokio::test]
async fn staff_notices_go_to_the_manager_in_office() {
    let state = site().await;
    elect(&state, today(&state).await, &["new-mgr"], &[])
        .await
        .expect("election");
    let sent = NotificationService::new(&state)
        .notify_staff(SITE, "TERM_CHECK", "Subject", "Body", "term-check")
        .await
        .expect("notices");
    assert_eq!(sent.len(), 1);
    assert!(sent[0].dedupe_key.ends_with(":new-mgr"), "{sent:?}");

    let options = terms::election_options(&state, SITE).await;
    assert_eq!(options.decisions.len(), 1);
    assert!(options.candidates.iter().any(|c| c.user_id == "new-mgr"));
    let described = terms::describe(&state, SITE).await.expect("overview");
    assert_eq!(described.names["new-mgr"], "User new-mgr");
}

async fn elect_with_handover(
    state: &AppState,
    on: NaiveDate,
    managers: &[&str],
    auditors: &[&str],
    handover_days: Option<u16>,
) -> Result<(), FinanceError> {
    let decision = AssemblyService::new(state)
        .record_decision(
            &chair("old-mgr"),
            serde_json::from_value::<RecordDecisionRequest>(json!({
                "title": "Yönetici devri seçimi",
                "text": "Genel kurul seçimi",
                "decided_on": on,
            }))
            .expect("decision request"),
        )
        .await
        .expect("decision recorded");
    let request = serde_json::from_value(json!({
        "decision_id": decision.id,
        "manager_user_ids": managers,
        "auditor_user_ids": auditors,
        "handover_days": handover_days,
    }))
    .expect("election request");
    terms::record_election(state, &chair("old-mgr"), request)
        .await
        .map(|_| ())
}

#[tokio::test]
async fn when_election_has_handover_overlap_then_both_managers_stay_active_until_expiry() {
    let state = site().await;
    let on = today(&state).await;
    elect_with_handover(&state, on, &["new-mgr"], &[], Some(7))
        .await
        .expect("election with handover");

    let site_terms = terms::site_terms(&state, SITE).await.expect("terms");
    let old_term = site_terms
        .iter()
        .find(|t| t.user_id == "old-mgr" && t.role == Role::SiteManager)
        .expect("old-mgr term");
    let expected_end = on + Days::new(7);
    assert_eq!(old_term.ends_before, Some(expected_end));
    assert!(roles_of(&state, "old-mgr")
        .await
        .contains(&Role::SiteManager));
    assert!(roles_of(&state, "new-mgr")
        .await
        .contains(&Role::SiteManager));

    let app = sitepulse_backend::app::build_router(state.clone());
    let old_token = crate::support::token(&state, "old-mgr", Role::SiteManager, SITE, None).await;
    let new_token = crate::support::token(&state, "new-mgr", Role::SiteManager, SITE, None).await;

    for token in [&old_token, &new_token] {
        let resp = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri("/api/v1/fiscal-years")
                    .header("Authorization", format!("Bearer {token}"))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
    }
}

#[tokio::test]
async fn when_incoming_manager_completes_handover_then_outgoing_term_ends_immediately() {
    let state = site().await;
    let on = today(&state).await;
    elect_with_handover(&state, on, &["new-mgr"], &[], Some(14))
        .await
        .expect("election with handover");

    // Outgoing manager cannot complete takeover on incoming manager (with or without target_user_id).
    for target in [None, Some("new-mgr".to_string())] {
        let err = sitepulse_backend::services::management_handover_service::complete_handover(
            &state,
            &chair("old-mgr"),
            target,
        )
        .await
        .expect_err("outgoing cannot revoke incoming open term");
        assert!(matches!(err, FinanceError::Forbidden(_)), "{err:?}");
    }
    let before = terms::describe(&state, SITE).await.expect("overview");
    assert_eq!(
        before
            .terms
            .iter()
            .find(|t| t.user_id == "new-mgr" && t.role == Role::SiteManager)
            .expect("new-mgr term")
            .ends_before,
        None
    );

    let app = sitepulse_backend::app::build_router(state.clone());
    let old_token = crate::support::token(&state, "old-mgr", Role::SiteManager, SITE, None).await;
    let new_token = crate::support::token(&state, "new-mgr", Role::SiteManager, SITE, None).await;

    // Without step-up, endpoint returns 403 STEP_UP_REQUIRED.
    let no_step_up = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/management-terms/handover-complete")
                .header("Authorization", format!("Bearer {new_token}"))
                .header("Content-Type", "application/json")
                .body(Body::from("{}"))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(no_step_up.status(), StatusCode::FORBIDDEN);

    let now = state.clock.now();
    for session in state.security.lock().await.sessions.values_mut() {
        if session.user_id == "new-mgr" {
            session.stepped_up_at = Some(now);
        }
    }

    // Incoming manager completes takeover via HTTP endpoint.
    let complete_resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/management-terms/handover-complete")
                .header("Authorization", format!("Bearer {new_token}"))
                .header("Content-Type", "application/json")
                .body(Body::from("{}"))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(complete_resp.status(), StatusCode::OK);

    let updated = terms::describe(&state, SITE).await.expect("overview");
    let old_term = updated
        .terms
        .iter()
        .find(|t| t.user_id == "old-mgr" && t.role == Role::SiteManager)
        .expect("old-mgr term");
    assert_eq!(old_term.ends_before, Some(on));

    // Outgoing manager immediately loses full fiscal-year list access (403),
    // while incoming manager keeps full access (200).
    let old_fy = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/fiscal-years")
                .header("Authorization", format!("Bearer {old_token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(old_fy.status(), StatusCode::FORBIDDEN);

    let new_fy = app
        .oneshot(
            Request::builder()
                .uri("/api/v1/fiscal-years")
                .header("Authorization", format!("Bearer {new_token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(new_fy.status(), StatusCode::OK);
}

#[tokio::test]
async fn when_handover_days_exceeds_limit_then_election_is_rejected() {
    let state = site().await;
    let on = today(&state).await;
    let err = elect_with_handover(&state, on, &["new-mgr"], &[], Some(31))
        .await
        .expect_err("handover > 30 days should fail");
    assert!(matches!(err, FinanceError::Invalid(_)), "{err:?}");
}

#[tokio::test]
async fn when_same_manager_is_re_elected_with_handover_days_then_no_duplicate_open_term() {
    let state = site().await;
    let on = today(&state).await;
    elect_with_handover(&state, on, &["old-mgr", "new-mgr"], &[], Some(7))
        .await
        .expect("re-election with handover");

    let site_terms = terms::site_terms(&state, SITE).await.expect("terms");
    let old_mgr_terms: Vec<_> = site_terms
        .iter()
        .filter(|t| t.user_id == "old-mgr" && t.role == Role::SiteManager)
        .collect();
    assert_eq!(old_mgr_terms.len(), 2);
    assert_eq!(old_mgr_terms[0].ends_before, Some(on));
    assert_eq!(old_mgr_terms[1].starts_on, on);
    assert_eq!(old_mgr_terms[1].ends_before, None);
}

#[tokio::test]
async fn when_co_manager_targeted_for_handover_completion_then_open_term_is_rejected() {
    let state = site().await;
    state
        .inner
        .write()
        .await
        .users
        .push(account("co-mgr", Role::HomeResident));
    let on = today(&state).await;
    elect_with_handover(&state, on, &["new-mgr", "co-mgr"], &[], Some(7))
        .await
        .expect("multi-manager election with handover");

    let err = sitepulse_backend::services::management_handover_service::complete_handover(
        &state,
        &chair("new-mgr"),
        Some("co-mgr".to_string()),
    )
    .await
    .expect_err("cannot revoke co-manager open term");
    assert!(matches!(err, FinanceError::NotFound(_)), "{err:?}");

    let described = terms::describe(&state, SITE).await.expect("overview");
    assert_eq!(
        described
            .terms
            .iter()
            .find(|t| t.user_id == "co-mgr" && t.role == Role::SiteManager)
            .expect("co-mgr term")
            .ends_before,
        None
    );
}

// covers: SC-11-12-21
#[tokio::test]
async fn when_backdated_election_has_handover_overlap_then_ends_before_anchors_on_today() {
    let state = site().await;
    let site_today = today(&state).await;
    let elected_on = site_today - Days::new(10);
    elect_with_handover(&state, elected_on, &["new-mgr"], &[], Some(7))
        .await
        .expect("backdated election with handover");

    let site_terms = terms::site_terms(&state, SITE).await.expect("terms");
    let old_term = site_terms
        .iter()
        .find(|t| t.user_id == "old-mgr" && t.role == Role::SiteManager)
        .expect("old-mgr term");
    assert_eq!(old_term.ends_before, Some(site_today + Days::new(7)));
    assert!(roles_of(&state, "old-mgr")
        .await
        .contains(&Role::SiteManager));
    assert!(roles_of(&state, "new-mgr")
        .await
        .contains(&Role::SiteManager));

    let app = sitepulse_backend::app::build_router(state.clone());
    let old_token = crate::support::token(&state, "old-mgr", Role::SiteManager, SITE, None).await;
    let resp = app
        .oneshot(
            Request::builder()
                .uri("/api/v1/fiscal-years")
                .header("Authorization", format!("Bearer {old_token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

// covers: SC-11-12-22
#[tokio::test]
async fn when_handover_completed_then_auth_me_and_login_omit_expired_manager_permissions() {
    let state = site().await;
    let password_hash =
        sitepulse_backend::services::auth_service::hash_password("Pass123!").expect("hash");
    {
        let mut inner = state.inner.write().await;
        if let Some(old_mgr) = inner.users.iter_mut().find(|u| u.id == "old-mgr") {
            old_mgr.password_hash = Some(password_hash);
        }
    }

    let on = today(&state).await;
    elect_with_handover(&state, on, &["new-mgr"], &[], Some(14))
        .await
        .expect("election with handover");

    let app = sitepulse_backend::app::build_router(state.clone());
    let old_token = crate::support::token(&state, "old-mgr", Role::SiteManager, SITE, None).await;
    let new_token = crate::support::token(&state, "new-mgr", Role::SiteManager, SITE, None).await;

    // During handover overlap, outgoing manager still holds manager permissions.
    let before_me = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/auth/me")
                .header("Authorization", format!("Bearer {old_token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(before_me.status(), StatusCode::OK);
    let before_json: Value =
        serde_json::from_slice(&to_bytes(before_me.into_body(), 16384).await.unwrap()).unwrap();
    assert!(before_json["permissions"]
        .as_array()
        .unwrap()
        .iter()
        .any(|p| p == "SITE_MANAGE"));

    // Incoming manager completes handover (`Devri tamamla`).
    let now = state.clock.now();
    for session in state.security.lock().await.sessions.values_mut() {
        if session.user_id == "new-mgr" {
            session.stepped_up_at = Some(now);
        }
    }
    let complete_resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/management-terms/handover-complete")
                .header("Authorization", format!("Bearer {new_token}"))
                .header("Content-Type", "application/json")
                .body(Body::from("{}"))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(complete_resp.status(), StatusCode::OK);

    // Outgoing manager's `GET /api/v1/auth/me` omits expired manager permissions.
    let after_me = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/auth/me")
                .header("Authorization", format!("Bearer {old_token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(after_me.status(), StatusCode::OK);
    let after_json: Value =
        serde_json::from_slice(&to_bytes(after_me.into_body(), 16384).await.unwrap()).unwrap();
    assert_eq!(after_json["permissions"].as_array().unwrap().len(), 0);
    assert_eq!(
        after_json["permission_descriptions"]
            .as_array()
            .unwrap()
            .len(),
        0
    );

    // Outgoing manager's login response also omits expired manager permissions.
    let login_resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/auth/login")
                .header("Content-Type", "application/json")
                .body(Body::from(
                    json!({
                        "email": "old-mgr@begonya.com",
                        "password": "Pass123!"
                    })
                    .to_string(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(login_resp.status(), StatusCode::OK);
    let login_json: Value =
        serde_json::from_slice(&to_bytes(login_resp.into_body(), 16384).await.unwrap()).unwrap();
    assert_eq!(
        login_json["user"]["permissions"].as_array().unwrap().len(),
        0
    );

    // Incoming manager retains full manager permissions.
    let new_me = app
        .oneshot(
            Request::builder()
                .uri("/api/v1/auth/me")
                .header("Authorization", format!("Bearer {new_token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(new_me.status(), StatusCode::OK);
    let new_json: Value =
        serde_json::from_slice(&to_bytes(new_me.into_body(), 16384).await.unwrap()).unwrap();
    assert!(new_json["permissions"]
        .as_array()
        .unwrap()
        .iter()
        .any(|p| p == "SITE_MANAGE"));
}
