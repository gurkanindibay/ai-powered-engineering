//! PostgreSQL coverage for the fiscal year start-month guard (FY-7).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_fiscal_year_settings_tests::/)' --run-ignored ignored-only`.

use chrono::NaiveDate;
use sitepulse_backend::{
    db::fiscal_year_repository::FiscalYearRepository, models::FiscalYearSettings,
};
use sitepulse_domain::domain::FinanceError;

// covers: SC-07-12-49
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn billing_periods_without_a_fiscal_year_row_still_block_a_midyear_change() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("fiscal_settings").await;
    let client = owner.get().await.expect("test connection");
    let row = client
        .query_one(
            "SELECT id, fiscal_year_start_month FROM sites WHERE deleted_at IS NULL ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded site");
    let (site_id, current_month): (i64, i16) = (row.get(0), row.get(1));
    client
        .execute("DELETE FROM fiscal_years WHERE site_id = $1", &[&site_id])
        .await
        .expect("leave the site without a fiscal year row");
    client
        .execute(
            "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
             VALUES ($1, $2, $3, DATE '2026-09-25', 'OPEN')
             ON CONFLICT (site_id, period_key) WHERE period_key IS NOT NULL DO NOTHING",
            &[&site_id, &"2026-09", &"2026-09"],
        )
        .await
        .expect("give the site billing activity");

    let refused = FiscalYearRepository::for_pool(Some(&pool))
        .save_settings(
            &site_id.to_string(),
            FiscalYearSettings {
                start_month: if current_month == 4 { 5 } else { 4 },
                effective_on: None,
            },
            NaiveDate::from_ymd_opt(2026, 10, 15).expect("valid date"),
        )
        .await
        .expect_err("billing activity keeps the change at a boundary");

    assert!(
        matches!(&refused, FinanceError::Conflict(message) if message.contains("only at a fiscal year boundary")),
        "{refused:?}"
    );
    let stored: i16 = client
        .query_one(
            "SELECT fiscal_year_start_month FROM sites WHERE id = $1",
            &[&site_id],
        )
        .await
        .expect("read the start month")
        .get(0);
    assert_eq!(stored, current_month);

    drop(client);
    drop(pool);
    drop(owner);
    admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop test database");
}

// covers: SC-07-17-20
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_late_y1_keeps_the_stored_start_of_a_short_year() {
    let db = crate::test_db::create("y1_effective_on").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    client
        .batch_execute(&format!(
            "UPDATE sites SET fiscal_year_start_month = 4, fiscal_year_start_effective_on = '2027-01-01' WHERE id = {site};
             DELETE FROM fiscal_years WHERE site_id = {site};"
        ))
        .await
        .expect("a pending short year");
    let repository = FiscalYearRepository::for_pool(Some(&db.pool));
    let effective_on = || async {
        client
            .query_one(
                "SELECT fiscal_year_start_effective_on FROM sites WHERE id = $1",
                &[&site],
            )
            .await
            .expect("read the site")
            .get::<_, Option<NaiveDate>>(0)
    };
    let date = |y, m, d| NaiveDate::from_ymd_opt(y, m, d).expect("valid date");

    let older = sitepulse_domain::domain::FiscalYear {
        year: 2025,
        start_month: 1,
        start: date(2025, 1, 1),
        end: date(2025, 12, 31),
    };
    repository
        .start_closing(&site.to_string(), older, "late-y1")
        .await
        .expect("start the older year");
    assert_eq!(effective_on().await, Some(date(2027, 1, 1)));

    let short = sitepulse_domain::domain::FiscalYear {
        year: 2027,
        start_month: 4,
        start: date(2027, 1, 1),
        end: date(2027, 3, 31),
    };
    repository
        .start_closing(&site.to_string(), short, "short-y1")
        .await
        .expect("start the short year");
    assert_eq!(effective_on().await, None);

    drop(client);
    db.drop_db().await;
}

// covers: SC-07-12-48
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn y1_from_a_start_month_change_is_audited_as_a_service_action() {
    let db = crate::test_db::create("y1_settings_audit").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    client
        .batch_execute(&format!(
            "UPDATE sites SET fiscal_year_start_month = 1, fiscal_year_start_effective_on = NULL WHERE id = {site};
             DELETE FROM fiscal_years WHERE site_id = {site};
             INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ({site}, 2026, 1, DATE '2026-01-01', DATE '2026-12-31', 'OPEN');"
        ))
        .await
        .expect("an open year ending today");

    let saved = FiscalYearRepository::for_pool(Some(&db.pool))
        .save_settings(
            &site.to_string(),
            FiscalYearSettings {
                start_month: 3,
                effective_on: None,
            },
            NaiveDate::from_ymd_opt(2027, 1, 1).expect("valid date"),
        )
        .await
        .expect("the short year starts closing");
    assert_eq!(
        saved.y1_start.map(|start| start.year.year),
        Some(2026),
        "the year ending on 1 January starts closing"
    );

    let status: String = client
        .query_one(
            "SELECT status FROM fiscal_years WHERE site_id = $1 AND fiscal_year = 2026",
            &[&site],
        )
        .await
        .expect("read the year")
        .get(0);
    assert_eq!(status, "CLOSING");
    let audit = client
        .query_one(
            "SELECT actor_kind, actor_role FROM audit_events \
             WHERE site_id = $1 AND action = 'FISCAL_YEAR_CLOSING_STARTED'",
            &[&site],
        )
        .await
        .expect("the Y1 audit event is stored");
    let kind: String = audit.get(0);
    let role: String = audit.get(1);
    assert_eq!((kind.as_str(), role.as_str()), ("SERVICE", "scheduler"));

    drop(client);
    db.drop_db().await;
}

