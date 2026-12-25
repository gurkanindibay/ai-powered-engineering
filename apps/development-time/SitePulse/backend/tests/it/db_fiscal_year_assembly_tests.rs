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
use sitepulse_backend::services::fiscal_year_pack_service::capture_year_snapshot;
use sitepulse_backend::services::management_term_service;
use sitepulse_backend::services::operating_budget_service::OperatingBudgetService;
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
            "SELECT id FROM users WHERE site_id = $1 AND role = 'SITE_MANAGER' ORDER BY id LIMIT 1",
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

    let request = RecordFiscalYearAssemblyDecisionRequest {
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
        election: Some(AssemblyElection {
            manager_user_ids: vec![manager_id.to_string()],
            auditor_user_ids: vec![],
            handover_days: None,
        }),
        budget: None,
    };
    let snapshot = capture_year_snapshot(
        &state,
        &site_id,
        2001,
        "user:mgr-db-y4",
        state.now(),
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .expect("draft year snapshot");
    // Capture only fills memory; the year close is what stores the row.
    let content = tokio_postgres::types::Json(serde_json::to_value(&snapshot).expect("json"));
    client
        .execute(
            "INSERT INTO fiscal_year_snapshots
                 (site_id, fiscal_year_id, fiscal_year, snapshot_version, content, closed_by, closed_at)
             SELECT site_id, id, fiscal_year, $2, $3, $4, $5 FROM fiscal_years
             WHERE site_id = $1 AND fiscal_year = 2001",
            &[
                &site,
                &snapshot.snapshot_version,
                &content,
                &snapshot.closed_by,
                &snapshot.closed_at,
            ],
        )
        .await
        .expect("stored draft snapshot");
    let snapshot_status = || async {
        client
            .query_one(
                "SELECT content->>'snapshot_status' FROM fiscal_year_snapshots \
                 WHERE site_id = $1 ORDER BY snapshot_version DESC LIMIT 1",
                &[&site],
            )
            .await
            .expect("stored snapshot")
            .get::<_, String>(0)
    };
    assert_eq!(snapshot_status().await, "DRAFT");
    let before = sitepulse_backend::db::management_term_repository::site_terms(&db.pool, site)
        .await
        .expect("original terms");
    client.batch_execute(
        "CREATE FUNCTION reject_test_assembly() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'injected failure'; END; $$;
         CREATE TRIGGER reject_test_assembly BEFORE INSERT ON fiscal_year_assembly_decisions FOR EACH ROW EXECUTE FUNCTION reject_test_assembly();"
    ).await.expect("install failure trigger");
    assert!(matches!(
        record_assembly_decision(&state, &caller, 2001, request.clone(), "req-db-failure").await,
        Err(sitepulse_backend::domain::finance_error::FinanceError::Unavailable(_))
    ));
    assert_eq!(
        sitepulse_backend::db::management_term_repository::site_terms(&db.pool, site)
            .await
            .expect("terms after rollback"),
        before
    );
    client.batch_execute("DROP TRIGGER reject_test_assembly ON fiscal_year_assembly_decisions; DROP FUNCTION reject_test_assembly();")
        .await.expect("remove failure trigger");
    let recorded = record_assembly_decision(&state, &caller, 2001, request, "req-db-y4")
        .await
        .expect("Y4 DB approval");
    assert_eq!(snapshot_status().await, "FINAL");

    let fresh = AppState::with_pool(Some(db.pool.clone()));
    fresh.reload_from_db().await.expect("reload after Y4");
    let reloaded_decision = get_assembly_decision(&fresh, &site_id, 2001)
        .await
        .expect("get assembly decision")
        .expect("persisted decision");
    assert_eq!(reloaded_decision.decision_id, recorded.decision_id);
    assert_eq!(reloaded_decision.outcome, AssemblyDecisionOutcome::Approved);
    let terms = sitepulse_backend::db::management_term_repository::site_terms(&db.pool, site)
        .await
        .expect("reloaded election");
    assert!(terms
        .iter()
        .any(|term| term.user_id == manager_id.to_string()
            && term.starts_on == NaiveDate::from_ymd_opt(2002, 1, 20).unwrap()));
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

    let releases = management_term_service::accountable(&state, &site_id, 2002)
        .await
        .expect("managers in office")
        .into_iter()
        .map(|term| ManagerReleaseDecision {
            manager_user_id: term.user_id,
            released: false,
        })
        .collect();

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
            manager_releases: releases,
            election: None,
            budget: None,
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

async fn draft(service: &OperatingBudgetService, site_id: &str, annual: &str) -> OperatingBudget {
    service
        .create_draft(
            site_id,
            CreateOperatingBudgetRequest {
                site_id: None,
                fiscal_year: 2002,
                period_start: None,
                period_end: None,
                notes: None,
                lines: vec![BudgetLineInput {
                    category: "CLEANING".to_string(),
                    description: None,
                    annual_amount: annual.parse().expect("amount"),
                    allocation_key: Some("LAND_SHARE".to_string()),
                    unit_weights: Vec::new(),
                }],
            },
            "mgr-db",
        )
        .await
        .expect("draft budget")
}

/// Accrues January 2002 for one unit under a provisional budget, pays it when
/// asked, then adopts a budget `next_annual` with the 2001 approval.
async fn adopt_over_provisional(tag: &str, next_annual: &str, paid: bool) {
    let db = crate::test_db::create(tag).await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    client
        .execute(
            "INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ($1, 2001, 1, '2001-01-01', '2001-12-31', 'AUDITED')",
            &[&site],
        )
        .await
        .expect("audited year");
    let site_id = site.to_string();
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load read model");

    let budgets = OperatingBudgetService::new(state.clone());
    budgets
        .set_revaluation_rate(RevaluationRate {
            year: 2002,
            rate: "900".parse().expect("rate"),
            source: Some("test".to_string()),
        })
        .await
        .expect("rate");
    let interim = draft(&budgets, &site_id, "120000.00").await;
    let interim = budgets
        .issue_interim(
            &site_id,
            &interim.id,
            IssueInterimBudgetRequest {
                issued_on: NaiveDate::from_ymd_opt(2002, 1, 1),
            },
        )
        .await
        .expect("provisional budget");
    let next = draft(&budgets, &site_id, next_annual).await;
    let share = interim.unit_shares.first().expect("a unit share");
    let unit: i64 = share.unit_id.parse().expect("unit id");
    let paid_amount = if paid {
        share.monthly_amount
    } else {
        rust_decimal::Decimal::ZERO
    };
    let budget: i64 = interim.id.parse().expect("budget id");
    client
        .execute(
            "INSERT INTO dues_liabilities
                 (unit_id, period, period_key, principal_amount, due_date, status, delay_penalty,
                  debtor_type, expense_type, operating_budget_id, paid_principal, paid_amount)
             VALUES ($1, '2002-01', '2002-01', $2, '2002-01-15',
                     CASE WHEN $4::numeric > 0 THEN 'PAID' ELSE 'PENDING' END, 0,
                     'OWNER', 'OPERATIONAL_DUES', $3, $4, $4)",
            &[&unit, &share.monthly_amount, &budget, &paid_amount],
        )
        .await
        .expect("accrued January");
    state.reload_from_db().await.expect("load accrual");

    let releases = management_term_service::accountable(&state, &site_id, 2001)
        .await
        .expect("managers in office")
        .into_iter()
        .map(|term| ManagerReleaseDecision {
            manager_user_id: term.user_id,
            released: true,
        })
        .collect();
    let caller = Caller {
        site_id: site_id.clone(),
        user_id: "mgr-db-budget".to_string(),
        email: "mgr-db-budget@begonya.com".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let record = record_assembly_decision(
        &state,
        &caller,
        2001,
        RecordFiscalYearAssemblyDecisionRequest {
            outcome: AssemblyDecisionOutcome::Approved,
            decision_id: None,
            decided_on: NaiveDate::from_ymd_opt(2002, 2, 10),
            call_number: Some(1),
            title: None,
            text: None,
            notes: None,
            manager_releases: releases,
            election: None,
            budget: Some(AssemblyBudgetAdoption {
                budget_id: next.id.clone(),
                effective_month: "2002-03".to_string(),
                correct_earlier_months: true,
            }),
        },
        "req-db-budget",
    )
    .await
    .expect("decision with adopted budget");

    let fresh = AppState::with_pool(Some(db.pool.clone()));
    fresh.reload_from_db().await.expect("reload after adoption");
    let inner = fresh.inner.read().await;
    let stored = inner
        .fiscal_year_assembly_decisions
        .iter()
        .find(|d| d.id == record.id)
        .expect("stored record");
    assert_eq!(stored.adopted_budget, record.adopted_budget);
    let adopted = stored.adopted_budget.as_ref().expect("adopted budget");
    assert_eq!(adopted.adjustment_count, 1);
    let status = |id: &str| {
        inner
            .operating_budgets
            .iter()
            .find(|b| b.id == id)
            .map(|b| b.status.clone())
    };
    assert_eq!(status(&next.id).as_deref(), Some(BUDGET_APPROVED));
    assert_eq!(status(&interim.id).as_deref(), Some(BUDGET_SUPERSEDED));
    if adopted.credited_total > rust_decimal::Decimal::ZERO {
        assert_eq!(adopted.charged_total, rust_decimal::Decimal::ZERO);
        let correction = inner
            .finance
            .corrections
            .iter()
            .find(|c| c.unit_id == share.unit_id)
            .expect("credit note");
        assert_eq!(correction.amount, adopted.credited_total);
        assert_eq!(correction.advance_credited, Some(adopted.credited_total));
        let advance: rust_decimal::Decimal = client
            .query_one(
                "SELECT COALESCE(SUM(balance), 0) FROM advance_balances WHERE unit_id = $1",
                &[&unit],
            )
            .await
            .expect("advance")
            .get(0);
        assert!(advance >= adopted.credited_total, "{advance}");
    } else {
        let charge = inner
            .dues
            .iter()
            .find(|d| inner.dues_source_period.get(&d.id).map(String::as_str) == Some("2002-01"))
            .expect("charge for January");
        assert_eq!(charge.principal_amount, adopted.charged_total);
        assert_eq!(inner.dues_budget_basis.get(&charge.id), Some(&next.id));
    }
    drop(inner);
    drop(client);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn adopted_budget_charges_are_stored_with_the_decision() {
    adopt_over_provisional("assembly_charge", "240000.00", false).await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn adopted_budget_credits_are_stored_with_the_decision() {
    adopt_over_provisional("assembly_credit", "60000.00", true).await;
}
