//! PostgreSQL coverage for the year close (Y2): the transition, snapshot and audit.
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_fiscal_year_close_tests::/)' --run-ignored ignored-only`.

use chrono::NaiveDate;
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::bank_matching_service::BankMatchingService;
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

// covers: SC-07-20-06
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn y5_reopen_persists_voided_snapshot_and_reloads_through_sync() {
    let db = crate::test_db::create("fiscal_year_y5_void").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    let mut dec_period_id = String::new();
    for month in 1..=12 {
        let key = format!("2001-{month:02}");
        let row = client
            .query_one(
                "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status, review_status)
                 VALUES ($1, $2::text, $2::text, $3::text::date, 'CLOSED', 'REVIEWED') RETURNING id",
                &[&site, &key, &format!("{key}-15")],
            )
            .await
            .expect("closed month");
        if month == 12 {
            dec_period_id = row.get::<_, i64>(0).to_string();
        }
    }
    client
        .batch_execute(&format!(
            "DELETE FROM fiscal_years WHERE site_id = {site};
             UPDATE site_bank_accounts SET is_active = FALSE WHERE site_id = {site};
             INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ({site}, 2001, 1, '2001-01-01', '2001-12-31', 'CLOSING');"
        ))
        .await
        .expect("a year waiting for Y2");

    let site_id = site.to_string();
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load the read model");
    let evaluation = BillingPeriodService::new(&state)
        .evaluate_year_close(&site_id, 2001)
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
    let manager_caller = Caller {
        site_id: site_id.clone(),
        user_id: "101".to_string(),
        email: "manager-close@begonya.com".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };

    FiscalYearCloseService::new(&state)
        .close(&manager_caller, 2001, &request, "db-y2-close")
        .await
        .expect("year close");

    let period_service = BillingPeriodService::new(&state);
    let reopen = period_service
        .request_reopen(
            &manager_caller,
            &dec_period_id,
            RequestPeriodReopen {
                reason: "December invoice adjustment".to_string(),
            },
            "db-y5-reopen-req",
        )
        .await
        .expect("reopen request");

    let auditor_id: i64 = client
        .query_one(
            "INSERT INTO users (site_id,email,role,must_change_password,is_active) VALUES ($1,$2,'AUDITOR',true,true) RETURNING id",
            &[&site, &"y5-auditor@begonya.com"],
        )
        .await
        .expect("insert auditor user")
        .get(0);

    let approver = Caller {
        site_id: site_id.clone(),
        user_id: auditor_id.to_string(),
        email: "y5-auditor@begonya.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    period_service
        .decide_reopen(
            &approver,
            &reopen.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: Some("Approved for Y5 test".to_string()),
            },
            true,
            "db-y5-reopen-decide",
        )
        .await
        .expect("approve reopen");

    let reloaded = AppState::with_pool(Some(db.pool.clone()));
    reloaded.reload_from_db().await.expect("reload from db");
    {
        let inner = reloaded.inner.read().await;
        let snap = inner
            .fiscal_year_snapshots
            .iter()
            .find(|s| s.fiscal_year == 2001)
            .expect("reloaded snapshot");
        assert_eq!(snap.snapshot_status, FiscalYearSnapshotStatus::Voided);
    }

    let pack = sitepulse_backend::services::fiscal_year_pack_service::year_end_pack(
        &reloaded, &site_id, 2001, None,
    )
    .await
    .expect("voided pack");
    assert!(
        pack.document.title.contains("Geçersiz (Y5)"),
        "expected voided Y5 title after DB reload, got: {}",
        pack.document.title
    );
    let statements = sitepulse_backend::services::fiscal_year_pack_service::unit_year_statements(
        &reloaded, &site_id, 2001,
    )
    .await
    .expect("voided statements");
    assert_eq!(
        statements[0].snapshot_status,
        FiscalYearSnapshotStatus::Voided
    );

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

// covers: SC-07-12-74
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn yc3_checks_every_active_account_stored_in_postgres() {
    let db = crate::test_db::create("yc3_accounts").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    client
        .batch_execute(&format!(
            "UPDATE site_bank_accounts SET is_active = FALSE WHERE site_id = {site};
             DELETE FROM fiscal_years WHERE site_id = {site};
             INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ({site}, 2000, 1, '2000-01-01', '2000-12-31', 'CLOSING');"
        ))
        .await
        .expect("a closing year without accounts");
    let mut accounts = Vec::new();
    for (account_type, name) in [("OPERATIONAL", "Bank One"), ("CAPITAL_RESERVE", "Bank Two")] {
        let id: i64 = client
            .query_one(
                "INSERT INTO site_bank_accounts
                     (site_id, bank_code, bank_name, iban, account_holder, statement_format, is_active, account_type, created_at)
                 SELECT site_id, bank_code, $2::text, iban, account_holder, statement_format, TRUE, $3::text, '2000-01-01'
                 FROM site_bank_accounts WHERE site_id = $1 ORDER BY id LIMIT 1
                 RETURNING id",
                &[&site, &name, &account_type],
            )
            .await
            .expect("active account")
            .get(0);
        accounts.push(id.to_string());
    }

    let site_id = site.to_string();
    let caller = Caller {
        site_id: site_id.clone(),
        user_id: "manager-close".to_string(),
        email: "manager-close@begonya.com".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load the read model");
    for (account, closing, expected) in [
        (&accounts[0], "0.00", "Bank Two"),
        (&accounts[1], "25.00", "differ from the ledger"),
        (&accounts[1], "0.00", ""),
    ] {
        BankMatchingService::new(&state)
            .daily_reconciliation(
                &caller,
                DailyReconciliationRequest {
                    business_date: NaiveDate::from_ymd_opt(2000, 12, 31).expect("year end"),
                    bank_closing_balance: Some(Decimal::from_str_exact(closing).expect("amount")),
                    site_bank_account_id: Some(account.clone()),
                    balance_only: false,
                    lines: vec![],
                },
            )
            .await
            .expect("a run for a stored account");

        let reloaded = AppState::with_pool(Some(db.pool.clone()));
        reloaded.reload_from_db().await.expect("reload");
        let yc3 = BillingPeriodService::new(&reloaded)
            .evaluate_year_close(&site_id, 2000)
            .await
            .expect("year checks")
            .checks
            .into_iter()
            .find(|check| check.check_id == "YC3")
            .expect("YC3");
        if expected.is_empty() {
            assert_eq!(yc3.status, CloseCheckStatus::Passed, "{}", yc3.message);
        } else {
            assert_eq!(yc3.status, CloseCheckStatus::Blocked);
            assert!(yc3.message.contains(expected), "{}", yc3.message);
        }
    }
}

// covers: SC-07-17-14
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn yc3_checks_the_account_held_at_the_year_end_after_a_replacement() {
    let db = crate::test_db::create("yc3_replaced").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    client
        .batch_execute(&format!(
            "UPDATE site_bank_accounts SET is_active = FALSE, updated_at = '1999-06-01' WHERE site_id = {site};
             DELETE FROM fiscal_years WHERE site_id = {site};
             INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ({site}, 2000, 1, '2000-01-01', '2000-12-31', 'CLOSING');"
        ))
        .await
        .expect("a closing year without accounts");
    let mut accounts = Vec::new();
    for (name, active, created, updated) in [
        ("Old Bank", false, "2000-01-01", "2001-01-10"),
        ("New Bank", true, "2001-01-10", "2001-01-10"),
    ] {
        let id: i64 = client
            .query_one(
                "INSERT INTO site_bank_accounts
                     (site_id, bank_code, bank_name, iban, account_holder, statement_format, is_active, created_at, updated_at)
                 SELECT site_id, bank_code, $2::text, iban, account_holder, statement_format, $3::boolean,
                        $4::text::timestamptz, $5::text::timestamptz
                 FROM site_bank_accounts WHERE site_id = $1 ORDER BY id LIMIT 1
                 RETURNING id",
                &[&site, &name, &active, &created, &updated],
            )
            .await
            .expect("account")
            .get(0);
        accounts.push(id.to_string());
    }

    let site_id = site.to_string();
    let caller = Caller {
        site_id: site_id.clone(),
        user_id: "manager-close".to_string(),
        email: "manager-close@begonya.com".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load the read model");
    let yc3 = || async {
        BillingPeriodService::new(&state)
            .evaluate_year_close(&site_id, 2000)
            .await
            .expect("year checks")
            .checks
            .into_iter()
            .find(|check| check.check_id == "YC3")
            .expect("YC3")
    };
    let before = yc3().await;
    assert_eq!(before.status, CloseCheckStatus::Blocked);
    assert!(
        before.message.contains("Old Bank") && !before.message.contains("New Bank"),
        "{}",
        before.message
    );

    BankMatchingService::new(&state)
        .daily_reconciliation(
            &caller,
            DailyReconciliationRequest {
                business_date: NaiveDate::from_ymd_opt(2000, 12, 31).expect("year end"),
                bank_closing_balance: Some(Decimal::ZERO),
                site_bank_account_id: Some(accounts[0].clone()),
                balance_only: true,
                lines: vec![],
            },
        )
        .await
        .expect("the replaced account takes its year-end statement");
    state.reload_from_db().await.expect("reload");
    assert_eq!(yc3().await.status, CloseCheckStatus::Passed);

    drop(client);
    drop(state);
    db.drop_db().await;
}
