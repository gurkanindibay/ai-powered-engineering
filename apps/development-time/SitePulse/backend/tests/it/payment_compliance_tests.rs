//! SPEC-005 acceptance tests: single ingestion path, KMK 20 penalty base,
//! TBK 101 payer designation, match-all without duplicates, debt aging.
//! In-memory mode; the PostgreSQL side is covered by the schema-integrity gate
//! and the API system check.

use std::sync::OnceLock;

use chrono::{Days, NaiveDate, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::*;
use sitepulse_backend::state::AppState;

fn webhook_secret() -> &'static str {
    static SECRET: OnceLock<String> = OnceLock::new();
    SECRET.get_or_init(|| format!("spec-005-test-webhook-{}", uuid::Uuid::new_v4()))
}
const UNIT: &str = "d-14";
const VIRTUAL_IBAN: &str = "TR410020504213991067000014";

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

fn liability(
    id: &str,
    period: &str,
    principal: &str,
    due_date: NaiveDate,
    debtor: &str,
    expense: &str,
) -> DuesLiability {
    DuesLiability {
        id: id.to_string(),
        unit_id: UNIT.to_string(),
        period: period.to_string(),
        principal_amount: d(principal),
        delay_penalty: Decimal::ZERO,
        total_amount: d(principal),
        due_date,
        status: DebtStatus::Pending,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type: DebtorType::from_str_loose(debtor),
        expense_type: ExpenseType::from_str_loose(expense),
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    }
}

/// The fixture site (unit d-14 in site-1) owing exactly `dues`: no seeded
/// liabilities, advances, receipts or ledger rows.
async fn state_with(dues: Vec<DuesLiability>) -> AppState {
    let mut state = AppState::new_with_test_fixtures();
    state.settings.bank_webhook_secret = Some(webhook_secret().to_string());
    {
        let mut inner = state.inner.write().await;
        inner.dues = dues;
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner.homeowner_payments.clear();
        inner.reconciliation_queue.clear();
    }
    state
}

/// Today in the site's time zone, the date every service works with.
fn today() -> NaiveDate {
    crate::support::site_today()
}

async fn webhook(
    state: &AppState,
    txn: &str,
    amount: &str,
    description: &str,
) -> BankIncomingWebhookResponse {
    let req = BankIncomingWebhookRequest {
        transaction_id: txn.to_string(),
        virtual_iban: VIRTUAL_IBAN.to_string(),
        amount: d(amount),
        currency: Some("TRY".to_string()),
        sender_name: Some("Zeynep Kaya".to_string()),
        sender_iban: None,
        description: Some(description.to_string()),
        value_date: None,
        signature: None,
    };
    let body = serde_json::to_vec(&req).unwrap();
    let mut headers = axum::http::HeaderMap::new();
    headers.insert(
        sitepulse_backend::handlers::BANK_WEBHOOK_SIGNATURE_HEADER,
        sitepulse_backend::auth::sign_webhook_body(webhook_secret(), &body)
            .parse()
            .unwrap(),
    );
    let (status, axum::Json(res)) = sitepulse_backend::handlers::handle_bank_incoming_webhook(
        axum::extract::State(state.clone()),
        headers,
        axum::body::Bytes::from(body),
    )
    .await
    .unwrap();
    assert_eq!(status, axum::http::StatusCode::OK);
    res
}

// covers: SC-09-06-04
#[tokio::test]
async fn when_tenant_webhook_mentions_capital_then_it_waits_for_manager_review() {
    let state = state_with(Vec::new()).await;
    {
        let mut inner = state.inner.write().await;
        let mut tenant = inner
            .users
            .iter()
            .find(|user| user.id == "usr-home-owner-1")
            .unwrap()
            .clone();
        tenant.id = "usr-review-tenant".to_string();
        tenant.full_name = "Canan Kaya".to_string();
        inner.users.push(tenant);
        inner
            .units
            .iter_mut()
            .find(|unit| unit.id == UNIT)
            .unwrap()
            .tenant_user_id = Some("usr-review-tenant".to_string());
    }
    let req = BankIncomingWebhookRequest {
        transaction_id: "CAPITAL-REVIEW-001".to_string(),
        virtual_iban: VIRTUAL_IBAN.to_string(),
        amount: d("300.00"),
        currency: Some("TRY".to_string()),
        sender_name: Some("Canan Kaya".to_string()),
        sender_iban: None,
        description: Some("A Blok D:14 Asansör Demirbaş".to_string()),
        value_date: None,
        signature: None,
    };
    let body = serde_json::to_vec(&req).unwrap();
    let mut headers = axum::http::HeaderMap::new();
    headers.insert(
        sitepulse_backend::handlers::BANK_WEBHOOK_SIGNATURE_HEADER,
        sitepulse_backend::auth::sign_webhook_body(webhook_secret(), &body)
            .parse()
            .unwrap(),
    );
    let (status, axum::Json(response)) = sitepulse_backend::handlers::handle_bank_incoming_webhook(
        axum::extract::State(state.clone()),
        headers,
        axum::body::Bytes::from(body),
    )
    .await
    .unwrap();

    assert_eq!(status, axum::http::StatusCode::ACCEPTED);
    assert_eq!(response.status, "PENDING_REVIEW");
    let inner = state.inner.read().await;
    assert!(inner.payment_receipts.is_empty());
    assert_eq!(inner.reconciliation_queue.len(), 1);
    assert_eq!(
        inner.reconciliation_queue[0].status,
        ReconciliationStatus::PendingApproval
    );
}

