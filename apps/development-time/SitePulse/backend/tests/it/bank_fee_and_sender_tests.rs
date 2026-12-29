//! #1518 / #1520: a statement line shows the debt with its late fee before it is
//! posted, and its receipt names who sent the money and whose debt was paid.

use chrono::{Days, NaiveDate};
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";
const UNIT: &str = "d-14";
const SENDER: &str = "SEVGİ ŞAHİN";
const TENANT_PERSON: i64 = 900;

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).expect("fixture amount is a decimal")
}

fn overdue(id: &str, amount: &str, due_date: NaiveDate) -> DuesLiability {
    DuesLiability {
        id: id.to_string(),
        unit_id: UNIT.to_string(),
        period: "Eylül 2026".to_string(),
        principal_amount: d(amount),
        delay_penalty: Decimal::ZERO,
        total_amount: d(amount),
        due_date,
        status: DebtStatus::Overdue,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type: DebtorType::Tenant,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    }
}

/// The unit with one tenant debt of ₺1.500,00 that fell due 30 days before the
/// returned value date, so 5% (₺75,00) late fee is owed on that date.
async fn state_with_overdue_tenant_debt() -> (AppState, NaiveDate, String) {
    let state = AppState::new();
    let value_date = crate::support::site_today();
    let tenant = "Oya Çelik".to_string();
    {
        let mut inner = state.inner.write().await;
        inner.dues.retain(|x| x.unit_id != UNIT);
        let mut due = overdue("late-tenant", "1500.00", value_date - Days::new(30));
        due.liable_person_id = Some(TENANT_PERSON);
        inner.dues.push(due);
        inner.reconciliation_queue.clear();
        let mut user = inner.users.first().cloned().expect("a seeded user");
        user.id = "tenant-oya".to_string();
        user.full_name = tenant.clone();
        user.person_id = Some(TENANT_PERSON);
        inner.users.push(user);
        inner
            .units
            .iter_mut()
            .find(|u| u.id == UNIT)
            .expect("the seeded unit")
            .tenant_user_id = Some("tenant-oya".to_string());
    }
    (state, value_date, tenant)
}

fn statement_line(amount: &str, value_date: NaiveDate) -> ReconciliationMatch {
    ReconciliationMatch {
        match_id: "MATCH-1520".to_string(),
        site_id: SITE.to_string(),
        transaction: BankTransactionItem {
            transaction_id: "TX-1520".to_string(),
            date: value_date,
            amount: d(amount),
            currency: "TRY".to_string(),
            description: format!("HAVALE - Gönderen: {SENDER}, daire 14"),
            sender_name: Some(SENDER.to_string()),
            sender_iban: None,
            reference_no: None,
        },
        matched_unit_id: Some(UNIT.to_string()),
        matched_block: None,
        matched_unit_number: None,
        matched_resident_name: None,
        confidence_score: 100,
        matched_due_id: None,
        outstanding_balance: None,
        amount_matches_balance: true,
        status: ReconciliationStatus::PendingApproval,
        status_code: ReconciliationStatus::PendingApproval.as_str().to_string(),
        notes: None,
        assigned_unit_id: None,
        assigned_debtor_role: None,
    }
}

async fn confirm(state: &AppState, line: ReconciliationMatch) -> PaymentReceipt {
    confirm_with_assignment(state, line, None).await
}

async fn confirm_with_assignment(
    state: &AppState,
    line: ReconciliationMatch,
    assignment: Option<DebtorAssignment>,
) -> PaymentReceipt {
    let assignments = assignment
        .map(|value| (line.match_id.clone(), value))
        .into_iter()
        .collect();
    let _ = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![line.match_id.clone()],
            matches: vec![line],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: assignments,
        }),
    )
    .await
    .expect("the statement line settles");
    state
        .inner
        .read()
        .await
        .payment_receipts
        .last()
        .cloned()
        .expect("a receipt was issued")
}

