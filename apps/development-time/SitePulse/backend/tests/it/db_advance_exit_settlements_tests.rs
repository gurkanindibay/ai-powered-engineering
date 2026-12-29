//! PostgreSQL system coverage for advance exit settlement decisions.
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_advance_exit_settlements_tests::/)' --run-ignored ignored-only --test-threads 4`.

use deadpool_postgres::Pool;
use rust_decimal::Decimal;
use sitepulse_backend::{
    models::{
        CreateAdvanceExitSettlementRequest, DebtorType, DecideAdvanceExitSettlementRequest,
        IndependentUnit, PaymentChannel, RecordManualPaymentRequest,
    },
    services::{
        advance_exit_settlement_service::AdvanceExitSettlementService,
        finance_common::{Caller, FinanceError},
        PaymentTrackingService,
    },
    state::AppState,
};

/// Today in the site's time zone, the date every service works with.
fn site_today() -> chrono::NaiveDate {
    crate::support::site_today()
}

struct TestDb {
    name: String,
    admin: Pool,
    owner: Pool,
    pool: Pool,
}

impl TestDb {
    async fn create() -> Self {
        let crate::test_db::TestDatabase {
            name,
            admin,
            owner,
            pool,
        } = crate::test_db::create("advance_exit").await;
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

    async fn seed_advance(&self, unit_id: i64, debtor: &str, amount: Decimal) {
        let client = self.owner.get().await.expect("test connection");
        client
            .batch_execute("SET sitepulse.allow_ledger_purge = 'on'")
            .await
            .expect("enable test cleanup");
        client
            .execute(
                "DELETE FROM advance_ledger_entries WHERE unit_id = $1 AND debtor_type = $2",
                &[&unit_id, &debtor],
            )
            .await
            .expect("clear test advance ledger");
        client
            .execute(
                "INSERT INTO advance_balances (unit_id, debtor_type, balance) VALUES ($1, $2, $3)
                 ON CONFLICT (unit_id, debtor_type) DO UPDATE SET balance = EXCLUDED.balance",
                &[&unit_id, &debtor, &amount],
            )
            .await
            .expect("seed advance balance");
        if amount > Decimal::ZERO {
            client
                .execute(
                    "INSERT INTO advance_ledger_entries (unit_id, debtor_type, entry_type, amount, description)
                     VALUES ($1, $2, 'PAYMENT_SURPLUS', $3, 'Test seed')",
                    &[&unit_id, &debtor, &amount],
                )
                .await
                .expect("seed append-only ledger");
        }
    }

    /// Seeds a seller advance that has already left the unit's role bucket for a
    /// person-scoped hold, with the same ledger entries a title transfer writes.
    async fn seed_hold(&self, unit_id: i64, person_id: i64, debtor: &str, amount: Decimal) {
        self.seed_advance(unit_id, debtor, amount).await;
        let client = self.owner.get().await.expect("test connection");
        client
            .batch_execute("SET sitepulse.allow_ledger_purge = 'on'")
            .await
            .expect("enable test cleanup");
        client
            .execute(
                "DELETE FROM person_advance_holds WHERE unit_id = $1 AND debtor_type = $2",
                &[&unit_id, &debtor],
            )
            .await
            .expect("clear test advance hold");
        if amount > Decimal::ZERO {
            client
                .execute(
                    "INSERT INTO person_advance_holds
                        (site_id, unit_id, person_id, debtor_type, balance)
                     SELECT site_id, id, $2, $3, $4 FROM units WHERE id = $1",
                    &[&unit_id, &person_id, &debtor, &amount],
                )
                .await
                .expect("seed person advance hold");
            client
                .execute(
                    "INSERT INTO advance_ledger_entries
                        (unit_id, debtor_type, person_id, entry_type, amount, description)
                     VALUES ($1, $2, $3, 'TITLE_TRANSFER_HOLD', $4, 'Test: seller advance held')",
                    &[&unit_id, &debtor, &person_id, &amount],
                )
                .await
                .expect("seed hold ledger");
            client
                .execute(
                    "UPDATE advance_balances SET balance = 0 WHERE unit_id = $1 AND debtor_type = $2",
                    &[&unit_id, &debtor],
                )
                .await
                .expect("empty the role bucket");
            client
                .execute(
                    "INSERT INTO advance_ledger_entries
                        (unit_id, debtor_type, entry_type, amount, description)
                     VALUES ($1, $2, 'TITLE_TRANSFER_DEBIT', $3, 'Test: role bucket handed over')",
                    &[&unit_id, &debtor, &amount],
                )
                .await
                .expect("seed role-bucket ledger");
        }
    }

    async fn unit(&self) -> (i64, String) {
        let row = self
            .owner
            .get()
            .await
            .expect("test connection")
            .query_one(
                "SELECT u.id, u.site_id::text
                   FROM units u JOIN blocks b ON b.id = u.block_id JOIN sites s ON s.id = u.site_id
                  WHERE s.slug = 'begonya-sitesi' AND b.block_name = 'A Blok' AND u.unit_number = 14",
                &[],
            )
            .await
            .expect("seed unit");
        (row.get(0), row.get(1))
    }

    async fn departing_tenant(&self, unit_id: i64, site_id: &str, debt: Decimal) -> i64 {
        let client = self.owner.get().await.expect("test connection");
        let site_id = site_id.parse::<i64>().expect("numeric site id");
        let person_id: i64 = client
            .query_one(
                "INSERT INTO persons (site_id, full_name, person_type)
                 VALUES ($1, 'Exit Settlement Test Tenant', 'HOME_RESIDENT') RETURNING id",
                &[&site_id],
            )
            .await
            .expect("create test tenant")
            .get(0);
        let occupancy_id: i64 = client
            .query_one(
                "INSERT INTO unit_occupancies
                    (unit_id, person_id, occupancy_type, start_date, end_date, is_active, exit_balance)
                 VALUES ($1, $2, 'TENANT', CURRENT_DATE - 30, CURRENT_DATE - 1, FALSE, $3)
                 RETURNING id",
                &[&unit_id, &person_id, &debt],
            )
            .await
            .expect("create closed test occupancy")
            .get(0);
        if debt > Decimal::ZERO {
            client
                .execute(
                    "INSERT INTO dues_liabilities
                        (unit_id, period, debtor_type, expense_type, liable_person_id, occupancy_id,
                         principal_amount, due_date, status)
                     VALUES ($1, 'Exit settlement test', 'TENANT', 'OPERATIONAL_DUES', $2, $3,
                             $4, CURRENT_DATE - 1, 'PENDING')",
                    &[&unit_id, &person_id, &occupancy_id, &debt],
                )
                .await
                .expect("create frozen exit due");
        }
        person_id
    }
}

fn caller(site_id: &str, user_id: &str) -> Caller {
    Caller {
        site_id: site_id.to_string(),
        user_id: user_id.to_string(),
        email: format!("{user_id}@sitepulse.test"),
        role: sitepulse_backend::models::Role::SiteManager,
        unit_id: None,
    }
}

fn request(
    kind: &str,
    source: &str,
    target: Option<&str>,
    amount: Decimal,
) -> CreateAdvanceExitSettlementRequest {
    CreateAdvanceExitSettlementRequest {
        request_key: format!(
            "{}-{}-{}-{}",
            kind,
            source,
            target.unwrap_or("none"),
            amount
        ),
        kind: kind.to_string(),
        source_debtor: source.to_string(),
        target_debtor: target.map(str::to_string),
        amount,
        beneficiary_name: "Departing Resident".to_string(),
        beneficiary_person_id: Some("1".to_string()),
        note: Some("Move-out settlement".to_string()),
    }
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-09-05-03, SC-09-05-04, SC-09-05-05, SC-09-05-06
async fn exit_settlement_payout_transfer_and_stale_balance_are_atomic() {
    let db = TestDb::create().await;
    let (unit, site_id) = db.unit().await;
    let amount = Decimal::new(10000, 2);
    db.seed_advance(unit, "TENANT", amount).await;
    db.seed_advance(unit, "OWNER", amount).await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    {
        let mut inner = state.inner.write().await;
        inner.adjust_advance(&unit.to_string(), "TENANT", amount);
        inner.adjust_advance(&unit.to_string(), "OWNER", amount);
    }
    let service = AdvanceExitSettlementService::new(&state);
    let requester = caller(&site_id, "requester");
    let checker = caller(&site_id, "checker");

    let owner_id: i64 = db
        .owner
        .get()
        .await
        .expect("test connection")
        .query_one("SELECT owner_person_id FROM units WHERE id = $1", &[&unit])
        .await
        .expect("seeded owner")
        .get(0);
    let indebted_tenant = db
        .departing_tenant(unit, &site_id, Decimal::new(30000, 2))
        .await;
    let mut blocked_request = request("PAYOUT", "TENANT", None, Decimal::new(100, 2));
    blocked_request.beneficiary_person_id = Some(indebted_tenant.to_string());
    assert!(matches!(
        service
            .create(&requester, &unit.to_string(), blocked_request)
            .await,
        Err(FinanceError::Conflict(_))
    ));
    state
        .reload_from_db()
        .await
        .expect("load the frozen exit debt for the normal collection service");
    let liability_id: String = db
        .owner
        .get()
        .await
        .expect("test connection")
        .query_one(
            "SELECT id::text FROM dues_liabilities WHERE liable_person_id = $1 ORDER BY id DESC LIMIT 1",
            &[&indebted_tenant],
        )
        .await
        .expect("frozen exit liability")
        .get(0);
    let payment_amount = {
        let inner = state.inner.read().await;
        let liability = inner
            .dues
            .iter()
            .find(|due| due.id == liability_id)
            .cloned()
            .expect("frozen liability in read model");
        sitepulse_backend::services::DuesCalculationService::new()
            .calculate_delay_penalty(liability, site_today())
            .total_amount
    };
    PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(site_id.clone()),
            unit_id: unit.to_string(),
            amount: payment_amount,
            payer_name: "Exit Settlement Test Tenant".to_string(),
            payer_role: DebtorType::Tenant,
            payment_channel: PaymentChannel::BankTransfer,
            ..Default::default()
        })
        .await
        .expect("pay frozen exit debt through normal collection");
    let mut unblocked_request = request("PAYOUT", "TENANT", None, Decimal::new(100, 2));
    unblocked_request.beneficiary_person_id = Some(indebted_tenant.to_string());
    let unblocked = service
        .create(&requester, &unit.to_string(), unblocked_request)
        .await
        .expect("allow settlement after the frozen debt is paid");
    assert_eq!(unblocked.status, "PENDING");
    let tenant_balance: Decimal = db
        .owner
        .get()
        .await
        .expect("test connection")
        .query_one(
            "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = 'TENANT'",
            &[&unit],
        )
        .await
        .expect("tenant advance remains available")
        .get(0);
    assert_eq!(tenant_balance, amount);
    service
        .decide(
            &checker,
            unblocked.id,
            DecideAdvanceExitSettlementRequest {
                approve: false,
                payment_reference: None,
                note: Some("Release the reservation for the remaining assertions".to_string()),
            },
        )
        .await
        .expect("reject the second request and release its reservation");
    let tenant_id = db.departing_tenant(unit, &site_id, Decimal::ZERO).await;
    {
        let mut inner = state.inner.write().await;
        inner.reserve_exit_advance(&unit.to_string(), "TENANT", Decimal::new(5000, 2));
        assert_eq!(
            inner.available_advance_of(&unit.to_string(), "TENANT"),
            Decimal::new(5000, 2)
        );
        inner.release_exit_advance_reservation(&unit.to_string(), "TENANT", Decimal::new(5000, 2));
        assert_eq!(
            inner.available_advance_of(&unit.to_string(), "TENANT"),
            amount
        );
    }
    let mut unrelated_tenant = request("PAYOUT", "TENANT", None, Decimal::new(100, 2));
    unrelated_tenant.beneficiary_person_id = Some(owner_id.to_string());
    assert!(matches!(
        service
            .create(&requester, &unit.to_string(), unrelated_tenant)
            .await,
        Err(FinanceError::NotFound(_))
    ));

