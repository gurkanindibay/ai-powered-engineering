//! Exercise reassignment through the service against a disposable PostgreSQL database.

use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
use chrono::{DateTime, Datelike, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::{
    authorization::AuthzContext,
    models::{
        CloseCheckStatus, CloseFiscalYearRequest, DebtorType, DecidePaymentReassignmentRequest,
        FiscalYearSnapshot, FiscalYearSnapshotStatus, InterLedgerTransferRequest, PaymentChannel,
        PaymentDesignation, Permission, RecordManualPaymentRequest,
        RequestPaymentReassignmentRequest, Role, REQUEST_APPROVED, REQUEST_PENDING,
    },
    services::{
        billing_period_service::BillingPeriodService, finance_common::Caller,
        fiscal_year_close_service::FiscalYearCloseService,
        fiscal_year_pack_service::capture_year_snapshot, PaymentTrackingService,
    },
    state::AppState,
};
use sitepulse_domain::domain::clock::Clock;
use tower::ServiceExt;

#[derive(Debug)]
struct FixedClock;

fn fixture_time() -> DateTime<Utc> {
    Utc.with_ymd_and_hms(2098, 6, 15, 12, 0, 0)
        .single()
        .expect("fixed fixture timestamp")
}

impl Clock for FixedClock {
    fn now(&self) -> DateTime<Utc> {
        fixture_time()
    }
}

fn test_state(pool: &deadpool_postgres::Pool) -> AppState {
    AppState::with_pool(Some(pool.clone())).with_clock(std::sync::Arc::new(FixedClock))
}

fn manager(site: i64, user: &str) -> AuthzContext {
    let token =
        sitepulse_backend::auth::issue_token(user, "", Role::SiteManager, &site.to_string(), None)
            .expect("manager token");
    let mut claims = sitepulse_backend::auth::verify_token(&token).expect("manager claims");
    claims.role = Role::SiteManager;
    claims.site_id = site.to_string();
    AuthzContext {
        claims,
        permissions: Permission::permissions_for_role(Role::SiteManager),
        request_id: "reassignment-service-test".into(),
        stepped_up: false,
    }
}

async fn get_queue(
    app: &Router,
    token: Option<&str>,
    site: i64,
) -> (StatusCode, serde_json::Value) {
    let mut request =
        Request::builder().uri(format!("/api/v1/payments/reassignments?site_id={site}"));
    if let Some(token) = token {
        request = request.header("authorization", format!("Bearer {token}"));
    }
    let response = app
        .clone()
        .oneshot(request.body(Body::empty()).expect("request"))
        .await
        .expect("response");
    let status = response.status();
    let body = to_bytes(response.into_body(), 1 << 20)
        .await
        .expect("response body");
    (status, serde_json::from_slice(&body).unwrap_or_default())
}

async fn ledger_footprint(owner: &deadpool_postgres::Pool) -> (i64, i64, Decimal, Decimal) {
    let row = owner
        .get()
        .await
        .expect("fixture connection")
        .query_one(
            "SELECT (SELECT count(*) FROM payment_receipts),
                (SELECT count(*) FROM payment_entries),
                (SELECT COALESCE(sum(balance), 0) FROM advance_balances),
                (SELECT COALESCE(sum(paid_principal + paid_penalty), 0) FROM dues_liabilities)",
            &[],
        )
        .await
        .expect("ledger footprint");
    (row.get(0), row.get(1), row.get(2), row.get(3))
}

#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn approval_rolls_back_all_ledger_writes_and_serializes_competing_decisions() {
    let db = crate::test_db::create("reassignment_service").await;
    let owner = db.owner.get().await.expect("fixture connection");
    let units = owner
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
        .expect("second unit in site")
        .get("id");
    let other_site: i64 = owner.query_one(
        "INSERT INTO sites (name, slug) VALUES ('Other site', 'reassignment-service-other') RETURNING id",
        &[],
    ).await.expect("other site").get(0);
    let requester_id: i64 = owner.query_one(
        "SELECT id FROM users WHERE site_id = $1 AND role = 'SITE_MANAGER' AND is_active ORDER BY id LIMIT 1",
        &[&site],
    ).await.expect("requesting manager").get(0);
    let approver_id: i64 = owner
        .query_one(
            "INSERT INTO users (site_id, email, role, is_active)
         VALUES ($1, 'reassignment-approver@example.test', 'SITE_MANAGER', true) RETURNING id",
            &[&site],
        )
        .await
        .expect("second manager")
        .get(0);
    let due_date = fixture_time().date_naive();
    let source_due: i64 = owner.query_one(
        "INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, principal_amount, due_date)
         VALUES ($1, 'Reassignment source', 'OWNER', 'OPERATIONAL_DUES', 100.00, $2) RETURNING id",
        &[&source, &due_date],
    ).await.expect("source liability").get(0);
    let target_due: i64 = owner.query_one(
        "INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, principal_amount, due_date)
         VALUES ($1, 'Reassignment target', 'OWNER', 'OPERATIONAL_DUES', 100.00, $2) RETURNING id",
        &[&target, &due_date],
    ).await.expect("target liability").get(0);
    drop(owner);

    let state = test_state(&db.pool);
    state.reload_from_db().await.expect("load fixture");
    let service = PaymentTrackingService::new(state.clone());
    let requester = manager(site, &requester_id.to_string());
    let approver = manager(site, &approver_id.to_string());
    let receipt = service
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(site.to_string()),
            unit_id: source.to_string(),
            amount: Decimal::new(10000, 2),
            payer_name: "Test payer".into(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::Cash,
            designation: Some(PaymentDesignation {
                due_ids: vec![source_due.to_string()],
                ..Default::default()
            }),
            ..Default::default()
        })
        .await
        .expect("record source payment");
    let request = RequestPaymentReassignmentRequest {
        site_id: Some(site.to_string()),
        receipt: receipt.receipt_number.clone(),
        target_unit_id: target.to_string(),
        target_payer_role: DebtorType::Owner,
        target_payer_name: Some("Target payer".into()),
        reason: "Wrong flat".into(),
        target_due_ids: vec![target_due.to_string()],
    };
    assert!(matches!(
        service
            .request_payment_reassignment(request.clone(), &manager(other_site, "other"))
            .await,
        Err(sitepulse_backend::services::PaymentError::Forbidden(_))
    ));
    let footprint = ledger_footprint(&db.owner).await;
    let preview = service
        .preview_payment_reassignment(request.clone(), &requester)
        .await
        .expect("preview reassignment");
    assert!(preview.may_change);
    assert_eq!(
        preview
            .allocation
            .items
            .iter()
            .find(|item| item.due_id == target_due.to_string())
            .expect("target preview")
            .applied_principal,
        Decimal::new(10000, 2)
    );
    assert_eq!(ledger_footprint(&db.owner).await, footprint);
    assert!(service
        .list_payment_reassignments(&site.to_string())
        .await
        .expect("queue")
        .is_empty());
    assert!(matches!(
        service
            .preview_payment_reassignment(request.clone(), &manager(other_site, "other"))
            .await,
        Err(sitepulse_backend::services::PaymentError::Forbidden(_))
    ));
    let pending = service
        .request_payment_reassignment(request.clone(), &requester)
        .await
        .expect("create reassignment");
    assert!(matches!(
        service
            .request_payment_reassignment(request, &requester)
            .await,
        Err(sitepulse_backend::services::PaymentError::Conflict(_))
    ));

    // The fiscal record is loaded before either approver updates the database.
    let year = fixture_time().year();
    let owner = db.owner.get().await.expect("fixture connection");
    owner
        .execute("DELETE FROM fiscal_years WHERE site_id = $1", &[&site])
        .await
        .expect("remove seeded fiscal years");
    owner.execute(
        "INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
         VALUES ($1, $2, 1, $3::text::date, $4::text::date, 'CLOSING')",
        &[&site, &year, &format!("{year}-01-01"), &format!("{year}-12-31")],
    ).await.expect("fiscal year awaiting close");
    drop(owner);

    // Reload into a fresh application state to prove the request is durable.
    let restarted = test_state(&db.pool);
    restarted.reload_from_db().await.expect("reload");
    let service = PaymentTrackingService::new(restarted.clone());
    let listed = service
        .list_payment_reassignments(&site.to_string())
        .await
        .expect("list");
    assert_eq!(listed.len(), 1);
    assert_eq!(listed[0].id, pending.id);
    assert!(service
        .list_payment_reassignments(&other_site.to_string())
        .await
        .expect("other site")
        .is_empty());
    // The HTTP endpoint requires ledger access and rejects another site's query.
    let users = db.owner.get().await.expect("fixture connection").query(
        "SELECT DISTINCT ON (role) id FROM users WHERE site_id = $1 AND role IN ('SITE_MANAGER', 'HOME_OWNER') AND is_active ORDER BY role, id",
        &[&site],
    ).await.expect("fixture users");
    let mut manager_token = None;
    let mut owner_token = None;
    for row in users {
        let id: i64 = row.get(0);
        let user = sitepulse_backend::security::user(&restarted, &id.to_string())
            .await
            .expect("user");
        let credentials = sitepulse_backend::security::create(&restarted, &user, None)
            .await
            .expect("session");
        match user.role {
            Role::SiteManager => manager_token = Some(credentials.access_token),
            Role::HomeOwner => owner_token = Some(credentials.access_token),
            _ => (),
        }
    }
    let app = sitepulse_backend::app::build_router(restarted.clone());
    assert_eq!(
        get_queue(&app, None, other_site).await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        get_queue(
            &app,
            Some(owner_token.as_deref().expect("owner")),
            other_site
        )
        .await
        .0,
        StatusCode::FORBIDDEN
    );
    assert_eq!(
        get_queue(
            &app,
            Some(manager_token.as_deref().expect("manager")),
            other_site
        )
        .await
        .0,
        StatusCode::NOT_FOUND
    );
    let (status, queue) =
        get_queue(&app, Some(manager_token.as_deref().expect("manager")), site).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(queue.as_array().expect("queue").len(), 1);
    assert_eq!(queue[0]["id"], pending.id);
    drop(app);

    let decision = DecidePaymentReassignmentRequest {
        approve: true,
        ..Default::default()
    };
    assert!(matches!(
        service
            .decide_payment_reassignment(
                &site.to_string(),
                &pending.id,
                decision.clone(),
                &manager(other_site, "other")
            )
            .await,
        Err(sitepulse_backend::services::PaymentError::Forbidden(_))
    ));
    assert!(matches!(
        service
            .decide_payment_reassignment(
                &site.to_string(),
                &pending.id,
                decision.clone(),
                &requester
            )
            .await,
        Err(sitepulse_backend::services::PaymentError::Conflict(_))
    ));

    // Fail at the final decision update, after both ledger receipts have been inserted.
    // PostgreSQL sequences are not rolled back, so this proves the injected failure ran.
    let owner = db.owner.get().await.expect("fixture connection");
    owner.batch_execute(
        "CREATE SEQUENCE reassignment_failure_reached;
         CREATE FUNCTION fail_reassignment_approval() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER AS $$
         BEGIN
           IF NEW.status = 'APPROVED'
              AND EXISTS (SELECT 1 FROM payment_receipts WHERE site_id = NEW.site_id AND receipt_number = NEW.reversal_receipt_number)
              AND EXISTS (SELECT 1 FROM payment_receipts WHERE site_id = NEW.site_id AND receipt_number = NEW.replacement_receipt_number) THEN
             PERFORM nextval('reassignment_failure_reached');
             RAISE EXCEPTION 'injected failure after ledger writes';
           END IF;
           RETURN NEW;
         END $$;
         CREATE TRIGGER fail_reassignment_approval BEFORE UPDATE ON payment_reassignments
         FOR EACH ROW EXECUTE FUNCTION fail_reassignment_approval();",
    ).await.expect("install failure injection");
    let before = ledger_footprint(&db.owner).await;
    assert!(matches!(
        service.decide_payment_reassignment(&site.to_string(), &pending.id, decision.clone(), &approver).await,
        Err(sitepulse_backend::services::PaymentError::Unavailable(ref message))
            if message.contains("injected failure after ledger writes")
    ));
    let reached: bool = owner
        .query_one("SELECT is_called FROM reassignment_failure_reached", &[])
        .await
        .expect("failure marker")
        .get(0);
    assert!(reached, "failure must occur after both ledger writes");
    assert_eq!(ledger_footprint(&db.owner).await, before);
    assert_eq!(
        service
            .list_payment_reassignments(&site.to_string())
            .await
            .expect("list")[0]
            .status,
        REQUEST_PENDING
    );
    owner.batch_execute("DROP TRIGGER fail_reassignment_approval ON payment_reassignments; DROP FUNCTION fail_reassignment_approval(); DROP SEQUENCE reassignment_failure_reached;").await.expect("remove failure injection");
    drop(owner);

    // Independent service instances contend for the same request row.
    let second_state = test_state(&db.pool);
    second_state
        .reload_from_db()
        .await
        .expect("second process reload");
    let second = PaymentTrackingService::new(second_state.clone());
    let second_approver = manager(site, "manager-three");
    let site_id = site.to_string();
    let caller = Caller {
        site_id: site_id.clone(),
        user_id: "101".into(),
        email: "manager-close@begonya.com".into(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let observer = test_state(&db.pool);
    observer
        .reload_from_db()
        .await
        .expect("load observer before approval");
    let before_preview = FiscalYearCloseService::new(&observer)
        .preview(&caller, year)
        .await
        .expect("preview before approval");
    let (first_result, second_result) = tokio::join!(
        service.decide_payment_reassignment(&site_id, &pending.id, decision.clone(), &approver),
        second.decide_payment_reassignment(&site_id, &pending.id, decision, &second_approver),
    );
    assert_ne!(
        first_result.is_ok(),
        second_result.is_ok(),
        "exactly one approval succeeds"
    );
    let saved = service
        .list_payment_reassignments(&site_id)
        .await
        .expect("final list");
    assert_eq!(saved[0].status, REQUEST_APPROVED);
    assert!(saved[0].reversal_receipt_number.is_some());
    assert!(saved[0].replacement_receipt_number.is_some());
    let after = db.owner.get().await.expect("fixture connection").query_one(
        "SELECT (SELECT count(*) FROM payment_receipts), (SELECT count(*) FROM payment_entries)", &[],
    ).await.expect("final footprint");
    assert_eq!(
        (after.get::<_, i64>(0), after.get::<_, i64>(1)),
        (before.0 + 2, before.1 + 2)
    );

    // The restarted state predates the winning approval in the other process.
    let assert_event = |snapshot: &FiscalYearSnapshot| {
        let event = snapshot
            .adjustments_and_reopens
            .iter()
            .find(|event| {
                event.event_kind == "PAYMENT_REASSIGNMENT" && event.reference_id == pending.id
            })
            .expect("approved reassignment in fiscal-year governance events");
        assert_eq!(event.amount, Some(saved[0].amount));
        assert_eq!(
            event.unit_id.as_deref(),
            Some(saved[0].target_unit_id.as_str())
        );
    };
    let preview = FiscalYearCloseService::new(&observer)
        .preview(&caller, year)
        .await
        .expect("preview from stale state");
    assert_event(&preview);
    let paid = |snapshot: &FiscalYearSnapshot, unit: i64| {
        snapshot
            .units
            .iter()
            .find(|row| row.unit_id == unit.to_string())
            .expect("unit balance")
            .paid
    };
    assert_eq!(
        paid(&preview, source),
        paid(&before_preview, source) - Decimal::new(10000, 2)
    );
    assert_eq!(
        paid(&preview, target),
        paid(&before_preview, target) + Decimal::new(10000, 2)
    );
    let captured = capture_year_snapshot(
        &observer,
        &site_id,
        year,
        "manager",
        fixture_time(),
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .expect("capture from stale state");
    assert_event(&captured);
    assert_eq!(paid(&captured, source), paid(&preview, source));
    assert_eq!(paid(&captured, target), paid(&preview, target));

    // Prepare the remaining close checks after approval. Close must archive the event.
    let owner = db.owner.get().await.expect("fixture connection");
    owner
        .execute(
            "UPDATE site_bank_accounts SET is_active = FALSE WHERE site_id = $1",
            &[&site],
        )
        .await
        .expect("disable bank accounts");
    for month in 1..=12 {
        let key = format!("{year}-{month:02}");
        owner
            .execute(
                "UPDATE dues_periods SET status = 'CLOSED', review_status = 'REVIEWED'
             WHERE site_id = $1 AND period_key = $2",
                &[&site, &key],
            )
            .await
            .expect("close existing month");
        owner.execute(
            "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status, review_status)
             SELECT $1, $2::text, $2::text, $3::text::date, 'CLOSED', 'REVIEWED'
             WHERE NOT EXISTS (SELECT 1 FROM dues_periods WHERE site_id = $1 AND period_key = $2)",
            &[&site, &key, &format!("{key}-15")],
        ).await.expect("insert closed month");
    }
    drop(owner);
    let checks_state = test_state(&db.pool);
    checks_state
        .reload_from_db()
        .await
        .expect("load close checks");
    let evaluation = BillingPeriodService::new(&checks_state)
        .evaluate_year_close(&site_id, year)
        .await
        .expect("close checks");
    let close_request = CloseFiscalYearRequest {
        accepted_warnings: evaluation
            .checks
            .iter()
            .filter(|check| check.status == CloseCheckStatus::Warning)
            .map(|check| sitepulse_backend::models::AcceptedYearWarning {
                check_id: check.check_id.clone(),
                reason: "Reviewed".into(),
            })
            .collect(),
    };
    let closed = FiscalYearCloseService::new(&observer)
        .close(&caller, year, &close_request, "reassignment-year-close")
        .await
        .expect("close year");
    assert_event(&closed);
    assert_eq!(paid(&closed, source), paid(&preview, source));
    assert_eq!(paid(&closed, target), paid(&preview, target));
    observer.reload_from_db().await.expect("reload closed year");
    let archived = FiscalYearCloseService::new(&observer)
        .detail(&site_id, year)
        .await
        .expect("closed year detail")
        .snapshot
        .expect("archived snapshot");
    assert_event(&archived);
    assert_eq!(paid(&archived, source), paid(&closed, source));
    assert_eq!(paid(&archived, target), paid(&closed, target));
    drop(second);
    drop(service);
    drop(observer);
    drop(second_state);
    drop(restarted);
    drop(state);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn opposite_direction_approvals_complete_across_processes() {
    let db = crate::test_db::create("reassignment_opposite").await;
    let owner = db.owner.get().await.expect("fixture connection");
    let units = owner
        .query(
            "SELECT id, site_id FROM units WHERE site_id IS NOT NULL ORDER BY site_id, id",
            &[],
        )
        .await
        .expect("units");
    let site: i64 = units[0].get("site_id");
    let first: i64 = units[0].get("id");
    let second: i64 = units
        .iter()
        .find(|row| row.get::<_, i64>("site_id") == site && row.get::<_, i64>("id") != first)
        .expect("second unit")
        .get("id");
    drop(owner);
    let state = test_state(&db.pool);
    state.reload_from_db().await.expect("load");
    let service = PaymentTrackingService::new(state.clone());
    let requester = manager(site, "manager-one");
    let approver = manager(site, "manager-two");
    let mut requests = Vec::new();
    for (source, target) in [(first, second), (second, first)] {
        let receipt = service
            .record_and_allocate_payment(RecordManualPaymentRequest {
                site_id: Some(site.to_string()),
                unit_id: source.to_string(),
                amount: Decimal::new(10000, 2),
                payer_name: "Test payer".into(),
                payer_role: DebtorType::Owner,
                payment_channel: PaymentChannel::Cash,
                ..Default::default()
            })
            .await
            .expect("record payment");
        requests.push(
            service
                .request_payment_reassignment(
                    RequestPaymentReassignmentRequest {
                        site_id: Some(site.to_string()),
                        receipt: receipt.receipt_number,
                        target_unit_id: target.to_string(),
                        target_payer_role: DebtorType::Owner,
                        target_payer_name: Some("Target payer".into()),
                        reason: "Wrong unit".into(),
                        ..Default::default()
                    },
                    &requester,
                )
                .await
                .expect("request"),
        );
    }
    let other = test_state(&db.pool);
    other.reload_from_db().await.expect("load second process");
    let second_service = PaymentTrackingService::new(other.clone());
    let site_id = site.to_string();
    let decision = DecidePaymentReassignmentRequest {
        approve: true,
        ..Default::default()
    };
    // Delay reversal inserts while the site counter is locked to expose lock-order regressions.
    db.owner.get().await.expect("fixture connection").batch_execute(
        "CREATE FUNCTION delay_reassignment_reversal() RETURNS trigger LANGUAGE plpgsql AS $$
           BEGIN IF NEW.receipt_type = 'REVERSAL' THEN PERFORM pg_sleep(0.25); END IF; RETURN NEW; END $$;
         CREATE TRIGGER delay_reassignment_reversal BEFORE INSERT ON payment_receipts
         FOR EACH ROW EXECUTE FUNCTION delay_reassignment_reversal();"
    ).await.expect("delay reversal");
    let results = tokio::time::timeout(std::time::Duration::from_secs(15), async {
        tokio::join!(
            service.decide_payment_reassignment(
                &site_id,
                &requests[0].id,
                decision.clone(),
                &approver
            ),
            second_service.decide_payment_reassignment(
                &site_id,
                &requests[1].id,
                decision,
                &approver
            )
        )
    })
    .await
    .expect("approvals finish");
    assert_eq!(results.0.expect("first approval").status, REQUEST_APPROVED);
    assert_eq!(results.1.expect("second approval").status, REQUEST_APPROVED);
    drop((service, second_service, state, other));
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn interledger_receipts_cannot_be_reassigned_as_cash() {
    let db = crate::test_db::create("reassignment_virman").await;
    let owner = db.owner.get().await.expect("fixture connection");
    let units = owner
        .query(
            "SELECT id, site_id FROM units WHERE site_id IS NOT NULL ORDER BY site_id, id",
            &[],
        )
        .await
        .expect("units");
    let site: i64 = units[0].get("site_id");
    let source: i64 = units[0].get("id");
    let target: i64 = units
        .iter()
        .find(|row| row.get::<_, i64>("site_id") == site && row.get::<_, i64>("id") != source)
        .expect("target unit")
        .get("id");
    drop(owner);
    let state = test_state(&db.pool);
    state.reload_from_db().await.expect("load");
    let service = PaymentTrackingService::new(state.clone());
    service
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(site.to_string()),
            unit_id: source.to_string(),
            amount: Decimal::new(100000000, 2),
            payer_name: "Test payer".into(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::Cash,
            ..Default::default()
        })
        .await
        .expect("fund advance");
    let date = fixture_time().date_naive();
    db.owner.get().await.expect("fixture connection").execute(
        "INSERT INTO dues_liabilities (unit_id, period, debtor_type, expense_type, principal_amount, due_date)
         VALUES ($1, 'Reassignment virman', 'OWNER', 'OPERATIONAL_DUES', 1.00, $2)",
        &[&source, &date]
    ).await.expect("liability");
    state.reload_from_db().await.expect("load liability");
    let transfer = service
        .inter_ledger_transfer(InterLedgerTransferRequest {
            site_id: Some(site.to_string()),
            unit_id: source.to_string(),
            amount: Decimal::new(100, 2),
            ..Default::default()
        })
        .await
        .expect("transfer advance");
    let before = ledger_footprint(&db.owner).await;
    let result = service
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(site.to_string()),
                receipt: transfer.receipt_number,
                target_unit_id: target.to_string(),
                target_payer_role: DebtorType::Owner,
                reason: "Wrong unit".into(),
                ..Default::default()
            },
            &manager(site, "manager-one"),
        )
        .await;
    assert!(
        matches!(result, Err(sitepulse_backend::services::PaymentError::Conflict(ref message))
        if message.contains("Avans mahsup makbuzları")),
        "virman must be refused with a specific conflict"
    );
    assert_eq!(ledger_footprint(&db.owner).await, before);
    assert!(service
        .list_payment_reassignments(&site.to_string())
        .await
        .expect("list")
        .is_empty());
    drop((service, state));
    db.drop_db().await;
}

// covers: SC-09-09-07
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn accountant_approves_manager_request_through_authenticated_router() {
    let db = crate::test_db::create("reassignment_accountant").await;
    let owner = db.owner.get().await.expect("fixture connection");
    let units = owner
        .query(
            "SELECT id, site_id FROM units WHERE site_id IS NOT NULL ORDER BY site_id, id",
            &[],
        )
        .await
        .expect("units");
    let source: i64 = units[0].get("id");
    let site: i64 = units[0].get("site_id");
    let target: i64 = units
        .iter()
        .find(|row| row.get::<_, i64>("site_id") == site && row.get::<_, i64>("id") != source)
        .expect("target")
        .get("id");
    let manager_id: i64 = owner.query_one("SELECT id FROM users WHERE site_id=$1 AND role='SITE_MANAGER' AND is_active ORDER BY id LIMIT 1", &[&site]).await.expect("manager").get(0);
    let accountant_id: i64 = owner.query_one("INSERT INTO users (site_id, email, role, is_active) VALUES ($1, 'reassignment-accountant@example.test', 'ACCOUNTANT', true) RETURNING id", &[&site]).await.expect("accountant").get(0);
    owner.execute("INSERT INTO user_site_roles (user_id, site_id, role) VALUES ($1, $2, 'ACCOUNTANT') ON CONFLICT DO NOTHING", &[&accountant_id, &site]).await.expect("assign accountant");
    owner.execute("INSERT INTO accountant_data_agreements (site_id, accountant_user_id, signed_on, reference, recorded_by) VALUES ($1, $2, CURRENT_DATE, 'agreement', 'manager')", &[&site, &accountant_id]).await.expect("agreement");
    drop(owner);
    let state = test_state(&db.pool);
    state.reload_from_db().await.expect("load state");
    let service = PaymentTrackingService::new(state.clone());
    let receipt = service
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(site.to_string()),
            unit_id: source.to_string(),
            amount: Decimal::new(10000, 2),
            payer_name: "Payer".into(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::Cash,
            ..Default::default()
        })
        .await
        .expect("source payment");
    let request = service
        .request_payment_reassignment(
            RequestPaymentReassignmentRequest {
                site_id: Some(site.to_string()),
                receipt: receipt.receipt_number,
                target_unit_id: target.to_string(),
                target_payer_role: DebtorType::Owner,
                target_payer_name: Some("Target".into()),
                reason: "Wrong flat".into(),
                target_due_ids: vec![],
            },
            &manager(site, &manager_id.to_string()),
        )
        .await
        .expect("request");
    let manager_user = sitepulse_backend::security::user(&state, &manager_id.to_string())
        .await
        .expect("manager user");
    let accountant_user = sitepulse_backend::security::user(&state, &accountant_id.to_string())
        .await
        .expect("accountant user");
    let manager_session = sitepulse_backend::security::create(&state, &manager_user, None)
        .await
        .expect("manager session");
    let accountant_session = sitepulse_backend::security::create(&state, &accountant_user, None)
        .await
        .expect("accountant session");
    let app = sitepulse_backend::app::build_router(state.clone());
    let (manager_status, manager_queue) =
        get_queue(&app, Some(&manager_session.access_token), site).await;
    assert_eq!(manager_status, StatusCode::OK);
    assert_eq!(manager_queue[0]["caller_can_approve"], false);
    let (accountant_status, accountant_queue) =
        get_queue(&app, Some(&accountant_session.access_token), site).await;
    assert_eq!(accountant_status, StatusCode::OK);
    assert_eq!(accountant_queue[0]["caller_can_approve"], true);
    let decide = || {
        Request::builder()
            .method("POST")
            .uri(format!(
                "/api/v1/payments/reassignments/{}/decide",
                request.id
            ))
            .header("content-type", "application/json")
            .header(
                "authorization",
                format!("Bearer {}", accountant_session.access_token),
            )
            .body(Body::from(format!(
                r#"{{"site_id":"{site}","approve":true}}"#
            )))
            .expect("request")
    };
    let denied = app.clone().oneshot(decide()).await.expect("response");
    assert_eq!(denied.status(), StatusCode::FORBIDDEN);
    let claims =
        sitepulse_backend::auth::verify_token(&accountant_session.access_token).expect("claims");
    db.owner
        .get()
        .await
        .expect("db")
        .execute(
            "UPDATE auth_sessions SET stepped_up_at=now() WHERE id=$1",
            &[&claims.sid],
        )
        .await
        .expect("step up");
    let direct_reversal = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/payments/reverse")
                .header("content-type", "application/json")
                .header(
                    "authorization",
                    format!("Bearer {}", accountant_session.access_token),
                )
                .body(Body::from("{}"))
                .expect("reversal request"),
        )
        .await
        .expect("response");
    assert_eq!(direct_reversal.status(), StatusCode::FORBIDDEN);
    let accepted = app.oneshot(decide()).await.expect("response");
    let status = accepted.status();
    let body = to_bytes(accepted.into_body(), 1 << 20).await.expect("body");
    assert_eq!(status, StatusCode::OK, "{}", String::from_utf8_lossy(&body));
    let final_row = db
        .owner
        .get()
        .await
        .expect("db")
        .query_one(
            "SELECT status, replacement_receipt_number FROM payment_reassignments WHERE id=$1",
            &[&request
                .id
                .strip_prefix("PRG-")
                .expect("prefix")
                .parse::<i64>()
                .expect("id")],
        )
        .await
        .expect("request row");
    assert_eq!(final_row.get::<_, String>(0), REQUEST_APPROVED);
    let replacement: String = final_row.get(1);
    let receipt_unit: i64 = db
        .owner
        .get()
        .await
        .expect("db")
        .query_one(
            "SELECT unit_id FROM payment_receipts WHERE receipt_number=$1",
            &[&replacement],
        )
        .await
        .expect("replacement")
        .get(0);
    assert_eq!(receipt_unit, target);
    db.drop_db().await;
}