fn manual(amount: &str) -> RecordManualPaymentRequest {
    RecordManualPaymentRequest {
        site_id: Some("site-1".to_string()),
        unit_id: UNIT.to_string(),
        amount: d(amount),
        payer_name: "Zeynep Kaya".to_string(),
        payer_role: DebtorType::Tenant,
        payment_channel: PaymentChannel::ManualCash,
        ..Default::default()
    }
}

/// R3 + TBK 100: an overdue due collects its penalty (accrued on the unpaid
/// principal up to the payment date) before principal, on every channel.
#[tokio::test]
async fn when_overdue_due_is_paid_by_webhook_then_penalty_is_collected_first_with_a_tah_receipt() {
    let due_date = today() - Days::new(30);
    let state = state_with(vec![liability(
        "op-1",
        "Eylül 2026",
        "1400.00",
        due_date,
        "TENANT",
        "OPERATIONAL_DUES",
    )])
    .await;
    let expected_penalty = d("70.00"); // 1,400 × 5% × 30 / 30

    let res = webhook(&state, "TXN-SPEC5-PENALTY", "1400.00", "Eylül 2026 aidatı").await;
    assert!(res.receipt_id.starts_with("TAH-"), "{}", res.receipt_id);
    assert_eq!(res.cleared_amount, d("1400.00"));
    assert_eq!(
        res.remaining_debt, expected_penalty,
        "the principal left unpaid equals the penalty collected first"
    );

    let inner = state.inner.read().await;
    let receipt = inner
        .payment_receipts
        .iter()
        .find(|r| r.receipt_number == res.receipt_id)
        .unwrap();
    assert_eq!(receipt.allocated_penalty, expected_penalty);
    assert_eq!(receipt.allocated_principal, d("1330.00"));
    assert_eq!(receipt.payment_channel, PaymentChannel::VirtualIban);
    let due = inner.dues.iter().find(|x| x.id == "op-1").unwrap();
    assert_eq!(due.penalty_accrued_through, Some(today()));
    assert_ne!(due.status, DebtStatus::Paid);
}

/// R1: a re-delivered bank transaction never produces a second receipt.
#[tokio::test]
async fn when_bank_webhook_is_redelivered_then_only_one_receipt_exists() {
    let state = state_with(vec![liability(
        "op-1",
        "Eylül 2026",
        "1400.00",
        today() + Days::new(10),
        "TENANT",
        "OPERATIONAL_DUES",
    )])
    .await;
    let first = webhook(&state, "TXN-SPEC5-DUP", "1500.00", "Eylül 2026").await;
    assert_eq!(first.status, "CLEARED");
    let second = webhook(&state, "TXN-SPEC5-DUP", "1500.00", "Eylül 2026").await;
    assert_eq!(second.status, "DUPLICATE_IGNORED");

    let inner = state.inner.read().await;
    assert_eq!(inner.payment_receipts.len(), 1);
    assert_eq!(Some(inner.advance_total(UNIT)), Some(d("100.00")));
}

/// R4 / TBK 101: the designated period is paid even though an older one is open.
// covers: SC-13-09-01
#[tokio::test]
async fn when_payer_designates_a_period_then_that_due_is_settled_before_older_dues() {
    let soon = today() + Days::new(5);
    let mut november = liability(
        "nov",
        "Kasım 2026",
        "1500.00",
        soon + Days::new(2),
        "TENANT",
        "OPERATIONAL_DUES",
    );
    november.delay_penalty = d("22.50");
    november.total_amount = d("1522.50");
    let state = state_with(vec![
        liability(
            "sep",
            "Eylül 2026",
            "1675.00",
            soon,
            "TENANT",
            "OPERATIONAL_DUES",
        ),
        liability(
            "oct",
            "Ekim 2026",
            "1600.00",
            soon + Days::new(1),
            "TENANT",
            "OPERATIONAL_DUES",
        ),
        november,
    ])
    .await;
    let mut req = manual("1522.50");
    req.designation = Some(PaymentDesignation {
        periods: vec!["KASIM 2026".to_string()],
        ..Default::default()
    });
    let receipt = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(req)
        .await
        .unwrap();

    assert_eq!(receipt.total_amount, d("1522.50"));
    assert_eq!(receipt.allocation_breakdown.len(), 1);
    assert_eq!(receipt.allocation_breakdown[0].period, "Kasım 2026");
    assert_eq!(receipt.allocation_breakdown[0].principal_paid, d("1500.00"));
    assert_eq!(receipt.allocation_breakdown[0].penalty_paid, d("22.50"));
    let inner = state.inner.read().await;
    assert_eq!(
        inner.dues.iter().find(|x| x.id == "nov").unwrap().status,
        DebtStatus::Paid
    );
    let november = inner.dues.iter().find(|x| x.id == "nov").unwrap();
    assert_eq!(november.paid_principal, d("1500.00"));
    assert_eq!(november.paid_penalty, d("22.50"));
    assert_eq!(november.principal_amount, d("1500.00"));
    assert_eq!(november.total_amount, Decimal::ZERO);
    for (id, expected_open) in [("sep", d("1675.00")), ("oct", d("1600.00"))] {
        let older = inner.dues.iter().find(|due| due.id == id).unwrap();
        assert_eq!(older.principal_amount, expected_open);
        assert_eq!(older.paid_principal, Decimal::ZERO);
        assert_eq!(older.paid_penalty, Decimal::ZERO);
        assert_eq!(
            older.total_amount - older.paid_principal - older.paid_penalty,
            expected_open
        );
    }
    // Ledger invariant: every unit paid across all dues equals the receipt total.
    let paid_across_dues: Decimal = inner
        .dues
        .iter()
        .map(|due| due.paid_principal + due.paid_penalty)
        .sum();
    assert_eq!(paid_across_dues, receipt.total_amount);
    assert_eq!(inner.advance_total(UNIT), Decimal::ZERO);
    assert!(inner
        .dues
        .iter()
        .filter(|x| x.id != "nov")
        .all(|x| x.status != DebtStatus::Paid));
    let entry = inner
        .payment_entries
        .iter()
        .find(|e| e.receipt_id == Some(receipt.id))
        .unwrap();
    assert!(
        entry
            .description
            .as_deref()
            .unwrap_or("")
            .starts_with("Seçilen borçlar: "),
        "{:?}",
        entry.description
    );
}

