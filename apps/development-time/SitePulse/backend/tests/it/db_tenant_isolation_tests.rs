//! PostgreSQL-backed tests for the production persistence path: multi-tenant
//! guardrails, read-only GETs, transactional advance offsets and loud failures.
//!
//! Every other Rust test runs on the in-memory state. These run the real router
//! on a throwaway database (created and dropped per test), so they need
//! PostgreSQL and `DB_PASS` (plus `DB_HOST`/`DB_PORT`/`DB_USER` if not default):
//!
//! ```text
//! cargo nextest run --locked --profile db --test it -E 'test(/db_tenant_isolation_tests::/)' --run-ignored ignored-only --test-threads 4
//! ```
//!
//! The verification gate `rust-db-test` (scripts/run_tests.py) runs them; with
//! `--skip-db` the gate is reported as SKIPPED, never as passed.

use std::sync::OnceLock;

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use axum::Router;
use deadpool_postgres::Pool;
use sitepulse_backend::models::UnitInviteLinkResponse;
use sitepulse_backend::{app::build_router, auth, db, state::AppState};
use tower::ServiceExt;

struct TestDb {
    name: String,
    admin: Pool,
    owner: Pool,
    pool: Pool,
}

impl TestDb {
    async fn create(tag: &str) -> Self {
        let crate::test_db::TestDatabase {
            name,
            admin,
            owner,
            pool,
        } = crate::test_db::create(tag).await;
        // One real site manager per site: tokens are session-backed, so the
        // tests log in through /api/v1/auth/login instead of minting tokens.
        let hash = auth::hash_password(manager_password()).expect("hash");
        owner.get()
            .await
            .expect("connection")
            .execute(
                "WITH s AS (SELECT id FROM sites WHERE deleted_at IS NULL),
                      p AS (INSERT INTO persons (full_name, email, person_type)
                            SELECT 'Manager ' || id, 'manager' || id || '@tenant.test', 'SITE_MANAGER' FROM s
                            RETURNING id, email)
                 INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
                 SELECT s.id, p.id, p.email, $1, 'SITE_MANAGER', FALSE
                 FROM s JOIN p ON p.email = 'manager' || s.id || '@tenant.test'",
                &[&hash],
            )
            .await
            .expect("seed site managers");
        Self {
            name,
            admin,
            owner,
            pool,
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

    async fn scalar_i64(&self, sql: &str) -> i64 {
        let client = self.owner.get().await.expect("connection");
        client.query_one(sql, &[]).await.expect(sql).get(0)
    }

    async fn scalar_text(&self, sql: &str) -> String {
        let client = self.owner.get().await.expect("connection");
        client.query_one(sql, &[]).await.expect(sql).get(0)
    }

    async fn exec(&self, sql: &str) {
        let client = self.owner.get().await.expect("connection");
        client.batch_execute(sql).await.expect(sql);
    }

    async fn state(&self) -> AppState {
        let state = AppState::with_pool(Some(self.pool.clone()));
        state.reload_from_db().await.expect("load state");
        state
    }

    async fn site_id(&self, slug: &str) -> i64 {
        self.scalar_i64(&format!("SELECT id FROM sites WHERE slug = '{}'", slug))
            .await
    }

    /// A unit of the site, its id as text.
    async fn unit_of(&self, site: i64) -> i64 {
        self.scalar_i64(&format!(
            "SELECT id FROM units WHERE site_id = {} ORDER BY id LIMIT 1",
            site
        ))
        .await
    }

    /// A fingerprint of every liability's payment state and every advance.
    async fn ledger_fingerprint(&self) -> String {
        self.scalar_text(
            "SELECT COALESCE((SELECT string_agg(id || ':' || status || ':' || paid_principal || ':' || paid_penalty, ',' ORDER BY id) FROM dues_liabilities), '')
             || '|' || COALESCE((SELECT string_agg(unit_id || ':' || debtor_type || ':' || balance, ',' ORDER BY unit_id, debtor_type) FROM advance_balances), '')
             || '|' || (SELECT count(*) FROM advance_ledger_entries)
             || '|' || (SELECT count(*) FROM payment_receipts)",
        )
        .await
    }
}

fn manager_password() -> &'static str {
    static PASSWORD: OnceLock<String> = OnceLock::new();
    PASSWORD.get_or_init(|| format!("Tenant-Manager-{}", uuid::Uuid::new_v4()))
}

/// The password of the residents that [`seed_resident`] creates. It is derived
/// per test process so the seeding never adds a hard-coded credential to the
/// source: code scanning flags a literal used as a password, and a throwaway
/// database gives nothing for a stable value to protect.
fn resident_password() -> &'static str {
    static PASSWORD: OnceLock<String> = OnceLock::new();
    PASSWORD.get_or_init(|| format!("Resident-{}", uuid::Uuid::new_v4()))
}

/// Logs in as the seeded manager of `site` and returns a session-backed token.
async fn manager_token(app: &Router, site: i64) -> String {
    login(
        app,
        &format!("manager{}@tenant.test", site),
        manager_password(),
    )
    .await
}

