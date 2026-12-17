//! Handover of a management term and its acknowledgements (#1010, TM-6–TM-8).

use axum::{
    body::Body,
    http::{Request, StatusCode},
};
use chrono::{Datelike, Days, NaiveDate};
use rust_decimal::Decimal;
use sitepulse_backend::{
    domain::{fiscal_year::FiscalYearState, FinanceError},
    models::{
        AssemblyDecisionOutcome, AssemblyElection, FiscalYearRecord, HandoverKind, HandoverSide,
        ManagementHandoverView, ManagerReleaseDecision, RecordFiscalYearAssemblyDecisionRequest,
        Role,
    },
    services::{
        finance_common::Caller, fiscal_year_assembly_service::record_assembly_decision,
        management_handover_service as handovers,
    },
    state::AppState,
};
use tower::ServiceExt;

use crate::billing_period_lifecycle_tests::SITE;
use crate::management_term_tests::{chair, elect, roles_of, site, today};

/// Someone who is not a manager or auditor, so every handover is theirs to read.
fn viewer() -> Caller {
    Caller {
        role: Role::Accountant,
        ..chair("viewer")
    }
}

async fn all(state: &AppState) -> Vec<ManagementHandoverView> {
    handovers::list(state, &viewer())
        .await
        .expect("list")
        .handovers
}