// covers: SC-13-04-18
#[tokio::test]
async fn exact_owner_payment_finishes_the_selected_november_debt() {
    let due_date = today() + Days::new(1);
    let mut november = liability(
        "nov-owner",
        "Kasım 2026",
        "1800.00",
        due_date,
        "OWNER",
        "OPERATIONAL_DUES",
    );
    november.paid_principal = d("1400.00");
    november.total_amount = d("400.00");
    let state = state_with(vec![
        november,
        liability(
            "nov-other",
            "Kasım 2026",
            "1800.00",
            due_date,
            "OWNER",
            "OPERATIONAL_DUES",
        ),
        liability(
            "oct",
            "Ekim 2026",
            "1800.00",
            due_date,
            "OWNER",
            "OPERATIONAL_DUES",
        ),
    ])
    .await;
    let target = PaymentDesignation {
        due_ids: vec!["nov-owner".into()],
        periods: vec!["November 2026".into()],
        exact: true,
        ..Default::default()
    };
    let service = PaymentTrackingService::new(state.clone());

    let request = |amount, role, designation| RecordManualPaymentRequest {
        payer_role: role,
        designation: Some(designation),
        ..manual(amount)
    };
    for invalid in [
        request("400.00", DebtorType::Tenant, target.clone()),
        request(
            "400.00",
            DebtorType::Owner,
            PaymentDesignation {
                due_ids: vec!["oct".into()],
                ..target.clone()
            },
        ),
        request("400.01", DebtorType::Owner, target.clone()),
    ] {
        assert!(matches!(
            service.record_and_allocate_payment(invalid).await,
            Err(PaymentError::Conflict(_) | PaymentError::Invalid(_))
        ));
    }
    {
        let inner = state.inner.read().await;
        assert!(inner.payment_receipts.is_empty());
        assert!(inner.payment_entries.is_empty());
        assert_eq!(inner.advance_total(UNIT), Decimal::ZERO);
    }

    let receipt = service
        .record_and_allocate_payment(request("400.00", DebtorType::Owner, target.clone()))
        .await
        .expect("the exact payment settles the debt");
    assert_eq!(receipt.allocated_advance, Decimal::ZERO);
    assert_eq!(receipt.allocated_principal, d("400.00"));
    assert_eq!(receipt.allocation_breakdown.len(), 1);
    let line = &receipt.allocation_breakdown[0];
    assert_eq!(line.period, "Kasım 2026");
    assert_eq!(line.due_id.as_deref(), Some("nov-owner"));

    assert!(matches!(
        service
            .record_and_allocate_payment(request("400.00", DebtorType::Owner, target))
            .await,
        Err(PaymentError::Conflict(_))
    ));
    let inner = state.inner.read().await;
    assert_eq!(inner.payment_receipts.len(), 1);
    assert_eq!(inner.dues[0].status, DebtStatus::Paid);
    assert_eq!(inner.dues[0].paid_principal, d("1800.00"));
    assert_eq!(inner.dues[1].paid_principal, Decimal::ZERO);
    assert_eq!(inner.dues[2].paid_principal, Decimal::ZERO);
}