async fn state_with_former_tenant() -> (AppState, NaiveDate) {
    let (state, date, _) = state_with_overdue_tenant_debt().await;
    state.inner.write().await.unit_occupancies.insert(
        UNIT.to_string(),
        vec![OccupancyHistoryItem {
            id: 1,
            unit_id: 14,
            person_id: 901,
            person_name: "Selin Demir".to_string(),
            person_phone: None,
            person_email: None,
            role: DebtorType::Tenant,
            start_date: "2025-01-01".to_string(),
            end_date: Some("2026-11-15".to_string()),
            is_active: false,
            exit_balance: Decimal::ZERO,
            notes: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
        }],
    );
    (state, date)
}

async fn preview_payer(state: &AppState, sender: &str) -> (DebtorType, bool) {
    let item = preview_payer_item(state, sender, crate::support::site_today()).await;
    (item.payer_role, item.has_payable_debt)
}

async fn preview_payer_item(
    state: &AppState,
    sender: &str,
    date: NaiveDate,
) -> sitepulse_backend::handlers::PayerPreviewItem {
    let axum::Json(preview) = sitepulse_backend::handlers::preview_statement_payers(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(sitepulse_backend::handlers::PayerPreviewRequest {
            site_id: SITE.to_string(),
            lines: vec![sitepulse_backend::handlers::PayerPreviewLine {
                match_id: "MATCH-1520".to_string(),
                unit_id: UNIT.to_string(),
                sender_name: Some(sender.to_string()),
                value_date: Some(date),
                ..Default::default()
            }],
        }),
    )
    .await
    .expect("the payer is previewed");
    preview
        .items
        .into_iter()
        .next()
        .expect("the unit is in the site")
}

// covers: SC-09-10-28
#[tokio::test]
async fn same_role_preview_only_counts_the_senders_own_principal_and_penalty() {
    let (state, date) = state_with_former_tenant().await;
    {
        let mut inner = state.inner.write().await;
        let mut former_due = overdue("former-tenant", "500.00", date - Days::new(30));
        former_due.liable_person_id = Some(901);
        inner.dues.push(former_due);
    }
    let preview = preview_payer_item(&state, "Selin Demir", date).await;
    assert_eq!(preview.payer_role, DebtorType::Tenant);
    assert_eq!(preview.payable_debt, d("525.00"));
    assert_eq!(preview.assignment_debts.get("TENANT"), Some(&d("525.00")));
    let before_due = preview_payer_item(&state, "Selin Demir", date - Days::new(31)).await;
    assert_eq!(before_due.payable_debt, d("500.00"));
    let mut line = statement_line("1575.00", date);
    line.transaction.sender_name = Some("Selin Demir".to_string());
    let receipt = confirm(&state, line).await;
    assert_eq!(receipt.allocated_principal, d("500.00"));
    assert_eq!(receipt.allocated_penalty, d("25.00"));
    assert_eq!(receipt.allocated_advance, d("1050.00"));
    let inner = state.inner.read().await;
    let current = inner
        .dues
        .iter()
        .find(|due| due.id == "late-tenant")
        .expect("current debt");
    assert_eq!(current.paid_principal, Decimal::ZERO);
    assert_eq!(current.paid_penalty, Decimal::ZERO);
}

// covers: SC-09-10-27
#[tokio::test]
async fn former_tenant_preview_and_posting_both_credit_advance() {
    let (state, date) = state_with_former_tenant().await;
    assert_eq!(
        preview_payer(&state, "Selin Demir").await,
        (DebtorType::Tenant, false)
    );
    assert_eq!(
        preview_payer(&state, "Oya Çelik").await,
        (DebtorType::Tenant, true)
    );
    let mut line = statement_line("1575.00", date);
    line.transaction.sender_name = Some("Selin Demir".to_string());
    let receipt = confirm(&state, line).await;
    assert_eq!(receipt.allocated_principal, Decimal::ZERO);
    assert_eq!(receipt.allocated_penalty, Decimal::ZERO);
    assert_eq!(receipt.allocated_advance, d("1575.00"));
    assert_eq!(
        quote(&state, date)
            .await
            .items
            .iter()
            .find(|i| i.unit_id == UNIT)
            .expect("debt remains")
            .total,
        d("1575.00")
    );
}