    let mut payout_request = request("PAYOUT", "TENANT", None, Decimal::new(4000, 2));
    payout_request.beneficiary_person_id = Some(tenant_id.to_string());
    let payout = service
        .create(&requester, &unit.to_string(), payout_request.clone())
        .await
        .expect("create payout request");
    let retried_payout = service
        .create(&requester, &unit.to_string(), payout_request)
        .await
        .expect("idempotent retry returns the original request");
    assert_eq!(retried_payout.id, payout.id);
    assert_eq!(
        state
            .inner
            .read()
            .await
            .available_advance_of(&unit.to_string(), "TENANT"),
        Decimal::new(6000, 2)
    );
    let unit_projection = IndependentUnit {
        id: unit.to_string(),
        site_id: site_id.clone(),
        block_id: "A Blok".to_string(),
        unit_number: 14,
        floor: 0,
        land_share: 1,
        owner_user_id: None,
        tenant_user_id: None,
        virtual_iban: None,
        house_type: None,
        monthly_tariff_override: None,

        created_on: None,
    };
    let inner = state.inner.read().await;
    let statement = sitepulse_backend::services::resident_statement::build_statement(
        &inner,
        &unit_projection,
        Some("TENANT"),
        site_today(),
    );
    assert_eq!(statement.debtors[0].advance_balance, Decimal::new(6000, 2));
    drop(inner);
    let mut changed_payload = request("PAYOUT", "TENANT", None, Decimal::new(5000, 2));
    changed_payload.request_key = retried_payout.request_key.clone();
    changed_payload.beneficiary_person_id = Some(tenant_id.to_string());
    assert!(matches!(
        service
            .create(&requester, &unit.to_string(), changed_payload)
            .await,
        Err(FinanceError::Conflict(_))
    ));
    let self_approval = service
        .decide(
            &requester,
            payout.id,
            DecideAdvanceExitSettlementRequest {
                approve: true,
                payment_reference: Some("bank-ref-001".to_string()),
                note: None,
            },
        )
        .await;
    assert!(matches!(self_approval, Err(FinanceError::Forbidden(_))));
    let paid = service
        .decide(
            &checker,
            payout.id,
            DecideAdvanceExitSettlementRequest {
                approve: true,
                payment_reference: Some("bank-ref-001".to_string()),
                note: None,
            },
        )
        .await
        .expect("approve payout");
    assert_eq!(paid.status, "APPROVED");
    assert_eq!(paid.beneficiary_name, "Departing Resident");
    // The approved refund survives a reload, so the statement can show it.
    state
        .reload_from_db()
        .await
        .expect("reload the finance book");
    assert!(state
        .inner
        .read()
        .await
        .finance
        .exit_payouts
        .iter()
        .any(|s| s.id == paid.id && s.amount == paid.amount));
    let client = db.owner.get().await.expect("test connection");
    let disbursement_count: i64 = client
        .query_one(
            "SELECT COUNT(*) FROM advance_exit_disbursements WHERE settlement_id = $1",
            &[&payout.id],
        )
        .await
        .expect("read disbursement")
        .get(0);
    let tenant_balance: Decimal = client
        .query_one(
            "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = 'TENANT'",
            &[&unit],
        )
        .await
        .expect("read tenant balance")
        .get(0);
    assert_eq!(disbursement_count, 1);
    assert_eq!(tenant_balance, Decimal::new(6000, 2));
    assert_eq!(
        state
            .inner
            .read()
            .await
            .advance_of(&unit.to_string(), "TENANT"),
        Decimal::new(6000, 2)
    );
    assert!(matches!(
        service
            .decide(
                &checker,
                payout.id,
                DecideAdvanceExitSettlementRequest {
                    approve: true,
                    payment_reference: Some("bank-ref-001".into()),
                    note: None
                },
            )
            .await,
        Err(FinanceError::Conflict(_))
    ));
    drop(client);

