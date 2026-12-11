//! PostgreSQL coverage for Y4/Y6 assembly decision capture, T7 month locking,
//! and reload round-trips.
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_fiscal_year_assembly_tests::/)' --run-ignored ignored-only`.

use chrono::NaiveDate;
use sitepulse_backend::models::*;
use sitepulse_backend::services::finance_common::Caller;
use sitepulse_backend::services::fiscal_year_assembly_service::{
    get_assembly_decision, record_assembly_decision,
};
use sitepulse_backend::state::AppState;
use sitepulse_domain::domain::FiscalYearState;

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn y4_assembly_approval_locks_year_and_months_and_survives_reload() {
    let db = crate::test_db::create("fiscal_year_assembly_y4").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);

    for month in 1..=12 {
        let key = format!("2001-{month:02}");
        client
            .execute(
                "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status, review_status)
                 VALUES ($1, $2::text, $2::text, $3::text::date, 'CLOSED', 'REVIEWED')",
                &[&site, &key, &format!("{key}-15")],
            )
            .await
            .expect("closed month");
    }
    client
        .execute(
            "INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ($1, 2001, 1, '2001-01-01', '2001-12-31', 'AUDITED')",
            &[&site],
        )
        .await
        .expect("audited year");

    let manager_id: i64 = client
        .query_one(
            "SELECT id FROM users WHERE site_id = $1 ORDER BY id LIMIT 1",
            &[&site],
        )
        .await
        .expect("seed user")
        .get(0);
    client.execute(
        "INSERT INTO management_terms (site_id,user_id,role,starts_on,decision_ref,recorded_by) VALUES ($1,$2,'SITE_MANAGER','2001-01-01','earlier decision','test')",
        &[&site, &manager_id],
    ).await.expect("accountable manager");

    let site_id = site.to_string();
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load read model");

    let caller = Caller {
        site_id: site_id.clone(),
        user_id: "mgr-db-y4".to_string(),
        email: "mgr-db-y4@begonya.com".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };

    let recorded = record_assembly_decision(
        &state,
        &caller,
        2001,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Approved,
            decision_id: None,
            decided_on: Some(NaiveDate::from_ymd_opt(2002, 1, 20).unwrap()),
            call_number: Some(1),
            title: None,
            text: None,
            notes: Some("DB round-trip approval".to_string()),
            manager_releases: vec![ManagerReleaseDecision {
                manager_user_id: manager_id.to_string(),
                released: true,
            }],
        },
        "req-db-y4",
    )
    .await
    .expect("Y4 DB approval");

    let fresh = AppState::with_pool(Some(db.pool.clone()));
    fresh.reload_from_db().await.expect("reload after Y4");
    let reloaded_decision = get_assembly_decision(&fresh, &site_id, 2001)
        .await
        .expect("get assembly decision")
        .expect("persisted decision");
    assert_eq!(reloaded_decision.decision_id, recorded.decision_id);
    assert_eq!(reloaded_decision.outcome, AssemblyDecisionOutcome::Approved);
    assert_eq!(
        reloaded_decision.manager_releases,
        recorded.manager_releases
    );

    let inner = fresh.inner.read().await;
    let year = inner
        .fiscal_years
        .iter()
        .find(|y| y.site_id == site_id && y.year == 2001)
        .expect("year 2001");
    assert_eq!(year.state, FiscalYearState::Locked);
    assert!(!year.rejection_flag);
    assert_eq!(
        inner
            .dues_periods
            .iter()
            .filter(|p| p.site_id == site_id
                && p.period_name.starts_with("2001-")
                && p.status == DuesPeriodStatus::Locked)
            .count(),
        12
    );
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn y6_assembly_rejection_persists_flag_and_survives_reload() {
    let db = crate::test_db::create("fiscal_year_assembly_y6").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);

    client
        .execute(
            "INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ($1, 2002, 1, '2002-01-01', '2002-12-31', 'AUDITED')",
            &[&site],
        )
        .await
        .expect("audited year");

    let site_id = site.to_string();
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load read model");

    let caller = Caller {
        site_id: site_id.clone(),
        user_id: "mgr-db-y6".to_string(),
        email: "mgr-db-y6@begonya.com".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };

    record_assembly_decision(
        &state,
        &caller,
        2002,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Rejected,
            decision_id: None,
            decided_on: Some(NaiveDate::from_ymd_opt(2003, 1, 25).unwrap()),
            call_number: Some(2),
            title: None,
            text: None,
            notes: Some("DB round-trip rejection".to_string()),
            manager_releases: vec![],
        },
        "req-db-y6",
    )
    .await
    .expect("Y6 DB rejection");

    let fresh = AppState::with_pool(Some(db.pool.clone()));
    fresh.reload_from_db().await.expect("reload after Y6");
    let inner = fresh.inner.read().await;
    let year = inner
        .fiscal_years
        .iter()
        .find(|y| y.site_id == site_id && y.year == 2002)
        .expect("year 2002");
    assert_eq!(year.state, FiscalYearState::Audited);
    assert!(year.rejection_flag);
}