/// Logs in through /api/v1/auth/login and returns the access token.
async fn login(app: &Router, email: &str, password: &str) -> String {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    serde_json::json!({ "email": email, "password": password }).to_string(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
    let json: serde_json::Value = serde_json::from_slice(&bytes).unwrap_or_default();
    assert_eq!(status, StatusCode::OK, "login as {}: {}", email, json);
    json["access_token"]
        .as_str()
        .expect("access_token")
        .to_string()
}

async fn call(
    app: &Router,
    method: &str,
    uri: &str,
    token: &str,
    body: Option<serde_json::Value>,
) -> (StatusCode, serde_json::Value) {
    let mut req = Request::builder()
        .method(method)
        .uri(uri)
        .header("authorization", format!("Bearer {}", token));
    let body = match body {
        Some(b) => {
            req = req.header("content-type", "application/json");
            Body::from(b.to_string())
        }
        None => Body::empty(),
    };
    let resp = app.clone().oneshot(req.body(body).unwrap()).await.unwrap();
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 4 * 1024 * 1024).await.unwrap();
    let json = serde_json::from_slice(&bytes).unwrap_or(serde_json::Value::Null);
    (status, json)
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-11-15-15, SC-11-15-16
async fn collections_workspace_reads_multiple_liable_people_from_postgresql() {
    let t = TestDb::create("collections_people").await;
    let site = t.site_id("begonya-sitesi").await;
    let unit = t.scalar_i64(&format!("SELECT id FROM units WHERE site_id={site} AND owner_person_id IS NOT NULL ORDER BY id LIMIT 1")).await;
    let current = t
        .scalar_i64(&format!(
            "SELECT owner_person_id FROM units WHERE id={unit}"
        ))
        .await;
    let former = t.scalar_i64(&format!("INSERT INTO persons (site_id, full_name, email, person_type) VALUES ({site}, 'Former Collection Owner', 'former-collection@example.test', 'HOME_OWNER') RETURNING id")).await;
    t.exec(&format!("INSERT INTO dues_liabilities (unit_id, period, principal_amount, due_date, status, debtor_type, liable_person_id) VALUES ({unit}, 'Collection old', 100.00, CURRENT_DATE + 5, 'PENDING', 'OWNER', {former}), ({unit}, 'Collection new', 200.00, CURRENT_DATE + 35, 'PENDING', 'OWNER', {current})")).await;
    let state = t.state().await;
    let app = build_router(state);
    let token = manager_token(&app, site).await;
    let (status, body) = call(&app, "GET", "/api/v1/collections/workspace", &token, None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let rows = body["rows"].as_array().expect("workspace rows");
    let unit_id = unit.to_string();
    let row = rows
        .iter()
        .find(|row| row["unit_id"] == unit_id.as_str() && row["debtor_type"] == "OWNER")
        .expect("owner row");
    assert!(
        row["resident_name"]
            .as_str()
            .unwrap_or_default()
            .contains("Former Collection Owner"),
        "{row}"
    );
    let periods = row["periods"].as_array().expect("periods");
    assert!(
        periods
            .iter()
            .any(|period| period["period"] == "Collection old"),
        "{row}"
    );
    assert!(
        periods
            .iter()
            .any(|period| period["period"] == "Collection new"),
        "{row}"
    );
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn rls_hides_other_tenants_inside_a_bound_transaction() {
    let t = TestDb::create("rls").await;
    let a = t.site_id("begonya-sitesi").await;
    let b = t.site_id("kardelen-rezidans").await;
    assert!(db::rls_guard_installed(&t.pool).await.unwrap());

    let mut client = t.pool.get().await.unwrap();
    let tx = db::begin_tenant_read(&mut client, a).await.unwrap();
    assert_eq!(db::tx_bound_tenant(&tx).await.unwrap(), Some(a));
    let sites: i64 = tx
        .query_one("SELECT count(*) FROM sites", &[])
        .await
        .unwrap()
        .get(0);
    let foreign_units: i64 = tx
        .query_one("SELECT count(*) FROM units WHERE site_id <> $1", &[&a])
        .await
        .unwrap()
        .get(0);
    assert_eq!(sites, 1, "a bound transaction sees only its own site");
    assert_eq!(
        foreign_units, 0,
        "a query without a site filter still sees no foreign units"
    );
    tx.rollback().await.unwrap();

    // A write into another tenant is rejected by WITH CHECK, not just hidden.
    let tx = client.transaction().await.unwrap();
    db::tx_bind_tenant(&tx, a).await.unwrap();
    let err = tx
        .execute(
            "INSERT INTO blocks (site_id, block_name, total_floors) VALUES ($1, 'X', 1)",
            &[&b],
        )
        .await
        .expect_err("cross-tenant insert must fail");
    let message = err
        .as_db_error()
        .map(|e| e.message().to_string())
        .unwrap_or_default();
    assert!(message.contains("row-level security"), "{:?}", err);
    drop(tx);

    // The binding ends with the transaction: the pooled connection is clean, so an
    // unbound query fails closed instead of leaking every site (V54).
    let unbound: i64 = client
        .query_one("SELECT count(*) FROM sites", &[])
        .await
        .unwrap()
        .get(0);
    assert_eq!(unbound, 0, "an unbound query sees no tenant rows");
    drop(client);
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn rls_fails_closed_when_unbound_and_allows_explicit_platform() {
    let t = TestDb::create("rls_fail_closed").await;
    let a = t.site_id("begonya-sitesi").await;
    let mut client = t.pool.get().await.unwrap();

    // Unbound non-bypass role sees zero rows and cannot insert.
    let tx = client.transaction().await.unwrap();
    tx.batch_execute(&format!("SET LOCAL ROLE {}", db::TENANT_ROLE))
        .await
        .unwrap();
    let visible_sites: i64 = tx
        .query_one("SELECT count(*) FROM sites", &[])
        .await
        .unwrap()
        .get(0);
    assert_eq!(visible_sites, 0, "unbound tenant query must fail closed");
    let visible_units: i64 = tx
        .query_one("SELECT count(*) FROM units", &[])
        .await
        .unwrap()
        .get(0);
    assert_eq!(visible_units, 0, "unbound unit query must fail closed");

    // UPDATE and DELETE address no rows when the transaction is unbound, so a
    // tenant's data cannot be changed or removed either (V56).
    let updated = tx
        .execute(
            "UPDATE blocks SET block_name = 'Hijacked' WHERE site_id = $1",
            &[&a],
        )
        .await
        .expect("an unbound update runs but matches no rows");
    assert_eq!(updated, 0, "unbound update must not touch tenant rows");
    let deleted = tx
        .execute("DELETE FROM blocks WHERE site_id = $1", &[&a])
        .await
        .expect("an unbound delete runs but matches no rows");
    assert_eq!(deleted, 0, "unbound delete must not touch tenant rows");

    let err = tx
        .execute(
            "INSERT INTO blocks (site_id, block_name, total_floors) VALUES ($1, 'Unbound', 1)",
            &[&a],
        )
        .await
        .expect_err("unbound insert must fail");
    let message = err
        .as_db_error()
        .map(|e| e.message().to_string())
        .unwrap_or_default();
    assert!(message.contains("row-level security"), "{:?}", err);
    tx.rollback().await.unwrap();

    // The V54 predicate is gone: every tenant policy uses sp_platform() and
    // guards the tenant lookup; no function with the old name remains.
    let stale_policies: i64 = client
        .query_one(
            "SELECT count(*) FROM pg_policy p
             WHERE p.polname = 'tenant_isolation'
               AND (coalesce(pg_get_expr(p.polqual, p.polrelid), '') NOT LIKE '%sp_platform()%'
                    OR coalesce(pg_get_expr(p.polqual, p.polrelid), '')
                       NOT LIKE '%sp_tenant_site() IS NOT NULL%')",
            &[],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(stale_policies, 0, "every tenant policy must be fail-closed");
    let old_function: i64 = client
        .query_one(
            "SELECT count(*) FROM pg_proc WHERE proname = 'sp_is_platform'",
            &[],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(
        old_function, 0,
        "sp_is_platform() was replaced by sp_platform()"
    );

    // Explicit platform binding allows reading across all sites even under FORCE RLS.
    let tx = db::begin_platform_read(&mut client).await.unwrap();
    let platform_sites: i64 = tx
        .query_one("SELECT count(*) FROM sites", &[])
        .await
        .unwrap()
        .get(0);
    assert!(platform_sites >= 2);
    tx.commit().await.unwrap();

    drop(client);
    t.drop_db().await;
}

/// The startup readiness probe must reject a policy that a later migration created
/// by hand without the fail-closed shape, not only one that is missing entirely.
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn rls_guard_rejects_a_tenant_blind_policy() {
    let t = TestDb::create("rls_guard_shape").await;
    assert!(
        db::rls_guard_installed(&t.pool).await.unwrap(),
        "the migrated schema passes the guard"
    );

    let owner = t.owner.get().await.unwrap();
    owner
        .batch_execute(
            "DROP POLICY tenant_isolation ON blocks;
             CREATE POLICY tenant_isolation ON blocks
                 USING (TRUE) WITH CHECK (TRUE);",
        )
        .await
        .unwrap();
    assert!(
        !db::rls_guard_installed(&t.pool).await.unwrap(),
        "a policy without the platform switch fails readiness"
    );

    owner
        .batch_execute(
            "DROP POLICY tenant_isolation ON blocks;
             CREATE POLICY tenant_isolation ON blocks
                 USING (sp_platform() OR (TRUE))
                 WITH CHECK (sp_platform() OR (TRUE));",
        )
        .await
        .unwrap();
    assert!(
        !db::rls_guard_installed(&t.pool).await.unwrap(),
        "a policy without the unbound guard fails readiness"
    );

    owner
        .batch_execute("DROP POLICY tenant_isolation ON blocks;")
        .await
        .unwrap();
    assert!(
        !db::rls_guard_installed(&t.pool).await.unwrap(),
        "a table without the policy must fail readiness"
    );

    drop(owner);
    t.drop_db().await;
}

/// The parent rows a child table in
/// [`child_tables_scoped_through_a_parent_stay_in_their_site`] needs.
struct ChildParents {
    meeting: i64,
    due: i64,
    mandate: i64,
    case: i64,
    entry: i64,
    plan: i64,
    occupancy: i64,
}

/// Creates one unit, person and row per parent table for `site`, so a child row
/// can be inserted through a parent the tenant owns.
async fn seed_child_parents(t: &TestDb, site: i64, tag: &str) -> ChildParents {
    let client = t.owner.get().await.expect("connection");
    let block: i64 = client
        .query_one(
            "INSERT INTO blocks (site_id, block_name, total_floors) VALUES ($1, $2, 1) RETURNING id",
            &[&site, &format!("RLS {}", tag)],
        )
        .await
        .expect("insert block")
        .get(0);
    let person: i64 = client
        .query_one(
            "INSERT INTO persons (full_name, person_type, site_id) VALUES ($1, 'HOME_OWNER', $2) RETURNING id",
            &[&format!("RLS Person {}", tag), &site],
        )
        .await
        .expect("insert person")
        .get(0);
    let unit: i64 = client
        .query_one(
            "INSERT INTO units (block_id, site_id, unit_number, floor, occupancy_status, owner_person_id)
             VALUES ($1, $2, 1, 0, 'OWNER_OCCUPIED', $3) RETURNING id",
            &[&block, &site, &person],
        )
        .await
        .expect("insert unit")
        .get(0);
    let due: i64 = client
        .query_one(
            "INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, principal_amount, due_date)
             VALUES ($1, 'January 2026', 'OWNER', 'OPERATIONAL_DUES', 10.00, DATE '2026-01-31') RETURNING id",
            &[&unit],
        )
        .await
        .expect("insert due")
        .get(0);
    let meeting: i64 = client
        .query_one(
            "INSERT INTO assembly_meetings
                 (site_id, kind, call_number, scheduled_at, location, status, created_by, created_at)
             VALUES ($1, 'ORDINARY', 1, now(), $2, 'PLANNED', 'rls-test', now()) RETURNING id",
            &[&site, &format!("RLS Hall {}", tag)],
        )
        .await
        .expect("insert meeting")
        .get(0);
    let method: i64 = client
        .query_one(
            "INSERT INTO saved_payment_methods
                 (site_id, unit_id, debtor_type, owner_ref, provider, token_ref, brand, last4,
                  exp_month, exp_year, status, created_at)
             VALUES ($1, $2, 'OWNER', $3, 'FAKE', $4, 'VISA', '4242', 12, 2030, 'ACTIVE', now())
             RETURNING id",
            &[
                &site,
                &unit,
                &format!("owner-{}", tag),
                &format!("token-{}", tag),
            ],
        )
        .await
        .expect("insert payment method")
        .get(0);
    let mandate: i64 = client
        .query_one(
            "INSERT INTO autopay_mandates
                 (site_id, unit_id, debtor_type, payment_method_id, status, consented_by,
                  consented_at, updated_at)
             VALUES ($1, $2, 'OWNER', $3, 'ACTIVE', 'rls-test', now(), now()) RETURNING id",
            &[&site, &unit, &method],
        )
        .await
        .expect("insert mandate")
        .get(0);
    let case: i64 = client
        .query_one(
            "INSERT INTO collection_cases
                 (site_id, unit_id, debtor_type, due_ids, opened_amount, status, opened_by, opened_at)
             VALUES ($1, $2, 'OWNER', '[]'::jsonb, 10.00, 'REMINDED', 'rls-test', now()) RETURNING id",
            &[&site, &unit],
        )
        .await
        .expect("insert collection case")
        .get(0);
    let entry: i64 = client
        .query_one(
            "INSERT INTO manual_journal_entries
                 (site_id, entry_date, kind, description, created_by, created_at)
             VALUES ($1, DATE '2026-01-01', 'GENERAL', $2, 'rls-test', now()) RETURNING id",
            &[&site, &format!("RLS journal {}", tag)],
        )
        .await
        .expect("insert journal entry")
        .get(0);
    let plan: i64 = client
        .query_one(
            "INSERT INTO payment_plans
                 (site_id, unit_id, debtor_type, due_ids, total_amount, installment_count,
                  first_due_date, grace_days, status, opened_on, created_by, approved_by)
             VALUES ($1, $2, 'OWNER', '[]'::jsonb, 100.00, 2, DATE '2026-02-01', 0, 'ACTIVE',
                     DATE '2026-01-01', 'creator', 'approver') RETURNING id",
            &[&site, &unit],
        )
        .await
        .expect("insert payment plan")
        .get(0);
    let occupancy: i64 = client
        .query_one(
            "INSERT INTO unit_occupancies (unit_id, person_id, occupancy_type, start_date, is_active)
             VALUES ($1, $2, 'OWNER', DATE '2026-01-01', TRUE) RETURNING id",
            &[&unit, &person],
        )
        .await
        .expect("insert occupancy")
        .get(0);
    ChildParents {
        meeting,
        due,
        mandate,
        case,
        entry,
        plan,
        occupancy,
    }
}

/// A bound transaction sees only the child rows of its own site and cannot
/// insert a child under another site's parent.
async fn assert_child_table_is_isolated(
    t: &TestDb,
    site: i64,
    table: &str,
    own: i64,
    foreign: i64,
    foreign_insert: &str,
) {
    let mut client = t.pool.get().await.expect("connection");
    let tx = db::begin_tenant_read(&mut client, site).await.unwrap();
    let visible: i64 = tx
        .query_one(
            &format!("SELECT count(*) FROM {table} WHERE id IN ({own}, {foreign})"),
            &[],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(
        visible, 1,
        "{}: a bound tenant sees only its own row",
        table
    );
    let leaked: i64 = tx
        .query_one(
            &format!("SELECT count(*) FROM {table} WHERE id = {foreign}"),
            &[],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(leaked, 0, "{}: another tenant's row is invisible", table);
    tx.rollback().await.unwrap();
    drop(client);

    let mut client = t.pool.get().await.expect("connection");
    let tx = client.transaction().await.unwrap();
    db::tx_bind_tenant(&tx, site).await.unwrap();
    let err = tx
        .execute(foreign_insert, &[])
        .await
        .expect_err("a cross-tenant child insert must fail");
    let message = err
        .as_db_error()
        .map(|e| e.message().to_string())
        .unwrap_or_default();
    assert!(
        message.contains("row-level security"),
        "{}: expected an RLS error, got {:?}",
        table,
        err
    );
    drop(tx);
    drop(client);
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn child_tables_scoped_through_a_parent_stay_in_their_site() {
    let t = TestDb::create("rls_child").await;
    let a = t.site_id("begonya-sitesi").await;
    let b = t.site_id("kardelen-rezidans").await;
    let pa = seed_child_parents(&t, a, "a").await;
    let pb = seed_child_parents(&t, b, "b").await;

    let agenda_a = t
        .scalar_i64(&format!(
            "INSERT INTO assembly_agenda_items (meeting_id, seq, title, rule, status)
             VALUES ({}, 1, 'Agenda A', 'SIMPLE', 'OPEN') RETURNING id",
            pa.meeting
        ))
        .await;
    let agenda_b = t
        .scalar_i64(&format!(
            "INSERT INTO assembly_agenda_items (meeting_id, seq, title, rule, status)
             VALUES ({}, 1, 'Agenda B', 'SIMPLE', 'OPEN') RETURNING id",
            pb.meeting
        ))
        .await;
    let attempt_a = t
        .scalar_i64(&format!(
            "INSERT INTO autopay_attempts
                 (mandate_id, due_id, attempt_no, amount, status, attempted_on, created_at)
             VALUES ({}, {}, 1, 10.00, 'DECLINED', DATE '2026-01-15', now()) RETURNING id",
            pa.mandate, pa.due
        ))
        .await;
    let attempt_b = t
        .scalar_i64(&format!(
            "INSERT INTO autopay_attempts
                 (mandate_id, due_id, attempt_no, amount, status, attempted_on, created_at)
             VALUES ({}, {}, 1, 10.00, 'DECLINED', DATE '2026-01-15', now()) RETURNING id",
            pb.mandate, pb.due
        ))
        .await;
    let event_a = t
        .scalar_i64(&format!(
            "INSERT INTO collection_case_events
                 (case_id, to_status, actor, occurred_on, created_at)
             VALUES ({}, 'REMINDED', 'rls-test', DATE '2026-01-15', now()) RETURNING id",
            pa.case
        ))
        .await;
    let event_b = t
        .scalar_i64(&format!(
            "INSERT INTO collection_case_events
                 (case_id, to_status, actor, occurred_on, created_at)
             VALUES ({}, 'REMINDED', 'rls-test', DATE '2026-01-15', now()) RETURNING id",
            pb.case
        ))
        .await;
    let line_a = t
        .scalar_i64(&format!(
            "INSERT INTO manual_journal_lines (entry_id, account_code, debit, credit)
             VALUES ({}, '100', 5.00, 0) RETURNING id",
            pa.entry
        ))
        .await;
    let line_b = t
        .scalar_i64(&format!(
            "INSERT INTO manual_journal_lines (entry_id, account_code, debit, credit)
             VALUES ({}, '100', 5.00, 0) RETURNING id",
            pb.entry
        ))
        .await;
    let installment_a = t
        .scalar_i64(&format!(
            "INSERT INTO payment_plan_installments (plan_id, seq, due_date, amount)
             VALUES ({}, 1, DATE '2026-02-01', 50.00) RETURNING id",
            pa.plan
        ))
        .await;
    let installment_b = t
        .scalar_i64(&format!(
            "INSERT INTO payment_plan_installments (plan_id, seq, due_date, amount)
             VALUES ({}, 1, DATE '2026-02-01', 50.00) RETURNING id",
            pb.plan
        ))
        .await;
    let member_a = t
        .scalar_i64(&format!(
            "INSERT INTO occupancy_members (occupancy_id, full_name, relationship)
             VALUES ({}, 'Member A', 'OTHER') RETURNING id",
            pa.occupancy
        ))
        .await;
    let member_b = t
        .scalar_i64(&format!(
            "INSERT INTO occupancy_members (occupancy_id, full_name, relationship)
             VALUES ({}, 'Member B', 'OTHER') RETURNING id",
            pb.occupancy
        ))
        .await;

    let cases = [
        (
            "assembly_agenda_items",
            agenda_a,
            agenda_b,
            format!(
                "INSERT INTO assembly_agenda_items (meeting_id, seq, title, rule, status)
                 VALUES ({}, 2, 'Foreign agenda', 'SIMPLE', 'OPEN')",
                pb.meeting
            ),
        ),
        (
            "autopay_attempts",
            attempt_a,
            attempt_b,
            format!(
                "INSERT INTO autopay_attempts
                     (mandate_id, due_id, attempt_no, amount, status, attempted_on, created_at)
                 VALUES ({}, {}, 2, 10.00, 'DECLINED', DATE '2026-01-16', now())",
                pb.mandate, pb.due
            ),
        ),
        (
            "collection_case_events",
            event_a,
            event_b,
            format!(
                "INSERT INTO collection_case_events
                     (case_id, to_status, actor, occurred_on, created_at)
                 VALUES ({}, 'REMINDED', 'rls-test', DATE '2026-01-16', now())",
                pb.case
            ),
        ),
        (
            "manual_journal_lines",
            line_a,
            line_b,
            format!(
                "INSERT INTO manual_journal_lines (entry_id, account_code, debit, credit)
                 VALUES ({}, '100', 6.00, 0)",
                pb.entry
            ),
        ),
        (
            "payment_plan_installments",
            installment_a,
            installment_b,
            format!(
                "INSERT INTO payment_plan_installments (plan_id, seq, due_date, amount)
                 VALUES ({}, 2, DATE '2026-03-01', 50.00)",
                pb.plan
            ),
        ),
        (
            "occupancy_members",
            member_a,
            member_b,
            format!(
                "INSERT INTO occupancy_members (occupancy_id, full_name, relationship)
                 VALUES ({}, 'Foreign member', 'OTHER')",
                pb.occupancy
            ),
        ),
    ];

    for (table, own, foreign, foreign_insert) in cases {
        assert_child_table_is_isolated(&t, a, table, own, foreign, &foreign_insert).await;
    }

    // A local mandate does not let the tenant attach another site's liability.
    let mut client = t.pool.get().await.expect("connection");
    let tx = client.transaction().await.unwrap();
    db::tx_bind_tenant(&tx, a).await.unwrap();
    let err = tx
        .execute(
            &format!(
                "INSERT INTO autopay_attempts
                     (mandate_id, due_id, attempt_no, amount, status, attempted_on, created_at)
                 VALUES ({}, {}, 3, 10.00, 'DECLINED', DATE '2026-01-17', now())",
                pa.mandate, pb.due
            ),
            &[],
        )
        .await
        .expect_err("a foreign due must not attach to a local mandate");
    let message = err
        .as_db_error()
        .map(|e| e.message().to_string())
        .unwrap_or_default();
    assert!(
        message.contains("row-level security"),
        "autopay_attempts: expected an RLS error for a foreign due, got {:?}",
        err
    );
    drop(tx);
    drop(client);

    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn get_views_never_change_the_ledger_and_accrual_offsets_transactionally() {
    let t = TestDb::create("ledger").await;
    let a = t.site_id("begonya-sitesi").await;
    let unit = t.unit_of(a).await;
    let state = t.state().await;
    let app = build_router(state.clone());
    let token = manager_token(&app, a).await;

    // A payment far above the open dues leaves an OWNER advance.
    let (status, receipt) = call(
        &app,
        "POST",
        "/api/v1/payments/record-manual",
        &token,
        Some(serde_json::json!({
            "unit_id": unit.to_string(), "amount": "5000.00", "payer_name": "Owner",
            "payer_role": "OWNER", "payment_channel": "MANUAL_CASH"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{}", receipt);

    // A liability arriving out of band, then a fresh read model.
    t.exec(&format!(
        "INSERT INTO dues_liabilities (unit_id, period, principal_amount, due_date, status, debtor_type)
         VALUES ({}, 'RUST-GET-CHECK', 100.00, CURRENT_DATE + 5, 'PENDING', 'OWNER')",
        unit
    ))
    .await;
    state.reload_from_db().await.unwrap();

    let before = t.ledger_fingerprint().await;
    let (s1, _) = call(
        &app,
        "GET",
        &format!("/api/v1/residents/{}/dashboard", unit),
        &token,
        None,
    )
    .await;
    let (s2, _) = call(
        &app,
        "GET",
        &format!("/api/v1/site-admin/overview?site_id={}", a),
        &token,
        None,
    )
    .await;
    assert_eq!((s1, s2), (StatusCode::OK, StatusCode::OK));
    assert_eq!(
        t.ledger_fingerprint().await,
        before,
        "GET requests must not move money"
    );

    // The accrual (a write) offsets the advance: receipt + allocations, no
    // integrity violations, and only this site is touched.
    let (status, res) = call(
        &app,
        "POST",
        "/api/v1/dues/accrue-period",
        &token,
        Some(serde_json::json!({
            "site_id": a.to_string(), "period": "2030-01", "amount": "10.00",
            "due_date": "2030-01-15"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{}", res);
    let open = t
        .scalar_i64(&format!(
            "SELECT count(*) FROM dues_liabilities WHERE unit_id = {} AND debtor_type = 'OWNER' AND status NOT IN ('PAID','CANCELLED')",
            unit
        ))
        .await;
    assert_eq!(open, 0, "the owner's advance settles the owner's open dues");
    let offset_receipts = t
        .scalar_i64(&format!(
            "SELECT count(*) FROM payment_receipts WHERE unit_id = {} AND payment_channel = 'INTER_LEDGER'",
            unit
        ))
        .await;
    assert!(
        offset_receipts >= 1,
        "every offset is documented by a receipt"
    );
    let violations = t
        .scalar_i64("SELECT count(*) FROM v_integrity_violations")
        .await;
    assert_eq!(violations, 0, "allocations must equal paid amounts");
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn tenant_data_never_crosses_sites() {
    let t = TestDb::create("tenant").await;
    let a = t.site_id("begonya-sitesi").await;
    let b = t.site_id("kardelen-rezidans").await;
    let unit_a = t.unit_of(a).await;
    let state = t.state().await;
    let app = build_router(state);

    let (status, _) = call(
        &app,
        "POST",
        "/api/v1/payments/record-manual",
        &manager_token(&app, a).await,
        Some(serde_json::json!({
            "unit_id": unit_a.to_string(), "amount": "77.00", "payer_name": "Private Payer A",
            "payer_role": "OWNER", "payment_channel": "MANUAL_CASH"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);

    // Site B's manager: no site A payment records leak through any listing.
    let token_b = manager_token(&app, b).await;
    let (status, records) = call(
        &app,
        "GET",
        "/api/v1/payments/homeowner-records",
        &token_b,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert!(
        !records.to_string().contains("Private Payer A"),
        "homeowner-records leaked another tenant's payment: {}",
        records
    );
    let (status, stream) = call(&app, "GET", "/api/v1/payments/stream", &token_b, None).await;
    assert_eq!(status, StatusCode::OK);
    assert!(!stream.to_string().contains("Private Payer A"));

    // Asking for site A explicitly is refused, as is site A's unit.
    for uri in [
        format!("/api/v1/payments/stream?site_id={}", a),
        format!("/api/v1/payments/homeowner-records?site_id={}", a),
        format!("/api/v1/payments/debt-aging?site_id={}", a),
        format!("/api/v1/residents/{}/dashboard", unit_a),
    ] {
        let (status, _) = call(&app, "GET", &uri, &token_b, None).await;
        assert!(
            status == StatusCode::FORBIDDEN || status == StatusCode::NOT_FOUND,
            "{} returned {} to another tenant",
            uri,
            status
        );
    }
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn financial_reads_fail_loudly_when_the_database_is_gone() {
    let t = TestDb::create("down").await;
    let a = t.site_id("begonya-sitesi").await;
    let state = t.state().await;
    let app = build_router(state);
    let token = manager_token(&app, a).await;
    let (status, _) = call(&app, "GET", "/api/v1/payments/stream", &token, None).await;
    assert_eq!(status, StatusCode::OK);

    let admin = t.admin.clone();
    let name = t.name.clone();
    admin
        .get()
        .await
        .unwrap()
        .batch_execute(&format!("DROP DATABASE {} WITH (FORCE)", name))
        .await
        .unwrap();

    for uri in [
        "/api/v1/payments/stream".to_string(),
        format!("/api/v1/payments/debt-aging?site_id={}", a),
        "/api/v1/payments/homeowner-records".to_string(),
    ] {
        let (status, body) = call(&app, "GET", &uri, &token, None).await;
        assert_eq!(
            status,
            StatusCode::SERVICE_UNAVAILABLE,
            "{} must not serve an empty or cached ledger when PostgreSQL fails: {}",
            uri,
            body
        );
    }
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn household_members_round_trip_and_stay_in_their_site() {
    let t = TestDb::create("household").await;
    let a = t.site_id("begonya-sitesi").await;
    let b = t.site_id("kardelen-rezidans").await;
    let unit = t.unit_of(a).await;
    let state = t.state().await;
    let app = build_router(state);
    let token = manager_token(&app, a).await;

    let (status, body) = call(
        &app,
        "POST",
        &format!("/api/v1/home-residents/members/{}?site_id={}", unit, a),
        &token,
        Some(serde_json::json!({
            "person": {"kind": "new", "card": {
                "full_name": "Ali Kaya", "phone": "05320000001", "email": "ali.kaya@rust.test"
            }}
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{}", body);

    let (status, members) = call(
        &app,
        "GET",
        &format!("/api/v1/home-residents/members/{}?site_id={}", unit, a),
        &token,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert!(
        members.to_string().contains("Ali Kaya"),
        "member not listed: {}",
        members
    );

    let (status, _) = call(
        &app,
        "GET",
        &format!("/api/v1/home-residents/members/{}", unit),
        &manager_token(&app, b).await,
        None,
    )
    .await;
    assert!(
        status == StatusCode::FORBIDDEN || status == StatusCode::NOT_FOUND,
        "another site's manager read the household: {}",
        status
    );
    t.drop_db().await;
}

/// Sender IBANs are stored as (iban -> unit). The handlers used to pass the unit
/// id where the IBAN goes, so every database-backed save failed after the
/// in-memory copy had already been changed.
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn sender_ibans_are_persisted_for_their_unit() {
    let t = TestDb::create("ibans").await;
    let a = t.site_id("begonya-sitesi").await;
    // Unit 14 is owned by the seeded home owner, who adds IBANs for it.
    let unit = t
        .scalar_i64(&format!(
            "SELECT id FROM units WHERE site_id = {} AND unit_number = 14 ORDER BY id LIMIT 1",
            a
        ))
        .await;
    let state = t.state().await;
    let app = build_router(state);
    let token = manager_token(&app, a).await;
    let owner = login(&app, "ahmet.yilmaz@begonya.com", "ahmet123").await;

    let (status, body) = call(
        &app,
        "POST",
        &format!("/api/v1/residents/{}/matching-criteria/ibans", unit),
        &owner,
        Some(serde_json::json!({ "sender_iban": "TR33 0006 1005 1978 6457 8413 26", "label": "Maaş" })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{}", body);
    let (status, body) = call(
        &app,
        "POST",
        "/api/v1/bank/remembered-ibans",
        &token,
        Some(serde_json::json!({
            "site_id": a.to_string(), "unit_id": unit.to_string(),
            "sender_iban": "TR12 0006 2000 0000 0000 0000 01"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{}", body);
    let stored = t
        .scalar_i64(&format!(
            "SELECT count(*) FROM unit_sender_ibans WHERE unit_id = {} AND sender_iban IN \
             ('TR330006100519786457841326', 'TR120006200000000000000001')",
            unit
        ))
        .await;
    assert_eq!(stored, 2, "both sender IBANs must be stored for the unit");
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn responsible_contact_persists_without_changing_owner_or_tenant() {
    let t = TestDb::create("responsible_contact").await;
    let site = t.site_id("begonya-sitesi").await;
    let other_site = t.site_id("kardelen-rezidans").await;
    let unit = t.unit_of(site).await;
    let unit_text = unit.to_string();
    t.exec(&format!(
        "INSERT INTO unit_occupancies (unit_id, person_id, occupancy_type, start_date, is_active)
        SELECT id, COALESCE(tenant_person_id, owner_person_id),
               CASE WHEN tenant_person_id IS NULL THEN 'OWNER' ELSE 'TENANT' END, CURRENT_DATE, TRUE
        FROM units WHERE id = {unit} AND NOT EXISTS
            (SELECT 1 FROM unit_occupancies WHERE unit_id = {unit} AND is_active = TRUE)"
    ))
    .await;
    t.exec(&format!(
        "INSERT INTO occupancy_members (occupancy_id, full_name, relationship, phone, email)
        SELECT id, 'Selected Household Contact', 'SPOUSE', '05321112233', 'contact@tenant.test'
        FROM unit_occupancies WHERE unit_id = {unit} AND is_active = TRUE"
    ))
    .await;
    let app = build_router(t.state().await);
    let token = manager_token(&app, site).await;
    let foreign_token = manager_token(&app, other_site).await;
    let list_url = format!("/api/v1/site-admin/home-owners?site_id={site}");
    let (_, before) = call(&app, "GET", &list_url, &token, None).await;
    let before = before
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["unit_id"] == unit_text)
        .unwrap()
        .clone();
    let uri = format!("/api/v1/site-admin/units/{unit}/responsible-contact?site_id={site}");
    let (status, saved) = call(
        &app,
        "PUT",
        &uri,
        &token,
        Some(serde_json::json!({"role":"OWNER", "resident_name":"ignored client identity"})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{saved}");
    assert_eq!(saved["primary_responsible_name"], before["owner_full_name"]);
    let member = before["household_residents"]
        .as_array()
        .unwrap()
        .iter()
        .find(|member| member["full_name"] == "Selected Household Contact")
        .unwrap();
    let (status, saved) = call(&app, "PUT", &uri, &token, Some(serde_json::json!({
        "role": "RESIDENT", "resident_name": "Selected Household Contact", "member_id": member["resident_id"]
    }))).await;
    assert_eq!(status, StatusCode::OK, "{saved}");
    let fresh_app = build_router(t.state().await);
    let (_, after) = call(&fresh_app, "GET", &list_url, &token, None).await;
    let after = after
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["unit_id"] == unit_text)
        .unwrap();
    assert_eq!(after["primary_responsible_role"], "RESIDENT");
    assert_eq!(
        after["primary_responsible_name"],
        "Selected Household Contact"
    );
    for field in [
        "owner_full_name",
        "email",
        "phone",
        "tenant_full_name",
        "tenant_phone",
        "tenant_email",
        "occupancy_status",
    ] {
        assert_eq!(
            after[field], before[field],
            "identity field changed: {field}"
        );
    }
    let (status, _) = call(&fresh_app, "PUT", &uri, &token, Some(serde_json::json!({"role":"RESIDENT", "resident_name":"unrelated person", "member_id":"-1"}))).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let foreign_uri =
        format!("/api/v1/site-admin/units/{unit}/responsible-contact?site_id={other_site}");
    let (status, _) = call(
        &fresh_app,
        "PUT",
        &foreign_uri,
        &foreign_token,
        Some(serde_json::json!({"role":"OWNER", "resident_name":"foreign"})),
    )
    .await;
    assert!(matches!(
        status,
        StatusCode::NOT_FOUND | StatusCode::FORBIDDEN
    ));
    t.drop_db().await;
}

/// Issue 296: the manager's unit/debtor choice is written on the queue row, is
/// tenant-scoped, and comes back when the queue is reloaded (a restart).
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn reconciliation_assignment_is_persisted_for_its_site_only() {
    let t = TestDb::create("recon_assignment").await;
    let site = t.site_id("begonya-sitesi").await;
    let other_site = t.site_id("kardelen-rezidans").await;
    let unit = t.unit_of(site).await;
    t.exec(&format!(
        "INSERT INTO reconciliation_queue (match_id, transaction_id, txn_date, amount, description, status, site_id) \
         VALUES ('MATCH-ASSIGN-1', 'TX-ASSIGN-1', CURRENT_DATE, 1675.00, 'FAST TRANSFERI', 'UNMATCHED', {site})"
    ))
    .await;

    let site_text = site.to_string();
    let unit_text = unit.to_string();
    let saved = sitepulse_backend::db::save_reconciliation_assignment(
        &t.pool,
        "MATCH-ASSIGN-1",
        &site_text,
        &unit_text,
        sitepulse_backend::models::DebtorType::Owner,
    )
    .await
    .expect("the assignment is stored");
    assert!(saved, "the queue row belongs to the site");

    // A second site can never write the same row.
    let refused = sitepulse_backend::db::save_reconciliation_assignment(
        &t.pool,
        "MATCH-ASSIGN-1",
        &other_site.to_string(),
        &unit_text,
        sitepulse_backend::models::DebtorType::Tenant,
    )
    .await
    .expect("the scoped update runs");
    assert!(!refused, "a foreign site updates no row");

    let queue =
        sitepulse_backend::db::fetch_reconciliation_queue_from_db(&t.pool, Some(&site_text))
            .await
            .expect("the queue reloads");
    let item = queue
        .iter()
        .find(|m| m.match_id == "MATCH-ASSIGN-1")
        .expect("the row survives a reload");
    assert_eq!(item.assigned_unit_id.as_deref(), Some(unit_text.as_str()));
    assert_eq!(
        item.assigned_debtor_role,
        Some(sitepulse_backend::models::DebtorType::Owner)
    );

    // The UPDATE carries the handler's guards, so a confirmation that lands
    // between its read and write cannot be overwritten by a stale assignment.
    t.exec("UPDATE reconciliation_queue SET status = 'APPROVED' WHERE match_id = 'MATCH-ASSIGN-1'")
        .await;
    let approved = sitepulse_backend::db::save_reconciliation_assignment(
        &t.pool,
        "MATCH-ASSIGN-1",
        &site_text,
        &unit_text,
        sitepulse_backend::models::DebtorType::Tenant,
    )
    .await
    .expect("the guarded update runs");
    assert!(!approved, "an approved item takes no assignment");

    t.exec(&format!(
        "UPDATE reconciliation_queue SET status = 'UNMATCHED', matched_unit_id = {unit} \
         WHERE match_id = 'MATCH-ASSIGN-1'"
    ))
    .await;
    let matched = sitepulse_backend::db::save_reconciliation_assignment(
        &t.pool,
        "MATCH-ASSIGN-1",
        &site_text,
        &unit_text,
        sitepulse_backend::models::DebtorType::Owner,
    )
    .await
    .expect("the guarded update runs");
    assert!(
        matched,
        "an automatically matched item accepts a manager assignment"
    );

    t.drop_db().await;
}

// covers: SC-07-02-09
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_a_matched_transfer_is_reassigned_then_the_selected_unit_is_paid() {
    let t = TestDb::create("recon_override").await;
    let site = t.site_id("begonya-sitesi").await;
    let original = t.unit_of(site).await;
    let selected = t
        .scalar_i64(&format!(
            "SELECT id FROM units WHERE site_id = {site} AND id <> {original} ORDER BY id LIMIT 1"
        ))
        .await;
    t.exec(&format!(
        "INSERT INTO dues_liabilities (unit_id, period, principal_amount, due_date, status, debtor_type) \
         VALUES ({original}, 'RECON-OVERRIDE', 100.00, CURRENT_DATE + 30, 'PENDING', 'OWNER'), \
                ({selected}, 'RECON-OVERRIDE', 100.00, CURRENT_DATE + 30, 'PENDING', 'OWNER'); \
         INSERT INTO reconciliation_queue (match_id, transaction_id, txn_date, amount, description, status, site_id, matched_unit_id) \
         VALUES ('MATCH-OVERRIDE', 'TX-OVERRIDE', CURRENT_DATE, 100.00, 'Transfer', 'PENDING_APPROVAL', {site}, {original})"
    )).await;
    let state = t.state().await;
    let app = build_router(state);
    let token = manager_token(&app, site).await;
    let queue = db::fetch_reconciliation_queue_from_db(&t.pool, Some(&site.to_string()))
        .await
        .expect("load queue");
    let mut item = serde_json::to_value(
        queue
            .iter()
            .find(|m| m.match_id == "MATCH-OVERRIDE")
            .expect("seeded match"),
    )
    .expect("serialize match");
    item["assigned_unit_id"] = serde_json::json!(selected.to_string());
    item["assigned_debtor_role"] = serde_json::json!("OWNER");
    let (status, response) = call(&app, "POST", "/api/v1/bank/statements/confirm-reconciliation", &token,
        Some(serde_json::json!({"site_id": site.to_string(), "match_ids": ["MATCH-OVERRIDE"], "matches": [item]}))).await;
    assert_eq!(status, StatusCode::OK, "{response}");
    assert_eq!(
        t.scalar_i64(
            "SELECT unit_id FROM payment_entries WHERE external_reference = 'TX-OVERRIDE'"
        )
        .await,
        selected
    );
    assert_eq!(t.scalar_text(&format!("SELECT paid_principal::text FROM dues_liabilities WHERE unit_id = {original} AND period = 'RECON-OVERRIDE' ")).await, "0.00");
    assert_eq!(t.scalar_text(&format!("SELECT paid_principal::text FROM dues_liabilities WHERE unit_id = {selected} AND period = 'RECON-OVERRIDE' ")).await, "100.00");
    assert_eq!(
        t.scalar_i64(
            "SELECT assigned_unit_id FROM reconciliation_queue WHERE match_id = 'MATCH-OVERRIDE'"
        )
        .await,
        selected
    );
    assert_eq!(
        t.scalar_text("SELECT assigned_debtor_role FROM reconciliation_queue WHERE match_id = 'MATCH-OVERRIDE'").await,
        "OWNER"
    );
    assert_eq!(
        t.scalar_text("SELECT matched_block FROM reconciliation_queue WHERE match_id = 'MATCH-OVERRIDE'").await,
        t.scalar_text(&format!("SELECT b.block_name FROM blocks b JOIN units u ON u.block_id = b.id WHERE u.id = {selected}")).await
    );
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn the_database_rejects_capital_dues_billed_to_a_tenant() {
    let t = TestDb::create("capital").await;
    let a = t.site_id("begonya-sitesi").await;
    let unit = t.unit_of(a).await;
    let mut conn = t.owner.get().await.expect("connection");
    // A platform transaction so the check constraint, not row-level security, is what
    // a capital-due insert meets.
    let client = db::begin_platform_tx(&mut conn).await.unwrap();
    let insert = |period: &str, debtor: &str, expense_type: &str| {
        format!(
            "INSERT INTO dues_liabilities (unit_id, period, principal_amount, due_date, status, debtor_type, expense_type)
             VALUES ({}, '{}', 100.00, CURRENT_DATE + 5, 'PENDING', '{}', '{}')",
            unit, period, debtor, expense_type
        )
    };

    // Capital dues are owner-only (KMK, V12 chk_dues_capital_owner_only).
    client
        .batch_execute(&insert("RUST-CAPITAL-OWNER", "OWNER", "CAPITAL_DUES"))
        .await
        .expect("an owner may be billed capital dues");
    client
        .batch_execute(&insert(
            "RUST-OPERATIONAL-TENANT",
            "TENANT",
            "OPERATIONAL_DUES",
        ))
        .await
        .expect("a tenant may be billed operational dues");
    let err = client
        .batch_execute(&insert("RUST-CAPITAL-TENANT", "TENANT", "CAPITAL_DUES"))
        .await
        .expect_err("a tenant must never be billed capital dues");
    let db_error = err
        .as_db_error()
        .expect("the insert fails with a PostgreSQL error");
    assert_eq!(db_error.code().code(), "23514", "{}", err);
    assert_eq!(
        db_error.constraint(),
        Some("chk_dues_capital_owner_only"),
        "{}",
        err
    );

    drop(client);
    t.drop_db().await;
}

/// Seeds a resident login (person + session-backed user) and returns its person id.
async fn seed_resident(t: &TestDb, site: i64, name: &str, email: &str) -> i64 {
    let hash = auth::hash_password(resident_password()).expect("hash");
    let person = t
        .scalar_i64(&format!(
            "INSERT INTO persons (full_name, email, person_type) \
             VALUES ('{name}', '{email}', 'HOME_RESIDENT') RETURNING id"
        ))
        .await;
    t.exec(&format!(
        "INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password) \
         VALUES ({site}, {person}, '{email}', '{hash}', 'HOME_RESIDENT', FALSE)"
    ))
    .await;
    person
}

/// An accountant can select a site's debts without being a resident of its flat.
// covers: SC-07-11-94
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn accountant_can_select_only_assigned_site_correction_debts() {
    let t = TestDb::create("correction_debts").await;
    let site = t.site_id("begonya-sitesi").await;
    let foreign_site = t.site_id("kardelen-rezidans").await;
    let unit = t.unit_of(site).await;
    let foreign_unit = t.scalar_i64(&format!(
        "WITH block AS (INSERT INTO blocks (site_id, block_name, total_floors) VALUES ({foreign_site}, 'Correction block', 1) RETURNING id), \
         person AS (INSERT INTO persons (full_name, person_type, site_id) VALUES ('Foreign owner', 'HOME_OWNER', {foreign_site}) RETURNING id) \
         INSERT INTO units (block_id, site_id, unit_number, floor, occupancy_status, owner_person_id) \
         SELECT block.id, {foreign_site}, 1, 0, 'OWNER_OCCUPIED', person.id FROM block, person RETURNING units.id"
    )).await;
    let person = seed_resident(
        &t,
        site,
        "Correction Resident",
        "correction-resident@sitepulse.test",
    )
    .await;
    seed_resident(
        &t,
        site,
        "Correction Accountant",
        "correction-accountant@sitepulse.test",
    )
    .await;
    t.exec(&format!(
        "UPDATE users SET role = 'ACCOUNTANT' WHERE email = 'correction-accountant@sitepulse.test'; \
         INSERT INTO accountant_data_agreements (site_id, accountant_user_id, signed_on, reference, recorded_by) \
         SELECT {site}, id, CURRENT_DATE, 'Test agreement', 'test' FROM users WHERE email = 'correction-accountant@sitepulse.test'; \
         INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, liable_person_id, principal_amount, due_date, status) \
         VALUES ({unit}, 'Ekim 2026', 'TENANT', 'OPERATIONAL_DUES', {person}, 1016.13, CURRENT_DATE - 30, 'PENDING')"
    )).await;
    let app = build_router(t.state().await);
    let accountant = login(
        &app,
        "correction-accountant@sitepulse.test",
        resident_password(),
    )
    .await;
    let resident = login(
        &app,
        "correction-resident@sitepulse.test",
        resident_password(),
    )
    .await;
    let uri = format!("/api/v1/accrual-corrections/debts?unit_id={unit}");
    let (status, body) = call(&app, "GET", &uri, &accountant, None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["receipts"], serde_json::json!([]));
    assert_eq!(body["corrections"], serde_json::json!([]));
    assert!(
        body["debtors"]
            .as_array()
            .is_some_and(|debtors| debtors.iter().any(|debtor| {
                debtor["open_items"]
                    .as_array()
                    .is_some_and(|items| !items.is_empty())
            })),
        "{body}"
    );
    let foreign_uri = format!("/api/v1/accrual-corrections/debts?unit_id={foreign_unit}");
    assert_eq!(
        call(&app, "GET", &foreign_uri, &accountant, None).await.0,
        StatusCode::NOT_FOUND
    );
    assert_eq!(
        call(&app, "GET", &uri, &resident, None).await.0,
        StatusCode::FORBIDDEN
    );
    t.drop_db().await;
}

/// Issue #295: the production SQL behind `statement_unit` is the former-debtor
/// gate, so it gets its own PostgreSQL coverage: a former tenant and a joint
/// owner reach their own statement, an unrelated resident does not, and the
/// grant does not widen to another unit route.
// covers: SC-13-03-22 (Issue #489: a held advance grants only its owner's section)
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn statement_access_grants_former_debtors_in_postgresql() {
    let t = TestDb::create("statement_access").await;
    let site = t.site_id("begonya-sitesi").await;
    let unit = t.unit_of(site).await;
    let other_unit = t
        .scalar_i64(&format!(
            "SELECT id FROM units WHERE site_id = {site} AND id <> {unit} ORDER BY id LIMIT 1"
        ))
        .await;
    let former = seed_resident(&t, site, "Eski Kiraci", "former@sitepulse.test").await;
    let joint = seed_resident(&t, site, "Ortak Malik", "joint@sitepulse.test").await;
    let held_owner = seed_resident(&t, site, "Onceki Malik", "held-owner@sitepulse.test").await;
    seed_resident(&t, site, "Ilgisiz Kisi", "stranger@sitepulse.test").await;
    let tenant_due = t
        .scalar_i64(&format!(
            "INSERT INTO dues_liabilities \
                (unit_id, period, debtor_type, expense_type, liable_person_id, principal_amount, due_date, status) \
             VALUES ({unit}, 'Ekim 2026', 'TENANT', 'OPERATIONAL_DUES', {former}, 1016.13, CURRENT_DATE - 30, 'PENDING') \
             RETURNING id"
        ))
        .await;
    let joint_due = t
        .scalar_i64(&format!(
            "INSERT INTO dues_liabilities \
                (unit_id, period, debtor_type, expense_type, liable_person_id, principal_amount, due_date, status) \
             VALUES ({unit}, 'Kasim 2026', 'TENANT', 'OPERATIONAL_DUES', {former}, 1016.13, CURRENT_DATE - 10, 'OVERDUE') \
             RETURNING id"
        ))
        .await;
    t.exec(&format!(
        "INSERT INTO dues_liability_joint_owners \
            (site_id, due_id, owner_person_id, tenant_person_id, liable_from, liable_through) \
         VALUES ({site}, {joint_due}, {joint}, {former}, CURRENT_DATE - 60, CURRENT_DATE + 30)"
    ))
    .await;
    t.exec(&format!(
        "INSERT INTO person_advance_holds (site_id, unit_id, person_id, debtor_type, balance) \
         VALUES ({site}, {unit}, {held_owner}, 'OWNER', 425.75)"
    ))
    .await;

    let state = t.state().await;
    let app = build_router(state);
    let statement_uri = format!("/api/v1/residents/{unit}/statement");
    let dashboard_uri = format!("/api/v1/residents/{unit}/dashboard");

    for (who, email) in [
        ("former tenant", "former@sitepulse.test"),
        ("joint owner", "joint@sitepulse.test"),
    ] {
        let token = login(&app, email, resident_password()).await;
        let (status, body) = call(&app, "GET", &statement_uri, &token, None).await;
        assert_eq!(status, StatusCode::OK, "{} statement: {}", who, body);
        let (status, body) = call(&app, "GET", &dashboard_uri, &token, None).await;
        assert_eq!(
            status,
            StatusCode::NOT_FOUND,
            "{} keeps no other unit access: {}",
            who,
            body
        );
    }

    // A resident with no charge on the unit keeps the ordinary current-relationship answer.
    let stranger_token = login(&app, "stranger@sitepulse.test", resident_password()).await;
    let (status, body) = call(&app, "GET", &statement_uri, &stranger_token, None).await;
    assert_eq!(
        status,
        StatusCode::NOT_FOUND,
        "unrelated resident: {}",
        body
    );

    // The grant never crosses a unit boundary: the same former debtor on a
    // different unit, where they owe nothing, is still refused.
    let (status, body) = call(
        &app,
        "GET",
        &format!("/api/v1/residents/{other_unit}/statement"),
        &login(&app, "former@sitepulse.test", resident_password()).await,
        None,
    )
    .await;
    assert!(
        status == StatusCode::NOT_FOUND || status == StatusCode::FORBIDDEN,
        "another unit's statement: {} {}",
        status,
        body
    );

    // A paid charge is not a collectable one: the historical rule is about what
    // is still owed, so settling the liabilities closes the statement again.
    t.exec(&format!(
        "UPDATE dues_liabilities SET status = 'PAID', paid_principal = principal_amount, \
                paid_amount = principal_amount \
         WHERE id IN ({tenant_due}, {joint_due})"
    ))
    .await;
    let (status, body) = call(
        &app,
        "GET",
        &statement_uri,
        &login(&app, "joint@sitepulse.test", resident_password()).await,
        None,
    )
    .await;
    assert_eq!(
        status,
        StatusCode::NOT_FOUND,
        "a settled joint liability closes the statement: {}",
        body
    );

    let held_owner_token = login(&app, "held-owner@sitepulse.test", resident_password()).await;
    let (status, body) = call(&app, "GET", &statement_uri, &held_owner_token, None).await;
    assert_eq!(
        status,
        StatusCode::OK,
        "held former owner statement: {body}"
    );
    let debtors = body["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only held owner's section: {body}");
    assert_eq!(
        debtors[0]["liable_person_id"], held_owner,
        "person scope: {body}"
    );
    assert_eq!(
        debtors[0]["held_advance_balance"], "425.75",
        "hold amount: {body}"
    );
    let (status, body) = call(&app, "GET", &dashboard_uri, &held_owner_token, None).await;
    assert_eq!(
        status,
        StatusCode::NOT_FOUND,
        "hold does not widen unit access: {body}"
    );

    t.drop_db().await;
}

// covers: SC-13-10-09
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn readiness_reports_tenant_rls_policy_and_runtime_role_safety() {
    let t = TestDb::create("rls_health").await;
    let policy_installed = db::rls_guard_installed(&t.pool).await.unwrap();
    let runtime_role = db::runtime_role_status(&t.pool).await.unwrap();
    assert!(
        policy_installed,
        "all tenant-keyed tables must be protected"
    );
    let client = t.owner.get().await.unwrap();
    client
        .batch_execute("ALTER TABLE public.autopay_attempts NO FORCE ROW LEVEL SECURITY")
        .await
        .unwrap();
    assert!(!db::rls_guard_installed(&t.pool).await.unwrap());
    client
        .batch_execute("ALTER TABLE public.autopay_attempts FORCE ROW LEVEL SECURITY")
        .await
        .unwrap();
    drop(client);
    assert!(db::rls_guard_installed(&t.pool).await.unwrap());
    let mut state = AppState::with_pool(Some(t.pool.clone()));
    state.settings.production = true;
    let app = build_router(state);
    let health_response = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/health")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(health_response.status(), StatusCode::OK);
    let health_body = to_bytes(health_response.into_body(), 4096).await.unwrap();
    let liveness: serde_json::Value = serde_json::from_slice(&health_body).unwrap();
    assert!(liveness.get("tenant_rls").is_none());

    let response = app
        .oneshot(
            Request::builder()
                .uri("/ready")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    let status = response.status();
    let body = to_bytes(response.into_body(), 4096).await.unwrap();
    let health: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let expected_ready = policy_installed && runtime_role.is_safe();
    assert_eq!(
        health["readiness"],
        if expected_ready { "READY" } else { "NOT_READY" }
    );
    assert_eq!(
        health["tenant_rls"]["status"],
        if expected_ready {
            "ready"
        } else {
            "misconfigured"
        }
    );
    assert!(health["tenant_rls"]["runtime_role_superuser"].is_null());
    assert!(health["tenant_rls"]["runtime_role_bypassrls"].is_null());
    assert_eq!(
        status,
        if expected_ready {
            StatusCode::OK
        } else {
            StatusCode::SERVICE_UNAVAILABLE
        }
    );
    t.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn invitations_record_their_site_and_stay_in_their_tenant() {
    let t = TestDb::create("invite_site").await;
    let begonya = t.site_id("begonya-sitesi").await;
    let kardelen = t.site_id("kardelen-rezidans").await;
    let unit = t.unit_of(begonya).await;
    let invite = UnitInviteLinkResponse {
        invite_url: "https://app.sitepulse.test/invite/tenant-scoped".to_string(),
        token: format!("invite-{}", uuid::Uuid::new_v4().simple()),
        site_name: "Begonya Sitesi".to_string(),
        unit_id: unit.to_string(),
        building: "A Blok".to_string(),
        unit_number: "1".to_string(),
        relationship: "TENANT".to_string(),
        // A fixed instant: the invitation expiry never depends on the test clock.
        expires_at: chrono::DateTime::<chrono::Utc>::from_timestamp(1_800_000_000, 0)
            .expect("valid instant"),
        security_notice: "Single use".to_string(),
    };
    db::save_invitation_token(&t.pool, &invite)
        .await
        .expect("store the invitation");

    // The row carries its site, so the site policy and the site purge can see it.
    let site_of_token = t
        .scalar_text(&format!(
            "SELECT COALESCE(site_id::text, '') FROM invitation_tokens WHERE token = '{}'",
            invite.token
        ))
        .await;
    assert_eq!(site_of_token, begonya.to_string());

    // A tenant-bound read sees the invitation of its own site and nothing foreign.
    let mut client = t.pool.get().await.expect("connection");
    let tx = db::begin_tenant_read(&mut client, begonya).await.unwrap();
    let own: i64 = tx
        .query_one(
            "SELECT count(*) FROM invitation_tokens WHERE token = $1",
            &[&invite.token],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(own, 1, "the inviting site must see its own invitation");
    tx.rollback().await.unwrap();
    let tx = db::begin_tenant_read(&mut client, kardelen).await.unwrap();
    let foreign: i64 = tx
        .query_one(
            "SELECT count(*) FROM invitation_tokens WHERE token = $1",
            &[&invite.token],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(foreign, 0, "another tenant must not see the invitation");
    tx.rollback().await.unwrap();
    drop(client);
    t.drop_db().await;
}

/// V57's backfill must see the rows it changes. The policies are FORCEd, so they
/// apply to a schema owner that is not a superuser too: without an explicit platform
/// transaction the `UPDATE ... FROM units` matches nothing and commits as applied.
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn the_invitation_backfill_updates_rows_for_a_non_superuser_owner() {
    let t = TestDb::create("invite_backfill").await;
    let admin = t.admin.clone();
    let site = t.site_id("begonya-sitesi").await;
    let unit = t.unit_of(site).await;
    t.exec(&format!(
        "INSERT INTO invitation_tokens (token, token_type, unit_id, invite_url, expires_at) \
         VALUES ('legacy-backfill', 'UNIT', {unit}, 'https://app.sitepulse.test/legacy', \
                 now() + interval '1 day');"
    ))
    .await;
    // A login-less role that owns the two tables the backfill reads and writes.
    let probe = format!("sp_v57_probe_{}", uuid::Uuid::new_v4().simple());
    // The audit trigger reads `sites` and appends to `audit_events`; a real migration
    // identity owns those too, so grant what ownership would imply.
    t.exec(&format!(
        "CREATE ROLE {probe} NOLOGIN; \
         ALTER TABLE invitation_tokens OWNER TO {probe}; \
         ALTER TABLE units OWNER TO {probe}; \
         GRANT SELECT ON sites TO {probe}; \
         GRANT INSERT ON audit_events TO {probe};"
    ))
    .await;
    let mut client = t.pool.get().await.expect("connection");
    let runtime: String = client
        .query_one("SELECT current_user", &[])
        .await
        .expect("runtime identity")
        .get(0);
    t.exec(&format!("GRANT {probe} TO {runtime};")).await;
    let backfill = include_str!("../../migrations/V57__invitation_token_site.sql");

    let tx = client.transaction().await.expect("transaction");
    tx.batch_execute(&format!("SET LOCAL ROLE {probe}"))
        .await
        .expect("act as the schema owner");
    tx.batch_execute(backfill)
        .await
        .expect("run the backfill unbound");
    tx.commit().await.expect("commit");
    let unbound_site = t.scalar_text(
        "SELECT COALESCE(site_id::text, '') FROM invitation_tokens WHERE token = 'legacy-backfill'",
    );
    let unbound_site = unbound_site.await;
    assert_eq!(
        unbound_site, "",
        "an unbound backfill must be the no-op the platform bind prevents"
    );

    let tx = client.transaction().await.expect("transaction");
    tx.batch_execute(&format!("SET LOCAL ROLE {probe}"))
        .await
        .expect("act as the schema owner");
    db::tx_bind_platform(&tx).await.expect("bind platform");
    tx.batch_execute(backfill)
        .await
        .expect("run the bound backfill");
    tx.commit().await.expect("commit");
    drop(client);
    let bound_site = t
        .scalar_text(
            "SELECT COALESCE(site_id::text, '') FROM invitation_tokens WHERE token = 'legacy-backfill'",
        )
        .await;
    assert_eq!(
        bound_site,
        site.to_string(),
        "the platform bind backfills it"
    );

    t.drop_db().await;
    let cleanup = admin.get().await.expect("admin connection");
    let _ = cleanup
        .batch_execute(&format!("DROP ROLE IF EXISTS {probe};"))
        .await;
}