    let mut transfer_request = request("TRANSFER", "TENANT", Some("OWNER"), Decimal::new(2000, 2));
    transfer_request.beneficiary_person_id = Some(tenant_id.to_string());
    let transfer = service
        .create(&requester, &unit.to_string(), transfer_request)
        .await
        .expect("create transfer request");
    service
        .decide(
            &checker,
            transfer.id,
            DecideAdvanceExitSettlementRequest {
                approve: true,
                payment_reference: None,
                note: None,
            },
        )
        .await
        .expect("approve transfer");
    let client = db.owner.get().await.expect("test connection");
    let tenant_balance: Decimal = client
        .query_one(
            "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = 'TENANT'",
            &[&unit],
        )
        .await
        .expect("read transferred tenant balance")
        .get(0);
    let owner_balance: Decimal = client
        .query_one(
            "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = 'OWNER'",
            &[&unit],
        )
        .await
        .expect("read transferred owner balance")
        .get(0);
    assert_eq!(tenant_balance, Decimal::new(4000, 2));
    assert_eq!(owner_balance, Decimal::new(12000, 2));
    assert_eq!(
        state
            .inner
            .read()
            .await
            .advance_of(&unit.to_string(), "TENANT"),
        Decimal::new(4000, 2)
    );
    assert_eq!(
        state
            .inner
            .read()
            .await
            .advance_of(&unit.to_string(), "OWNER"),
        Decimal::new(12000, 2)
    );
    let exit_transfer_entries: i64 = client
        .query_one(
            "SELECT COUNT(*) FROM advance_ledger_entries WHERE reference_id = $1 AND entry_type IN ('EXIT_TRANSFER_DEBIT', 'EXIT_TRANSFER_CREDIT')",
            &[&format!("EXIT-SETTLEMENT-{}", transfer.id)],
        )
        .await
        .expect("read transfer ledger")
        .get(0);
    assert_eq!(exit_transfer_entries, 2);
    drop(client);

