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
            debtor_assignments: Default::default(),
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
