//! The approval queues name the flat, person, month and money (#1851, #1858,
//! #1859), and a delay fee the screen shows can be waived before the daily job
//! writes it (#1849). In memory.

use chrono::{DateTime, Days};
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::accounting_service::AccountingService;
use sitepulse_backend::services::approval_views;
use sitepulse_backend::services::capital_project_service::CapitalProjectService;
use sitepulse_backend::services::finance_common::Caller;
use sitepulse_backend::services::party_names::owing_names;
use sitepulse_backend::services::plan_service::{plan_view, PlanService};
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";

fn d(s: &str) -> Decimal {
    s.parse().unwrap()
}

fn manager(user: &str) -> Caller {
    Caller {
        user_id: user.to_string(),
        email: format!("{user}@example.com"),
        role: Role::SiteManager,
        site_id: SITE.to_string(),
        unit_id: None,
    }
}

/// A 30-day-old unpaid ₺1000 due whose fee (₺50) is only computed on read.
async fn fixture_with_unwritten_fee() -> AppState {
    let state = AppState::new_with_test_fixtures();
    let due_date = crate::support::site_today()
        .checked_sub_days(Days::new(30))
        .unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.dues.push(DuesLiability {
            id: "late-1".into(),
            unit_id: "d-14".into(),
            period: "Kasım 2026".into(),
            principal_amount: d("1000.00"),
            delay_penalty: Decimal::ZERO,
            total_amount: d("1000.00"),
            due_date,
            status: DebtStatus::Pending,
            paid_principal: Decimal::ZERO,
            paid_penalty: Decimal::ZERO,
            debtor_type: DebtorType::Owner,
            expense_type: ExpenseType::OperationalDues,
            penalty_accrued_through: None,
            grace_days: 0,
            effective_due_date: None,
            liable_person_id: None,
        });
        let mut second = inner
            .users
            .iter()
            .find(|u| u.id == "usr-site-manager-1")
            .cloned()
            .unwrap();
        second.id = "usr-site-manager-2".into();
        second.email = "second@example.com".into();
        second.full_name = "Second Manager".into();
        inner.users.push(second);
    }
    state
}