    let mut stale_request = request("PAYOUT", "TENANT", None, Decimal::new(3000, 2));
    stale_request.beneficiary_person_id = Some(tenant_id.to_string());
    let stale = service
        .create(&requester, &unit.to_string(), stale_request)
        .await
        .expect("create request before external balance change");
    let client = db.owner.get().await.expect("test connection");
    client
        .execute(
            "UPDATE advance_balances SET balance = $2 WHERE unit_id = $1 AND debtor_type = 'TENANT'",
            &[&unit, &Decimal::new(1000, 2)],
        )
        .await
        .expect("simulate advance spent elsewhere");
    client
        .execute(
            "INSERT INTO advance_ledger_entries (unit_id, debtor_type, entry_type, amount, description)
             VALUES ($1, 'TENANT', 'ADJUSTMENT_DEBIT', $2, 'Simulated external spend')",
            &[&unit, &Decimal::new(3000, 2)],
        )
        .await
        .expect("record simulated external spend");
    drop(client);
    assert!(matches!(
        service
            .decide(
                &checker,
                stale.id,
                DecideAdvanceExitSettlementRequest {
                    approve: true,
                    payment_reference: Some("bank-ref-002".into()),
                    note: None
                },
            )
            .await,
        Err(FinanceError::Conflict(_))
    ));
    let pending = service
        .list(&checker)
        .await
        .expect("list site settlements")
        .into_iter()
        .find(|item| item.id == stale.id)
        .expect("stale settlement remains");
    assert_eq!(pending.status, "PENDING");

    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-13-03-06
async fn seller_advance_held_after_a_title_transfer_is_paid_only_to_the_seller() {
    let db = TestDb::create().await;
    let (unit, site_id) = db.unit().await;
    let seller: i64 = db
        .owner
        .get()
        .await
        .expect("test connection")
        .query_one("SELECT owner_person_id FROM units WHERE id = $1", &[&unit])
        .await
        .expect("seeded owner")
        .get(0);
    // The title transfer already happened: the seller's 500.00 left the role
    // bucket, so the buyer's owner advance is zero.
    db.seed_hold(unit, seller, "OWNER", Decimal::new(50000, 2))
        .await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load the hold");
    {
        let inner = state.inner.read().await;
        assert_eq!(
            inner.advance_of(&unit.to_string(), "OWNER"),
            Decimal::ZERO,
            "the buyer's role bucket starts empty"
        );
        assert_eq!(
            inner.held_advance_of(&unit.to_string(), &seller.to_string(), "OWNER"),
            Decimal::new(50000, 2),
            "the advance is still the seller's"
        );
    }
    let service = AdvanceExitSettlementService::new(&state);
    let requester = caller(&site_id, "requester");
    let checker = caller(&site_id, "checker");
    let mut payout_request = request("PAYOUT", "OWNER", None, Decimal::new(50000, 2));
    payout_request.beneficiary_person_id = Some(seller.to_string());
    let payout = service
        .create(&requester, &unit.to_string(), payout_request)
        .await
        .expect("the seller can claim the advance held for them");
    let approved = service
        .decide(
            &checker,
            payout.id,
            DecideAdvanceExitSettlementRequest {
                approve: true,
                payment_reference: Some("BANK-REF-SELLER-1".to_string()),
                note: None,
            },
        )
        .await
        .expect("approve the seller payout");
    assert_eq!(approved.status, "APPROVED");

    let client = db.owner.get().await.expect("test connection");
    let held: Decimal = client
        .query_one(
            "SELECT COALESCE((SELECT balance FROM person_advance_holds
                               WHERE unit_id = $1 AND person_id = $2 AND debtor_type = 'OWNER'), 0)::NUMERIC(15,2)",
            &[&unit, &seller],
        )
        .await
        .expect("read the seller hold")
        .get(0);
    assert_eq!(held, Decimal::ZERO, "the payout spends the seller's hold");
    let role_bucket: Decimal = client
        .query_one(
            "SELECT COALESCE((SELECT balance FROM advance_balances
                               WHERE unit_id = $1 AND debtor_type = 'OWNER'), 0)::NUMERIC(15,2)",
            &[&unit],
        )
        .await
        .expect("read the buyer bucket")
        .get(0);
    assert_eq!(
        role_bucket,
        Decimal::ZERO,
        "the payout never touches the buyer's advance"
    );
    let disbursements: i64 = client
        .query_one(
            "SELECT COUNT(*) FROM advance_exit_disbursements WHERE settlement_id = $1",
            &[&payout.id],
        )
        .await
        .expect("read the disbursement")
        .get(0);
    assert_eq!(disbursements, 1);
    let hold_ledger: i64 = client
        .query_one(
            "SELECT COUNT(*) FROM advance_ledger_entries
              WHERE person_id = $1 AND entry_type = 'EXIT_PAYOUT_DEBIT'",
            &[&seller],
        )
        .await
        .expect("read the hold ledger")
        .get(0);
    assert_eq!(hold_ledger, 1, "the hold movement names the seller");
    let violations: i64 = client
        .query_one("SELECT COUNT(*) FROM v_integrity_violations", &[])
        .await
        .expect("check the ledger views")
        .get(0);
    assert_eq!(violations, 0, "the held advance reconciles with its ledger");
    drop(client);

    assert_eq!(
        state
            .inner
            .read()
            .await
            .held_advance_of(&unit.to_string(), &seller.to_string(), "OWNER"),
        Decimal::ZERO
    );

    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-13-03-06