// covers: SC-10-01-12
#[tokio::test]
async fn capital_row_collection_excludes_former_owners_and_other_projects() {
    let date = today() + Days::new(1);
    let mut dues = vec![
        liability(
            "former",
            "First installment",
            "476.19",
            date,
            "OWNER",
            "CAPITAL_DUES",
        ),
        liability(
            "other-project",
            "First installment",
            "476.19",
            date,
            "OWNER",
            "CAPITAL_DUES",
        ),
        liability(
            "current",
            "First installment",
            "476.19",
            date,
            "OWNER",
            "CAPITAL_DUES",
        ),
    ];
    dues[0].liable_person_id = Some(999);
    dues[1].liable_person_id = Some(1);
    dues[2].liable_person_id = Some(1);
    let state = state_with(dues).await;
    let projects = CapitalProjectService::new(state.clone());
    let project_request = || {
        serde_json::from_value::<CreateCapitalProjectRequest>(serde_json::json!({
            "site_id": "site-1", "title": "Insulation", "total_budget": "1000.00"
        }))
        .expect("project request")
    };
    let selected = projects
        .create_project(project_request())
        .await
        .expect("selected project");
    let other = projects
        .create_project(project_request())
        .await
        .expect("other project");
    {
        let mut inner = state.inner.write().await;
        let history = inner.unit_occupancies.get_mut(UNIT).expect("unit history");
        let mut former = history[0].clone();
        former.person_id = 999;
        former.person_name = "Former Owner".into();
        history.push(former);
        inner
            .capital_due_links
            .insert("former".into(), selected.id.clone());
        inner
            .capital_due_links
            .insert("other-project".into(), other.id);
        inner
            .capital_due_links
            .insert("current".into(), selected.id.clone());
    }
    let shares = projects
        .get_unit_capital_shares(&selected.id)
        .await
        .expect("project shares");
    let share = shares
        .iter()
        .find(|share| share.unit_id == UNIT)
        .expect("unit share");
    assert_eq!(share.current_owner_due_ids, vec!["current"]);

    let request = |ids: Vec<String>| RecordManualPaymentRequest {
        payer_role: DebtorType::Owner,
        payer_name: "Ahmet Yılmaz".into(),
        designation: Some(PaymentDesignation {
            due_ids: ids,
            expense_type: Some("CAPITAL_DUES".into()),
            exact: true,
            ..Default::default()
        }),
        ..manual("476.19")
    };
    let service = PaymentTrackingService::new(state.clone());
    let mut stale_without_type = request(vec!["former".into()]);
    stale_without_type
        .designation
        .as_mut()
        .unwrap()
        .expense_type = None;
    assert!(matches!(
        service
            .preview_manual_payment(stale_without_type.clone())
            .await,
        Err(PaymentError::Conflict(_))
    ));
    assert!(matches!(
        service
            .record_and_allocate_payment(stale_without_type)
            .await,
        Err(PaymentError::Conflict(_))
    ));
    {
        let inner = state.inner.read().await;
        assert!(inner
            .dues
            .iter()
            .all(|due| due.paid_principal == Decimal::ZERO));
    }
    assert!(matches!(
        service
            .record_and_allocate_payment(request(vec!["former".into()]))
            .await,
        Err(PaymentError::Conflict(_))
    ));
    let receipt = service
        .record_and_allocate_payment(request(share.current_owner_due_ids.clone()))
        .await
        .expect("collect current owner's project debt");
    assert_eq!(receipt.allocated_principal, d("476.19"));
    assert_eq!(receipt.allocation_breakdown.len(), 1);
    assert_eq!(
        receipt.allocation_breakdown[0].due_id.as_deref(),
        Some("current")
    );
    {
        let inner = state.inner.read().await;
        assert_eq!(inner.dues[0].paid_principal, Decimal::ZERO);
        assert_eq!(inner.dues[1].paid_principal, Decimal::ZERO);
        assert_eq!(inner.dues[2].paid_principal, d("476.19"));
    }
    // A general collection explicitly naming the former owner remains valid.
    let former_payment = RecordManualPaymentRequest {
        payer_name: "Former Owner".into(),
        ..request(vec!["former".into()])
    };
    let receipt = service
        .record_and_allocate_payment(former_payment)
        .await
        .expect("collect former owner's own capital debt");
    assert_eq!(receipt.allocation_breakdown.len(), 1);
    assert_eq!(
        receipt.allocation_breakdown[0].due_id.as_deref(),
        Some("former")
    );
    let inner = state.inner.read().await;
    assert_eq!(inner.dues[0].paid_principal, d("476.19"));
    assert_eq!(inner.dues[1].paid_principal, Decimal::ZERO);
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn exact_collection_persists_only_the_selected_november_allocation() {
    let db = crate::test_db::create("exact_collection").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    {
        let mut inner = state.inner.write().await;
        sitepulse_backend::services::state_sync::load_all_from_db(&db.pool, &mut inner)
            .await
            .expect("load seeded site and units");
    }
    let unit = state.inner.read().await.units[0].clone();
    let unit_id = unit.id.parse::<i64>().expect("numeric unit ID");
    let due_date = today() + Days::new(1);
    let owner = db.owner.get().await.expect("schema owner");
    let insert = |period: &'static str| {
        let owner = &owner;
        async move {
            owner
                .query_one(
                    "INSERT INTO dues_liabilities
                       (unit_id, period, debtor_type, expense_type, principal_amount, due_date)
                     VALUES ($1, $2, 'OWNER', 'OPERATIONAL_DUES', 1800.00, $3)
                     RETURNING id",
                    &[&unit_id, &period, &due_date],
                )
                .await
                .expect("insert test liability")
                .get::<_, i64>(0)
        }
    };
    let october = insert("Ekim 2098").await;
    let november = insert("Kasım 2098").await;
    let service = PaymentTrackingService::new(state);
    let request = |amount| RecordManualPaymentRequest {
        site_id: Some(unit.site_id.clone()),
        unit_id: unit.id.clone(),
        payer_role: DebtorType::Owner,
        designation: Some(PaymentDesignation {
            due_ids: vec![november.to_string()],
            periods: vec!["Kasım 2098".into()],
            exact: true,
            ..Default::default()
        }),
        ..manual(amount)
    };
    let partial = service
        .record_and_allocate_payment(request("1400.00"))
        .await
        .expect("record November partial payment");
    assert_eq!(partial.allocated_principal, d("1400.00"));
    let final_receipt = service
        .record_and_allocate_payment(request("400.00"))
        .await
        .expect("close the November balance");
    assert_eq!(final_receipt.allocated_advance, Decimal::ZERO);
    let actual = owner
        .query_one(
            "SELECT a.dues_liability_id, a.principal_amount, d.status
             FROM payment_entries p
             JOIN payment_allocations a ON a.payment_entry_id = p.id
             JOIN dues_liabilities d ON d.id = a.dues_liability_id
             WHERE p.receipt_id = $1",
            &[&final_receipt.id],
        )
        .await
        .expect("read the receipt's only persisted allocation");
    assert_eq!(actual.get::<_, i64>(0), november);
    assert_eq!(actual.get::<_, Decimal>(1), d("400.00"));
    assert_eq!(actual.get::<_, String>(2), "PAID");
    let other = owner
        .query_one(
            "SELECT paid_principal FROM dues_liabilities WHERE id = $1",
            &[&october],
        )
        .await
        .expect("read October's balance");
    assert_eq!(other.get::<_, Decimal>(0), Decimal::ZERO);
    drop(owner);
    drop(service);
    db.drop_db().await;
}

