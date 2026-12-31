//! PostgreSQL coverage for durable, tenant-scoped reassignment requests.

use chrono::{DateTime, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::{
    db::{self, payment_reassignment_repository as repo},
    models::{DebtorType, PaymentReassignment, Role, REQUEST_PENDING, REQUEST_REJECTED},
};
use sitepulse_domain::domain::self_approval::FourEyesApprovalError;

fn fixture_time() -> DateTime<Utc> {
    DateTime::from_timestamp(1_735_689_600, 0).expect("fixed fixture timestamp")
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn reassignment_requests_survive_reload_and_lock_decisions_per_site() {
    let database = crate::test_db::create("payment_reassignment").await;
    let client = database.owner.get().await.expect("fixture connection");
    let units = client
        .query(
            "SELECT id, site_id FROM units WHERE site_id IS NOT NULL ORDER BY site_id, id",
            &[],
        )
        .await
        .expect("seeded units");
    let source: i64 = units[0].get("id");
    let site: i64 = units[0].get("site_id");
    let target: i64 = units
        .iter()
        .find(|row| row.get::<_, i64>("site_id") == site && row.get::<_, i64>("id") != source)
        .expect("second site unit")
        .get("id");
    let other_site: i64 = client
        .query_one(
            "INSERT INTO sites (name, slug) VALUES ('Other site', 'reassignment-other') RETURNING id",
            &[],
        )
        .await
        .expect("other site")
        .get(0);
    let receipt: i64 = client
        .query_one(
            "INSERT INTO payment_receipts
         (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role,
          total_amount, payment_channel, allocated_principal, verification_hash)
         VALUES ($1, $2, 'TAH-REASSIGNMENT-TEST', 999999999, 'Test Payer', 'OWNER',
                 100, 'MANUAL_CASH', 100, 'test') RETURNING id",
            &[&site, &source],
        )
        .await
        .expect("seed original receipt")
        .get(0);
    drop(client);

    let mut request = PaymentReassignment {
        id: String::new(),
        site_id: site.to_string(),
        original_receipt_id: receipt,
        original_receipt_number: "TAH-REASSIGNMENT-TEST".into(),
        original_unit_id: source.to_string(),
        original_payer_role: DebtorType::Owner,
        amount: Decimal::new(10000, 2),
        target_unit_id: target.to_string(),
        target_payer_role: DebtorType::Tenant,
        target_payer_name: Some("Test Payer".into()),
        target_due_ids: vec![],
        reason: "Wrong flat".into(),
        status: REQUEST_PENDING.into(),
        requested_by: "manager-one".into(),
        requested_at: fixture_time(),
        decided_by: None,
        decided_at: None,
        decision_note: None,
        reversal_receipt_number: None,
        replacement_receipt_number: None,
        self_approved: false,
    };
    repo::insert(&database.pool, site, &mut request)
        .await
        .expect("insert request");
    assert!(request.id.starts_with("PRG-"));
    let saved = repo::list(&database.pool, site)
        .await
        .expect("reload requests");
    assert_eq!(saved.len(), 1);
    assert_eq!(saved[0].id, request.id);
    assert_eq!(saved[0].amount, request.amount);
    let book = db::finance_store::load_finance_book(&database.pool)
        .await
        .expect("hydrate finance book");
    assert_eq!(book.payment_reassignments.len(), 1);
    assert_eq!(book.payment_reassignments[0].id, request.id);
    assert!(repo::list(&database.pool, other_site)
        .await
        .expect("other site")
        .is_empty());
    let duplicate = repo::insert(&database.pool, site, &mut request).await;
    let error = duplicate.expect_err("duplicate request must be refused");
    let constraint = error
        .downcast_ref::<tokio_postgres::Error>()
        .and_then(|error| error.as_db_error())
        .and_then(|error| error.constraint());
    assert_eq!(constraint, Some("uq_payment_reassignments_active_receipt"));

    let mut connection = database.pool.get().await.expect("runtime connection");
    let tx = connection.transaction().await.expect("transaction");
    db::tx_bind_tenant(&tx, other_site)
        .await
        .expect("bind other site");
    let other_book = db::finance_store::load_finance_book_in_transaction(&tx)
        .await
        .expect("load tenant-scoped finance snapshot");
    assert!(other_book.payment_reassignments.is_empty());
    assert!(repo::tx_get_for_update(&tx, site, &request.id)
        .await
        .expect("scoped lookup")
        .is_none());
    tx.rollback().await.expect("rollback");

    let tx = connection.transaction().await.expect("transaction");
    db::tx_bind_tenant(&tx, site).await.expect("bind site");
    let mut locked = repo::tx_get_for_update(&tx, site, &request.id)
        .await
        .expect("lock request")
        .expect("request exists");
    locked.status = REQUEST_REJECTED.into();
    locked.decided_by = Some("manager-two".into());
    locked.decided_at = Some(fixture_time());
    repo::tx_update(&tx, site, &locked)
        .await
        .expect("update decision");
    tx.rollback().await.expect("rollback decision");
    assert_eq!(
        repo::list(&database.pool, site).await.expect("reload")[0].status,
        REQUEST_PENDING
    );

    let tx = connection.transaction().await.expect("transaction");
    db::tx_bind_tenant(&tx, site).await.expect("bind site");
    let mut locked = repo::tx_get_for_update(&tx, site, &request.id)
        .await
        .expect("lock request")
        .expect("request exists");
    assert_eq!(locked.status, REQUEST_PENDING);
    let (ready, waiting) = tokio::sync::oneshot::channel();
    let other_pool = database.pool.clone();
    let other_id = request.id.clone();
    let mut second = tokio::spawn(async move {
        let mut connection = other_pool.get().await.expect("second connection");
        let tx = connection.transaction().await.expect("second transaction");
        db::tx_bind_tenant(&tx, site)
            .await
            .expect("bind second site");
        ready.send(()).expect("signal lock attempt");
        let record = repo::tx_get_for_update(&tx, site, &other_id)
            .await
            .expect("second lock")
            .expect("request exists");
        tx.commit().await.expect("second commit");
        record.status
    });
    waiting.await.expect("second transaction ready");
    assert!(matches!(
        tokio::time::timeout(std::time::Duration::from_millis(100), &mut second).await,
        Err(tokio::time::error::Elapsed { .. })
    ));
    repo::tx_update(&tx, site, &{
        locked.status = REQUEST_REJECTED.into();
        locked.decided_by = Some("manager-two".into());
        locked.decided_at = Some(fixture_time());
        locked
    })
    .await
    .expect("commit decision");
    tx.commit().await.expect("commit");
    assert_eq!(second.await.expect("second task"), REQUEST_REJECTED);
    assert_eq!(
        repo::list(&database.pool, site).await.expect("reload")[0].status,
        REQUEST_REJECTED
    );
    let tx = connection
        .transaction()
        .await
        .expect("snapshot transaction");
    tx.batch_execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
        .await
        .expect("repeatable read");
    db::tx_bind_tenant(&tx, site)
        .await
        .expect("bind snapshot site");
    let snapshot = db::finance_store::load_finance_book_in_transaction(&tx)
        .await
        .expect("load snapshot");
    assert_eq!(snapshot.payment_reassignments[0].reason, "Wrong flat");
    database
        .owner
        .get()
        .await
        .expect("fixture connection")
        .execute(
            "UPDATE payment_reassignments SET reason = 'Updated reason' WHERE site_id = $1",
            &[&site],
        )
        .await
        .expect("concurrent update");
    assert_eq!(
        repo::tx_list(&tx, site).await.expect("same snapshot")[0].reason,
        "Wrong flat"
    );
    tx.commit().await.expect("finish snapshot");
    assert_eq!(
        repo::list(&database.pool, site)
            .await
            .expect("new snapshot")[0]
            .reason,
        "Updated reason"
    );
    let tx = connection.transaction().await.expect("lock transaction");
    db::tx_bind_tenant(&tx, site).await.expect("bind lock site");
    repo::tx_lock_reassignment_site(&tx, site)
        .await
        .expect("site lock");
    let (ready, waiting) = tokio::sync::oneshot::channel();
    let pool = database.pool.clone();
    let mut lock_waiter = tokio::spawn(async move {
        let mut client = pool.get().await.expect("waiter connection");
        let tx = client.transaction().await.expect("waiter transaction");
        db::tx_bind_tenant(&tx, site)
            .await
            .expect("bind waiter site");
        ready.send(()).expect("signal waiter");
        repo::tx_lock_reassignment_site(&tx, site)
            .await
            .expect("wait for site lock");
        tx.commit().await.expect("waiter commit");
    });
    waiting.await.expect("waiter ready");
    assert!(matches!(
        tokio::time::timeout(std::time::Duration::from_millis(100), &mut lock_waiter).await,
        Err(tokio::time::error::Elapsed { .. })
    ));
    tx.commit().await.expect("release site lock");
    lock_waiter.await.expect("waiter completed");
    drop(connection);
    database.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn self_approval_checks_current_roster_and_step_up() {
    let database = crate::test_db::create("reassignment_roster").await;
    let owner = database.owner.get().await.expect("fixture connection");
    let site: i64 = owner
        .query_one(
            "INSERT INTO sites (name, slug) VALUES ('Roster test', 'reassignment-roster') RETURNING id",
            &[],
        )
        .await
        .expect("site")
        .get(0);
    let manager: i64 = owner
        .query_one(
            "INSERT INTO users (site_id, email, role, is_active)
             VALUES ($1, 'first-roster@example.test', 'SITE_MANAGER', true) RETURNING id",
            &[&site],
        )
        .await
        .expect("first manager")
        .get(0);
    let mut connection = database.pool.get().await.expect("runtime connection");
    let tx = connection.transaction().await.expect("transaction");
    db::tx_bind_tenant(&tx, site).await.expect("bind site");
    let now = fixture_time();
    let caller = manager.to_string();
    assert_eq!(
        repo::tx_authorize_four_eyes(
            &tx,
            site,
            &caller,
            Role::SiteManager,
            true,
            true,
            false,
            now
        )
        .await
        .expect("step-up check"),
        Err(FourEyesApprovalError::StepUpRequired)
    );
    assert_eq!(
        repo::tx_authorize_four_eyes(&tx, site, &caller, Role::SiteManager, true, true, true, now)
            .await
            .expect("sole manager check"),
        Ok(true)
    );
    tx.commit().await.expect("release roster lock");
    owner
        .execute(
            "INSERT INTO users (site_id, email, role, is_active)
             VALUES ($1, 'second-roster@example.test', 'SITE_MANAGER', true)",
            &[&site],
        )
        .await
        .expect("add second manager outside cached state");
    let tx = connection.transaction().await.expect("transaction");
    db::tx_bind_tenant(&tx, site).await.expect("bind site");
    assert_eq!(
        repo::tx_authorize_four_eyes(&tx, site, &caller, Role::SiteManager, true, true, true, now)
            .await
            .expect("updated roster check"),
        Err(FourEyesApprovalError::FourEyesRequired)
    );
    tx.commit().await.expect("commit");
    drop(connection);
    drop(owner);
    database.drop_db().await;
}

// covers: SC-07-27-08
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn receipt_lookup_scopes_numeric_and_number_identifiers_to_the_site() {
    let database = crate::test_db::create("receipt_lookup_scope").await;
    let client = database.owner.get().await.expect("fixture connection");
    let unit = client
        .query_one(
            "SELECT id, site_id FROM units WHERE site_id IS NOT NULL ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded unit");
    let unit_id: i64 = unit.get("id");
    let site: i64 = unit.get("site_id");
    let other_site: i64 = client.query_one(
        "INSERT INTO sites (name, slug) VALUES ('Other site', 'receipt-lookup-other') RETURNING id",
        &[],
    ).await.expect("other site").get(0);
    let receipt: i64 = client
        .query_one(
            "INSERT INTO payment_receipts
         (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role,
          total_amount, payment_channel, allocated_principal, verification_hash)
         VALUES ($1, $2, 'TAH-LOOKUP-SCOPE', 999999999, 'Test Payer', 'OWNER',
                 100, 'MANUAL_CASH', 100, 'test') RETURNING id",
            &[&site, &unit_id],
        )
        .await
        .expect("seed receipt")
        .get(0);
    drop(client);

    for identifier in [receipt.to_string(), "TAH-LOOKUP-SCOPE".to_string()] {
        let own = db::find_payment_receipt(&database.pool, site, &identifier)
            .await
            .expect("own receipt lookup")
            .expect("own receipt");
        assert_eq!(own.id, receipt);
        assert!(
            db::find_payment_receipt(&database.pool, other_site, &identifier)
                .await
                .expect("foreign receipt lookup")
                .is_none()
        );
        // The explicit platform sentinel retains its existing cross-site semantics.
        let platform = db::find_payment_receipt(&database.pool, 0, &identifier)
            .await
            .expect("platform receipt lookup")
            .expect("platform receipt");
        assert_eq!(platform.id, receipt);
    }
    for site_id in [site, other_site, 0] {
        assert!(
            db::find_payment_receipt(&database.pool, site_id, "-999999999")
                .await
                .expect("missing receipt lookup")
                .is_none()
        );
    }
}