async fn pending_requests_of_one_holder_cannot_count_the_same_hold_twice() {
    let db = TestDb::create().await;
    let (unit, site_id) = db.unit().await;
    let owner: i64 = db
        .owner
        .get()
        .await
        .expect("test connection")
        .query_one("SELECT owner_person_id FROM units WHERE id = $1", &[&unit])
        .await
        .expect("seeded owner")
        .get(0);
    db.seed_hold(unit, owner, "OWNER", Decimal::new(20000, 2))
        .await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load the hold");
    let service = AdvanceExitSettlementService::new(&state);
    let requester = caller(&site_id, "requester");

    for key in ["held-request-1", "held-request-2"] {
        let mut pending = request("PAYOUT", "OWNER", None, Decimal::new(10000, 2));
        pending.request_key = key.to_string();
        pending.beneficiary_person_id = Some(owner.to_string());
        service
            .create(&requester, &unit.to_string(), pending)
            .await
            .expect("each request fits the hold at the time it is made");
    }

    // The hold shrinks outside this service and the buyer's own advance arrives:
    // 100.00 of the 200.00 is gone, and 100.00 sits in the unit's owner bucket.
    let client = db.owner.get().await.expect("test connection");
    client
        .batch_execute("SET sitepulse.allow_ledger_purge = 'on'")
        .await
        .expect("enable test ledger writes");
    client
        .execute(
            "UPDATE person_advance_holds SET balance = $3
              WHERE unit_id = $1 AND person_id = $2 AND debtor_type = 'OWNER'",
            &[&unit, &owner, &Decimal::new(10000, 2)],
        )
        .await
        .expect("shrink the hold");
    client
        .execute(
            "INSERT INTO advance_ledger_entries
                (unit_id, debtor_type, person_id, entry_type, amount, description)
             VALUES ($1, 'OWNER', $2, 'EXIT_PAYOUT_DEBIT', $3, 'Test: hold spent elsewhere')",
            &[&unit, &owner, &Decimal::new(10000, 2)],
        )
        .await
        .expect("record the external hold spend");
    client
        .execute(
            "INSERT INTO advance_balances (unit_id, debtor_type, balance)
             VALUES ($1, 'OWNER', $2)
             ON CONFLICT (unit_id, debtor_type) DO UPDATE SET balance = EXCLUDED.balance",
            &[&unit, &Decimal::new(10000, 2)],
        )
        .await
        .expect("seed the buyer bucket");
    client
        .execute(
            "INSERT INTO advance_ledger_entries
                (unit_id, debtor_type, entry_type, amount, description)
             VALUES ($1, 'OWNER', 'PAYMENT_SURPLUS', $2, 'Test: buyer advance')",
            &[&unit, &Decimal::new(10000, 2)],
        )
        .await
        .expect("record the buyer advance");
    drop(client);

    // The two pending payouts already claim 100.00 of the hold and 100.00 of the
    // bucket, so nothing is left for a third request from the same person.
    let mut third = request("PAYOUT", "OWNER", None, Decimal::new(10000, 2));
    third.request_key = "held-request-3".to_string();
    third.beneficiary_person_id = Some(owner.to_string());
    assert!(matches!(
        service.create(&requester, &unit.to_string(), third).await,
        Err(FinanceError::Conflict(_))
    ));

    db.drop_db().await;
}

