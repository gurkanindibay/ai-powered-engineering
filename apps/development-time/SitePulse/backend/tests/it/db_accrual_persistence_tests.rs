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
    let checker = Caller {
        user_id: "checker".to_string(),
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
            "pg-decision",
        )
        .await
        .expect("approve reopen");

    let mut client = db.owner.get().await.expect("site read connection");
    let tx = begin_tenant_tx(&mut client, db.site).await;
    let status: String = tx
        .query_one("SELECT status FROM dues_periods WHERE id=$1", &[&db.period])
        .await
        .expect("read reopened period")
        .get(0);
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
    assert_eq!(status, "OPEN");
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

// covers: SC-07-12-16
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
              WHERE request_id=$1 AND action='DUES_PERIOD_REOPEN_DECIDED'
              ORDER BY event_id DESC LIMIT 1",
            &[&"self-decision"],
        )
        .await
        .expect("read persisted reopen decision audit");
    let action: String = audit.get(0);
    let approved: Option<String> = audit.get(1);
    let audited_self_approved: Option<String> = audit.get(2);
    assert_eq!(action, "DUES_PERIOD_REOPEN_DECIDED");
    assert_eq!(approved.as_deref(), Some("true"));
    assert_eq!(audited_self_approved.as_deref(), Some("true"));
    db.drop_db().await;
}

// covers: SC-07-12-15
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