// covers: SC-09-10-27
#[tokio::test]
async fn manager_can_redirect_former_tenant_payment_to_current_tenant() {
    let (state, date) = state_with_former_tenant().await;
    let mut line = statement_line("1575.00", date);
    line.transaction.sender_name = Some("Selin Demir".to_string());
    let receipt = confirm_with_assignment(
        &state,
        line,
        Some(DebtorAssignment::Role(DebtorType::Tenant)),
    )
    .await;
    assert_eq!(receipt.payer_name, "Selin Demir");
    assert_eq!(receipt.allocated_principal, d("1500.00"));
    assert_eq!(receipt.allocated_penalty, d("75.00"));
    assert_eq!(receipt.allocated_advance, Decimal::ZERO);
}

// covers: SC-09-10-27
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn former_tenant_preview_and_confirmation_use_database_liabilities() {
    use axum::{
        body::{to_bytes, Body},
        http::{Request, StatusCode},
    };
    use tower::ServiceExt;

    let db = crate::test_db::create("bank_sender_2078").await;
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load seeded users");
    let manager = state
        .inner
        .read()
        .await
        .users
        .iter()
        .find(|user| user.role == Role::SiteManager)
        .cloned()
        .expect("seeded site manager");
    let site: i64 = manager.site_id.parse().expect("numeric site id");
    let client = db.owner.get().await.expect("database connection");
    let block: i64 = client
        .query_one("SELECT id FROM blocks WHERE site_id = $1 LIMIT 1", &[&site])
        .await
        .expect("site block")
        .get(0);
    let former: i64 = client.query_one("INSERT INTO persons (full_name, person_type, site_id) VALUES ('Selin Demir', 'HOME_RESIDENT', $1) RETURNING id", &[&site])
        .await.expect("former tenant").get(0);
    let current: i64 = client.query_one("INSERT INTO persons (full_name, person_type, site_id) VALUES ('Mert Kılıç', 'HOME_RESIDENT', $1) RETURNING id", &[&site])
        .await.expect("current tenant").get(0);
    let unit: i64 = client.query_one("INSERT INTO units (block_id, site_id, unit_number, floor, occupancy_status, tenant_person_id) VALUES ($1, $2, 9999, 0, 'TENANT_OCCUPIED', $3) RETURNING id", &[&block, &site, &current])
        .await.expect("test unit").get(0);
    client.execute("INSERT INTO unit_occupancies (unit_id, person_id, occupancy_type, start_date, end_date, is_active) VALUES ($1, $2, 'TENANT', DATE '2024-01-01', DATE '2024-12-31', FALSE), ($1, $3, 'TENANT', DATE '2025-01-01', NULL, TRUE)", &[&unit, &former, &current])
        .await.expect("occupancy history");
    let due: i64 = client.query_one("INSERT INTO dues_liabilities (unit_id, period, period_key, principal_amount, due_date, status, debtor_type, expense_type, liable_person_id) VALUES ($1, 'Test period', '2099-01', 1500.00, CURRENT_DATE + 30, 'PENDING', 'TENANT', 'OPERATIONAL_DUES', $2) RETURNING id", &[&unit, &current])
        .await.expect("current tenant liability").get(0);
    drop(client);
    state
        .reload_from_db()
        .await
        .expect("load unit and occupancy history");
    let token = crate::support::token(
        &state,
        &manager.id,
        Role::SiteManager,
        &manager.site_id,
        None,
    )
    .await;
    let app = sitepulse_backend::app::build_router(state.clone());
    let request = |path: &str, body: serde_json::Value| {
        Request::builder()
            .method("POST")
            .uri(path)
            .header("content-type", "application/json")
            .header("authorization", format!("Bearer {token}"))
            .body(Body::from(body.to_string()))
            .expect("request")
    };
    let response = app.clone().oneshot(request("/api/v1/bank/statements/payer-preview", serde_json::json!({
        "site_id": site.to_string(), "lines": [{"match_id": "MATCH-2078", "unit_id": unit.to_string(), "sender_name": "Selin Demir"}]
    }))).await.expect("preview response");
    assert_eq!(response.status(), StatusCode::OK);
    let body: serde_json::Value =
        serde_json::from_slice(&to_bytes(response.into_body(), 1 << 20).await.expect("body"))
            .expect("json");
    assert_eq!(body["items"][0]["payer_role"], "TENANT");
    assert_eq!(body["items"][0]["has_payable_debt"], false);
    assert_eq!(
        serde_json::from_value::<Decimal>(body["items"][0]["payable_debt"].clone())
            .expect("payable debt"),
        Decimal::ZERO
    );
    assert_eq!(
        serde_json::from_value::<Decimal>(body["items"][0]["assignment_debts"]["TENANT"].clone())
            .expect("assigned debt"),
        d("1500.00")
    );
    let mut line = statement_line("1500.00", crate::support::site_today());
    line.match_id = "MATCH-2078".to_string();
    line.site_id = site.to_string();
    line.matched_unit_id = Some(unit.to_string());
    line.transaction.sender_name = Some("Selin Demir".to_string());
    let response = app
        .oneshot(request(
            "/api/v1/bank/statements/confirm-reconciliation",
            serde_json::json!({
                "site_id": site.to_string(), "match_ids": ["MATCH-2078"], "matches": [line]
            }),
        ))
        .await
        .expect("confirmation response");
    let status = response.status();
    let body = to_bytes(response.into_body(), 1 << 20).await.expect("body");
    assert_eq!(status, StatusCode::OK, "{}", String::from_utf8_lossy(&body));
    let client = db.owner.get().await.expect("database connection");
    let row = client
        .query_one(
            "SELECT paid_principal, status FROM dues_liabilities WHERE id = $1",
            &[&due],
        )
        .await
        .expect("liability");
    assert_eq!(row.get::<_, Decimal>(0), Decimal::ZERO);
    assert_eq!(row.get::<_, String>(1), "PENDING");
    let row = client.query_one("SELECT allocated_advance FROM payment_receipts WHERE unit_id = $1 ORDER BY id DESC LIMIT 1", &[&unit]).await.expect("receipt");
    assert_eq!(row.get::<_, Decimal>(0), d("1500.00"));
    drop(client);
    db.drop_db().await;
}

