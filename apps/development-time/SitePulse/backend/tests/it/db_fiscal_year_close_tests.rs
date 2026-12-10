//! PostgreSQL coverage for the year close (Y2): the transition, snapshot and audit.
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_fiscal_year_close_tests::/)' --run-ignored ignored-only`.

use sitepulse_backend::models::*;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::Caller;
use sitepulse_backend::services::fiscal_year_close_service::FiscalYearCloseService;
use sitepulse_backend::state::AppState;
use sitepulse_domain::domain::FiscalYearState;

// covers: SC-07-17-08
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_year_close_is_stored_with_its_snapshot_and_survives_a_reload() {
    let db = crate::test_db::create("fiscal_year_close").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    // A year long before the seeded activity, with every month closed and reviewed.
    for month in 1..=12 {
        let key = format!("2000-{month:02}");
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
        .batch_execute(&format!(
            "DELETE FROM fiscal_years WHERE site_id = {site};
             UPDATE site_bank_accounts SET is_active = FALSE WHERE site_id = {site};
             INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ({site}, 2000, 1, '2000-01-01', '2000-12-31', 'CLOSING');"
        ))
        .await
        .expect("a year waiting for Y2");

    let site_id = site.to_string();
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load the read model");
    let evaluation = BillingPeriodService::new(&state)
        .evaluate_year_close(&site_id, 2000)
        .await
        .expect("year checks");
    let request = CloseFiscalYearRequest {
        accepted_warnings: evaluation
            .checks
            .iter()
            .filter(|check| check.status == CloseCheckStatus::Warning)
            .map(|check| AcceptedYearWarning {
                check_id: check.check_id.clone(),
                reason: "Agreed at the board meeting".to_string(),
            })
            .collect(),
    };
    let caller = Caller {
        site_id: site_id.clone(),
        user_id: "manager-close".to_string(),
        email: "manager-close@begonya.com".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };

    FiscalYearCloseService::new(&state)
        .close(&caller, 2000, &request, "db-year-close")
        .await
        .expect("year close");

    let reloaded = AppState::with_pool(Some(db.pool.clone()));
    reloaded.reload_from_db().await.expect("reload");
    let detail = FiscalYearCloseService::new(&reloaded)
        .detail(&site_id, 2000)
        .await
        .expect("closed year");
    assert_eq!(detail.overview.state, FiscalYearState::Closed);
    assert_eq!(detail.overview.snapshot_version, Some(1));
    let snapshot = detail.snapshot.expect("stored snapshot");
    assert_eq!(snapshot.months.len(), 12);
    assert_eq!(snapshot.accepted_warnings, request.accepted_warnings);
    let audited: i64 = client
        .query_one(
            "SELECT COUNT(*) FROM audit_events WHERE site_id = $1 AND action = 'FISCAL_YEAR_CLOSED'",
            &[&site],
        )
        .await
        .expect("audit trail")
        .get(0);
    assert_eq!(audited, 1);

    drop(client);
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = db;
    drop((state, reloaded, pool, owner));
    admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop test database");
}
