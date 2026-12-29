//! Journey bug classes that need PostgreSQL, because the defects appear only once
//! the backend rebuilds its state from the database (#2172):
//! one flat's debt reads the same in the manager, resident, statement and
//! year-end views, and every money movement has its ledger entry.

use chrono::{Datelike, NaiveDate};
use deadpool_postgres::Pool;
use rust_decimal::Decimal;
use sitepulse_backend::{
    models::{
        CreateAdvanceExitSettlementRequest, DebtorType, DecideAdvanceExitSettlementRequest,
        DecideRequest, FiscalYearSnapshotStatus, PaymentChannel, RecordManualPaymentRequest,
        RequestCorrectionRequest, Role,
    },
    services::{
        accounting_service::AccountingService,
        advance_exit_settlement_service::AdvanceExitSettlementService,
        advance_offset_service::{settle_advances, OffsetScope},
        correction_service::CorrectionService,
        finance_common::Caller,
        fiscal_year_pack_service::{capture_year_snapshot, unit_year_statement},
        PaymentTrackingService,
    },
    state::AppState,
};

use crate::support::{pending, same, site_today, turkish_defects};

fn d(value: &str) -> Decimal {
    Decimal::from_str_exact(value).expect("decimal literal")
}

struct World {
    name: String,
    admin: Pool,
    owner: Pool,
    state: AppState,
    site_id: String,
    unit_id: i64,
    owner_person_id: i64,
    /// (email, password) of a stored site manager and of the flat's owner.
    accounts: [(String, String); 2],
}

impl World {
    /// A seeded site and one of its flats that has an owner and no charge yet.
    async fn create(tag: &str) -> Self {
        let db = crate::test_db::create(tag).await;
        let row = db
            .owner
            .get()
            .await
            .expect("test connection")
            .query_one(
                "SELECT u.id, u.site_id::text, u.owner_person_id
                   FROM units u JOIN sites s ON s.id = u.site_id
                  WHERE s.slug = 'begonya-sitesi' AND u.owner_person_id IS NOT NULL
                    AND NOT EXISTS (SELECT 1 FROM dues_liabilities l WHERE l.unit_id = u.id)
                    AND NOT EXISTS (SELECT 1 FROM advance_balances a
                                     WHERE a.unit_id = u.id AND a.balance <> 0)
                  ORDER BY u.id LIMIT 1",
                &[],
            )
            .await
            .expect("a seeded flat with an owner and no charge");
        let mut world = Self {
            unit_id: row.get(0),
            site_id: row.get(1),
            owner_person_id: row.get(2),
            accounts: Default::default(),
            state: AppState::with_pool(Some(db.pool.clone())),
            name: db.name,
            admin: db.admin,
            owner: db.owner,
        };
        world.accounts = [
            world.account_for(None).await,
            world.account_for(Some(world.owner_person_id)).await,
        ];
        world.open_fiscal_year().await;
        world.reload().await;
        world
    }

    fn unit(&self) -> String {
        self.unit_id.to_string()
    }

    async fn drop_db(self) {
        drop(self.state);
        if let Ok(client) = self.admin.get().await {
            let _ = client
                .batch_execute(&format!(
                    "DROP DATABASE IF EXISTS {} WITH (FORCE)",
                    self.name
                ))
                .await;
        }
    }

    async fn reload(&self) {
        self.state.reload_from_db().await.expect("reload state");
    }

    /// An operational charge of the owner, billed in the month of `due_date`.
    async fn charge(&self, amount: Decimal, due_date: NaiveDate) -> String {
        let period = due_date.format("%Y-%m").to_string();
        let id: String = self
            .owner
            .get()
            .await
            .expect("test connection")
            .query_one(
                "INSERT INTO dues_liabilities
                    (unit_id, period, debtor_type, expense_type, liable_person_id,
                     principal_amount, due_date, status)
                 VALUES ($1, $2, 'OWNER', 'OPERATIONAL_DUES', $3, $4, $5, 'PENDING')
                 RETURNING id::text",
                &[
                    &self.unit_id,
                    &period,
                    &self.owner_person_id,
                    &amount,
                    &due_date,
                ],
            )
            .await
            .expect("insert charge")
            .get(0);
        self.reload().await;
        id
    }