// covers: SC-13-04-19
#[tokio::test]
async fn named_bank_transfer_does_not_spill_to_other_months() {
    let due_date = today() + Days::new(1);
    let state = state_with(vec![
        liability(
            "oct",
            "Ekim 2026",
            "1800.00",
            due_date,
            "TENANT",
            "OPERATIONAL_DUES",
        ),
        liability(
            "nov",
            "Kasım 2026",
            "1800.00",
            due_date,
            "TENANT",
            "OPERATIONAL_DUES",
        ),
    ])
    .await;
    let service = PaymentTrackingService::new(state.clone());
    for (description, allocated, advance) in [
        ("A Blok D:14 / December 2026", "0.00", "2000.00"),
        ("A Blok D:14 / KASIM 2026 (Aidat)", "1800.00", "200.00"),
    ] {
        let receipt = service
            .record_and_allocate_payment(RecordManualPaymentRequest {
                description: Some(description.into()),
                payment_channel: PaymentChannel::BankStatement,
                designate_from_description: true,
                ..manual("2000.00")
            })
            .await
            .expect("transfer is recorded");
        assert_eq!(receipt.allocated_principal, d(allocated));
        assert_eq!(receipt.allocated_advance, d(advance));
        assert!(receipt
            .allocation_breakdown
            .iter()
            .all(|line| line.due_id.as_deref() == Some("nov")));
    }
    let inner = state.inner.read().await;
    assert_eq!(inner.dues[0].paid_principal, Decimal::ZERO);
    assert_eq!(inner.dues[1].status, DebtStatus::Paid);
    assert_eq!(inner.advance_total(UNIT), d("2200.00"));
}

/// R4: without a designation, FIFO applies (oldest first).
#[tokio::test]
async fn when_no_designation_is_given_then_the_oldest_due_is_settled_first() {
    let soon = today() + Days::new(5);
    let state = state_with(vec![
        liability(
            "sep",
            "Eylül 2026",
            "1400.00",
            soon + Days::new(1),
            "TENANT",
            "OPERATIONAL_DUES",
        ),
        liability(
            "aug",
            "Ağustos 2026",
            "1400.00",
            soon,
            "TENANT",
            "OPERATIONAL_DUES",
        ),
    ])
    .await;
    let receipt = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(manual("1400.00"))
        .await
        .unwrap();
    assert_eq!(receipt.allocation_breakdown[0].period, "Ağustos 2026");
}

/// R1: confirming the same statement line twice settles it once.
#[tokio::test]
async fn when_a_statement_line_is_confirmed_twice_then_it_is_settled_once() {
    let state = state_with(vec![liability(
        "op-1",
        "Eylül 2026",
        "1400.00",
        today() + Days::new(10),
        "TENANT",
        "OPERATIONAL_DUES",
    )])
    .await;
    let item = ReconciliationMatch {
        match_id: "MATCH-SPEC5".to_string(),
        site_id: "site-1".to_string(),
        transaction: BankTransactionItem {
            transaction_id: "STMT-TXN-1".to_string(),
            date: today(),
            amount: d("2000.00"),
            currency: "TRY".to_string(),
            description: "A BLOK D:14 EYLUL 2026 AIDAT".to_string(),
            sender_name: Some("Zeynep Kaya".to_string()),
            sender_iban: None,
            reference_no: None,
        },
        matched_unit_id: Some(UNIT.to_string()),
        matched_block: Some("A".to_string()),
        matched_unit_number: Some(14),
        matched_resident_name: None,
        confidence_score: 90,
        matched_due_id: None,
        outstanding_balance: None,
        amount_matches_balance: false,
        status: ReconciliationStatus::PendingApproval,
        status_code: ReconciliationStatus::PendingApproval.as_str().to_string(),
        notes: None,
        assigned_unit_id: None,
        assigned_debtor_role: None,
    };
    state.inner.write().await.reconciliation_queue.push(item);
    for _ in 0..2 {
        let (status, axum::Json(res)) = sitepulse_backend::handlers::confirm_reconciliation(
            axum::extract::State(state.clone()),
            sitepulse_backend::tenancy::TenantScope::platform(),
            axum::Json(ConfirmReconciliationRequest {
                site_id: "site-1".to_string(),
                match_ids: vec!["MATCH-SPEC5".to_string()],
                matches: vec![],
                optional_message: None,
                remember_sender_iban: None,
                owner_capital_match_ids: Vec::new(),
                debtor_assignments: Default::default(),
            }),
        )
        .await
        .unwrap();
        assert_eq!(status, axum::http::StatusCode::OK);
        assert_eq!(res.confirmed_count, 1);
    }
    let inner = state.inner.read().await;
    assert_eq!(
        inner.payment_receipts.len(),
        1,
        "idempotent on STMT:<transaction id>"
    );
    assert_eq!(
        inner.payment_receipts[0].payment_channel,
        PaymentChannel::BankStatement
    );
    assert_eq!(Some(inner.advance_total(UNIT)), Some(d("600.00")));
    assert_eq!(inner.dues[0].status, DebtStatus::Paid);
}