#[tokio::test]
// covers: SC-11-10-06
async fn when_the_fee_is_not_written_yet_then_it_can_still_be_waived() {
    let state = fixture_with_unwritten_fee().await;
    let plans = PlanService::new(&state);
    let adjustment = plans
        .request_adjustment(
            &manager("usr-site-manager-1"),
            RequestAdjustmentRequest {
                due_id: "late-1".into(),
                kind: "PENALTY_WAIVER".into(),
                amount: None,
                reason: "Hastalık nedeniyle".into(),
            },
            "MANUAL",
        )
        .await
        .unwrap();
    let fee = adjustment.amount;
    assert!(fee > Decimal::ZERO);
    assert!(adjustment.requested_by.starts_with("user:"));
    let requester_name = state
        .inner
        .read()
        .await
        .users
        .iter()
        .find(|user| user.id == "usr-site-manager-1")
        .unwrap()
        .full_name
        .clone();

    let views = approval_views::adjustment_views(
        &state,
        &manager("usr-site-manager-2"),
        plans.adjustments(SITE).await,
    )
    .await;
    let view = &views[0];
    assert_eq!(view.adjustment.requested_by, requester_name);
    assert_eq!(view.period, "Kasım 2026");
    assert!(!view.unit_label.is_empty() && view.unit_label != "d-14");
    assert!(!view.debtor_name.is_empty());
    assert_eq!(view.debt_before, Some(d("1000.00") + fee));
    assert_eq!(view.debt_after, Some(d("1000.00")));
    assert!(view.caller_can_approve);
    assert_eq!(view.approver_label, "site yöneticisi");
    {
        let mut inner = state.inner.write().await;
        let mut accountant = inner
            .users
            .iter()
            .find(|user| user.id == "usr-site-manager-1")
            .cloned()
            .unwrap();
        accountant.id = "usr-accountant-label".into();
        accountant.email = "accountant-label@example.com".into();
        accountant.role = Role::Accountant;
        let user_id = accountant.id.clone();
        inner.users.push(accountant);
        inner
            .accountant_data_agreements
            .push(AccountantDataAgreement {
                user_id,
                site_id: SITE.to_string(),
                signed_on: crate::support::site_today(),
                reference: "test".to_string(),
            });
    }
    let with_accountant = approval_views::adjustment_views(
        &state,
        &manager("usr-site-manager-2"),
        plans.adjustments(SITE).await,
    )
    .await;
    assert_eq!(
        with_accountant[0].approver_label,
        "site yöneticisi veya muhasebeci"
    );
    let own = approval_views::adjustment_views(
        &state,
        &manager("usr-site-manager-1"),
        plans.adjustments(SITE).await,
    )
    .await;
    assert!(!own[0].caller_can_approve);

    plans
        .decide_adjustment(
            &manager("usr-site-manager-2"),
            adjustment.id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .unwrap();
    let decided_views = approval_views::adjustment_views(
        &state,
        &manager("usr-site-manager-1"),
        plans.adjustments(SITE).await,
    )
    .await;
    assert_eq!(
        decided_views[0].adjustment.decided_by.as_deref(),
        Some("Second Manager")
    );
    let inner = state.inner.read().await;
    let due = inner.dues.iter().find(|d| d.id == "late-1").unwrap();
    assert_eq!(due.delay_penalty, Decimal::ZERO);
    assert_eq!(due.total_amount, d("1000.00"));
    drop(inner);
    assert!(
        AccountingService::new(&state)
            .trial_balance(SITE, None, None)
            .await
            .balanced
    );
}

#[tokio::test]
// covers: SC-07-11-91
async fn when_a_correction_is_listed_then_only_another_manager_may_approve_it() {
    let state = fixture_with_unwritten_fee().await;
    let correction = AccrualCorrection {
        id: 1,
        site_id: SITE.into(),
        unit_id: "d-14".into(),
        due_id: "late-1".into(),
        period: "Kasım 2026".into(),
        debtor_type: "OWNER".into(),
        kind: "CREDIT_NOTE".into(),
        amount: d("200.00"),
        new_due_date: None,
        new_debtor_type: None,
        reason: "Fazla tahakkuk".into(),
        requested_by: manager("usr-site-manager-1").actor(),
        requested_at: DateTime::UNIX_EPOCH,
        status: "PENDING".into(),
        decided_by: None,
        decided_at: None,
        decision_note: None,
        principal_before: None,
        penalty_before: None,
        paid_before: None,
        penalty_reversed: None,
        advance_credited: None,
        replacement_due_id: None,
        replacement_shares: Vec::new(),
        replacement_due_ids: Vec::new(),
        self_approved: false,
        occupancy_origin: false,
    };
    let own = approval_views::correction_views(
        &state,
        &manager("usr-site-manager-1"),
        vec![correction.clone()],
    )
    .await;
    assert!(!own[0].caller_can_approve);
    assert!(!own[0].unit_label.is_empty() && own[0].unit_label != "d-14");
    let other =
        approval_views::correction_views(&state, &manager("usr-site-manager-2"), vec![correction])
            .await;
    assert!(other[0].caller_can_approve);
    assert_eq!(other[0].approver_label, "site yöneticisi");

    let mut decided = other[0].correction.clone();
    decided.requested_by = manager("usr-site-manager-1").actor();
    decided.status = "APPROVED".into();
    decided.decided_by = Some(manager("usr-site-manager-2").actor());
    let views =
        approval_views::correction_views(&state, &manager("usr-site-manager-1"), vec![decided])
            .await;
    assert_eq!(
        views[0].correction.decided_by.as_deref(),
        Some("Second Manager")
    );
}

#[tokio::test]
// covers: SC-08-05-10, SC-08-05-13
async fn when_a_seller_pays_request_is_pending_then_it_shows_the_installments_and_parties() {
    let state = fixture_with_unwritten_fee().await;
    let due_date = crate::support::site_today()
        .checked_add_days(Days::new(30))
        .unwrap();
    CapitalProjectService::new(state.clone())
        .create_project(CreateCapitalProjectRequest {
            site_id: Some(SITE.into()),
            title: "Asansör".into(),
            category: None,
            description: None,
            total_budget: d("20000.00"),
            allocation_basis: None,
            target_start_date: Some(due_date),
            target_completion_date: None,
            contractor_name: None,
            contractor_tax_no: None,
            contractor_iban: None,
            contract_amount: None,
            installments: Some(vec![CreateInstallmentItem {
                installment_number: 1,
                total_installments: 1,
                due_date,
                installment_budget: d("20000.00"),
                percentage: None,
            }]),
        })
        .await
        .unwrap();
    let request = SellerPaysOverride {
        id: 1,
        site_id: SITE.into(),
        unit_id: "d-14".into(),
        seller_person_id: 1,
        buyer_person_id: 2,
        transfer_date: crate::support::site_today(),
        reason: "Sözleşme gereği".into(),
        requested_by: "user:1".into(),
        status: "PENDING".into(),
        decided_by: None,
        decided_at: None,
        decision_note: None,
        created_at: DateTime::UNIX_EPOCH,
    };
    let requester = manager("usr-site-manager-1");
    let own = SellerPaysOverride {
        requested_by: requester.actor(),
        ..request.clone()
    };
    let own_views = approval_views::seller_pays_views(&state, &requester, vec![own]).await;
    assert!(!own_views[0].caller_can_approve);
    let requester_name = state
        .inner
        .read()
        .await
        .users
        .iter()
        .find(|user| user.id == "usr-site-manager-1")
        .unwrap()
        .full_name
        .clone();
    assert_eq!(own_views[0].request.requested_by, requester_name);

    let views =
        approval_views::seller_pays_views(&state, &manager("usr-site-manager-2"), vec![request])
            .await;
    let view = &views[0];
    assert!(!view.unit_label.is_empty() && view.unit_label != "d-14");
    assert_eq!(view.installments.len(), 1);
    assert!(view.installments_total > Decimal::ZERO);
    assert_eq!(view.installments_total, view.installments[0].amount);
    assert!(view.caller_can_approve);

    let mut decided = view.request.clone();
    decided.requested_by = requester.actor();
    decided.status = "APPROVED".into();
    decided.decided_by = Some(manager("usr-site-manager-2").actor());
    let views = approval_views::seller_pays_views(&state, &requester, vec![decided]).await;
    assert_eq!(
        views[0].request.decided_by.as_deref(),
        Some("Second Manager")
    );
}

#[tokio::test]
async fn when_a_system_transfer_is_listed_then_it_reads_in_turkish_with_names() {
    let state = fixture_with_unwritten_fee().await;
    {
        let mut inner = state.inner.write().await;
        let mut buyer = inner.users[0].clone();
        buyer.id = "person-11".into();
        buyer.person_id = Some(11);
        buyer.full_name = "Deniz Alıcı".into();
        inner.users.push(buyer);
        inner.dues[0].liable_person_id = Some(11);
    }
    let correction: AccrualCorrection = serde_json::from_value(serde_json::json!({
        "id": 2, "site_id": SITE, "unit_id": "d-14", "due_id": "late-1",
        "period": "Kasım 2026", "debtor_type": "OWNER",
        "kind": "RESPONSIBILITY_TRANSFER", "amount": "200.00",
        "reason": "Capital installment responsibility transfer after sale effective 2026-11-19",
        "requested_by": manager("usr-site-manager-1").actor(),
        "requested_at": DateTime::UNIX_EPOCH, "status": "PENDING",
        "replacement_shares": [
            {"debtor_type": "OWNER", "amount": "200.00", "liable_person_id": 11}
        ],
    }))
    .unwrap();

    let views =
        approval_views::correction_views(&state, &manager("usr-site-manager-2"), vec![correction])
            .await;

    assert_eq!(views[0].share_names, vec!["Deniz Alıcı".to_string()]);
    assert_eq!(
        views[0].correction.reason,
        "Satış sonrası demirbaş taksiti sorumluluk devri (geçerlilik: 19.11.2026)"
    );
    let inner = state.inner.read().await;
    assert_eq!(
        owing_names(&inner, "d-14", &["late-1".into()], "OWNER"),
        "Deniz Alıcı"
    );
}

#[tokio::test]
async fn when_a_plan_is_shown_then_its_creator_is_named() {
    let state = fixture_with_unwritten_fee().await;
    let plan: PaymentPlan = serde_json::from_value(serde_json::json!({
        "id": 1, "site_id": SITE, "unit_id": "d-14", "debtor_type": "OWNER",
        "due_ids": ["late-1"], "total_amount": "1000.00", "installment_count": 1,
        "first_due_date": "2026-12-01", "grace_days": 0,
        "waive_penalty_on_completion": false, "status": "PENDING",
        "opened_on": "2026-11-01",
        "created_by": manager("usr-site-manager-2").actor(),
    }))
    .unwrap();

    let inner = state.inner.read().await;
    let view = plan_view(&inner, &plan, crate::support::site_today());

    assert_eq!(view.plan.created_by, "Second Manager");
}
