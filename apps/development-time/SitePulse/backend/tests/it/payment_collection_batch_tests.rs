//! Payment and collection regressions: card checkouts for settled debts
//! (#1733), journal row ids (#1753) and the wording of advance offsets (#1751).

use chrono::Days;
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::accounting_service::AccountingService;
use sitepulse_backend::services::card_payment_service::{
    self, CardPaymentError, REFUSED_CAPTURE_REASON,
};
use sitepulse_backend::services::resident_statement;
use sitepulse_backend::services::*;
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";
const UNIT: &str = "d-14";
const ACTOR: &str = "user:usr-site-manager-1 <mehmet.demir@begonya.com>";

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

/// Unit A-14 owing one owner liability `op-1`, due `days_ago` days ago.
async fn owner_owing(amount: &str, days_ago: u64) -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner.payment_idempotency.clear();
        inner.dues = vec![DuesLiability {
            id: "op-1".to_string(),
            unit_id: UNIT.to_string(),
            period: "Kasım 2026".to_string(),
            principal_amount: d(amount),
            delay_penalty: Decimal::ZERO,
            total_amount: d(amount),
            due_date: crate::support::site_today() - Days::new(days_ago),
            status: DebtStatus::Pending,
            paid_principal: Decimal::ZERO,
            paid_penalty: Decimal::ZERO,
            debtor_type: DebtorType::Owner,
            expense_type: ExpenseType::OperationalDues,
            penalty_accrued_through: None,
            grace_days: 0,
            effective_due_date: None,
            liable_person_id: None,
        }];
    }
    state
}

fn pay_op_1() -> CreatePaymentIntentRequest {
    CreatePaymentIntentRequest {
        amount: d("1675.00"),
        designation: Some(PaymentDesignation {
            due_ids: vec!["op-1".to_string()],
            ..Default::default()
        }),
        ..Default::default()
    }
}

fn captured(intent: &PaymentIntent) -> ProviderWebhookEvent {
    ProviderWebhookEvent {
        provider: intent.provider.clone(),
        provider_ref: intent.provider_ref.clone(),
        status: "CAPTURED".to_string(),
        amount: intent.amount,
        fee_amount: None,
        three_ds_status: Some("Y".to_string()),
        failure_reason: None,
    }
}

// covers: SC-11-05-91
#[tokio::test]
async fn when_the_designated_debt_is_already_paid_then_no_checkout_is_opened() {
    let state = owner_owing("1675.00", 0).await;
    let service = CardPaymentService::new(state.clone());
    let first = service
        .create_intent(UNIT, pay_op_1(), Some("OWNER"), ACTOR)
        .await
        .unwrap();
    service
        .apply_provider_event(captured(&first))
        .await
        .unwrap();

    let again = service
        .create_intent(UNIT, pay_op_1(), Some("OWNER"), ACTOR)
        .await;

    assert_eq!(
        again.unwrap_err(),
        CardPaymentError::Conflict("The designated liability is already PAID".to_string())
    );
    assert_eq!(state.inner.read().await.payment_intents.len(), 1);
}

// covers: SC-11-05-92
#[tokio::test]
async fn when_the_debt_is_paid_before_the_capture_then_the_authorization_is_voided() {
    let state = owner_owing("1675.00", 0).await;
    let service = CardPaymentService::new(state.clone());
    let first = service
        .create_intent(UNIT, pay_op_1(), Some("OWNER"), ACTOR)
        .await
        .unwrap();
    let second = service
        .create_intent(UNIT, pay_op_1(), Some("OWNER"), ACTOR)
        .await
        .unwrap();
    service
        .apply_provider_event(captured(&first))
        .await
        .unwrap();

    let refused = service
        .apply_provider_event(captured(&second))
        .await
        .unwrap();

    assert_eq!(refused.status, "FAILED");
    assert_eq!(
        refused.failure_reason.as_deref(),
        Some(REFUSED_CAPTURE_REASON)
    );
    assert!(refused
        .refusal_detail
        .as_deref()
        .is_some_and(|detail| !detail.is_empty() && detail != REFUSED_CAPTURE_REASON));
    assert!(refused.receipt_number.is_none());
    // The provider repeating its notification gets the same answer.
    let repeated = service
        .apply_provider_event(captured(&second))
        .await
        .unwrap();
    assert_eq!(repeated.status, "FAILED");
    assert_eq!(state.inner.read().await.payment_receipts.len(), 1);
    let page = card_payment_service::sandbox_checkout_page(&refused);
    assert!(page.contains("Ödeme tamamlanmadı"));
}

// covers: SC-11-07-98
#[tokio::test]
async fn one_liability_has_one_late_fee_row_per_day() {
    let state = owner_owing("1000.00", 60).await;
    state.inner.write().await.dues[0].delay_penalty = d("2.50");

    let journal = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await;

    let penalties: Vec<_> = journal.iter().filter(|e| e.source == "PENALTY").collect();
    assert_eq!(penalties.len(), 1);
    let booked: Decimal = penalties[0].lines.iter().map(|line| line.debit).sum();
    assert!(
        booked > d("2.50"),
        "stored and accrued fee in one row: {booked}"
    );
    let ids: std::collections::HashSet<_> = journal.iter().map(|e| &e.id).collect();
    assert_eq!(ids.len(), journal.len());
}

// covers: SC-11-05-93
#[tokio::test]
async fn when_the_advance_pays_a_debt_then_the_statement_shows_it_leaving_the_advance() {
    let state = owner_owing("1500.00", 0).await;
    let payments = PaymentTrackingService::new(state.clone());
    let due = state.inner.write().await.dues.remove(0);
    payments
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            amount: d("4500.00"),
            payer_name: "Ayşe Kaya".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::CreditCard,
            ..Default::default()
        })
        .await
        .unwrap();
    state.inner.write().await.dues.push(due);
    payments
        .inter_ledger_transfer(InterLedgerTransferRequest {
            site_id: Some(SITE.to_string()),
            unit_id: UNIT.to_string(),
            amount: d("1500.00"),
            ..Default::default()
        })
        .await
        .unwrap();

    let inner = state.inner.read().await;
    let unit = inner.units.iter().find(|u| u.id == UNIT).unwrap();
    let statement =
        resident_statement::build_statement(&inner, unit, None, crate::support::site_today());
    let mut changes: Vec<Decimal> = statement
        .receipts
        .iter()
        .map(|r| r.advance_change)
        .collect();
    changes.sort();
    assert_eq!(changes, vec![d("-1500.00"), d("4500.00")]);
}
