//! Y4 follow-ups: one release per manager (#1811) and final year statements (#1812).

use chrono::NaiveDate;
use sitepulse_backend::domain::fiscal_year::FiscalYearState;
use sitepulse_backend::models::*;
use sitepulse_backend::services::fiscal_year_assembly_service::record_assembly_decision;
use sitepulse_backend::services::fiscal_year_pack_service::{
    capture_year_snapshot, unit_year_statement,
};

use crate::billing_period_lifecycle_tests::{manager, SITE};
use crate::fiscal_year_assembly_tests::{audited_year_fixture, release_managers};

// covers: SC-07-26-17
#[tokio::test]
async fn a_managers_person_account_is_not_a_second_manager_to_release() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    let before = release_managers(&state).await;
    {
        let mut inner = state.inner.write().await;
        let mut person = inner
            .users
            .iter()
            .find(|u| u.id == "mgr-1")
            .unwrap()
            .clone();
        person.id = "person-1".into();
        inner.users.push(person);
    }
    assert_eq!(release_managers(&state).await, before);
}

// covers: SC-07-26-18
#[tokio::test]
async fn y4_approval_finalizes_the_year_snapshot_and_statements() {
    let state = audited_year_fixture(FiscalYearState::Audited).await;
    let now = state.now();
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "user:mgr-1 <mgr-1@begonya.com>",
        now,
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();
    let request = RecordFiscalYearAssemblyDecisionRequest {
        outcome: AssemblyDecisionOutcome::Approved,
        decision_id: None,
        decided_on: Some(NaiveDate::from_ymd_opt(2026, 12, 10).unwrap()),
        call_number: Some(1),
        title: None,
        text: None,
        notes: None,
        manager_releases: release_managers(&state).await,
        election: None,
        budget: None,
    };
    record_assembly_decision(&state, &manager("mgr-1"), 2026, request, "final")
        .await
        .unwrap();

    let inner = state.inner.read().await;
    let snapshot = inner.fiscal_year_snapshots.last().unwrap();
    assert_eq!(snapshot.snapshot_status, FiscalYearSnapshotStatus::Final);
    assert!(snapshot.finalized_at.is_some());
    let unit_id = snapshot.units.first().unwrap().unit_id.clone();
    drop(inner);
    let view = unit_year_statement(&state, SITE, 2026, &unit_id)
        .await
        .unwrap();
    assert!(view.is_final);
    assert_eq!(view.decision_number, Some(1));
}