async fn quote(state: &AppState, value_date: NaiveDate) -> DebtQuote {
    sitepulse_backend::services::PaymentTrackingService::new(state.clone())
        .debt_quote(SITE, value_date)
        .await
        .expect("the debt is quoted")
}

// covers: SC-09-10-05
#[tokio::test]
async fn the_quoted_debt_splits_principal_and_late_fee_and_posting_it_clears_the_charge() {
    let (state, value_date, _) = state_with_overdue_tenant_debt().await;

    let quoted = quote(&state, value_date).await;
    let item = quoted
        .items
        .iter()
        .find(|i| i.unit_id == UNIT)
        .expect("the unit is quoted");
    assert_eq!(item.debtor_type, DebtorType::Tenant);
    assert_eq!(item.principal, d("1500.00"));
    assert_eq!(item.delay_fee, d("75.00"));
    assert_eq!(item.total, d("1575.00"));

    let receipt = confirm(&state, statement_line("1575.00", value_date)).await;

    assert_eq!(receipt.allocated_penalty, item.delay_fee);
    assert_eq!(receipt.allocated_principal, item.principal);
    assert_eq!(receipt.allocated_advance, Decimal::ZERO);
    assert!(quote(&state, value_date)
        .await
        .items
        .iter()
        .all(|i| i.unit_id != UNIT));
}

// covers: SC-09-10-05
#[tokio::test]
async fn the_quote_is_dated_by_the_value_date_even_after_later_late_fee_runs() {
    let (state, value_date, _) = state_with_overdue_tenant_debt().await;
    {
        let mut inner = state.inner.write().await;
        let due = inner
            .dues
            .iter_mut()
            .find(|x| x.id == "late-tenant")
            .expect("fixture due exists");
        due.delay_penalty = d("100.00");
        due.total_amount = d("1600.00");
        due.penalty_accrued_through = Some(value_date + Days::new(10));
    }

    let quoted = quote(&state, value_date).await;
    let item = quoted
        .items
        .iter()
        .find(|i| i.unit_id == UNIT)
        .expect("the unit is quoted");

    assert_eq!(item.delay_fee, d("75.00"));
    assert_eq!(item.total, d("1575.00"));
}