    async fn pay(&self, amount: Decimal) {
        PaymentTrackingService::new(self.state.clone())
            .record_and_allocate_payment(RecordManualPaymentRequest {
                site_id: Some(self.site_id.clone()),
                unit_id: self.unit(),
                amount,
                payer_name: "Guard Owner".to_string(),
                payer_role: DebtorType::Owner,
                payer_person_id: Some(self.owner_person_id),
                payment_channel: PaymentChannel::BankTransfer,
                ..Default::default()
            })
            .await
            .expect("record payment");
    }

    fn caller(&self, user_id: &str) -> Caller {
        Caller {
            site_id: self.site_id.clone(),
            user_id: user_id.to_string(),
            email: format!("{user_id}@sitepulse.test"),
            role: Role::SiteManager,
            unit_id: None,
        }
    }

    /// Cancels a charge with a second manager's approval.
    async fn cancel(&self, due_id: &str) {
        let service = CorrectionService::new(&self.state);
        let request = service
            .request(
                &self.caller("guard-requester"),
                RequestCorrectionRequest {
                    due_id: due_id.to_string(),
                    kind: "CANCEL".to_string(),
                    amount: None,
                    due_date: None,
                    debtor_type: None,
                    replacement_shares: Vec::new(),
                    reason: "Billed by mistake".to_string(),
                },
            )
            .await
            .expect("request cancellation");
        service
            .decide(
                &self.caller("guard-checker"),
                request.id,
                DecideRequest {
                    approve: true,
                    note: None,
                },
            )
            .await
            .expect("approve cancellation");
    }

    /// Debit minus credit of one account over the journal up to `to`.
    async fn account(&self, code: &str, to: Option<NaiveDate>) -> Decimal {
        AccountingService::new(&self.state)
            .trial_balance(&self.site_id, None, to)
            .await
            .rows
            .iter()
            .filter(|row| row.account_code == code)
            .map(|row| row.debit - row.credit)
            .sum()
    }

    async fn receivable_cash_advance(&self) -> [Decimal; 3] {
        [
            self.account("120", None).await,
            self.account("100", None).await + self.account("102", None).await,
            self.account("340", None).await,
        ]
    }

    async fn api_get(&self, app: &axum::Router, token: &str, path: &str) -> serde_json::Value {
        use tower::ServiceExt;
        let response = app
            .clone()
            .oneshot(
                axum::http::Request::get(path)
                    .header("authorization", format!("Bearer {token}"))
                    .body(axum::body::Body::empty())
                    .expect("request"),
            )
            .await
            .expect("response");
        let status = response.status();
        let body = axum::body::to_bytes(response.into_body(), usize::MAX)
            .await
            .expect("body");
        assert_eq!(status, axum::http::StatusCode::OK, "{path}");
        serde_json::from_slice(&body).expect("JSON body")
    }