async fn http_send(
    app: &axum::Router,
    method: &str,
    uri: &str,
    token: Option<&str>,
    body: Option<serde_json::Value>,
) -> (axum::http::StatusCode, serde_json::Value) {
    use axum::body::{to_bytes, Body};
    use axum::http::Request;
    use tower::ServiceExt;

    let mut req = Request::builder().method(method).uri(uri);
    if let Some(token) = token {
        req = req.header("authorization", format!("Bearer {token}"));
    }
    let body = match body {
        Some(payload) => {
            req = req.header("content-type", "application/json");
            Body::from(payload.to_string())
        }
        None => Body::empty(),
    };
    let resp = app
        .clone()
        .oneshot(req.body(body).expect("http request"))
        .await
        .expect("http response");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 4 * 1024 * 1024)
        .await
        .expect("http body");
    (
        status,
        serde_json::from_slice(&bytes).unwrap_or_else(|_| {
            serde_json::Value::String(String::from_utf8_lossy(&bytes).into_owned())
        }),
    )
}

async fn http_login(app: &axum::Router, email: &str, password: &str) -> String {
    let (status, body) = http_send(
        app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(serde_json::json!({ "email": email, "password": password })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "login failed: {body}");
    body["access_token"]
        .as_str()
        .expect("access_token")
        .to_string()
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-09-05-07, SC-09-05-08
async fn sole_manager_self_approves_exit_settlement_with_step_up_while_two_managers_keep_four_eyes()
{
    let db = TestDb::create().await;
    let (unit, site_id) = db.unit().await;
    let site_num: i64 = site_id.parse().expect("numeric site id");
    let amount = Decimal::new(37750, 2);
    db.seed_advance(unit, "TENANT", amount).await;
    let tenant_id = db.departing_tenant(unit, &site_id, Decimal::ZERO).await;

    let password = format!("Exit-Solo-Mgr-{}", uuid::Uuid::new_v4());
    let password_hash = sitepulse_backend::auth::hash_password(&password).expect("hash password");
    let owner = db.owner.get().await.expect("owner connection");
    owner
        .execute(
            "UPDATE users SET is_active = FALSE WHERE site_id = $1",
            &[&site_num],
        )
        .await
        .expect("clear existing site users for sole-manager check");
    owner
        .execute(
            "DELETE FROM management_terms WHERE site_id = $1",
            &[&site_num],
        )
        .await
        .expect("clear management terms");
    owner
        .execute(
            "DELETE FROM user_site_roles WHERE site_id = $1",
            &[&site_num],
        )
        .await
        .expect("clear site roles");
    owner
        .execute(
            "DELETE FROM accountant_data_agreements WHERE site_id = $1",
            &[&site_num],
        )
        .await
        .expect("clear accountant agreements");
    let solo_person: i64 = owner
        .query_one(
            "INSERT INTO persons (site_id, full_name, email, person_type)
             VALUES ($1, 'Solo Manager', 'solo-exit@sitepulse.test', 'SITE_MANAGER')
             RETURNING id",
            &[&site_num],
        )
        .await
        .expect("solo person")
        .get(0);
    owner
        .execute(
            "INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password, is_active)
             VALUES ($1, $2, 'solo-exit@sitepulse.test', $3, 'SITE_MANAGER', FALSE, TRUE)",
            &[&site_num, &solo_person, &password_hash],
        )
        .await
        .expect("solo manager user");
    drop(owner);

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload state");
    let app = sitepulse_backend::app::build_router(state);
    let solo_token = http_login(&app, "solo-exit@sitepulse.test", &password).await;

    // 0. Requester can reject/withdraw their own pending settlement without step-up,
    // releasing the full advance reservation for a subsequent request.
    let (status, withdrawn_req) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/advance-exit-settlements"),
        Some(&solo_token),
        Some(serde_json::json!({
            "request_key": "sm5-exit-withdraw-1",
            "kind": "PAYOUT",
            "source_debtor": "TENANT",
            "beneficiary_name": "Exit Settlement Test Tenant",
            "beneficiary_person_id": tenant_id.to_string(),
            "amount": "377.50",
            "note": "Withdrawn before step-up",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::CREATED, "{withdrawn_req}");
    let withdrawn_id = withdrawn_req["id"]
        .as_i64()
        .expect("withdrawn settlement id");

    let (status, rejected_own) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/advance-exit-settlements/{withdrawn_id}/decide"),
        Some(&solo_token),
        Some(serde_json::json!({
            "approve": false,
            "note": "Requester withdrew pending settlement",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{rejected_own}");
    assert_eq!(rejected_own["status"], "REJECTED");
    assert_eq!(rejected_own["self_approved"], false);

    // 1. Sole manager requests a 377.50 exit-advance refund.
    let (status, created) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/advance-exit-settlements"),
        Some(&solo_token),
        Some(serde_json::json!({
            "request_key": "sm5-exit-1",
            "kind": "PAYOUT",
            "source_debtor": "TENANT",
            "beneficiary_name": "Exit Settlement Test Tenant",
            "beneficiary_person_id": tenant_id.to_string(),
            "amount": "377.50",
            "note": "Sole manager exit refund",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::CREATED, "{created}");
    let settlement_id = created["id"].as_i64().expect("settlement id");

    // 2. Waiting approvals inbox shows the pending exit settlement for the sole manager.
    let (status, inbox) = http_send(
        &app,
        "GET",
        "/api/v1/approvals/waiting",
        Some(&solo_token),
        None,
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{inbox}");
    assert!(
        inbox
            .as_array()
            .expect("inbox array")
            .iter()
            .any(|row| row["queue"] == "ADVANCE_EXIT_SETTLEMENTS" && row["count"] == 1),
        "sole manager should see pending exit settlement in waiting approvals: {inbox}"
    );

    // 3. Approving without step-up returns 403 STEP_UP_REQUIRED and leaves balance intact.
    let (status, denied) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/advance-exit-settlements/{settlement_id}/decide"),
        Some(&solo_token),
        Some(serde_json::json!({
            "approve": true,
            "payment_reference": "REF-SM5-1",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::FORBIDDEN, "{denied}");
    assert_eq!(denied["error"]["code"], "STEP_UP_REQUIRED", "{denied}");

    // 4. After password step-up, the sole manager self-approves and records self_approved = true.
    let (status, step_up_body) = http_send(
        &app,
        "POST",
        "/api/v1/auth/step-up",
        Some(&solo_token),
        Some(serde_json::json!({ "password": password })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{step_up_body}");

    let (status, approved) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/advance-exit-settlements/{settlement_id}/decide"),
        Some(&solo_token),
        Some(serde_json::json!({
            "approve": true,
            "payment_reference": "REF-SM5-1",
            "note": "SM-5 step-up self-approval",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{approved}");
    assert_eq!(approved["status"], "APPROVED");
    assert_eq!(approved["self_approved"], true);

    let owner = db.owner.get().await.expect("owner connection");
    let remaining: Decimal = owner
        .query_one(
            "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = 'TENANT'",
            &[&unit],
        )
        .await
        .expect("tenant balance")
        .get(0);
    assert_eq!(remaining, Decimal::ZERO);
    let disbursements: i64 = owner
        .query_one(
            "SELECT COUNT(*) FROM advance_exit_disbursements WHERE settlement_id = $1",
            &[&settlement_id],
        )
        .await
        .expect("disbursement count")
        .get(0);
    assert_eq!(disbursements, 1);
    let violations: i64 = owner
        .query_one("SELECT COUNT(*) FROM v_integrity_violations", &[])
        .await
        .expect("integrity views")
        .get(0);
    assert_eq!(violations, 0);

    // 5. Adding a second active manager restores strict four-eyes even when solo manager is stepped up.
    db.seed_advance(unit, "TENANT", Decimal::new(10000, 2))
        .await;
    let second_person: i64 = owner
        .query_one(
            "INSERT INTO persons (site_id, full_name, email, person_type)
             VALUES ($1, 'Second Manager', 'second-exit@sitepulse.test', 'SITE_MANAGER')
             RETURNING id",
            &[&site_num],
        )
        .await
        .expect("second person")
        .get(0);
    owner
        .execute(
            "INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password, is_active)
             VALUES ($1, $2, 'second-exit@sitepulse.test', $3, 'SITE_MANAGER', FALSE, TRUE)",
            &[&site_num, &second_person, &password_hash],
        )
        .await
        .expect("second manager user");
    drop(owner);

    let (status, second_req) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/advance-exit-settlements"),
        Some(&solo_token),
        Some(serde_json::json!({
            "request_key": "sm5-exit-2",
            "kind": "PAYOUT",
            "source_debtor": "TENANT",
            "beneficiary_name": "Exit Settlement Test Tenant",
            "beneficiary_person_id": tenant_id.to_string(),
            "amount": "50.00",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::CREATED, "{second_req}");
    let second_id = second_req["id"].as_i64().expect("second settlement id");

    // #2002: the queue names the requester, not the `user:<id> <email>` actor.
    let (status, listed) = http_send(
        &app,
        "GET",
        "/api/v1/site-admin/advance-exit-settlements",
        Some(&solo_token),
        None,
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{listed}");
    let requester = listed
        .as_array()
        .and_then(|rows| {
            rows.iter()
                .find(|row| row["id"].as_i64() == Some(second_id))
        })
        .and_then(|row| row["requested_by"].as_str());
    assert_eq!(requester, Some("Solo Manager"));

    let (status, blocked_two_mgr) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/advance-exit-settlements/{second_id}/decide"),
        Some(&solo_token),
        Some(serde_json::json!({
            "approve": true,
            "payment_reference": "REF-SM5-2",
        })),
    )
    .await;
    assert_eq!(
        status,
        axum::http::StatusCode::FORBIDDEN,
        "{blocked_two_mgr}"
    );
    assert_ne!(
        blocked_two_mgr["error"]["code"], "STEP_UP_REQUIRED",
        "two-manager site must refuse self-approval outright: {blocked_two_mgr}"
    );

    let second_token = http_login(&app, "second-exit@sitepulse.test", &password).await;
    let (status, approved_by_second) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/advance-exit-settlements/{second_id}/decide"),
        Some(&second_token),
        Some(serde_json::json!({
            "approve": true,
            "payment_reference": "REF-SM5-2",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{approved_by_second}");
    assert_eq!(approved_by_second["status"], "APPROVED");
    assert_eq!(approved_by_second["self_approved"], false);

    // Even with two active managers, the requester can reject/withdraw their own
    // pending settlement without step-up, releasing the reservation.
    let (status, two_mgr_withdraw_req) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/advance-exit-settlements"),
        Some(&second_token),
        Some(serde_json::json!({
            "request_key": "sm5-exit-withdraw-2",
            "kind": "PAYOUT",
            "source_debtor": "TENANT",
            "beneficiary_name": "Exit Settlement Test Tenant",
            "beneficiary_person_id": tenant_id.to_string(),
            "amount": "50.00",
        })),
    )
    .await;
    assert_eq!(
        status,
        axum::http::StatusCode::CREATED,
        "{two_mgr_withdraw_req}"
    );
    let two_mgr_withdraw_id = two_mgr_withdraw_req["id"]
        .as_i64()
        .expect("two-manager withdraw settlement id");
    let (status, two_mgr_rejected_own) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/advance-exit-settlements/{two_mgr_withdraw_id}/decide"),
        Some(&second_token),
        Some(serde_json::json!({
            "approve": false,
            "note": "Requester withdrew on two-manager site",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{two_mgr_rejected_own}");
    assert_eq!(two_mgr_rejected_own["status"], "REJECTED");
    assert_eq!(two_mgr_rejected_own["self_approved"], false);

    // 6. Removing the second manager but adding an active accountant also enforces four-eyes.
    let owner = db.owner.get().await.expect("owner connection");
    owner
        .execute(
            "UPDATE users SET is_active = FALSE WHERE email = 'second-exit@sitepulse.test'",
            &[],
        )
        .await
        .expect("deactivate second manager");
    let acc_user: i64 = owner
        .query_one(
            "INSERT INTO users (site_id, email, password_hash, role, must_change_password, is_active)
             VALUES ($1, 'acc-exit@sitepulse.test', $2, 'ACCOUNTANT', FALSE, TRUE)
             RETURNING id",
            &[&site_num, &password_hash],
        )
        .await
        .expect("accountant user")
        .get(0);
    // trg_users_professional_role_row (V76) inserts the user_site_roles row for ACCOUNTANT.
    owner
        .execute(
            "INSERT INTO accountant_data_agreements (site_id, accountant_user_id, signed_on, reference, recorded_by)
             VALUES ($1, $2, CURRENT_DATE, 'DPA-EXIT-TEST', 'test')",
            &[&site_num, &acc_user],
        )
        .await
        .expect("accountant DPA");
    drop(owner);

    let (status, third_req) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/units/{unit}/advance-exit-settlements"),
        Some(&solo_token),
        Some(serde_json::json!({
            "request_key": "sm5-exit-3",
            "kind": "PAYOUT",
            "source_debtor": "TENANT",
            "beneficiary_name": "Exit Settlement Test Tenant",
            "beneficiary_person_id": tenant_id.to_string(),
            "amount": "25.00",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::CREATED, "{third_req}");
    let third_id = third_req["id"].as_i64().expect("third settlement id");

    let (status, blocked_by_acc) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/advance-exit-settlements/{third_id}/decide"),
        Some(&solo_token),
        Some(serde_json::json!({
            "approve": true,
            "payment_reference": "REF-SM5-3",
        })),
    )
    .await;
    assert_eq!(
        status,
        axum::http::StatusCode::FORBIDDEN,
        "{blocked_by_acc}"
    );
    assert_ne!(
        blocked_by_acc["error"]["code"], "STEP_UP_REQUIRED",
        "accountant presence must enforce four-eyes: {blocked_by_acc}"
    );

    let (status, solo_queue_with_acc) = http_send(
        &app,
        "GET",
        "/api/v1/site-admin/advance-exit-settlements",
        Some(&solo_token),
        None,
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{solo_queue_with_acc}");
    let solo_third = solo_queue_with_acc
        .as_array()
        .and_then(|rows| rows.iter().find(|row| row["id"].as_i64() == Some(third_id)))
        .expect("third settlement visible to manager");
    assert_eq!(solo_third["caller_can_approve"], false);

    let acc_token = http_login(&app, "acc-exit@sitepulse.test", &password).await;
    let (status, acc_inbox) = http_send(
        &app,
        "GET",
        "/api/v1/approvals/waiting",
        Some(&acc_token),
        None,
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{acc_inbox}");
    assert!(
        acc_inbox
            .as_array()
            .expect("acc inbox array")
            .iter()
            .any(|row| row["queue"] == "ADVANCE_EXIT_SETTLEMENTS" && row["count"] == 1),
        "accountant must see pending exit settlement in waiting approvals: {acc_inbox}"
    );

    let (status, acc_queue) = http_send(
        &app,
        "GET",
        "/api/v1/site-admin/advance-exit-settlements",
        Some(&acc_token),
        None,
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{acc_queue}");
    let acc_third = acc_queue
        .as_array()
        .and_then(|rows| rows.iter().find(|row| row["id"].as_i64() == Some(third_id)))
        .expect("third settlement visible to accountant");
    assert_eq!(acc_third["caller_can_approve"], true);

    let (status, approved_by_acc) = http_send(
        &app,
        "POST",
        &format!("/api/v1/site-admin/advance-exit-settlements/{third_id}/decide"),
        Some(&acc_token),
        Some(serde_json::json!({
            "approve": true,
            "payment_reference": "REF-ACC-1",
            "note": "Approved by accountant on one-manager site",
        })),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{approved_by_acc}");
    assert_eq!(approved_by_acc["status"], "APPROVED");
    assert_eq!(approved_by_acc["self_approved"], false);

    let owner = db.owner.get().await.expect("owner connection");
    let violations: i64 = owner
        .query_one("SELECT COUNT(*) FROM v_integrity_violations", &[])
        .await
        .expect("integrity views")
        .get(0);
    assert_eq!(violations, 0);
    drop(owner);

    db.drop_db().await;
}