// covers: SC-09-04-15
#[tokio::test]
async fn a_receipt_for_a_stranger_names_the_sender_and_whose_debt_was_paid() {
    let (state, value_date, tenant) = state_with_overdue_tenant_debt().await;

    let receipt = confirm(&state, statement_line("1575.00", value_date)).await;

    assert_eq!(receipt.payer_name, SENDER);
    assert_eq!(receipt.on_behalf_of_name.as_deref(), Some(tenant.as_str()));
    assert_eq!(receipt.on_behalf_of_role, None);
    assert_eq!(receipt.payer_relation(), None);
    assert_eq!(receipt.payer_role, DebtorType::Tenant);
    assert_eq!(receipt.allocated_principal, d("1500.00"));
    // The debtor still sees the receipt among their own.
    assert_eq!(receipt.payer_person_id, Some(TENANT_PERSON));
}

// covers: SC-09-04-15
#[tokio::test]
async fn a_manually_assigned_debtor_does_not_replace_the_sender_on_the_receipt() {
    let (state, value_date, tenant) = state_with_overdue_tenant_debt().await;
    let mut line = statement_line("1575.00", value_date);
    line.matched_unit_id = None;
    line.assigned_unit_id = Some(UNIT.to_string());
    line.assigned_debtor_role = Some(DebtorType::Tenant);

    let receipt = confirm(&state, line).await;

    assert_eq!(receipt.payer_name, SENDER);
    assert_eq!(receipt.on_behalf_of_name.as_deref(), Some(tenant.as_str()));
    assert_eq!(receipt.allocated_principal, d("1500.00"));
}

#[tokio::test]
async fn multi_date_preview_preserves_order_and_site_scope() {
    let (state, date) = state_with_former_tenant().await;
    {
        let mut inner = state.inner.write().await;
        let mut foreign = inner
            .units
            .iter()
            .find(|unit| unit.id == UNIT)
            .expect("unit")
            .clone();
        foreign.id = "foreign-unit".to_string();
        foreign.site_id = "foreign-site".to_string();
        inner.units.push(foreign);
    }
    let lines = [
        ("later", UNIT, date),
        ("foreign", "foreign-unit", date),
        ("earlier", UNIT, date - Days::new(15)),
        ("repeat", UNIT, date),
    ]
    .into_iter()
    .map(
        |(id, unit, value_date)| sitepulse_backend::handlers::PayerPreviewLine {
            match_id: id.to_string(),
            unit_id: unit.to_string(),
            sender_name: Some("Oya Çelik".to_string()),
            value_date: Some(value_date),
            ..Default::default()
        },
    )
    .collect();
    let axum::Json(preview) = sitepulse_backend::handlers::preview_statement_payers(
        axum::extract::State(state),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(sitepulse_backend::handlers::PayerPreviewRequest {
            site_id: SITE.to_string(),
            lines,
        }),
    )
    .await
    .expect("preview");
    let amounts: Vec<_> = preview
        .items
        .iter()
        .map(|item| (item.match_id.as_str(), item.payable_debt))
        .collect();
    assert_eq!(
        amounts,
        vec![
            ("later", d("1575.00")),
            ("earlier", d("1537.50")),
            ("repeat", d("1575.00"))
        ]
    );
}

