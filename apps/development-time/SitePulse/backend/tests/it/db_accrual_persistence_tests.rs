//! PostgreSQL round trips for EPIC-07 accrual and billing-period persistence.
//!
//! Each test creates a disposable database, binds every tenant write/read with
//! `tx_bind_tenant`, then verifies the records survive an application reload.
//! The `rust-db-test` harness gate runs this target with `--ignored`.

use chrono::{NaiveDate, Utc};
use deadpool_postgres::Pool;
use rust_decimal::Decimal;
use sitepulse_backend::{
    db, migrations,
    models::{DecidePeriodReopen, RequestPeriodReopen, Role},
    services::{
        billing_period_service::BillingPeriodService,
        finance_common::{Caller, FinanceError},
    },
    state::AppState,
};
use std::time::Duration;

struct TestDb {
    name: String,
    admin: Pool,
    owner: Pool,
    pool: Pool,
    site: i64,
    other_site: i64,
    unit: i64,
    due: i64,
    period: i64,
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn stable_actor_id_migration_preserves_legacy_completed_decisions() {
    let db = TestDb::create("reopen_migration_legacy_decision").await;

    // Rewind only V61 in this disposable clone so the fixture represents the
    // V60 schema that production upgrades from.
    let client = db.owner.get().await.expect("migration setup connection");
    client
        .batch_execute(
            "ALTER TABLE dues_period_reopen_requests
                 DROP CONSTRAINT chk_dues_period_reopen_four_eyes,
                 DROP COLUMN requested_by_user_id,
                 DROP COLUMN decided_by_user_id,
                 DROP COLUMN legacy_four_eyes_exception;
             ALTER TABLE dues_period_reopen_requests
                 ADD CONSTRAINT chk_dues_period_reopen_four_eyes
                 CHECK (decided_by IS NULL OR decided_by <> requested_by OR self_approved);
             DELETE FROM schema_migrations WHERE version = 61;",
        )
        .await
        .expect("restore V60 schema");
    drop(client);

    let mut client = db.owner.get().await.expect("legacy decision connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let legacy_id: i64 = tx
        .query_one(
            "INSERT INTO dues_period_reopen_requests
                (site_id, period_id, reason, requested_by, status, decided_by,
                 decided_at, self_approved)
             VALUES ($1, $2, 'legacy completed decision',
                     'user:stable-manager old@example.test', 'APPROVED',
                     'user:stable-manager new@example.test', CURRENT_TIMESTAMP, false)
             RETURNING id",
            &[&db.site, &db.period],
        )
        .await
        .expect("seed V43-compatible completed decision")
        .get(0);
    tx.commit().await.expect("finish legacy decision seed");
    drop(client);

    migrations::run(&db.owner)
        .await
        .expect("apply V61 over completed legacy decision");

    let mut client = db.owner.get().await.expect("migrated decision connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let row = tx
        .query_one(
            "SELECT reason, requested_by, decided_by, status, self_approved,
                    requested_by_user_id, decided_by_user_id, legacy_four_eyes_exception
               FROM dues_period_reopen_requests WHERE id=$1",
            &[&legacy_id],
        )
        .await
        .expect("read migrated legacy decision");
    assert_eq!(row.get::<_, String>(0), "legacy completed decision");
    assert_eq!(
        row.get::<_, String>(1),
        "user:stable-manager old@example.test"
    );
    assert_eq!(
        row.get::<_, String>(2),
        "user:stable-manager new@example.test"
    );
    assert_eq!(row.get::<_, String>(3), "APPROVED");
    assert!(!row.get::<_, bool>(4));
    assert_eq!(
        row.get::<_, Option<String>>(5).as_deref(),
        Some("stable-manager")
    );
    assert_eq!(
        row.get::<_, Option<String>>(6).as_deref(),
        Some("stable-manager")
    );
    assert!(row.get::<_, bool>(7));

    tx.batch_execute("SAVEPOINT reject_new_self_decision")
        .await
        .expect("create constraint test savepoint");
    let rejected = tx
        .execute(
            "INSERT INTO dues_period_reopen_requests
                (site_id, period_id, reason, requested_by, status, decided_by,
                 decided_at, self_approved, requested_by_user_id, decided_by_user_id)
             VALUES ($1, $2, 'new invalid decision',
                     'user:stable-manager old@example.test', 'APPROVED',
                     'user:stable-manager new@example.test', CURRENT_TIMESTAMP, false,
                     'stable-manager', 'stable-manager')",
            &[&db.site, &db.period],
        )
        .await;
    assert!(matches!(
        rejected,
        Err(error)
            if error.code()
                == Some(&tokio_postgres::error::SqlState::CHECK_VIOLATION)
    ));
    tx.batch_execute("ROLLBACK TO SAVEPOINT reject_new_self_decision")
        .await
        .expect("recover from rejected decision insert");
    tx.commit().await.expect("finish migration regression test");

    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn period_lifecycle_migration_preserves_legacy_reasons_and_normalizes_accrued() {
    let db = TestDb::create("period_lifecycle_legacy_rows").await;

    // Rewind the disposable clone to the relevant V66 constraints, then seed
    // rows that were valid before V67 but would fail its unguarded CHECKs.
    let client = db.owner.get().await.expect("migration setup connection");
    client
        .batch_execute(
            "ALTER TABLE dues_periods DROP CONSTRAINT chk_dues_periods_status;
             ALTER TABLE dues_periods ADD CONSTRAINT chk_dues_periods_status
                 CHECK (status IN ('DRAFT', 'OPEN', 'ACTIVE', 'ACCRUED', 'CLOSED'));
             ALTER TABLE dues_period_reopen_requests
                 DROP CONSTRAINT dues_period_reopen_requests_reason_check;
             ALTER TABLE dues_period_reopen_requests
                 ADD CONSTRAINT dues_period_reopen_requests_reason_check
                 CHECK (length(trim(reason)) >= 5);
             DELETE FROM schema_migrations WHERE version = 67;",
        )
        .await
        .expect("restore V66 constraints");
    drop(client);

    let mut client = db.owner.get().await.expect("legacy data connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    tx.execute(
        "UPDATE dues_periods SET status='ACCRUED' WHERE id=$1",
        &[&db.period],
    )
    .await
    .expect("seed legacy accrued status");
    let request_id: i64 = tx
        .query_one(
            "INSERT INTO dues_period_reopen_requests
                (site_id, period_id, reason, requested_by, status)
             VALUES ($1, $2, 'legacy reason', 'legacy-manager', 'PENDING') RETURNING id",
            &[&db.site, &db.period],
        )
        .await
        .expect("seed V66-compatible short reason")
        .get(0);
    tx.commit().await.expect("commit legacy data");
    drop(client);

    migrations::run(&db.owner)
        .await
        .expect("apply V67 over legacy rows");

    let mut client = db.owner.get().await.expect("migrated rows connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let status: String = tx
        .query_one("SELECT status FROM dues_periods WHERE id=$1", &[&db.period])
        .await
        .expect("read normalized period")
        .get(0);
    assert_eq!(status, "OPEN");
    let reason: String = tx
        .query_one(
            "SELECT reason FROM dues_period_reopen_requests WHERE id=$1",
            &[&request_id],
        )
        .await
        .expect("read preserved legacy request")
        .get(0);
    assert_eq!(reason, "legacy reason");

    tx.batch_execute("SAVEPOINT reject_new_invalid_reason")
        .await
        .expect("create constraint test savepoint");
    let rejected = tx
        .execute(
            "INSERT INTO dues_period_reopen_requests
                (site_id, period_id, reason, requested_by, status)
             VALUES ($1, $2, 'tiny', 'new-manager', 'PENDING')",
            &[&db.site, &db.period],
        )
        .await;
    assert!(matches!(
        rejected,
        Err(error)
            if error.code()
                == Some(&tokio_postgres::error::SqlState::CHECK_VIOLATION)
    ));
    tx.batch_execute("ROLLBACK TO SAVEPOINT reject_new_invalid_reason")
        .await
        .expect("recover from rejected short reason");
    tx.commit().await.expect("finish migration regression test");

    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-07-12-44
async fn auditor_review_waits_for_lifecycle_lock_and_keeps_compare_and_set() {
    let db = TestDb::create("period_review_lifecycle_lock").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load period state");
    let manager = Caller {
        site_id: db.site.to_string(),
        user_id: "period-manager".to_string(),
        email: "manager@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    BillingPeriodService::new(&state)
        .close(&manager, &db.period.to_string(), "review-lock-close")
        .await
        .expect("close period before audit review");
    let auditor = Caller {
        site_id: db.site.to_string(),
        user_id: "period-auditor".to_string(),
        email: "auditor@sitepulse.test".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };

    let mut guard_client = db.owner.get().await.expect("lifecycle guard connection");
    let guard_tx = guard_client
        .transaction()
        .await
        .expect("begin lifecycle guard transaction");
    db::tx_bind_tenant(&guard_tx, db.site)
        .await
        .expect("bind lifecycle guard tenant");
    db::billing_period_repository::lock_site_period_lifecycle(&guard_tx, db.site)
        .await
        .expect("hold site lifecycle lock");

    let review_state = state.clone();
    let review_auditor = auditor.clone();
    let period_id = db.period.to_string();
    let review_task = tokio::spawn(async move {
        sitepulse_backend::services::billing_period_review_service::review(
            &review_state,
            &review_auditor,
            &period_id,
            sitepulse_backend::models::ReviewDuesPeriodRequest {
                status: sitepulse_domain::domain::PeriodReviewStatus::Reviewed,
                comment: Some("Reviewed against the monthly statement".to_string()),
            },
            "review-lock-update",
        )
        .await
    });

    let lock_wait_observed = tokio::time::timeout(Duration::from_secs(3), async {
        loop {
            if review_task.is_finished() {
                break false;
            }
            let client = db
                .owner
                .get()
                .await
                .expect("lock observation connection");
            let row = client
                .query_one(
                    "WITH expected AS (
                         SELECT hashtext($1::bigint::text)::bigint AS key
                     )
                     SELECT count(*) FILTER (WHERE l.granted),
                            count(*) FILTER (WHERE NOT l.granted)
                       FROM pg_locks l, expected e
                      WHERE l.locktype='advisory'
                        AND l.database=(SELECT oid FROM pg_database WHERE datname=current_database())
                        AND l.classid=7708::oid
                        AND l.objid=((e.key & 4294967295)::oid)
                        AND l.objsubid=2",
                    &[&db.site],
                )
                .await
                .expect("inspect period lifecycle advisory lock");
            let granted: i64 = row.get(0);
            let waiting: i64 = row.get(1);
            if granted == 1 && waiting >= 1 {
                break true;
            }
            tokio::task::yield_now().await;
        }
    })
    .await
    .unwrap_or(false);

    guard_tx
        .commit()
        .await
        .expect("release site lifecycle lock");
    let result = review_task.await.expect("join auditor review task");
    assert!(
        lock_wait_observed,
        "review did not wait behind the site's lifecycle transaction"
    );
    result.expect("review succeeds after lifecycle lock is released");

    // Model a concurrent review write after this AppState snapshot was loaded.
    // The repository's expected-status predicate must reject the stale update.
    let mut client = db.owner.get().await.expect("concurrent review connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    tx.execute(
        "UPDATE dues_periods SET review_status='FINDING_RAISED' WHERE id=$1",
        &[&db.period],
    )
    .await
    .expect("simulate a concurrent review status change");
    tx.commit().await.expect("commit concurrent review status");
    let stale_result = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        &db.period.to_string(),
        sitepulse_backend::models::ReviewDuesPeriodRequest {
            status: sitepulse_domain::domain::PeriodReviewStatus::FindingRaised,
            comment: Some("Stale concurrent finding".to_string()),
        },
        "review-lock-stale-cas",
    )
    .await;
    assert!(matches!(stale_result, Err(FinanceError::Conflict(_))));
    assert_eq!(
        state.inner.read().await.dues_periods[0].review_status,
        sitepulse_domain::domain::PeriodReviewStatus::Reviewed
    );
    // A refused stale call must not leave a vote or a SUCCESS audit event behind.
    let client = db
        .owner
        .get()
        .await
        .expect("stale review assertion connection");
    let stored: serde_json::Value = client
        .query_one(
            "SELECT review_votes FROM dues_periods WHERE id=$1",
            &[&db.period],
        )
        .await
        .expect("read the stored round")
        .get(0);
    assert_eq!(
        stored,
        serde_json::json!([]),
        "a refused vote leaves the stored round untouched"
    );
    let refused_events: i64 = client
        .query_one(
            "SELECT COUNT(*) FROM audit_events
              WHERE action='DUES_PERIOD_REVIEW_VOTED' AND request_id=$1",
            &[&"review-lock-stale-cas"],
        )
        .await
        .expect("count refused vote events")
        .get(0);
    assert_eq!(refused_events, 0, "a refused vote writes no audit event");
    db.drop_db().await;
}

// covers: SC-07-25-09
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn monthly_board_votes_persist_and_reload_until_the_round_is_applied() {
    let db = TestDb::create("period_board_votes").await;
    let mut client = db.owner.get().await.expect("auditor setup connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let mut auditors = Vec::new();
    for name in ["auditor-a", "auditor-b", "auditor-c"] {
        let id: i64 = tx
            .query_one(
                "INSERT INTO users (site_id,email,role,must_change_password,is_active)
                 VALUES ($1,$2,'AUDITOR',true,true) RETURNING id",
                &[&db.site, &format!("{name}@sitepulse.test")],
            )
            .await
            .expect("create an audit board member")
            .get(0);
        auditors.push(id);
    }
    tx.commit().await.expect("commit the audit board");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load period state");
    let manager = Caller {
        site_id: db.site.to_string(),
        user_id: "period-manager".to_string(),
        email: "manager@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    BillingPeriodService::new(&state)
        .close(&manager, &db.period.to_string(), "board-review-close")
        .await
        .expect("close the month");
    let member = |id: &i64| Caller {
        site_id: db.site.to_string(),
        user_id: id.to_string(),
        email: format!("auditor{id}@sitepulse.test"),
        role: Role::Auditor,
        unit_id: None,
    };
    let period_id = db.period.to_string();
    let reviewed = |comment: Option<String>| sitepulse_backend::models::ReviewDuesPeriodRequest {
        status: sitepulse_domain::domain::PeriodReviewStatus::Reviewed,
        comment,
    };

    let first = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &member(&auditors[0]),
        &period_id,
        reviewed(Some("First board note".to_string())),
        "board-vote-a",
    )
    .await
    .expect("the first member votes");
    assert_eq!(
        first.review_status,
        sitepulse_domain::domain::PeriodReviewStatus::AwaitingReview
    );

    // The loader rebuilds the open round from the period row.
    let reloaded = AppState::with_pool(Some(db.pool.clone()));
    reloaded.reload_from_db().await.expect("reload the round");
    {
        let inner = reloaded.inner.read().await;
        assert_eq!(inner.dues_period_review_votes.len(), 1);
        assert_eq!(
            inner.dues_period_review_votes[0].note.as_deref(),
            Some("First board note")
        );
        assert_eq!(
            inner.dues_period_review_votes[0].user_id,
            auditors[0].to_string()
        );
    }

    let second = sitepulse_backend::services::billing_period_review_service::review(
        &reloaded,
        &member(&auditors[1]),
        &period_id,
        reviewed(None),
        "board-vote-b",
    )
    .await
    .expect("the second member reaches the majority");
    assert_eq!(
        second.review_status,
        sitepulse_domain::domain::PeriodReviewStatus::Reviewed
    );

    let applied = AppState::with_pool(Some(db.pool.clone()));
    applied.reload_from_db().await.expect("reload the outcome");
    assert!(
        applied
            .inner
            .read()
            .await
            .dues_period_review_votes
            .is_empty(),
        "the applied round is over"
    );
    let client = db.owner.get().await.expect("audit connection");
    let changes: serde_json::Value = client
        .query_one(
            "SELECT changes FROM audit_events
              WHERE action='DUES_PERIOD_REVIEWED' AND resource_id=$1
              ORDER BY event_id DESC LIMIT 1",
            &[&period_id],
        )
        .await
        .expect("read the applied review event")
        .get(0);
    assert_eq!(changes["comment"], "First board note");
    assert_eq!(
        changes["votes"].as_array().map(Vec::len),
        Some(2),
        "both members' votes stay in the audit trail"
    );
    // #2002: the deciding vote is one action, so it writes one record.
    let vote_events: i64 = client
        .query_one(
            "SELECT COUNT(*) FROM audit_events
              WHERE action='DUES_PERIOD_REVIEW_VOTED' AND request_id=$1",
            &[&"board-vote-b"],
        )
        .await
        .expect("count deciding vote events")
        .get(0);
    assert_eq!(vote_events, 0);
    db.drop_db().await;
}

// covers: SC-07-25-12
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn concurrent_board_votes_from_two_processes_are_not_lost() {
    let db = TestDb::create("period_board_concurrent").await;
    let mut client = db.owner.get().await.expect("auditor setup connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let mut auditors = Vec::new();
    for name in ["auditor-a", "auditor-b", "auditor-c"] {
        let id: i64 = tx
            .query_one(
                "INSERT INTO users (site_id,email,role,must_change_password,is_active)
                 VALUES ($1,$2,'AUDITOR',true,true) RETURNING id",
                &[&db.site, &format!("{name}@sitepulse.test")],
            )
            .await
            .expect("create an audit board member")
            .get(0);
        auditors.push(id);
    }
    tx.commit().await.expect("commit the audit board");

    // Two application instances load the same open round, then both members vote.
    let first_state = AppState::with_pool(Some(db.pool.clone()));
    first_state
        .reload_from_db()
        .await
        .expect("load first state");
    let manager = Caller {
        site_id: db.site.to_string(),
        user_id: "period-manager".to_string(),
        email: "manager@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    BillingPeriodService::new(&first_state)
        .close(&manager, &db.period.to_string(), "concurrent-board-close")
        .await
        .expect("close the month");
    let second_state = AppState::with_pool(Some(db.pool.clone()));
    second_state
        .reload_from_db()
        .await
        .expect("load second state");
    let period_id = db.period.to_string();
    let member = |id: &i64| Caller {
        site_id: db.site.to_string(),
        user_id: id.to_string(),
        email: format!("auditor{id}@sitepulse.test"),
        role: Role::Auditor,
        unit_id: None,
    };
    let first_member = member(&auditors[0]);
    let second_member = member(&auditors[1]);
    let vote = || sitepulse_backend::models::ReviewDuesPeriodRequest {
        status: sitepulse_domain::domain::PeriodReviewStatus::Reviewed,
        comment: None,
    };
    let (first, second) = tokio::join!(
        sitepulse_backend::services::billing_period_review_service::review(
            &first_state,
            &first_member,
            &period_id,
            vote(),
            "concurrent-vote-a",
        ),
        sitepulse_backend::services::billing_period_review_service::review(
            &second_state,
            &second_member,
            &period_id,
            vote(),
            "concurrent-vote-b",
        ),
    );
    let first = first.expect("the first member's vote is recorded");
    let second = second.expect("the second member's vote is recorded");
    let statuses = [first.review_status, second.review_status];
    let reviewed = statuses
        .iter()
        .filter(|status| **status == sitepulse_domain::domain::PeriodReviewStatus::Reviewed)
        .count();
    let awaiting = statuses
        .iter()
        .filter(|status| **status == sitepulse_domain::domain::PeriodReviewStatus::AwaitingReview)
        .count();
    assert_eq!(
        (reviewed, awaiting),
        (1, 1),
        "either member may reach the majority first, but both votes count"
    );

    let reloaded = AppState::with_pool(Some(db.pool.clone()));
    reloaded.reload_from_db().await.expect("reload the outcome");
    {
        let inner = reloaded.inner.read().await;
        let period = inner
            .dues_periods
            .iter()
            .find(|period| period.id == period_id)
            .expect("the reviewed month is loaded");
        assert_eq!(
            period.review_status,
            sitepulse_domain::domain::PeriodReviewStatus::Reviewed
        );
        assert!(
            inner.dues_period_review_votes.is_empty(),
            "the applied round is over"
        );
    }
    let client = db.owner.get().await.expect("audit connection");
    let changes: serde_json::Value = client
        .query_one(
            "SELECT changes FROM audit_events
              WHERE action='DUES_PERIOD_REVIEWED' AND resource_id=$1
              ORDER BY event_id DESC LIMIT 1",
            &[&period_id],
        )
        .await
        .expect("read the applied review event")
        .get(0);
    assert_eq!(
        changes["votes"].as_array().map(Vec::len),
        Some(2),
        "neither member's vote was overwritten"
    );
    db.drop_db().await;
}

impl TestDb {
    async fn create(tag: &str) -> Self {
        let crate::test_db::TestDatabase {
            name,
            admin,
            owner,
            pool,
        } = crate::test_db::create(tag).await;
        let client = owner.get().await.expect("test connection");
        let row = client
            .query_one(
                "SELECT s.id, u.id
                   FROM sites s JOIN units u ON u.site_id=s.id AND u.deleted_at IS NULL
                  WHERE s.slug='begonya-sitesi' ORDER BY u.id LIMIT 1",
                &[],
            )
            .await
            .expect("seeded site and unit");
        let site: i64 = row.get(0);
        let unit: i64 = row.get(1);
        let other_site = client
            .query_one("SELECT id FROM sites WHERE slug='kardelen-rezidans'", &[])
            .await
            .expect("second seeded site")
            .get(0);
        let period = client
            .query_one(
                "INSERT INTO dues_periods (site_id,period_name,due_date,status,period_key)
                 VALUES ($1,'November 2026',DATE '2026-11-15','OPEN','2026-11') RETURNING id",
                &[&site],
            )
            .await
            .expect("create active test period")
            .get(0);
        let due = client
            .query_one(
                "INSERT INTO dues_liabilities
                    (unit_id,period,debtor_type,expense_type,principal_amount,due_date,status,period_key,dues_period_id)
                 VALUES ($1,'November 2026','OWNER','OPERATIONAL_DUES',100.00,DATE '2026-11-15','PENDING','2026-11',$2)
                 RETURNING id",
                &[&unit, &period],
            )
            .await
            .expect("create test liability")
            .get(0);
        Self {
            name,
            admin,
            owner,
            pool,
            site,
            other_site,
            unit,
            due,
            period,
        }
    }

    async fn drop_db(self) {
        drop(self.pool);
        if let Ok(client) = self.admin.get().await {
            let _ = client
                .batch_execute(&format!(
                    "DROP DATABASE IF EXISTS {} WITH (FORCE)",
                    self.name
                ))
                .await;
        }
    }
}

async fn begin_tenant_tx<'a>(
    client: &'a mut deadpool_postgres::Object,
    site: i64,
) -> deadpool_postgres::Transaction<'a> {
    let tx = client
        .transaction()
        .await
        .expect("start tenant transaction");
    db::tx_bind_tenant(&tx, site)
        .await
        .expect("bind tenant RLS");
    tx
}

async fn replace_site_managers(db: &TestDb, email: &str) -> i64 {
    let mut client = db.owner.get().await.expect("manager setup connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    tx.execute(
        "UPDATE users SET is_active=false,auth_version=auth_version+1
          WHERE site_id=$1 AND role='SITE_MANAGER' AND is_active",
        &[&db.site],
    )
    .await
    .expect("deactivate fixture managers");
    let user_id: i64 = tx
        .query_one(
            "INSERT INTO users (site_id,email,role,must_change_password,is_active)
             VALUES ($1,$2,'SITE_MANAGER',true,true) RETURNING id",
            &[&db.site, &email],
        )
        .await
        .expect("create the sole active test manager")
        .get(0);
    tx.commit().await.expect("commit manager setup");
    user_id
}

async fn add_site_manager(db: &TestDb, email: &str) -> i64 {
    let mut client = db.owner.get().await.expect("additional manager connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let user_id: i64 = tx
        .query_one(
            "INSERT INTO users (site_id,email,role,must_change_password,is_active)
             VALUES ($1,$2,'SITE_MANAGER',true,true) RETURNING id",
            &[&db.site, &email],
        )
        .await
        .expect("add active site manager")
        .get(0);
    tx.commit().await.expect("commit additional manager");
    user_id
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn reopen_approval_uses_current_auditor_roster() {
    let db = TestDb::create("period_auditor_roster").await;
    let manager_id = replace_site_managers(&db, "requester@sitepulse.test").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load period state");
    let manager = Caller {
        site_id: db.site.to_string(),
        user_id: manager_id.to_string(),
        email: "requester@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager, &db.period.to_string(), "close")
        .await
        .expect("close");
    let request = service
        .request_reopen(
            &manager,
            &db.period.to_string(),
            RequestPeriodReopen {
                reason: "Missing supplier invoice discovered".to_string(),
            },
            "request",
        )
        .await
        .expect("request");
    let mut client = db.owner.get().await.expect("auditor connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let auditor_id: i64 = tx.query_one(
        "INSERT INTO users (site_id,email,role,must_change_password,is_active) VALUES ($1,$2,'AUDITOR',true,true) RETURNING id",
        &[&db.site, &"auditor@sitepulse.test"],
    ).await.expect("add auditor").get(0);
    tx.commit().await.expect("commit auditor");
    let decision = DecidePeriodReopen {
        approve: true,
        decision_note: None,
    };
    assert!(matches!(
        service
            .decide_reopen(
                &manager,
                &request.id,
                decision.clone(),
                true,
                "manager-decision"
            )
            .await,
        Err(FinanceError::Forbidden(_))
    ));
    let auditor = Caller {
        user_id: auditor_id.to_string(),
        email: "auditor@sitepulse.test".to_string(),
        role: Role::Auditor,
        ..manager
    };
    let approved = service
        .decide_reopen(&auditor, &request.id, decision, false, "auditor-decision")
        .await
        .expect("auditor approves");
    assert!(!approved.self_approved);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn v38_corrections_and_v41_reevaluation_adjustments_round_trip_with_rls() {
    let db = TestDb::create("correction").await;
    let mut client = db.owner.get().await.expect("test connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let correction: i64 = tx.query_one(
        "INSERT INTO accrual_corrections
            (site_id,unit_id,due_id,period,debtor_type,kind,amount,reason,requested_by,requested_at,status)
         SELECT $1,$2,$3,'2026-11','OWNER','CREDIT_NOTE',10.00,'persistence check','requester',$4,'PENDING'
         RETURNING id",
        &[&db.site, &db.unit, &db.due, &Utc::now()],
    ).await.expect("insert correction").get(0);
    let adjustment: i64 = tx.query_one(
        "INSERT INTO ledger_adjustments
            (site_id,unit_id,due_id,kind,amount,reason,source,requested_by,requested_at,status,decided_by,decided_at)
         VALUES ($1,$2,$3,'PENALTY_REEVALUATION',1.00,'reevaluation test','PAYMENT_DATE','system',$4,'APPROVED','approver',$4)
         RETURNING id",
        &[&db.site, &db.unit, &db.due, &Utc::now()],
    ).await.expect("V41 adjustment constraint accepts new kind and source").get(0);
    tx.commit().await.expect("commit accrual rows");

    let mut client = db.owner.get().await.expect("second-site connection");
    let tx = begin_tenant_tx(&mut client, db.other_site).await;
    let rows: i64 = tx
        .query_one(
            "SELECT count(*) FROM accrual_corrections WHERE id=$1",
            &[&correction],
        )
        .await
        .expect("RLS correction read")
        .get(0);
    let adjustments: i64 = tx
        .query_one(
            "SELECT count(*) FROM ledger_adjustments WHERE id=$1",
            &[&adjustment],
        )
        .await
        .expect("RLS adjustment read")
        .get(0);
    assert_eq!(
        (rows, adjustments),
        (0, 0),
        "a second site cannot read either row"
    );
    tx.commit().await.expect("finish second-site read");

    let mut client = db.owner.get().await.expect("reload connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let correction_status: String = tx
        .query_one(
            "SELECT status FROM accrual_corrections WHERE id=$1",
            &[&correction],
        )
        .await
        .expect("read correction after reconnect")
        .get(0);
    let adjustment_kind: String = tx
        .query_one(
            "SELECT kind FROM ledger_adjustments WHERE id=$1",
            &[&adjustment],
        )
        .await
        .expect("read adjustment after reconnect")
        .get(0);
    assert_eq!(correction_status, "PENDING");
    assert_eq!(adjustment_kind, "PENALTY_REEVALUATION");
    tx.commit().await.expect("finish reload read");
    let reloaded = AppState::with_pool(Some(db.pool.clone()));
    reloaded
        .reload_from_db()
        .await
        .expect("reload corrections and adjustments");
    {
        let inner = reloaded.inner.read().await;
        assert!(inner
            .finance
            .corrections
            .iter()
            .any(|row| row.id == correction));
        assert!(inner
            .finance
            .adjustments
            .iter()
            .any(|row| row.id == adjustment));
    }
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn v40_late_fee_rows_and_v42_schedule_survive_database_reload() {
    let db = TestDb::create("schedule").await;
    let date = NaiveDate::from_ymd_opt(2026, 11, 19).expect("valid fixture date");
    let mut client = db.owner.get().await.expect("test connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    tx.execute(
        "UPDATE sites SET accrual_day=5,due_day=20,grace_days=7,catch_up_limit_months=9,go_live_date=$2 WHERE id=$1",
        &[&db.site, &date],
    ).await.expect("persist schedule");
    tx.execute(
        "UPDATE dues_liabilities SET grace_days=7 WHERE id=$1",
        &[&db.due],
    )
    .await
    .expect("persist liability grace");
    let late_fee: i64 = tx.query_one(
        "INSERT INTO late_fee_accruals (site_id,due_id,accrual_date,outstanding_principal,segment_start,segment_base,cumulative_fee,daily_amount)
         VALUES ($1,$2,$3,100.00,$3,0.00,1.00,0.10) RETURNING id",
        &[&db.site, &db.due, &date],
    ).await.expect("persist daily late fee").get(0);
    tx.commit().await.expect("commit fee and grace");

    let reloaded = AppState::with_pool(Some(db.pool.clone()));
    reloaded
        .reload_from_db()
        .await
        .expect("reload persisted state");
    {
        let inner = reloaded.inner.read().await;
        let schedule = inner
            .site_accrual_schedules
            .get(&db.site.to_string())
            .expect("schedule restored after reload");
        assert_eq!(schedule.accrual_day, 5);
        assert_eq!(schedule.due_day, 20);
        assert_eq!(schedule.grace_days, 7);
        assert_eq!(schedule.catch_up_limit_months, 9);
        assert_eq!(schedule.go_live_date, Some(date));
        assert!(inner
            .finance
            .late_fee_accruals
            .iter()
            .any(|row| row.id == late_fee));
    }
    let mut client = db.owner.get().await.expect("readback connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let row = tx.query_one(
        "SELECT s.accrual_day,s.due_day,s.grace_days,s.catch_up_limit_months,s.go_live_date,d.grace_days,l.cumulative_fee
           FROM sites s JOIN dues_liabilities d ON d.unit_id=$2 JOIN late_fee_accruals l ON l.id=$3
          WHERE s.id=$1 AND d.id=$4",
        &[&db.site, &db.unit, &late_fee, &db.due],
    ).await.expect("read back schedule, grace and late fee");
    assert_eq!(row.get::<_, i16>(0), 5);
    assert_eq!(row.get::<_, i16>(1), 20);
    assert_eq!(row.get::<_, i16>(2), 7);
    assert_eq!(row.get::<_, i16>(3), 9);
    assert_eq!(row.get::<_, NaiveDate>(4), date);
    assert_eq!(row.get::<_, i32>(5), 7);
    assert_eq!(row.get::<_, Decimal>(6), Decimal::ONE);
    tx.commit().await.expect("finish tenant readback");

    let mut client = db.owner.get().await.expect("second-site connection");
    let tx = begin_tenant_tx(&mut client, db.other_site).await;
    let hidden: i64 = tx
        .query_one(
            "SELECT count(*) FROM late_fee_accruals WHERE id=$1",
            &[&late_fee],
        )
        .await
        .expect("RLS late-fee read")
        .get(0);
    assert_eq!(hidden, 0, "second site cannot read the late-fee row");
    tx.commit().await.expect("finish second-site read");
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-07-12-42
async fn v43_period_close_snapshot_and_four_eyes_reopen_round_trip_with_rls() {
    let db = TestDb::create("period").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load period state");
    let caller = Caller {
        site_id: db.site.to_string(),
        user_id: "requester".to_string(),
        email: "requester@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let service = BillingPeriodService::new(&state);
    let snapshot = service
        .close(&caller, &db.period.to_string(), "pg-close")
        .await
        .expect("close period");
    assert_eq!(snapshot.period_id, db.period.to_string());
    let request = service
        .request_reopen(
            &caller,
            &db.period.to_string(),
            RequestPeriodReopen {
                reason: "database verification".to_string(),
            },
            "pg-reopen",
        )
        .await
        .expect("request reopen");
    let checker_id = add_site_manager(&db, "checker@sitepulse.test").await;
    let checker = Caller {
        user_id: checker_id.to_string(),
        email: "checker@sitepulse.test".to_string(),
        ..caller.clone()
    };
    service
        .decide_reopen(
            &checker,
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: Some("approved".to_string()),
            },
            true,
            "pg-decision",
        )
        .await
        .expect("approve reopen");

    {
        let mut client = db.owner.get().await.expect("site connection");
        let tx = begin_tenant_tx(&mut client, db.site).await;
        tx.execute(
            "UPDATE dues_periods SET review_status='REVIEWED' WHERE id=$1",
            &[&db.period],
        )
        .await
        .expect("set review status");
        tx.commit().await.expect("persist review status");
    }
    state
        .inner
        .write()
        .await
        .dues_periods
        .iter_mut()
        .find(|period| period.id == db.period.to_string())
        .expect("period remains loaded")
        .review_status = sitepulse_domain::domain::PeriodReviewStatus::Reviewed;

    let (accrual_status, _) = sitepulse_backend::handlers::accrue_monthly_dues(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::site(db.site.to_string()),
        axum::Json(sitepulse_backend::models::AccrueDuesPeriodRequest {
            site_id: db.site.to_string(),
            period: "2026-11".to_string(),
            amount: None,
            due_date: NaiveDate::from_ymd_opt(2026, 11, 15).expect("November due date"),
        }),
    )
    .await
    .expect("manual accrual after reopen");
    assert_eq!(accrual_status, axum::http::StatusCode::OK);
    let in_memory_period_state = {
        let inner = state.inner.read().await;
        let period = inner
            .dues_periods
            .iter()
            .find(|period| period.id == db.period.to_string())
            .expect("period remains loaded");
        (period.status, period.review_status)
    };
    assert_eq!(
        in_memory_period_state.0,
        sitepulse_backend::models::DuesPeriodStatus::Reopened
    );
    assert_eq!(
        in_memory_period_state.1,
        sitepulse_domain::domain::PeriodReviewStatus::Reviewed
    );

    let mut client = db.owner.get().await.expect("site read connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let period_row = tx
        .query_one(
            "SELECT status,review_status FROM dues_periods WHERE id=$1",
            &[&db.period],
        )
        .await
        .expect("read reopened period");
    let status: String = period_row.get(0);
    let review_status: String = period_row.get(1);
    let snapshot_count: i64 = tx
        .query_one(
            "SELECT count(*) FROM dues_period_snapshots WHERE period_id=$1",
            &[&db.period],
        )
        .await
        .expect("read snapshot")
        .get(0);
    let reopen_status: String = tx
        .query_one(
            "SELECT status FROM dues_period_reopen_requests WHERE id=$1",
            &[&request.id.parse::<i64>().expect("request id")],
        )
        .await
        .expect("read decision")
        .get(0);
    assert_eq!(status, "REOPENED");
    assert_eq!(review_status, "REVIEWED");
    assert_eq!(snapshot_count, 1);
    assert_eq!(reopen_status, "APPROVED");
    tx.commit().await.expect("finish site read");
    let mut client = db.owner.get().await.expect("other-site connection");
    let tx = begin_tenant_tx(&mut client, db.other_site).await;
    let hidden: i64 = tx
        .query_one(
            "SELECT count(*) FROM dues_period_snapshots WHERE period_id=$1",
            &[&db.period],
        )
        .await
        .expect("RLS snapshot read")
        .get(0);
    assert_eq!(hidden, 0, "second site cannot read snapshot");
    let hidden_requests: i64 = tx
        .query_one(
            "SELECT count(*) FROM dues_period_reopen_requests WHERE id=$1",
            &[&request.id.parse::<i64>().expect("request id")],
        )
        .await
        .expect("RLS reopen-request read")
        .get(0);
    assert_eq!(hidden_requests, 0, "second site cannot read reopen request");
    tx.commit().await.expect("finish other-site read");
    db.drop_db().await;
}

// covers: SC-07-12-25
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn sole_manager_reopen_persists_stable_identity_reason_and_audit_after_email_change() {
    let db = TestDb::create("period_self_approval").await;
    let manager_id = replace_site_managers(&db, "original@sitepulse.test").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load period state");
    let service = BillingPeriodService::new(&state);
    let original_email_caller = Caller {
        site_id: db.site.to_string(),
        user_id: manager_id.to_string(),
        email: "original@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    service
        .close(&original_email_caller, &db.period.to_string(), "self-close")
        .await
        .expect("close period");
    let request = service
        .request_reopen(
            &original_email_caller,
            &db.period.to_string(),
            RequestPeriodReopen {
                reason: "original reopen reason".to_string(),
            },
            "self-request",
        )
        .await
        .expect("request reopen");
    let mut client = db
        .owner
        .get()
        .await
        .expect("manager email update connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    tx.execute(
        "UPDATE users SET email=$3 WHERE id=$2 AND site_id=$1",
        &[&db.site, &manager_id, &"updated@sitepulse.test"],
    )
    .await
    .expect("persist manager email change");
    tx.commit().await.expect("commit manager email change");
    let updated_email_caller = Caller {
        email: "updated@sitepulse.test".to_string(),
        ..original_email_caller
    };
    service
        .decide_reopen(
            &updated_email_caller,
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "self-decision",
        )
        .await
        .expect("sole manager approves after changing email");

    let mut client = db.owner.get().await.expect("site read connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let row = tx
        .query_one(
            "SELECT reason,requested_by_user_id,decided_by_user_id,self_approved,status
               FROM dues_period_reopen_requests WHERE id=$1",
            &[&request.id.parse::<i64>().expect("request id")],
        )
        .await
        .expect("read persisted reopen request");
    let reason: String = row.get(0);
    let requested_by_user_id: Option<String> = row.get(1);
    let decided_by_user_id: Option<String> = row.get(2);
    let self_approved: bool = row.get(3);
    let status: String = row.get(4);
    let manager_id = manager_id.to_string();
    assert_eq!(reason, "original reopen reason");
    assert_eq!(requested_by_user_id.as_deref(), Some(manager_id.as_str()));
    assert_eq!(decided_by_user_id.as_deref(), Some(manager_id.as_str()));
    assert!(self_approved);
    assert_eq!(status, "APPROVED");
    tx.commit().await.expect("finish tenant request read");

    // Audit-event reads require an explicit audit permission context, so use
    // the schema-owner connection to verify the committed audit record.
    let audit_client = db.owner.get().await.expect("owner audit connection");
    let audit = audit_client
        .query_one(
            "SELECT action,changes->>'approved',changes->>'self_approved'
               FROM audit_events
              WHERE request_id=$1 AND action='DUES_PERIOD_REOPENED'
              ORDER BY event_id DESC LIMIT 1",
            &[&"self-decision"],
        )
        .await
        .expect("read persisted reopen decision audit");
    let action: String = audit.get(0);
    let approved: Option<String> = audit.get(1);
    let audited_self_approved: Option<String> = audit.get(2);
    assert_eq!(action, "DUES_PERIOD_REOPENED");
    assert_eq!(approved.as_deref(), Some("true"));
    assert_eq!(audited_self_approved.as_deref(), Some("true"));
    db.drop_db().await;
}

// covers: SC-07-12-24
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn self_approval_uses_the_database_manager_roster_when_the_cache_is_stale() {
    let db = TestDb::create("period_stale_manager_cache").await;
    let manager_id = replace_site_managers(&db, "requester@sitepulse.test").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load period state");
    let service = BillingPeriodService::new(&state);
    let caller = Caller {
        site_id: db.site.to_string(),
        user_id: manager_id.to_string(),
        email: "requester@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    service
        .close(&caller, &db.period.to_string(), "stale-cache-close")
        .await
        .expect("close period");
    let request = service
        .request_reopen(
            &caller,
            &db.period.to_string(),
            RequestPeriodReopen {
                reason: "verify current manager roster".to_string(),
            },
            "stale-cache-request",
        )
        .await
        .expect("create reopen request");

    let second_manager_email = format!("second-manager-{}@sitepulse.test", db.site);
    add_site_manager(&db, &second_manager_email).await;

    let decision = service
        .decide_reopen(
            &caller,
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "stale-cache-decision",
        )
        .await;
    assert!(matches!(decision, Err(FinanceError::Forbidden(_))));

    let mut client = db.owner.get().await.expect("read rejected decision");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let row = tx
        .query_one(
            "SELECT r.status,p.status
               FROM dues_period_reopen_requests r
               JOIN dues_periods p ON p.id=r.period_id
              WHERE r.id=$1",
            &[&request.id.parse::<i64>().expect("numeric request id")],
        )
        .await
        .expect("read pending request and closed period");
    let request_status: String = row.get(0);
    let period_status: String = row.get(1);
    assert_eq!(request_status, "PENDING");
    assert_eq!(period_status, "CLOSED");
    tx.commit().await.expect("finish rejection-state read");

    let audit_client = db.owner.get().await.expect("audit read connection");
    let decision_audits: i64 = audit_client
        .query_one(
            "SELECT count(*) FROM audit_events
              WHERE request_id=$1 AND action='DUES_PERIOD_REOPEN_DECIDED'",
            &[&"stale-cache-decision"],
        )
        .await
        .expect("read absent decision audit")
        .get(0);
    assert_eq!(decision_audits, 0);
    db.drop_db().await;
}

// covers: SC-07-12-15
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn self_approval_waits_for_a_concurrent_manager_roster_change() {
    let db = TestDb::create("period_manager_roster_lock").await;
    let manager_id = replace_site_managers(&db, "requester@sitepulse.test").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load period state");
    let caller = Caller {
        site_id: db.site.to_string(),
        user_id: manager_id.to_string(),
        email: "requester@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let service = BillingPeriodService::new(&state);
    service
        .close(&caller, &db.period.to_string(), "lock-close")
        .await
        .expect("close period");
    let request = service
        .request_reopen(
            &caller,
            &db.period.to_string(),
            RequestPeriodReopen {
                reason: "verify concurrent manager roster change".to_string(),
            },
            "lock-request",
        )
        .await
        .expect("create reopen request");

    // This insert's trigger takes the manager-roster advisory lock and retains
    // it until commit, just as a concurrent production roster update would.
    let mut roster_client = db.owner.get().await.expect("roster transaction connection");
    let roster_tx = begin_tenant_tx(&mut roster_client, db.site).await;
    let second_manager_email = format!("lock-manager-{}@sitepulse.test", db.site);
    roster_tx
        .execute(
            "INSERT INTO users (site_id,email,role,must_change_password,is_active)
             VALUES ($1,$2,'SITE_MANAGER',true,true)",
            &[&db.site, &second_manager_email],
        )
        .await
        .expect("insert second manager while holding roster lock");

    let decision_state = state.clone();
    let decision_caller = caller.clone();
    let decision_request_id = request.id.clone();
    let decision = tokio::spawn(async move {
        BillingPeriodService::new(&decision_state)
            .decide_reopen(
                &decision_caller,
                &decision_request_id,
                DecidePeriodReopen {
                    approve: true,
                    decision_note: None,
                },
                true,
                "lock-decision",
            )
            .await
    });

    let lock_wait_observed = tokio::time::timeout(Duration::from_secs(3), async {
        loop {
            if decision.is_finished() {
                break false;
            }
            let client = db
                .owner
                .get()
                .await
                .expect("lock observation connection");
            let row = client
                .query_one(
                    "WITH expected AS (
                         SELECT hashtextextended('site-manager-roster:' || $1::bigint::text, 0) AS key
                     )
                     SELECT count(*) FILTER (WHERE l.granted),
                            count(*) FILTER (WHERE NOT l.granted)
                       FROM pg_locks l, expected e
                      WHERE l.locktype='advisory'
                        AND l.database=(SELECT oid FROM pg_database WHERE datname=current_database())
                        AND l.classid=((e.key >> 32) & 4294967295)::oid
                        AND l.objid=(e.key & 4294967295)::oid
                        AND l.objsubid=1",
                    &[&db.site],
                )
                .await
                .expect("inspect site roster advisory lock");
            let granted: i64 = row.get(0);
            let waiting: i64 = row.get(1);
            if granted == 1 && waiting >= 1 {
                break true;
            }
            tokio::task::yield_now().await;
        }
    })
    .await
    .unwrap_or(false);

    roster_tx
        .commit()
        .await
        .expect("commit second manager roster change");
    let decision_result = decision.await.expect("join self-approval task");
    assert!(
        lock_wait_observed,
        "self-approval did not wait behind the site's manager-roster transaction"
    );
    assert!(matches!(decision_result, Err(FinanceError::Forbidden(_))));

    let mut client = db.owner.get().await.expect("read locked decision state");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let row = tx
        .query_one(
            "SELECT r.status,p.status
               FROM dues_period_reopen_requests r
               JOIN dues_periods p ON p.id=r.period_id
              WHERE r.id=$1",
            &[&request.id.parse::<i64>().expect("numeric request id")],
        )
        .await
        .expect("read pending request and closed period");
    assert_eq!(row.get::<_, String>(0), "PENDING");
    assert_eq!(row.get::<_, String>(1), "CLOSED");
    tx.commit().await.expect("finish decision state read");

    let audit_client = db.owner.get().await.expect("audit read connection");
    let decision_audits: i64 = audit_client
        .query_one(
            "SELECT count(*) FROM audit_events
              WHERE request_id=$1 AND action='DUES_PERIOD_REOPEN_DECIDED'",
            &[&"lock-decision"],
        )
        .await
        .expect("read absent decision audit")
        .get(0);
    assert_eq!(decision_audits, 0);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn reload_keeps_one_canonical_dues_period_per_database_row() {
    let db = TestDb::create("period_loader").await;
    // A second period of the same name in another site must stay a separate row.
    let other_period: i64 = {
        let client = db.owner.get().await.expect("test connection");
        client
            .query_one(
                "INSERT INTO dues_periods (site_id,period_name,due_date,status,period_key)
                 VALUES ($1,'November 2026',DATE '2026-11-15','OPEN','2026-11') RETURNING id",
                &[&db.other_site],
            )
            .await
            .expect("create period in the other site")
            .get(0)
    };
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load period state");

    let expected_site_id = db.site.to_string();
    let expected_period_id = db.period.to_string();
    let (period_count, loaded_site_id) = {
        let inner = state.inner.read().await;
        let matches: Vec<_> = inner
            .dues_periods
            .iter()
            .filter(|period| period.id == expected_period_id)
            .collect();
        (
            matches.len(),
            matches.first().map(|period| period.site_id.clone()),
        )
    };

    // No stray copy under another id: exactly one loaded period per site for this key.
    let november_periods = {
        let inner = state.inner.read().await;
        inner
            .dues_periods
            .iter()
            .filter(|period| period.period_name == "November 2026")
            .count()
    };
    let other_id = other_period.to_string();
    let expected_other_site = db.other_site.to_string();
    let (other_count, other_loaded_site) = {
        let inner = state.inner.read().await;
        let matches: Vec<_> = inner
            .dues_periods
            .iter()
            .filter(|period| period.id == other_id)
            .collect();
        (
            matches.len(),
            matches.first().map(|period| period.site_id.clone()),
        )
    };

    drop(state);
    db.drop_db().await;

    assert_eq!(period_count, 1);
    assert_eq!(loaded_site_id.as_deref(), Some(expected_site_id.as_str()));
    assert_eq!(november_periods, 2);
    assert_eq!(other_count, 1);
    assert_eq!(
        other_loaded_site.as_deref(),
        Some(expected_other_site.as_str())
    );
}

// covers: SC-07-12-29
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn period_close_and_reopen_approval_serialize_on_the_site_lifecycle_guard() {
    let db = TestDb::create("period_race").await;
    let client = db.owner.get().await.expect("period setup connection");
    client
        .execute(
            "UPDATE dues_periods SET status='CLOSED' WHERE id=$1 AND site_id=$2",
            &[&db.period, &db.site],
        )
        .await
        .expect("close November fixture period");
    let december: i64 = client
        .query_one(
            "INSERT INTO dues_periods (site_id,period_name,due_date,status,period_key) VALUES ($1,'December 2026',DATE '2026-12-15','OPEN','2026-12') RETURNING id",
            &[&db.site],
        )
        .await
        .expect("create December period")
        .get(0);

    let setup_state = AppState::with_pool(Some(db.pool.clone()));
    setup_state
        .reload_from_db()
        .await
        .expect("load close/reopen fixture");
    let requester = Caller {
        site_id: db.site.to_string(),
        user_id: "requester".to_string(),
        email: "requester@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let request = BillingPeriodService::new(&setup_state)
        .request_reopen(
            &requester,
            &db.period.to_string(),
            RequestPeriodReopen {
                reason: "Reopen during a later month close".to_string(),
            },
            "race-reopen-request",
        )
        .await
        .expect("create pending November reopen request");

    // Each operation uses its own application snapshot so the test reaches the database
    // guard instead of being decided by an in-memory check from the competing operation.
    let close_state = AppState::with_pool(Some(db.pool.clone()));
    close_state
        .reload_from_db()
        .await
        .expect("load close state");
    let reopen_state = AppState::with_pool(Some(db.pool.clone()));
    reopen_state
        .reload_from_db()
        .await
        .expect("load reopen state");
    let closer = Caller {
        user_id: "december-closer".to_string(),
        email: "closer@sitepulse.test".to_string(),
        ..requester.clone()
    };
    let checker_id = add_site_manager(&db, "checker@sitepulse.test").await;
    let checker = Caller {
        user_id: checker_id.to_string(),
        email: "checker@sitepulse.test".to_string(),
        ..requester
    };

    let mut guard_client = db.owner.get().await.expect("guard connection");
    let guard_tx = guard_client
        .transaction()
        .await
        .expect("begin lifecycle guard transaction");
    sitepulse_backend::db::tx_bind_tenant(&guard_tx, db.site)
        .await
        .expect("bind lifecycle guard tenant");
    sitepulse_backend::db::billing_period_repository::lock_site_period_lifecycle(
        &guard_tx, db.site,
    )
    .await
    .expect("acquire lifecycle guard");

    let mut close_task = tokio::spawn(async move {
        BillingPeriodService::new(&close_state)
            .close(&closer, &december.to_string(), "race-close")
            .await
    });
    let reopen_id = request.id.clone();
    let mut reopen_task = tokio::spawn(async move {
        BillingPeriodService::new(&reopen_state)
            .decide_reopen(
                &checker,
                &reopen_id,
                DecidePeriodReopen {
                    approve: true,
                    decision_note: None,
                },
                true,
                "race-reopen-decision",
            )
            .await
    });
    assert!(
        tokio::time::timeout(std::time::Duration::from_millis(100), &mut close_task)
            .await
            .err()
            .is_some()
    );
    assert!(
        tokio::time::timeout(std::time::Duration::from_millis(100), &mut reopen_task)
            .await
            .err()
            .is_some()
    );
    guard_tx.commit().await.expect("release lifecycle guard");

    let close_result = close_task.await.expect("close worker join");
    let reopen_result = reopen_task.await.expect("reopen worker join");
    assert_ne!(
        close_result.is_ok(),
        reopen_result.is_ok(),
        "one transition must see and reject the other's conflicting period state"
    );

    let rows = client
        .query(
            "SELECT period_key,status FROM dues_periods WHERE site_id=$1 AND period_key IN ('2026-11','2026-12') ORDER BY period_key",
            &[&db.site],
        )
        .await
        .expect("read serialized period states");
    let november: String = rows[0].get(1);
    let december_status: String = rows[1].get(1);
    assert!(
        november != "OPEN" || december_status != "CLOSED",
        "a later period must not be closed while an earlier period is reopened"
    );

    client
        .execute(
            "UPDATE dues_periods SET status='CLOSED' WHERE id=$1 AND site_id=$2",
            &[&december, &db.site],
        )
        .await
        .expect("close December for the earlier-accrual check");
    let empty_dues: Vec<(sitepulse_backend::models::DuesLiability, Option<String>)> = Vec::new();
    let skipped = vec!["no eligible unit".to_string()];
    let earlier_accrual = sitepulse_backend::db::commit_accrual_batch(
        &db.pool,
        &sitepulse_backend::db::AccrualBatch {
            site_id: &db.site.to_string(),
            period_key: "2026-10",
            period_label: "October 2026",
            due_date: NaiveDate::from_ymd_opt(2026, 10, 15).unwrap(),
            source: "SCHEDULER",
            dues: &empty_dues,
            skipped: &skipped,
            has_unowned_units: false,
        },
    )
    .await;
    assert!(
        earlier_accrual.err().is_some(),
        "an earlier month cannot open after December closes"
    );
    let october_count: i64 = client
        .query_one(
            "SELECT count(*) FROM dues_periods WHERE site_id=$1 AND period_key='2026-10'",
            &[&db.site],
        )
        .await
        .expect("check rejected earlier accrual")
        .get(0);
    assert_eq!(october_count, 0);
    db.drop_db().await;
}

// covers: SC-07-12-30
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn same_month_accrual_waiting_ahead_of_close_is_included_in_the_snapshot() {
    let db = TestDb::create("close_accrual_race").await;
    let client = db.owner.get().await.expect("unit lookup connection");
    let other_unit: i64 = client
        .query_one(
            "SELECT id FROM units WHERE site_id=$1 AND deleted_at IS NULL AND id<>$2 ORDER BY id LIMIT 1",
            &[&db.site, &db.unit],
        )
        .await
        .expect("find a second unit")
        .get(0);
    let due = sitepulse_backend::models::DuesLiability {
        id: String::new(),
        unit_id: other_unit.to_string(),
        period: "November 2026".to_string(),
        principal_amount: Decimal::new(5000, 2),
        delay_penalty: Decimal::ZERO,
        total_amount: Decimal::new(5000, 2),
        due_date: NaiveDate::from_ymd_opt(2026, 11, 15).expect("valid due date"),
        status: sitepulse_backend::models::DebtStatus::Pending,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type: sitepulse_backend::models::DebtorType::Owner,
        expense_type: sitepulse_backend::models::ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    };
    let dues = vec![(due, None)];
    let skipped: Vec<String> = Vec::new();
    let mut guard_client = db.owner.get().await.expect("lifecycle guard connection");
    let guard_tx = guard_client
        .transaction()
        .await
        .expect("begin guard transaction");
    db::tx_bind_tenant(&guard_tx, db.site)
        .await
        .expect("bind guard tenant");
    db::billing_period_repository::lock_site_period_lifecycle(&guard_tx, db.site)
        .await
        .expect("hold site lifecycle lock");

    let accrual_pool = db.pool.clone();
    let site_id = db.site.to_string();
    let mut accrual_task = tokio::spawn(async move {
        db::commit_accrual_batch(
            &accrual_pool,
            &db::AccrualBatch {
                site_id: &site_id,
                period_key: "2026-11",
                period_label: "November 2026",
                due_date: NaiveDate::from_ymd_opt(2026, 11, 15).expect("valid due date"),
                source: "SCHEDULER",
                dues: &dues,
                skipped: &skipped,
                has_unowned_units: false,
            },
        )
        .await
    });
    assert!(
        tokio::time::timeout(std::time::Duration::from_millis(100), &mut accrual_task)
            .await
            .err()
            .is_some()
    );

    let close_state = AppState::with_pool(Some(db.pool.clone()));
    close_state
        .reload_from_db()
        .await
        .expect("load close state");
    let caller = Caller {
        site_id: db.site.to_string(),
        user_id: "period-closer".to_string(),
        email: "closer@sitepulse.test".to_string(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let close_period = db.period.to_string();
    let mut close_task = tokio::spawn(async move {
        BillingPeriodService::new(&close_state)
            .close(&caller, &close_period, "close-accrual-race")
            .await
    });
    assert!(
        tokio::time::timeout(std::time::Duration::from_millis(100), &mut close_task)
            .await
            .err()
            .is_some()
    );
    guard_tx.commit().await.expect("release lifecycle guard");

    accrual_task
        .await
        .expect("accrual worker join")
        .expect("same-month accrual commits before close");
    let snapshot = close_task
        .await
        .expect("close worker join")
        .expect("close period after accrual");
    let total_accrued: Decimal = client
        .query_one(
            "SELECT COALESCE(sum(principal_amount),0)::numeric FROM dues_liabilities WHERE period_key='2026-11' AND unit_id IN (SELECT id FROM units WHERE site_id=$1)",
            &[&db.site],
        )
        .await
        .expect("read committed same-month dues")
        .get(0);
    assert_eq!(snapshot.accrued, total_accrued);
    assert_eq!(snapshot.accrued, Decimal::new(15000, 2));
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn timestamp_migration_widens_an_int_registry_and_applies() {
    let db = TestDb::create("timestamp_migration_widens_registry").await;
    let client = db.owner.get().await.expect("registry setup connection");
    // A pre-timestamp registry holds only the sequential versions, which fit INT.
    client
        .batch_execute(&format!(
            "DELETE FROM schema_migrations WHERE version > {max};
             ALTER TABLE schema_migrations ALTER COLUMN version TYPE INT",
            max = i32::MAX
        ))
        .await
        .expect("restore the pre-timestamp registry");
    drop(client);
    let sequential: Vec<_> = migrations::MIGRATIONS
        .iter()
        .filter(|m| m.version <= i64::from(i32::MAX))
        .map(|m| migrations::Migration {
            version: m.version,
            name: m.name,
            sql: m.sql,
        })
        .collect();
    assert!(migrations::run_set(&db.owner, &sequential)
        .await
        .expect("an INT registry with nothing pending still starts")
        .is_empty());

    let pending = migrations::Migration {
        version: 29990101000000,
        name: "V29990101000000__probe.sql",
        sql: "SELECT 1",
    };
    let applied = migrations::run_set(&db.owner, &[pending])
        .await
        .expect("apply a timestamp migration");
    assert_eq!(applied, vec![29990101000000]);
}