/// R2: match-all settles the pending row in place (no second ledger row).
#[tokio::test]
async fn when_match_all_settles_a_pending_payment_then_no_duplicate_ledger_row_is_created() {
    let state = state_with(vec![liability(
        "op-1",
        "Eylül 2026",
        "1400.00",
        today() + Days::new(10),
        "TENANT",
        "OPERATIONAL_DUES",
    )])
    .await;
    state
        .inner
        .write()
        .await
        .homeowner_payments
        .push(HomeownerPaymentRecord {
            id: "77".to_string(),
            unit_id: UNIT.to_string(),
            block_id: "A".to_string(),
            unit_number: 14,
            homeowner_name: Some("Zeynep Kaya".to_string()),
            amount: d("1400.00"),
            payment_method: PaymentChannel::BankTransfer,
            reference_code: Some("REF-77".to_string()),
            note: None,
            status: PaymentMatchStatus::Pending,
            cleared_debt_amount: Decimal::ZERO,
            advance_credit_amount: Decimal::ZERO,
            created_at: Utc::now(),
        });
    let (_, axum::Json(res)) = sitepulse_backend::handlers::match_all_homeowner_payments(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(MatchAllPaymentsRequest {
            site_id: Some("site-1".to_string()),
        }),
    )
    .await
    .unwrap();
    assert_eq!(res.total_payments_processed, 1);

    let inner = state.inner.read().await;
    assert_eq!(
        inner.homeowner_payments.len(),
        1,
        "the pending record is updated, not duplicated"
    );
    assert_eq!(
        inner.homeowner_payments[0].status,
        PaymentMatchStatus::MatchedDebt
    );
    assert_eq!(inner.payment_receipts.len(), 1);
    assert_eq!(inner.payment_entries.len(), 1);
    assert_eq!(inner.payment_entries[0].id, 77);
    assert_eq!(inner.dues[0].status, DebtStatus::Paid);

    // A second run finds nothing pending.
    drop(inner);
    let (_, axum::Json(again)) = sitepulse_backend::handlers::match_all_homeowner_payments(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(MatchAllPaymentsRequest {
            site_id: Some("site-1".to_string()),
        }),
    )
    .await
    .unwrap();
    assert_eq!(again.total_payments_processed, 0);
}

/// R1: a channel outside the V14 vocabulary is rejected, not stored.
#[tokio::test]
async fn when_payment_channel_is_unknown_then_the_payment_is_rejected() {
    let err = sitepulse_backend::services::payment_tracking_service::normalize_payment_channel(
        "TELEPATHY",
    )
    .unwrap_err()
    .to_string();
    assert!(err.contains("Unknown payment channel"), "{}", err);
    let state = state_with(vec![]).await;
    assert!(state.inner.read().await.payment_receipts.is_empty());
}

/// R5: aging uses unpaid amounts and the liability's own debtor.
#[tokio::test]
async fn when_debt_aging_is_computed_then_it_uses_outstanding_amounts_and_the_liabilitys_debtor() {
    let mut partially_paid = liability(
        "op-1",
        "Ekim 2026",
        "1000.00",
        today() + Days::new(3),
        "TENANT",
        "OPERATIONAL_DUES",
    );
    partially_paid.paid_principal = d("400.00");
    partially_paid.total_amount = d("600.00");
    let capital = liability(
        "cap-1",
        "Asansör",
        "3000.00",
        today() + Days::new(3),
        "OWNER",
        "CAPITAL_DUES",
    );
    let state = state_with(vec![partially_paid, capital]).await;
    {
        // A tenanted unit: the old report put every row under TENANT.
        let mut inner = state.inner.write().await;
        let tenant_id = inner.users.first().map(|u| u.id.clone());
        if let Some(u) = inner.units.iter_mut().find(|u| u.id == UNIT) {
            u.tenant_user_id = tenant_id;
        }
    }
    let report = PaymentTrackingService::new(state.clone())
        .get_debt_aging_report("site-1")
        .await
        .unwrap();
    let tenant = report
        .brackets
        .iter()
        .find(|b| b.debtor_type == DebtorType::Tenant)
        .expect("tenant row");
    let owner = report
        .brackets
        .iter()
        .find(|b| b.debtor_type == DebtorType::Owner)
        .expect("owner row");
    assert_eq!(tenant.current_due, d("600.00"), "only the unpaid remainder");
    assert_eq!(
        owner.current_due,
        d("3000.00"),
        "capital dues belong to the owner"
    );
    assert_eq!(report.total_current, d("3600.00"));
}