#[tokio::test]
async fn batch_preview_matches_booked_allocation_across_different_value_dates() {
    let state = AppState::new();
    let nov10 = NaiveDate::from_ymd_opt(2026, 11, 10).unwrap();
    let nov16 = NaiveDate::from_ymd_opt(2026, 11, 16).unwrap();
    let nov17 = NaiveDate::from_ymd_opt(2026, 11, 17).unwrap();
    let nov19 = NaiveDate::from_ymd_opt(2026, 11, 19).unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.dues.retain(|x| x.unit_id != UNIT);
        let mut due = overdue("nov-due", "1500.00", nov10);
        due.period = "2026-11".to_string();
        due.penalty_accrued_through = Some(nov19);
        due.delay_penalty = d("22.50");
        due.total_amount = d("1522.50");
        due.liable_person_id = Some(TENANT_PERSON);
        inner.dues.push(due);
        inner.reconciliation_queue.clear();
        let mut user = inner.users.first().cloned().expect("a seeded user");
        user.id = "tenant-oya".to_string();
        user.full_name = "Oya Çelik".to_string();
        user.person_id = Some(TENANT_PERSON);
        inner.users.push(user);
        inner
            .units
            .iter_mut()
            .find(|u| u.id == UNIT)
            .expect("the seeded unit")
            .tenant_user_id = Some("tenant-oya".to_string());
    }

    let make_preview_lines = |include_first: bool| {
        vec![
            sitepulse_backend::handlers::PayerPreviewLine {
                match_id: "M-16".to_string(),
                unit_id: UNIT.to_string(),
                sender_name: Some("Oya Çelik".to_string()),
                value_date: Some(nov16),
                amount: Some(d("1500.00")),
                included_in_batch: include_first,
                ..Default::default()
            },
            sitepulse_backend::handlers::PayerPreviewLine {
                match_id: "M-17".to_string(),
                unit_id: UNIT.to_string(),
                sender_name: Some("Oya Çelik".to_string()),
                value_date: Some(nov17),
                amount: Some(d("500.00")),
                included_in_batch: true,
                ..Default::default()
            },
        ]
    };

    // Unchecked first line does not reduce the second line's quoted debt.
    let axum::Json(unchecked_preview) = sitepulse_backend::handlers::preview_statement_payers(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(sitepulse_backend::handlers::PayerPreviewRequest {
            site_id: SITE.to_string(),
            lines: make_preview_lines(false),
        }),
    )
    .await
    .expect("unchecked preview");
    assert_eq!(unchecked_preview.items[1].payable_debt, d("1517.50"));

    // Checked first line (16.11 ₺1.500,00) settles ₺15,00 fee + ₺1.485,00 principal,
    // leaving ₺15,00 principal that accrues ₺0,02 fee by 17.11 (₺15,02 total).
    let axum::Json(batch_preview) = sitepulse_backend::handlers::preview_statement_payers(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(sitepulse_backend::handlers::PayerPreviewRequest {
            site_id: SITE.to_string(),
            lines: make_preview_lines(true),
        }),
    )
    .await
    .expect("batch preview");
    assert_eq!(batch_preview.items[0].payable_debt, d("1515.00"));
    assert_eq!(batch_preview.items[1].payable_debt, d("15.02"));
    assert_eq!(batch_preview.items[1].debtors.len(), 1);
    assert_eq!(batch_preview.items[1].debtors[0].principal, d("15.00"));
    assert_eq!(batch_preview.items[1].debtors[0].delay_fee, d("0.02"));
    assert_eq!(batch_preview.items[1].debtors[0].total, d("15.02"));

    // Booking the same two lines produces the exact same ₺15,02 debt + ₺484,98 advance.
    let mut line1 = statement_line("1500.00", nov16);
    line1.match_id = "M-16".to_string();
    line1.transaction.transaction_id = "TX-16".to_string();
    line1.transaction.sender_name = Some("Oya Çelik".to_string());
    let mut line2 = statement_line("500.00", nov17);
    line2.match_id = "M-17".to_string();
    line2.transaction.transaction_id = "TX-17".to_string();
    line2.transaction.sender_name = Some("Oya Çelik".to_string());

    let (_, axum::Json(confirmed)) = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec!["M-16".to_string(), "M-17".to_string()],
            matches: vec![line1, line2],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .expect("batch confirmation");
    assert_eq!(confirmed.total_debt_applied, Some(d("1515.02")));
    assert_eq!(confirmed.total_advance_credited, Some(d("484.98")));

    let receipts = state.inner.read().await.payment_receipts.clone();
    let second_receipt = receipts.last().expect("second receipt");
    assert_eq!(second_receipt.allocated_principal, d("15.00"));
    assert_eq!(second_receipt.allocated_penalty, d("0.02"));
    assert_eq!(second_receipt.allocated_advance, d("484.98"));
}