async fn lock_every_year(state: &AppState) {
    let last = today(state).await.year() + 1;
    let mut inner = state.inner.write().await;
    for number in 2019..=last {
        inner.fiscal_years.push(FiscalYearRecord {
            id: format!("fy-{number}"),
            site_id: SITE.to_string(),
            year: number,
            start_month: 1,
            start_date: NaiveDate::from_ymd_opt(number, 1, 1).unwrap(),
            end_date: NaiveDate::from_ymd_opt(number, 12, 31).unwrap(),
            state: FiscalYearState::Locked,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
    }
}

// covers: SC-11-12-17
#[tokio::test]
async fn a_mid_term_change_records_an_interim_handover_and_leaves_the_year_open() {
    let state = site().await;
    let on = today(&state).await;
    elect(&state, on, &["new-mgr"], &[])
        .await
        .expect("election");

    let list = all(&state).await;
    assert_eq!(list.len(), 1);
    let handover = &list[0].handover;
    assert_eq!(handover.kind, HandoverKind::Interim);
    assert_eq!(handover.handover_date, on);
    assert_eq!(handover.snapshot.as_of, on);
    assert!(!list[0].acknowledged);
    let side = |id: &str| {
        handover
            .parties
            .iter()
            .find(|p| p.user_id == id)
            .map(|p| p.side)
    };
    assert_eq!(side("old-mgr"), Some(HandoverSide::Outgoing));
    assert_eq!(side("new-mgr"), Some(HandoverSide::Incoming));
    assert!(handover.parties.iter().all(|p| !p.full_name.is_empty()));
    // The change does not close any year.
    assert!(state
        .inner
        .read()
        .await
        .fiscal_years
        .iter()
        .all(|y| y.state != FiscalYearState::Locked));
}

// covers: SC-11-12-11
#[tokio::test]
async fn the_outgoing_and_incoming_managers_each_acknowledge_the_handover() {
    let state = site().await;
    elect(&state, today(&state).await, &["new-mgr"], &[])
        .await
        .expect("election");
    let id = all(&state).await[0].handover.id;

    let first = handovers::acknowledge(&state, &chair("old-mgr"), id)
        .await
        .expect("outgoing acknowledges");
    assert!(!first.acknowledged);
    let again = handovers::acknowledge(&state, &chair("old-mgr"), id)
        .await
        .expect("repeating changes nothing");
    assert!(!again.acknowledged);
    let stamped = |view: &ManagementHandoverView| {
        view.handover
            .parties
            .iter()
            .find(|p| p.user_id == "old-mgr")
            .and_then(|p| p.acknowledged_at)
    };
    assert_eq!(stamped(&first), stamped(&again));

    let done = handovers::acknowledge(&state, &chair("new-mgr"), id)
        .await
        .expect("incoming acknowledges");
    assert!(done.acknowledged);
    assert!(done
        .handover
        .parties
        .iter()
        .all(|p| p.acknowledged_at.is_some()));
}

// covers: SC-11-12-12
#[tokio::test]
async fn only_the_people_named_on_a_handover_can_acknowledge_it() {
    let state = site().await;
    elect(&state, today(&state).await, &["new-mgr"], &[])
        .await
        .expect("election");
    let id = all(&state).await[0].handover.id;
    assert!(matches!(
        handovers::acknowledge(&state, &chair("new-aud"), id).await,
        Err(FinanceError::Forbidden(_))
    ));
    assert!(matches!(
        handovers::acknowledge(&state, &chair("old-mgr"), id + 100).await,
        Err(FinanceError::NotFound(_))
    ));
    assert!(!all(&state).await[0].acknowledged);
}

// covers: SC-11-12-16
#[tokio::test]
async fn re_electing_the_same_manager_still_hands_over_and_one_acknowledgement_covers_both_sides() {
    let state = site().await;
    elect(&state, today(&state).await, &["old-mgr"], &[])
        .await
        .expect("election");
    let list = all(&state).await;
    assert_eq!(list.len(), 1);
    let sides: Vec<_> = list[0].handover.parties.iter().map(|p| p.side).collect();
    assert_eq!(sides, [HandoverSide::Outgoing, HandoverSide::Incoming]);

    let done = handovers::acknowledge(&state, &chair("old-mgr"), list[0].handover.id)
        .await
        .expect("acknowledges");
    assert!(done.acknowledged);
}

// covers: SC-11-12-15
#[tokio::test]
async fn an_election_of_an_auditor_alone_changes_no_management_and_hands_nothing_over() {
    let state = site().await;
    elect(&state, today(&state).await, &[], &["new-aud"])
        .await
        .expect("election");
    assert!(all(&state).await.is_empty());
}

// covers: SC-11-12-13
#[tokio::test]
async fn the_snapshot_is_frozen_when_it_is_recorded() {
    let state = site().await;
    elect(&state, today(&state).await, &["new-mgr"], &[])
        .await
        .expect("election");
    let before = all(&state).await[0].handover.snapshot.clone();
    assert!(
        !before.open_debts.is_empty(),
        "the fixture has an unpaid month"
    );
    {
        let mut inner = state.inner.write().await;
        for due in &mut inner.dues {
            due.paid_principal = due.principal_amount;
        }
    }
    assert_eq!(all(&state).await[0].handover.snapshot, before);
}

// covers: SC-11-12-14
#[tokio::test]
async fn an_outgoing_manager_keeps_access_to_the_handover_until_they_acknowledge_it() {
    let state = site().await;
    lock_every_year(&state).await;
    elect(&state, today(&state).await, &["new-mgr"], &[])
        .await
        .expect("election");
    let id = all(&state).await[0].handover.id;
    assert!(roles_of(&state, "old-mgr")
        .await
        .contains(&Role::SiteManager));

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
    assert_eq!(
        status("/api/v1/management-handovers".to_string()).await,
        StatusCode::OK
    );
    assert_eq!(
        status("/api/v1/management-terms".to_string()).await,
        StatusCode::FORBIDDEN
    );

    handovers::acknowledge(&state, &chair("old-mgr"), id)
        .await
        .expect("acknowledges");
    assert!(!roles_of(&state, "old-mgr")
        .await
        .contains(&Role::SiteManager));
}

// covers: SC-11-12-10
#[tokio::test]
async fn the_year_end_election_hands_the_year_over_to_the_elected_manager() {
    let state =
        crate::fiscal_year_assembly_tests::audited_year_fixture(FiscalYearState::Audited).await;
    state.inner.write().await.management_terms.push(
        sitepulse_backend::models::ManagementTermRecord {
            site_id: SITE.to_string(),
            user_id: "mgr-1".into(),
            role: Role::SiteManager,
            starts_on: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            ends_before: None,
            decision_ref: "earlier election".into(),
        },
    );
    let on = NaiveDate::from_ymd_opt(2026, 12, 10).unwrap();
    record_assembly_decision(
        &state,
        &crate::billing_period_lifecycle_tests::manager("mgr-1"),
        2026,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Approved,
            decision_id: None,
            decided_on: Some(on),
            call_number: Some(1),
            title: None,
            text: None,
            notes: None,
            manager_releases: vec![ManagerReleaseDecision {
                manager_user_id: "mgr-1".into(),
                released: true,
            }],
            election: Some(AssemblyElection {
                manager_user_ids: vec!["own-1".into()],
                auditor_user_ids: vec![],
                handover_days: None,
            }),
            budget: None,
        },
        "year-end-election",
    )
    .await
    .expect("assembly decision with election");

    let list = all(&state).await;
    assert_eq!(list.len(), 1);
    let handover = &list[0].handover;
    // The books of the election date: the fixture's unpaid month is owed and
    // nothing was collected.
    assert_eq!(handover.snapshot.as_of, on);
    assert_eq!(handover.snapshot.cash_balance, Decimal::ZERO);
    assert_eq!(handover.snapshot.bank_balance, Decimal::ZERO);
    assert_eq!(handover.snapshot.advances_total, Decimal::ZERO);
    assert!(!handover.snapshot.open_debts.is_empty());
    assert!(handover
        .snapshot
        .open_debts
        .iter()
        .all(|d| d.balance > Decimal::ZERO));
    assert_eq!(handover.kind, HandoverKind::YearEnd);
    assert_eq!(handover.fiscal_year, Some(2026));
    assert_eq!(handover.handover_date, on);
    let named: Vec<_> = handover
        .parties
        .iter()
        .map(|p| (p.user_id.as_str(), p.side))
        .collect();
    assert_eq!(
        named,
        [
            ("mgr-1", HandoverSide::Outgoing),
            ("own-1", HandoverSide::Incoming)
        ]
    );
}

fn advance_receipt(
    number: i64,
    on: NaiveDate,
    amount: &str,
) -> sitepulse_backend::models::PaymentReceipt {
    serde_json::from_value(serde_json::json!({
        "id": number,
        "site_id": SITE,
        "unit_id": crate::billing_period_lifecycle_tests::UNIT,
        "receipt_number": format!("TAH-{number}"),
        "sequence_number": number,
        "payer_name": "Payer",
        "payer_role": "OWNER",
        "total_amount": amount,
        "payment_channel": "CASH",
        "allocated_principal": "0.00",
        "allocated_penalty": "0.00",
        "allocated_advance": amount,
        "is_rent_offset_eligible": false,
        "verification_hash": format!("hash-{number}"),
        "issued_at": format!("{on}T09:00:00Z"),
    }))
    .expect("receipt")
}

// covers: SC-11-12-18
#[tokio::test]
async fn advances_are_those_of_the_election_date_even_when_it_is_entered_later() {
    let state = site().await;
    let on = today(&state).await.checked_sub_days(Days::new(10)).unwrap();
    {
        let mut inner = state.inner.write().await;
        // Received before the election date, and after it.
        inner.payment_receipts.push(advance_receipt(
            9001,
            on.checked_sub_days(Days::new(3)).unwrap(),
            "200.00",
        ));
        inner.payment_receipts.push(advance_receipt(
            9002,
            on.checked_add_days(Days::new(5)).unwrap(),
            "500.00",
        ));
    }
    elect(&state, on, &["new-mgr"], &[])
        .await
        .expect("backdated election");

    let snapshot = all(&state).await[0].handover.snapshot.clone();
    assert_eq!(snapshot.advances.len(), 1);
    assert_eq!(
        snapshot.advances[0].unit_id,
        crate::billing_period_lifecycle_tests::UNIT
    );
    assert_eq!(snapshot.advances[0].amount, Decimal::new(20000, 2));
    assert_eq!(snapshot.advances_total, Decimal::new(20000, 2));
}

// covers: SC-11-12-19
#[tokio::test]
async fn an_outgoing_manager_reads_only_the_handovers_that_name_them() {
    let state = site().await;
    lock_every_year(&state).await;
    let today = today(&state).await;
    elect(
        &state,
        today.checked_sub_days(Days::new(10)).unwrap(),
        &["new-mgr"],
        &[],
    )
    .await
    .expect("first change");
    // Handing over from new-mgr to someone else, which old-mgr has no part in.
    elect(&state, today, &["new-aud"], &[])
        .await
        .expect("second change");

    let theirs = handovers::list(&state, &chair("old-mgr"))
        .await
        .expect("out of office, but named on the first");
    assert_eq!(theirs.handovers.len(), 1);
    assert!(theirs.handovers[0]
        .handover
        .parties
        .iter()
        .any(|p| p.user_id == "old-mgr"));
    assert_eq!(all(&state).await.len(), 2);
}

// covers: SC-11-12-20
#[tokio::test]
async fn an_outgoing_auditor_cannot_read_the_handovers() {
    let state = site().await;
    elect(&state, today(&state).await, &["new-mgr"], &["new-aud"])
        .await
        .expect("election");
    assert_eq!(all(&state).await.len(), 1);
    let auditor = Caller {
        role: Role::Auditor,
        ..chair("old-aud")
    };
    assert!(matches!(
        handovers::list(&state, &auditor).await,
        Err(FinanceError::Forbidden(_))
    ));
    // The auditor in office is not out of office.
    let elected = Caller {
        role: Role::Auditor,
        ..chair("new-aud")
    };
    assert!(handovers::list(&state, &elected).await.is_ok());
}