/// Regression test for #238 / P1: on a tenanted unit with only tenant debt,
/// an incoming bank transfer with an unmatched sender follows the debt and
/// settles the tenant liability instead of crediting owner advance.
#[tokio::test]
async fn when_unmatched_sender_pays_tenanted_unit_with_only_tenant_debt_then_it_settles_tenant_debt(
) {
    let state = state_with(vec![liability(
        "tenant-due-1",
        "Ekim 2026",
        "1400.00",
        today() + Days::new(10),
        "TENANT",
        "OPERATIONAL_DUES",
    )])
    .await;

    let req = BankIncomingWebhookRequest {
        transaction_id: "UNMATCHED-SENDER-TXN-1".to_string(),
        virtual_iban: VIRTUAL_IBAN.to_string(),
        amount: d("1400.00"),
        currency: Some("TRY".to_string()),
        sender_name: Some("Ali Kaya - Kiracı Yakını".to_string()),
        sender_iban: None,
        description: Some("Ekim 2026 aidatı".to_string()),
        value_date: None,
        signature: None,
    };
    let body = serde_json::to_vec(&req).unwrap();
    let mut headers = axum::http::HeaderMap::new();
    headers.insert(
        sitepulse_backend::handlers::BANK_WEBHOOK_SIGNATURE_HEADER,
        sitepulse_backend::auth::sign_webhook_body(webhook_secret(), &body)
            .parse()
            .unwrap(),
    );
    let (status, axum::Json(res)) = sitepulse_backend::handlers::handle_bank_incoming_webhook(
        axum::extract::State(state.clone()),
        headers,
        axum::body::Bytes::from(body),
    )
    .await
    .unwrap();

    assert_eq!(status, axum::http::StatusCode::OK);
    assert_eq!(res.status, "CLEARED");
    assert_eq!(res.cleared_amount, d("1400.00"));
    assert_eq!(res.remaining_debt, Decimal::ZERO);
    assert_eq!(res.advance_payment, Decimal::ZERO);

    let inner = state.inner.read().await;
    let due = inner.dues.iter().find(|d| d.id == "tenant-due-1").unwrap();
    assert_eq!(due.status, DebtStatus::Paid);
    assert_eq!(due.paid_principal, d("1400.00"));
    assert_eq!(inner.advance_total(UNIT), Decimal::ZERO);
}

/// Regression test for #238 / P1: on a tenanted unit with only tenant debt,
/// confirming a bank statement line with an unmatched sender follows the debt
/// and settles the tenant liability.
#[tokio::test]
async fn when_unmatched_sender_statement_line_confirmed_on_tenanted_unit_with_only_tenant_debt_then_it_settles_tenant_debt(
) {
    let state = state_with(vec![liability(
        "tenant-due-stmt-1",
        "Ekim 2026",
        "1400.00",
        today() + Days::new(10),
        "TENANT",
        "OPERATIONAL_DUES",
    )])
    .await;

    let item = ReconciliationMatch {
        match_id: "MATCH-UNMATCHED-1".to_string(),
        site_id: "site-1".to_string(),
        transaction: BankTransactionItem {
            transaction_id: "STMT-UNMATCHED-1".to_string(),
            date: today(),
            amount: d("1400.00"),
            currency: "TRY".to_string(),
            description: "A BLOK D:14 AIDAT ODEMESI".to_string(),
            sender_name: Some("Ali Kaya - Kiracı Yakını".to_string()),
            sender_iban: None,
            reference_no: None,
        },
        matched_unit_id: Some(UNIT.to_string()),
        matched_block: Some("A".to_string()),
        matched_unit_number: Some(14),
        matched_resident_name: None,
        confidence_score: 90,
        matched_due_id: None,
        outstanding_balance: None,
        amount_matches_balance: true,
        status: ReconciliationStatus::PendingApproval,
        status_code: ReconciliationStatus::PendingApproval.as_str().to_string(),
        notes: None,
        assigned_unit_id: None,
        assigned_debtor_role: None,
    };
    state.inner.write().await.reconciliation_queue.push(item);

    let (status, axum::Json(res)) = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: "site-1".to_string(),
            match_ids: vec!["MATCH-UNMATCHED-1".to_string()],
            matches: vec![],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .unwrap();

    assert_eq!(status, axum::http::StatusCode::OK);
    assert_eq!(res.confirmed_count, 1);

    let inner = state.inner.read().await;
    let due = inner
        .dues
        .iter()
        .find(|d| d.id == "tenant-due-stmt-1")
        .unwrap();
    assert_eq!(due.status, DebtStatus::Paid);
    assert_eq!(due.paid_principal, d("1400.00"));
    assert_eq!(inner.advance_total(UNIT), Decimal::ZERO);
}