    /// A password for a stored user of the site: database sessions need a real one.
    async fn account_for(&self, person_id: Option<i64>) -> (String, String) {
        let password = format!("Guard-{}", uuid::Uuid::new_v4());
        let hash = sitepulse_backend::auth::hash_password(&password).expect("hash password");
        let site: i64 = self.site_id.parse().expect("numeric site id");
        let client = self.owner.get().await.expect("test connection");
        let (role, filter, fallback) = match person_id {
            Some(_) => ("HOME_OWNER", "person_id = $3", "guard-owner@sitepulse.test"),
            None => (
                "SITE_MANAGER",
                "role = 'SITE_MANAGER' AND $3::bigint IS NULL",
                "guard-manager@sitepulse.test",
            ),
        };
        let existing = client
            .query_opt(
                &format!(
                    "UPDATE users SET password_hash = $1, must_change_password = FALSE
                      WHERE id = (SELECT id FROM users
                                   WHERE site_id = $2 AND is_active AND {filter}
                                   ORDER BY id LIMIT 1)
                  RETURNING email"
                ),
                &[&hash, &site, &person_id],
            )
            .await
            .expect("set test password");
        let email: String = match existing {
            Some(row) => row.get(0),
            None => client
                .query_one(
                    "INSERT INTO users (site_id, person_id, email, password_hash, role,
                                        must_change_password, is_active)
                     VALUES ($1, $2, $3, $4, $5, FALSE, TRUE) RETURNING email",
                    &[&site, &person_id, &fallback, &hash, &role],
                )
                .await
                .expect("create test user")
                .get(0),
        };
        (email, password)
    }

    async fn open_fiscal_year(&self) {
        let site: i64 = self.site_id.parse().expect("numeric site id");
        self.owner
            .get()
            .await
            .expect("test connection")
            .execute(
                "INSERT INTO fiscal_years
                    (site_id, fiscal_year, start_month, start_date, end_date, status)
                 VALUES ($1, $2, 1, make_date($2, 1, 1), make_date($2, 12, 31), 'OPEN')
                 ON CONFLICT (site_id, fiscal_year) DO NOTHING",
                &[&site, &site_today().year()],
            )
            .await
            .expect("open the fiscal year");
    }

    async fn sign_in(&self, app: &axum::Router, account: &(String, String)) -> String {
        use tower::ServiceExt;
        let (email, password) = account;
        let response = app
            .clone()
            .oneshot(
                axum::http::Request::post("/api/v1/auth/login")
                    .header("content-type", "application/json")
                    .body(axum::body::Body::from(
                        serde_json::json!({ "email": email, "password": password }).to_string(),
                    ))
                    .expect("request"),
            )
            .await
            .expect("response");
        assert_eq!(
            response.status(),
            axum::http::StatusCode::OK,
            "sign in {email}"
        );
        let body = axum::body::to_bytes(response.into_body(), usize::MAX)
            .await
            .expect("body");
        let body: serde_json::Value = serde_json::from_slice(&body).expect("JSON body");
        body["access_token"]
            .as_str()
            .expect("access token")
            .to_string()
    }

    /// The flat's debt as the manager's dashboard, the owner's dashboard, the
    /// statement each of them opens and the year-end statement report it.
    async fn debt_in_every_view(&self) -> [(&'static str, Decimal); 5] {
        let app = sitepulse_backend::app::build_router(self.state.clone());
        let manager = self.sign_in(&app, &self.accounts[0]).await;
        let resident = self.sign_in(&app, &self.accounts[1]).await;
        let today = site_today();
        let dashboard = format!("/api/v1/residents/{}/dashboard", self.unit_id);
        let statement = format!("/api/v1/residents/{}/statement", self.unit_id);
        let amount = |value: &serde_json::Value| d(value.as_str().expect("decimal string"));
        let statement_total = |body: serde_json::Value| -> Decimal {
            body["debtors"]
                .as_array()
                .expect("debtors")
                .iter()
                .map(|debtor| amount(&debtor["total_outstanding"]))
                .sum()
        };
        let managed = self.api_get(&app, &manager, &dashboard).await;
        let owned = self.api_get(&app, &resident, &dashboard).await;
        let staff_statement = self.api_get(&app, &manager, &statement).await;
        let own_statement = self.api_get(&app, &resident, &statement).await;
        capture_year_snapshot(
            &self.state,
            &self.site_id,
            today.year(),
            "guard@sitepulse.test",
            self.state.now(),
            FiscalYearSnapshotStatus::Draft,
        )
        .await
        .expect("year snapshot");
        let year = unit_year_statement(&self.state, &self.site_id, today.year(), &self.unit())
            .await
            .expect("year statement");
        [
            ("manager dashboard", amount(&managed["total_debt"])),
            ("resident dashboard", amount(&owned["total_debt"])),
            ("manager statement", statement_total(staff_statement)),
            ("resident statement", statement_total(own_statement)),
            ("year-end statement", year.statement.closing_balance),
        ]
    }
}

