//! Manual collection receipt and allocation preview (J-MGR-04).

use chrono::NaiveDate;
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::receipt_document::render_receipt_pdf;
use sitepulse_backend::services::PaymentTrackingService;
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";
const UNIT: &str = "d-14";
const OWNER: &str = "Can Öztürk";
const TENANT: &str = "Deniz Arslan";

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

fn tenant_due(id: &str, period: &str, due_date: NaiveDate) -> DuesLiability {
    DuesLiability {
        id: id.into(),
        unit_id: UNIT.into(),
        period: period.into(),
        principal_amount: d("1000.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1000.00"),
        due_date,
        status: DebtStatus::Pending,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type: DebtorType::Tenant,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 3650,
        effective_due_date: None,
        liable_person_id: None,
    }
}

/// Unit d-14 with a named owner and tenant and two open tenant months.
async fn fixture() -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner.payment_idempotency.clear();
        let unit = inner.units.iter().find(|u| u.id == UNIT).cloned().unwrap();
        let owner = unit.owner_user_id.clone().unwrap();
        let template = inner.users.iter().find(|u| u.id == owner).cloned().unwrap();
        let mut tenant = template.clone();
        tenant.id = "usr-test-tenant".into();
        tenant.person_id = Some(987_654);
        tenant.full_name = TENANT.into();
        for user in inner.users.iter_mut().filter(|u| u.id == owner) {
            user.full_name = OWNER.into();
        }
        inner.users.push(tenant);
        for unit in inner.units.iter_mut().filter(|u| u.id == UNIT) {
            unit.tenant_user_id = Some("usr-test-tenant".into());
        }
        let date = |m| NaiveDate::from_ymd_opt(2026, m, 1).unwrap();
        inner.dues.push(tenant_due("due-sep", "2026-09", date(9)));
        inner.dues.push(tenant_due("due-nov", "2026-11", date(11)));
    }
    state
}

fn request(payer: &str) -> RecordManualPaymentRequest {
    RecordManualPaymentRequest {
        site_id: Some(SITE.into()),
        unit_id: UNIT.into(),
        amount: d("1500.00"),
        payer_name: payer.into(),
        payer_role: DebtorType::Tenant,
        payment_channel: PaymentChannel::ManualCash,
        ..Default::default()
    }
}

// covers: SC-09-04-10
#[tokio::test]
async fn when_the_owner_pays_the_tenant_debt_then_payer_and_debtor_are_separate() {
    let state = fixture().await;
    let service = PaymentTrackingService::new(state.clone());
    let receipt = service
        .record_and_allocate_payment(request(OWNER))
        .await
        .unwrap();

    assert_eq!(receipt.payer_name, OWNER);
    assert_eq!(receipt.payer_relation(), Some(DebtorType::Owner));
    assert_eq!(receipt.on_behalf_of_name.as_deref(), Some(TENANT));
    assert_eq!(receipt.on_behalf_of_role, Some(DebtorType::Tenant));
    // The debts settled are still the tenant's.
    assert_eq!(receipt.payer_role, DebtorType::Tenant);
    assert_eq!(receipt.on_behalf_of_person_id, None);
}

#[tokio::test]
async fn when_the_tenant_pays_their_own_debt_then_nobody_is_named_behind_them() {
    let state = fixture().await;
    let receipt = PaymentTrackingService::new(state)
        .record_and_allocate_payment(request(TENANT))
        .await
        .unwrap();

    assert_eq!(receipt.payer_relation(), Some(DebtorType::Tenant));
    assert_eq!(receipt.on_behalf_of_name, None);
}

#[tokio::test]
async fn when_a_receipt_is_read_then_it_carries_the_block_and_door_label() {
    let state = fixture().await;
    let service = PaymentTrackingService::new(state.clone());
    let issued = service
        .record_and_allocate_payment(request(OWNER))
        .await
        .unwrap();
    let read = service
        .get_receipt(SITE, &issued.receipt_number)
        .await
        .unwrap();

    let label = read.unit_label.clone().unwrap();
    assert_ne!(label, UNIT);
    assert_eq!(issued.unit_label, read.unit_label);
    assert!(render_receipt_pdf(&read, &label, false).is_ok());
}

// covers: SC-09-04-10
#[tokio::test]
async fn when_a_payment_dated_in_a_closed_month_is_previewed_then_rc1_is_returned() {
    let state = fixture().await;
    let closed_day = NaiveDate::from_ymd_opt(2026, 9, 25).unwrap();
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "period-closed-sep".into(),
        site_id: SITE.into(),
        period_name: "Eylül 2026".into(),
        due_date: closed_day,
        status: DuesPeriodStatus::Closed,
        review_status: Default::default(),
        created_at: None,
    });
    let mut req = request(OWNER);
    req.payment_date = Some(closed_day.and_hms_opt(9, 0, 0).unwrap().and_utc());

    let refused = PaymentTrackingService::new(state)
        .preview_manual_payment(req)
        .await
        .expect_err("a closed month is refused in preview too");

    assert!(refused.to_string().contains("RC-1 (CL-1)"), "{refused}");
}

// covers: SC-09-04-10
#[tokio::test]
async fn when_a_manual_payment_is_previewed_then_it_shows_every_open_month_and_writes_nothing() {
    let state = fixture().await;
    let service = PaymentTrackingService::new(state.clone());
    let mut req = request(OWNER);
    req.designation = Some(PaymentDesignation {
        due_ids: vec!["due-nov".into()],
        periods: vec!["2026-11".into()],
        ..Default::default()
    });

    let preview = service.preview_manual_payment(req.clone()).await.unwrap();

    let applied: Vec<_> = preview
        .items
        .iter()
        .map(|i| (i.period.as_str(), i.applied_principal, i.remaining))
        .collect();
    assert_eq!(
        applied,
        vec![
            ("2026-09", d("500.00"), d("500.00")),
            ("2026-11", d("1000.00"), d("0")),
        ]
    );
    assert_eq!(preview.advance, Decimal::ZERO);
    {
        let inner = state.inner.read().await;
        assert!(inner.payment_receipts.is_empty());
        assert!(inner.dues.iter().all(|due| due.paid_principal.is_zero()));
    }

    let receipt = service.record_and_allocate_payment(req).await.unwrap();
    let paid: Decimal = preview.items.iter().map(|i| i.applied_principal).sum();
    assert_eq!(receipt.allocated_principal, paid);
}

#[tokio::test]
async fn when_the_payer_name_is_blank_then_the_flat_resident_in_that_role_is_named() {
    let state = fixture().await;
    let service = PaymentTrackingService::new(state.clone());
    let receipt = service
        .record_and_allocate_payment(request("  "))
        .await
        .expect("record");
    assert_eq!(receipt.payer_name, TENANT);
}

#[tokio::test]
async fn when_nobody_is_registered_then_a_blank_payer_can_be_previewed_but_not_recorded() {
    let state = fixture().await;
    for unit in state.inner.write().await.units.iter_mut() {
        unit.tenant_user_id = None;
    }
    state.inner.write().await.unit_occupancies.remove(UNIT);
    let service = PaymentTrackingService::new(state);

    service.preview_manual_payment(request("")).await.unwrap();
    let refused = service
        .record_and_allocate_payment(request(""))
        .await
        .expect_err("a receipt must name its payer");
    assert!(
        refused.to_string().contains("Ödeyen kişinin adını girin"),
        "{refused}"
    );
}