// covers: SC-07-12-48
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn a_start_month_change_that_would_reuse_the_ending_year_is_refused() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("fiscal_refuse").await;
    let client = owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one(
            "SELECT id FROM sites WHERE deleted_at IS NULL ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded site")
        .get(0);
    client
        .batch_execute(&format!(
            "UPDATE sites SET fiscal_year_start_month = 4, fiscal_year_start_effective_on = NULL, status = 'ACTIVE' WHERE id = {site};
             DELETE FROM fiscal_years WHERE site_id = {site};
             INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ({site}, 2027, 4, '2026-04-01', '2027-03-31', 'OPEN');"
        ))
        .await
        .expect("an April year ending today");

    let refused = FiscalYearRepository::for_pool(Some(&pool))
        .save_settings(
            &site.to_string(),
            FiscalYearSettings {
                start_month: 1,
                effective_on: None,
            },
            NaiveDate::from_ymd_opt(2027, 4, 1).expect("valid date"),
        )
        .await
        .expect_err("the first year would reuse fiscal year 2027");

    assert!(
        matches!(&refused, FinanceError::Conflict(message) if message.contains("already has a fiscal year")),
        "{refused:?}"
    );
    let row = client
        .query_one(
            "SELECT fiscal_year_start_month, fiscal_year_start_effective_on FROM sites WHERE id = $1",
            &[&site],
        )
        .await
        .expect("read the settings back");
    assert_eq!(row.get::<_, i16>(0), 4);
    assert_eq!(row.get::<_, Option<NaiveDate>>(1), None);
    let stored: String = client
        .query_one(
            "SELECT status FROM fiscal_years WHERE site_id = $1 AND fiscal_year = 2027",
            &[&site],
        )
        .await
        .expect("the April year is untouched")
        .get(0);
    assert_eq!(stored, "OPEN");

    drop(client);
    drop(pool);
    drop(owner);
    admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop test database");
}

// covers: SC-07-12-48
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn a_stale_effective_start_is_cleared_and_later_years_resume() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("fiscal_stale").await;
    let client = owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one(
            "SELECT id FROM sites WHERE deleted_at IS NULL ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded site")
        .get(0);
    client
        .batch_execute(&format!(
            "UPDATE sites SET fiscal_year_start_month = 1, fiscal_year_start_effective_on = DATE '2027-04-01', status = 'ACTIVE' WHERE id = {site};
             DELETE FROM fiscal_years WHERE site_id = {site};
             INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ({site}, 2027, 4, '2026-04-01', '2027-03-31', 'LOCKED');"
        ))
        .await
        .expect("a site frozen by an unusable effective start");

    let state = sitepulse_backend::state::AppState::with_pool(Some(pool.clone()));
    state.reload_from_db().await.expect("load the read model");
    let later = chrono::DateTime::parse_from_rfc3339("2029-01-01T12:00:00+00:00")
        .expect("valid instant")
        .to_utc();
    sitepulse_backend::scheduler::run_fiscal_year_start(&state, later).await;

    let effective: Option<NaiveDate> = client
        .query_one(
            "SELECT fiscal_year_start_effective_on FROM sites WHERE id = $1",
            &[&site],
        )
        .await
        .expect("read the cleared effective start")
        .get(0);
    assert_eq!(effective, None);
    let year = client
        .query_one(
            "SELECT start_date, end_date, status FROM fiscal_years WHERE site_id = $1 AND fiscal_year = 2028",
            &[&site],
        )
        .await
        .expect("the first January year resumes");
    assert_eq!(
        year.get::<_, NaiveDate>(0),
        NaiveDate::from_ymd_opt(2028, 1, 1).expect("valid date")
    );
    assert_eq!(
        year.get::<_, NaiveDate>(1),
        NaiveDate::from_ymd_opt(2028, 12, 31).expect("valid date")
    );
    assert_eq!(year.get::<_, String>(2), "CLOSING");
    let actor_kind: String = client
        .query_one(
            "SELECT actor_kind FROM audit_events WHERE site_id = $1 AND action = 'FISCAL_YEAR_CLOSING_STARTED' ORDER BY event_id DESC LIMIT 1",
            &[&site],
        )
        .await
        .expect("the Y1 audit event is stored")
        .get(0);
    assert_eq!(actor_kind, "SERVICE");

    drop(client);
    drop(pool);
    drop(owner);
    admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop test database");
}