/// Regression test for #238 / P1: when the owner is positively identified and
/// only tenant debt is open on the unit, debtor isolation ensures the tenant's debt
/// remains untouched and the payment goes entirely to the owner's advance balance.
#[tokio::test]
async fn when_identified_owner_pays_tenanted_unit_with_only_tenant_debt_then_tenant_debt_is_untouched_and_advances_to_owner(
) {
    let state = state_with(vec![liability(
        "tenant-due-isolated-1",
        "Ekim 2026",
        "1400.00",
        today() + Days::new(10),
        "TENANT",
        "OPERATIONAL_DUES",
    )])
    .await;

    let req = BankIncomingWebhookRequest {
        transaction_id: "OWNER-IDENTIFIED-TXN-1".to_string(),
        virtual_iban: VIRTUAL_IBAN.to_string(),
        amount: d("1000.00"),
        currency: Some("TRY".to_string()),
        sender_name: Some("Ahmet Yılmaz".to_string()),
        sender_iban: None,
        description: Some("Ekim 2026 aidatı".to_string()),
        value_date: None,
        signature: None,
    };
    let body = serde_json::to_vec(&req).unwrap();
    let mut headers = axum::http::HeaderMap::new();
    headers.insert(
        sitepulse_backend::handlers::BANK_WEBHOOK_SIGNATURE_HEADER,
        sitepulse_backend::auth::sign_webhook_body(webhook_secret(), &body)
            .parse()
            .unwrap(),
    );
    let (status, axum::Json(res)) = sitepulse_backend::handlers::handle_bank_incoming_webhook(
        axum::extract::State(state.clone()),
        headers,
        axum::body::Bytes::from(body),
    )
    .await
    .unwrap();

    assert_eq!(status, axum::http::StatusCode::OK);
    assert_eq!(res.status, "CLEARED");
    assert_eq!(res.cleared_amount, Decimal::ZERO);
    assert_eq!(res.remaining_debt, d("1400.00"));
    assert_eq!(res.advance_payment, d("1000.00"));

    let inner = state.inner.read().await;
    let due = inner
        .dues
        .iter()
        .find(|d| d.id == "tenant-due-isolated-1")
        .unwrap();
    assert_eq!(due.status, DebtStatus::Pending);
    assert_eq!(due.paid_principal, Decimal::ZERO);
    assert_eq!(due.paid_penalty, Decimal::ZERO);
    assert_eq!(inner.advance_total(UNIT), d("1000.00"));

    let receipts = &inner.payment_receipts;
    assert_eq!(receipts.len(), 1);
    assert_eq!(receipts[0].payer_role, DebtorType::Owner);
    assert_eq!(receipts[0].allocated_principal, Decimal::ZERO);
    assert_eq!(receipts[0].allocated_advance, d("1000.00"));
}

// covers: SC-13-14-08
#[tokio::test]
async fn successor_owner_payment_does_not_settle_predecessor_charges() {
    let mut ada_feb = liability(
        "ada-feb",
        "Şubat 2027",
        "800.00",
        NaiveDate::from_ymd_opt(2027, 2, 10).unwrap(),
        "OWNER",
        "OPERATIONAL_DUES",
    );
    ada_feb.liable_person_id = Some(101); // Ada (predecessor owner)

    let mut ben_mar = liability(
        "ben-mar",
        "Mart 2027",
        "1000.00",
        NaiveDate::from_ymd_opt(2027, 3, 10).unwrap(),
        "OWNER",
        "OPERATIONAL_DUES",
    );
    ben_mar.liable_person_id = Some(102); // Ben (successor owner)

    // Both debts are not yet due, so no late fee takes part of the payment.
    let state = state_with(vec![ada_feb, ben_mar])
        .await
        .with_clock(crate::support::clock_at(2026, 12, 1));
    {
        let mut inner = state.inner.write().await;
        // Register Ben as current owner with person_id 102
        if let Some(unit) = inner.units.iter_mut().find(|u| u.id == UNIT) {
            unit.owner_user_id = Some("person-102".to_string());
        }
        inner.users.push(sitepulse_backend::models::User {
            id: "person-102".to_string(),
            site_id: "site-1".to_string(),
            full_name: "Ben Bilgin".to_string(),
            email: "ben@sitepulse.test".to_string(),
            phone: "+905550000002".to_string(),
            password_hash: None,
            role: sitepulse_backend::models::Role::HomeOwner,
            must_change_password: false,
            auth_provider: sitepulse_backend::models::AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: Utc::now(),
            person_id: Some(102),
        });
    }

    let svc = PaymentTrackingService::new(state.clone());
    let receipt = svc
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some("site-1".to_string()),
            unit_id: UNIT.to_string(),
            amount: d("500.00"),
            payer_name: "Ben Bilgin".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::ManualCash,
            description: Some("Mart 2027 kısmi ödeme".to_string()),
            payment_date: Some(state.now()),
            value_date: None,
            idempotency_key: Some("ben-pay-mar".to_string()),
            designation: None,
            settles_owner_capital_dues: false,
            settles_tenant_joint_liability: false,
            external_reference: None,
            settles_unmatched_entry_id: None,
            designate_from_description: false,
            payer_person_id: None,
        })
        .await
        .unwrap();

    assert_eq!(receipt.allocated_principal, d("500.00"));
    assert_eq!(receipt.allocation_breakdown.len(), 1);
    assert_eq!(receipt.allocation_breakdown[0].period, "Mart 2027");
    assert_eq!(receipt.allocation_breakdown[0].principal_paid, d("500.00"));

    let inner = state.inner.read().await;
    let ada_due = inner.dues.iter().find(|d| d.id == "ada-feb").unwrap();
    assert_eq!(
        ada_due.paid_principal,
        Decimal::ZERO,
        "Ada's February debt must remain untouched"
    );
    assert_eq!(ada_due.status, DebtStatus::Pending);

    let ben_due = inner.dues.iter().find(|d| d.id == "ben-mar").unwrap();
    assert_eq!(
        ben_due.paid_principal,
        d("500.00"),
        "Ben's payment settled Ben's March debt"
    );
}