fn all_views(amount: Decimal) -> [(&'static str, Decimal); 5] {
    [
        "manager dashboard",
        "resident dashboard",
        "manager statement",
        "resident statement",
        "year-end statement",
    ]
    .map(|view| (view, amount))
}

/// The year statement is built from a fresh load of the database, which drops the
/// cancelled charge but keeps its reversal (#2172), so only that column is pending.
fn assert_no_debt_after_cancelling(views: [(&'static str, Decimal); 5]) {
    let [manager, resident, manager_statement, resident_statement, year] = views;
    assert_eq!(
        [manager, resident, manager_statement, resident_statement].map(|view| view.1),
        [Decimal::ZERO; 4],
    );
    pending(
        "#2172",
        same("year-end closing balance", year.1, Decimal::ZERO),
    );
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_part_paid_charge_reads_the_same_in_every_view_before_and_after_a_reload() {
    let world = World::create("guard_views").await;
    world.charge(d("1000.00"), site_today()).await;
    world.pay(d("400.00")).await;

    assert_eq!(world.debt_in_every_view().await, all_views(d("600.00")));
    world.reload().await;
    assert_eq!(world.debt_in_every_view().await, all_views(d("600.00")));
    world.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_payment_and_a_cancellation_keep_the_books_matched_to_the_money() {
    let world = World::create("guard_ledger").await;
    let due = world.charge(d("1000.00"), site_today()).await;
    let [receivable, cash, advance] = world.receivable_cash_advance().await;

    world.pay(d("400.00")).await;
    assert_eq!(
        world.receivable_cash_advance().await,
        [receivable - d("400.00"), cash + d("400.00"), advance],
    );

    // Cancelling the part-paid charge takes off the rest of the debt and turns
    // the 400.00 already collected into advance held for the owner.
    world.cancel(&due).await;
    let cancelled = [
        receivable - d("1000.00"),
        cash + d("400.00"),
        advance - d("400.00"),
    ];
    assert_eq!(world.receivable_cash_advance().await, cancelled);
    assert_no_debt_after_cancelling(world.debt_in_every_view().await);
    world.reload().await;
    assert_eq!(world.receivable_cash_advance().await, cancelled);
    assert_no_debt_after_cancelling(world.debt_in_every_view().await);

    let recorded_as_paid: Decimal = world
        .owner
        .get()
        .await
        .expect("test connection")
        .query_one(
            "SELECT paid_amount FROM dues_liabilities WHERE id::text = $1",
            &[&due],
        )
        .await
        .expect("cancelled charge")
        .get(0);
    // Ledger health I1: a cancelled charge carries no money.
    pending(
        "#2172",
        same(
            "paid amount on a cancelled charge",
            recorded_as_paid,
            Decimal::ZERO,
        ),
    );
    world.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_later_cancellation_leaves_the_earlier_year_unchanged_after_a_reload() {
    let world = World::create("guard_year").await;
    let last_year = site_today().year() - 1;
    let december = NaiveDate::from_ymd_opt(last_year, 12, 20).expect("20 December");
    let year_end = NaiveDate::from_ymd_opt(last_year, 12, 31).expect("31 December");
    let before_charge = world.account("120", Some(year_end)).await;
    let due = world.charge(d("500.00"), december).await;
    world.cancel(&due).await;

    assert_eq!(
        world.account("120", Some(year_end)).await,
        before_charge + d("500.00"),
    );
    world.reload().await;
    pending(
        "#2172",
        same(
            "last year's receivable after a reload",
            world.account("120", Some(year_end)).await,
            before_charge + d("500.00"),
        ),
    );
    world.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn an_approved_exit_refund_leaves_the_bank_and_the_advance_account() {
    let world = World::create("guard_refund").await;
    let tenant: i64 = {
        let client = world.owner.get().await.expect("test connection");
        let site: i64 = world.site_id.parse().expect("numeric site id");
        let person: i64 = client
            .query_one(
                "INSERT INTO persons (site_id, full_name, person_type)
                 VALUES ($1, 'Guard Leaving Tenant', 'HOME_RESIDENT') RETURNING id",
                &[&site],
            )
            .await
            .expect("create tenant")
            .get(0);
        client
            .execute(
                "INSERT INTO unit_occupancies
                    (unit_id, person_id, occupancy_type, start_date, end_date, is_active, exit_balance)
                 VALUES ($1, $2, 'TENANT', CURRENT_DATE - 30, CURRENT_DATE - 1, FALSE, 0)",
                &[&world.unit_id, &person],
            )
            .await
            .expect("create closed occupancy");
        person
    };
    world.reload().await;
    let [_, cash, advance] = world.receivable_cash_advance().await;
    PaymentTrackingService::new(world.state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(world.site_id.clone()),
            unit_id: world.unit(),
            amount: d("500.00"),
            payer_name: "Guard Leaving Tenant".to_string(),
            payer_role: DebtorType::Tenant,
            payment_channel: PaymentChannel::BankTransfer,
            ..Default::default()
        })
        .await
        .expect("tenant advance");
    let [_, cash_held, advance_held] = world.receivable_cash_advance().await;
    assert_eq!(
        (cash_held, advance_held),
        (cash + d("500.00"), advance - d("500.00")),
    );

    let service = AdvanceExitSettlementService::new(&world.state);
    let settlement = service
        .create(
            &world.caller("guard-requester"),
            &world.unit(),
            CreateAdvanceExitSettlementRequest {
                request_key: "guard-exit-refund".to_string(),
                kind: "PAYOUT".to_string(),
                source_debtor: "TENANT".to_string(),
                target_debtor: None,
                amount: d("500.00"),
                beneficiary_name: "Guard Leaving Tenant".to_string(),
                beneficiary_person_id: Some(tenant.to_string()),
                note: None,
            },
        )
        .await
        .expect("request refund");
    service
        .decide(
            &world.caller("guard-checker"),
            settlement.id,
            DecideAdvanceExitSettlementRequest {
                approve: true,
                payment_reference: Some("GUARD-REFUND-1".to_string()),
                note: None,
            },
        )
        .await
        .expect("approve refund");
    world.reload().await;

    // The 500.00 came in and went out again: bank and account 340 end where they began.
    let [_, cash_after, advance_after] = world.receivable_cash_advance().await;
    pending(
        "#2172",
        same(
            "bank and advance after the refund",
            (cash_after, advance_after),
            (cash, advance),
        ),
    );
    world.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn the_automatic_advance_offset_note_reads_in_turkish() {
    let world = World::create("guard_note").await;
    world.pay(d("500.00")).await;
    world.charge(d("1000.00"), site_today()).await;
    let summary = settle_advances(&world.state, OffsetScope::Site(&world.site_id))
        .await
        .expect("offset the advance");
    assert_eq!(summary.total_offset, d("500.00"));

    let notes: Vec<String> = world
        .owner
        .get()
        .await
        .expect("test connection")
        .query(
            "SELECT description FROM advance_ledger_entries
              WHERE unit_id = $1 AND description LIKE 'Avans mahsubu%'",
            &[&world.unit_id],
        )
        .await
        .expect("offset notes")
        .iter()
        .map(|row| row.get(0))
        .collect();
    assert!(
        !notes.is_empty(),
        "the offset records why the advance moved"
    );
    let defects: Vec<String> = notes
        .iter()
        .flat_map(|note| turkish_defects(note))
        .collect();
    pending(
        "#2179",
        same("defects in the offset note", defects.len(), 0),
    );
    world.drop_db().await;
}
