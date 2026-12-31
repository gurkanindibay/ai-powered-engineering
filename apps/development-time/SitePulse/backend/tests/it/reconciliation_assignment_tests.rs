//! Issue 296 / SC-13-09-07: a manager assigns an unmatched statement item to a
//! unit and debtor, and confirm-reconciliation settles it exactly once.

use axum::body::Body;
use axum::extract::FromRequest;
use axum::http::{Request, StatusCode};
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::state::AppState;

/// The seeded site account of Begonya Sitesi: a transfer here has no unit.
const SITE_IBAN: &str = "TR620020500009863791600001";
const SITE: &str = "site-1";
const UNIT: &str = "d-14";

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).expect("fixture amount is a decimal")
}

fn due(id: &str, debtor: DebtorType, amount: &str) -> DuesLiability {
    DuesLiability {
        id: id.to_string(),
        unit_id: UNIT.to_string(),
        period: "Eylül 2026".to_string(),
        principal_amount: d(amount),
        delay_penalty: Decimal::ZERO,
        total_amount: d(amount),
        due_date: crate::support::site_today() + chrono::Days::new(15),
        status: DebtStatus::Pending,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type: debtor,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    }
}

async fn state_with(dues: Vec<DuesLiability>) -> AppState {
    let state = AppState::new();
    {
        let mut inner = state.inner.write().await;
        inner.dues.retain(|x| x.unit_id != UNIT);
        inner.dues.extend(dues);
        inner.reconciliation_queue.clear();
    }
    state
}

/// Files one transfer to the site account with no unit and no sender hint, so it
/// lands in the reconciliation queue as `UNMATCHED` (SC-13-09-07 given).
async fn import_unmatched(state: &AppState, transaction_id: &str, amount: &str) -> String {
    let payload = BankIncomingWebhookRequest {
        transaction_id: transaction_id.to_string(),
        virtual_iban: SITE_IBAN.to_string(),
        amount: d(amount),
        currency: Some("TRY".to_string()),
        sender_name: None,
        sender_iban: None,
        description: Some(String::new()),
        value_date: None,
        signature: None,
    };
    let (_, axum::Json(res)) =
        sitepulse_backend::handlers::process_bank_incoming_webhook(state.clone(), payload)
            .await
            .expect("the unmatched transfer is accepted");
    assert_eq!(res.status, "UNMATCHED");
    let inner = state.inner.read().await;
    let item = inner
        .reconciliation_queue
        .iter()
        .find(|m| m.transaction.transaction_id == transaction_id)
        .expect("the transfer is in the queue");
    assert_eq!(item.status, ReconciliationStatus::Unmatched);
    assert!(item.matched_unit_id.is_none());
    assert!(item.assigned_unit_id.is_none());
    item.match_id.clone()
}

async fn assign(
    state: &AppState,
    match_id: &str,
    site_id: &str,
    unit_id: &str,
    debtor_role: DebtorType,
) -> Result<ReconciliationMatch, (StatusCode, String)> {
    sitepulse_backend::handlers::assign_reconciliation_match(
        axum::extract::Path(match_id.to_string()),
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(AssignReconciliationMatchRequest {
            site_id: site_id.to_string(),
            unit_id: unit_id.to_string(),
            debtor_role,
        }),
    )
    .await
    .map(|axum::Json(m)| m)
}

async fn confirm(
    state: &AppState,
    match_id: &str,
) -> Result<ConfirmReconciliationResponse, (StatusCode, String)> {
    sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![match_id.to_string()],
            matches: vec![],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .map(|(_, axum::Json(res))| res)
    .map_err(|e| (e.0, e.1))
}

async fn paid_principal(state: &AppState, due_id: &str) -> Decimal {
    state
        .inner
        .read()
        .await
        .dues
        .iter()
        .find(|x| x.id == due_id)
        .expect("fixture due exists")
        .paid_principal
}

// covers: SC-13-09-07
// covers: SC-11-09-05
#[tokio::test]
async fn when_unmatched_item_is_assigned_then_confirm_settles_it_exactly_once() {
    let state = state_with(vec![
        due("stmt-owner", DebtorType::Owner, "1675.00"),
        due("stmt-tenant", DebtorType::Tenant, "1675.00"),
    ])
    .await;
    let state = &state;
    {
        let mut inner = state.inner.write().await;
        let block_id = inner
            .units
            .iter()
            .find(|u| u.id == UNIT)
            .expect("fixture unit")
            .block_id
            .clone();
        inner
            .blocks
            .retain(|block| block.id != block_id || block.site_id != SITE);
        inner.blocks.push(BlockDto {
            id: block_id,
            site_id: SITE.to_string(),
            block_name: "A Blok".to_string(),
            total_floors: 5,
        });
    }
    let match_id = import_unmatched(state, "TX-STMT-296", "1675.00").await;

    let assigned = assign(state, &match_id, SITE, UNIT, DebtorType::Tenant)
        .await
        .expect("the unmatched item is assigned to the unit");
    assert_eq!(assigned.assigned_unit_id.as_deref(), Some(UNIT));
    assert_eq!(assigned.assigned_debtor_role, Some(DebtorType::Tenant));
    assert!(assigned.matched_unit_id.is_none());
    assert_eq!(assigned.status, ReconciliationStatus::Unmatched);

    // Assigning the same pair again succeeds and does not duplicate the item.
    let again = assign(state, &match_id, SITE, UNIT, DebtorType::Tenant)
        .await
        .expect("assigning the same pair is idempotent");
    assert_eq!(again.match_id, match_id);
    assert_eq!(state.inner.read().await.reconciliation_queue.len(), 1);

    let done = confirm(state, &match_id).await.expect("the item settles");
    assert_eq!(done.confirmed_count, 1);
    {
        let inner = state.inner.read().await;
        assert_eq!(inner.payment_receipts.len(), 1);
        assert_eq!(inner.payment_entries.len(), 1);
        let item = inner
            .reconciliation_queue
            .iter()
            .find(|m| m.match_id == match_id)
            .expect("the item stays in the queue");
        assert_eq!(item.status, ReconciliationStatus::Approved);
        assert_eq!(item.assigned_unit_id.as_deref(), Some(UNIT));
        assert_eq!(item.assigned_debtor_role, Some(DebtorType::Tenant));
        // The card names the flat the line was assigned to (#1778).
        assert!(item.matched_unit_number.is_some());
        assert_eq!(item.matched_block.as_deref(), Some("A Blok"));
        assert!(item.matched_resident_name.is_some());
    }
    // The assigned debtor paid; the other debtor of the same unit was not touched.
    assert_eq!(paid_principal(state, "stmt-tenant").await, d("1675.00"));
    assert_eq!(paid_principal(state, "stmt-owner").await, Decimal::ZERO);

    // A retried approval is harmless: same receipt, same single entry, same allocations.
    let retry = confirm(state, &match_id)
        .await
        .expect("a repeated approval is idempotent");
    assert_eq!(retry.confirmed_count, 1);
    assert_eq!(retry.confirmed_matches.len(), 1);
    {
        let inner = state.inner.read().await;
        assert_eq!(inner.payment_receipts.len(), 1);
        assert_eq!(inner.payment_entries.len(), 1);
        assert_eq!(inner.payment_receipts[0].allocation_breakdown.len(), 1);
    }
    assert_eq!(paid_principal(state, "stmt-tenant").await, d("1675.00"));
    assert_eq!(paid_principal(state, "stmt-owner").await, Decimal::ZERO);
}

// covers: SC-07-12-97
#[tokio::test]
async fn a_bank_value_date_in_a_closed_month_is_retained_while_the_payment_is_booked_today() {
    let state = state_with(vec![due("closed-period-debt", DebtorType::Owner, "500.00")]).await;
    let closed_value_date = chrono::NaiveDate::from_ymd_opt(2026, 10, 20).unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.dues[0].period = "Ekim 2026".to_string();
        inner.dues_periods.push(DuesPeriod {
            id: "closed-october".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-10".to_string(),
            due_date: chrono::NaiveDate::from_ymd_opt(2026, 10, 15).unwrap(),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            created_at: None,
        });
    }
    let match_id = import_unmatched(&state, "TX-CLOSED-VALUE-DATE", "500.00").await;
    {
        let mut inner = state.inner.write().await;
        let item = inner
            .reconciliation_queue
            .iter_mut()
            .find(|item| item.match_id == match_id)
            .expect("statement item exists");
        item.transaction.date = closed_value_date;
    }
    assign(&state, &match_id, SITE, UNIT, DebtorType::Owner)
        .await
        .expect("the bank statement item is assigned");

    let result = confirm(&state, &match_id)
        .await
        .expect("a bank value date does not backdate the payment");
    assert_eq!(result.confirmed_count, 1);
    let inner = state.inner.read().await;
    let receipt = inner
        .payment_receipts
        .iter()
        .find(|receipt| receipt.value_date == Some(closed_value_date))
        .expect("receipt retains the bank value date");
    let booked_date =
        sitepulse_backend::services::finance_common::local_date(&inner, SITE, receipt.issued_at);
    assert_eq!(booked_date, crate::support::site_today());
    assert_ne!(booked_date, closed_value_date);
    assert_eq!(inner.dues[0].paid_principal, d("500.00"));
}

// covers: SC-07-12-98
#[tokio::test]
async fn an_open_month_bank_payment_rewinds_penalties_to_its_arrival_date() {
    let mut open_due = due("open-period-debt", DebtorType::Owner, "500.00");
    let arrival_date = crate::support::site_today() - chrono::Days::new(5);
    open_due.due_date = arrival_date + chrono::Days::new(2);
    open_due.penalty_accrued_through = Some(crate::support::site_today());
    let state = state_with(vec![open_due]).await;
    let match_id = import_unmatched(&state, "TX-OPEN-ON-TIME", "500.00").await;
    {
        let mut inner = state.inner.write().await;
        let item = inner
            .reconciliation_queue
            .iter_mut()
            .find(|item| item.match_id == match_id)
            .expect("statement item exists");
        item.transaction.date = arrival_date;
    }
    assign(&state, &match_id, SITE, UNIT, DebtorType::Owner)
        .await
        .expect("the bank statement item is assigned");

    confirm(&state, &match_id)
        .await
        .expect("the open-period arrival date remains the payment date");

    let inner = state.inner.read().await;
    let receipt = inner
        .payment_receipts
        .iter()
        .find(|receipt| receipt.value_date == Some(arrival_date))
        .expect("receipt retains the statement value date");
    assert_eq!(
        sitepulse_backend::services::finance_common::local_date(&inner, SITE, receipt.issued_at),
        arrival_date
    );
    let paid_due = inner
        .dues
        .iter()
        .find(|item| item.id == "open-period-debt")
        .expect("the liability remains in the ledger");
    assert_eq!(paid_due.delay_penalty, Decimal::ZERO);
}

#[tokio::test]
async fn when_assignment_is_invalid_then_it_is_refused_and_leaves_no_state() {
    let state = state_with(vec![due("stmt-owner", DebtorType::Owner, "1675.00")]).await;
    let state = &state;
    let match_id = import_unmatched(state, "TX-STMT-296-BAD", "1675.00").await;

    // Unknown match.
    let unknown = assign(state, "MATCH-DOES-NOT-EXIST", SITE, UNIT, DebtorType::Owner)
        .await
        .expect_err("an unknown match is refused");
    assert_eq!(unknown.0, StatusCode::NOT_FOUND);

    // Unit that is not part of the claimed site.
    let foreign_unit = assign(
        state,
        &match_id,
        SITE,
        "unit-of-another-site",
        DebtorType::Owner,
    )
    .await
    .expect_err("a unit outside the site is refused");
    assert_eq!(foreign_unit.0, StatusCode::NOT_FOUND);

    // A match that belongs to another site is never touched (tenant boundary).
    {
        let mut inner = state.inner.write().await;
        let mut foreign = inner
            .reconciliation_queue
            .iter()
            .find(|m| m.match_id == match_id)
            .expect("fixture item")
            .clone();
        foreign.match_id = "MATCH-FOREIGN-SITE".to_string();
        foreign.site_id = "site-2".to_string();
        inner.reconciliation_queue.push(foreign);
    }
    let foreign_match = assign(state, "MATCH-FOREIGN-SITE", SITE, UNIT, DebtorType::Owner)
        .await
        .expect_err("a match of another site is refused");
    assert_eq!(foreign_match.0, StatusCode::FORBIDDEN);

    let stored = state.inner.read().await;
    let item = stored
        .reconciliation_queue
        .iter()
        .find(|m| m.match_id == match_id)
        .expect("the fixture item exists");
    assert!(item.assigned_unit_id.is_none());
    assert!(item.assigned_debtor_role.is_none());
}

#[tokio::test]
async fn when_assignment_targets_an_approved_match_then_it_is_conflict() {
    let state = state_with(vec![due("stmt-owner", DebtorType::Owner, "1675.00")]).await;
    let state = &state;
    let match_id = import_unmatched(state, "TX-STMT-296-APPROVED", "1675.00").await;
    assign(state, &match_id, SITE, UNIT, DebtorType::Owner)
        .await
        .expect("the item is assigned");
    confirm(state, &match_id).await.expect("the item settles");

    let refused = assign(state, &match_id, SITE, UNIT, DebtorType::Owner)
        .await
        .expect_err("an approved item cannot be reassigned");
    assert_eq!(refused.0, StatusCode::CONFLICT);
}

#[tokio::test]
async fn when_the_match_has_no_site_then_assignment_is_forbidden() {
    let state = state_with(vec![due("stmt-owner", DebtorType::Owner, "1675.00")]).await;
    let state = &state;
    let match_id = import_unmatched(state, "TX-STMT-296-NO-SITE", "1675.00").await;
    {
        let mut inner = state.inner.write().await;
        let item = inner
            .reconciliation_queue
            .iter_mut()
            .find(|m| m.match_id == match_id)
            .expect("the fixture item exists");
        item.site_id = String::new();
    }

    let refused = assign(state, &match_id, SITE, UNIT, DebtorType::Owner)
        .await
        .expect_err("an item with no site is not assignable");
    assert_eq!(refused.0, StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn when_the_unit_has_no_open_debt_for_the_assigned_role_then_it_is_unprocessable() {
    // An owner-occupied unit: assigning the transfer to a tenant would create a
    // tenant advance instead of settling the owner's charge.
    let state = state_with(vec![due("stmt-owner", DebtorType::Owner, "1675.00")]).await;
    let state = &state;
    let match_id = import_unmatched(state, "TX-STMT-296-ROLE", "1675.00").await;
    let refused = assign(state, &match_id, SITE, UNIT, DebtorType::Tenant)
        .await
        .expect_err("the unit owes the tenant nothing");
    assert_eq!(refused.0, StatusCode::UNPROCESSABLE_ENTITY);
    {
        let inner = state.inner.read().await;
        let item = inner
            .reconciliation_queue
            .iter()
            .find(|m| m.match_id == match_id)
            .expect("the fixture item exists");
        assert!(item.assigned_unit_id.is_none());
        assert!(item.assigned_debtor_role.is_none());
    }

    // A unit with no charge at all also has no role to settle to.
    let empty = state_with(Vec::new()).await;
    let empty = &empty;
    let empty_match = import_unmatched(empty, "TX-STMT-296-NO-DEBT", "1675.00").await;
    let refused = assign(empty, &empty_match, SITE, UNIT, DebtorType::Owner)
        .await
        .expect_err("the unit owes nothing");
    assert_eq!(refused.0, StatusCode::UNPROCESSABLE_ENTITY);
}

#[tokio::test]
async fn when_assignment_targets_an_automatically_matched_item_then_it_is_stored() {
    let state = state_with(vec![due("stmt-owner", DebtorType::Owner, "1675.00")]).await;
    let state = &state;
    let match_id = import_unmatched(state, "TX-STMT-296-MATCHED", "1675.00").await;
    {
        // A manager can override an automatic match before approval.
        let mut inner = state.inner.write().await;
        let item = inner
            .reconciliation_queue
            .iter_mut()
            .find(|m| m.match_id == match_id)
            .expect("the fixture item exists");
        item.matched_unit_id = Some(UNIT.to_string());
    }

    let assigned = assign(state, &match_id, SITE, UNIT, DebtorType::Owner)
        .await
        .expect("an automatically matched item can be assigned");
    assert_eq!(assigned.assigned_unit_id.as_deref(), Some(UNIT));
    let inner = state.inner.read().await;
    let item = inner
        .reconciliation_queue
        .iter()
        .find(|m| m.match_id == match_id)
        .expect("the fixture item exists");
    assert_eq!(item.assigned_unit_id.as_deref(), Some(UNIT));
}

// covers: SC-07-02-09
#[tokio::test]
async fn when_a_matched_transfer_is_reassigned_then_only_the_selected_unit_is_paid() {
    let mut selected_due = due("selected-due", DebtorType::Owner, "100.00");
    selected_due.unit_id = "d-15".to_string();
    let state = state_with(vec![
        due("original-due", DebtorType::Owner, "100.00"),
        selected_due,
    ])
    .await;
    let match_id = import_unmatched(&state, "TX-OVERRIDE", "100.00").await;
    let mut submitted = {
        let mut inner = state.inner.write().await;
        let mut unit = inner
            .units
            .iter()
            .find(|u| u.id == UNIT)
            .expect("original unit")
            .clone();
        unit.id = "d-15".to_string();
        unit.unit_number = 15;
        unit.block_id = "selected-block".to_string();
        inner.blocks.push(BlockDto {
            id: "selected-block".to_string(),
            site_id: SITE.to_string(),
            block_name: "B Blok".to_string(),
            total_floors: 5,
        });
        inner.units.push(unit);
        let item = inner
            .reconciliation_queue
            .iter_mut()
            .find(|m| m.match_id == match_id)
            .expect("queued item");
        item.matched_unit_id = Some(UNIT.to_string());
        item.status = ReconciliationStatus::PendingApproval;
        item.clone()
    };
    submitted.assigned_unit_id = Some("d-15".to_string());
    submitted.assigned_debtor_role = Some(DebtorType::Owner);
    let (_, axum::Json(result)) = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![match_id],
            matches: vec![submitted],
            ..Default::default()
        }),
    )
    .await
    .expect("selected unit settles");
    assert_eq!(result.updated_unit_ids, vec!["d-15"]);
    assert_eq!(paid_principal(&state, "original-due").await, Decimal::ZERO);
    assert_eq!(paid_principal(&state, "selected-due").await, d("100.00"));
    let inner = state.inner.read().await;
    assert_eq!(inner.payment_receipts[0].unit_id, "d-15");
    assert_eq!(
        result.confirmed_matches[0].assigned_unit_id.as_deref(),
        Some("d-15")
    );
    assert_eq!(
        result.confirmed_matches[0].matched_block.as_deref(),
        Some("B Blok")
    );
}

#[tokio::test]
async fn when_a_new_unit_has_no_role_then_the_previous_units_role_is_not_reused() {
    let mut selected_due = due("selected-owner", DebtorType::Owner, "100.00");
    selected_due.unit_id = "d-15".to_string();
    let state = state_with(vec![
        due("original-tenant", DebtorType::Tenant, "100.00"),
        selected_due,
    ])
    .await;
    let match_id = import_unmatched(&state, "TX-ROLE-OVERRIDE", "100.00").await;
    let mut submitted = {
        let mut inner = state.inner.write().await;
        let mut unit = inner
            .units
            .iter()
            .find(|u| u.id == UNIT)
            .expect("fixture unit")
            .clone();
        unit.id = "d-15".to_string();
        unit.unit_number = 15;
        inner.units.push(unit);
        let item = inner
            .reconciliation_queue
            .iter_mut()
            .find(|m| m.match_id == match_id)
            .expect("queued item");
        item.assigned_unit_id = Some(UNIT.to_string());
        item.assigned_debtor_role = Some(DebtorType::Tenant);
        item.clone()
    };
    submitted.assigned_unit_id = Some("d-15".to_string());
    submitted.assigned_debtor_role = None;
    let (_, axum::Json(result)) = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![match_id],
            matches: vec![submitted],
            ..Default::default()
        }),
    )
    .await
    .expect("selected owner's debt settles");
    assert_eq!(result.confirmed_matches[0].assigned_debtor_role, None);
    assert_eq!(paid_principal(&state, "selected-owner").await, d("100.00"));
    assert_eq!(
        paid_principal(&state, "original-tenant").await,
        Decimal::ZERO
    );
    assert_eq!(
        state.inner.read().await.payment_receipts[0].payer_role,
        DebtorType::Owner
    );
}

#[tokio::test]
async fn when_debtor_role_is_not_owner_or_tenant_then_the_body_is_unprocessable() {
    let request = Request::post("/api/v1/bank/statements/reconciliation-queue/MATCH-1/assign")
        .header("content-type", "application/json")
        .body(Body::from(
            r#"{"site_id":"site-1","unit_id":"d-14","debtor_role":"JANITOR"}"#,
        ))
        .expect("the request is well formed");
    let rejection = axum::Json::<AssignReconciliationMatchRequest>::from_request(request, &())
        .await
        .expect_err("only OWNER and TENANT are accepted");
    // Axum answers a refused JSON body with 422 Unprocessable Entity.
    assert_eq!(rejection.status(), StatusCode::UNPROCESSABLE_ENTITY);
}

#[test]
fn when_the_assignment_route_is_looked_up_then_it_requires_reconciliation_confirm() {
    use sitepulse_backend::authorization::RoutePolicy;
    use sitepulse_backend::models::Permission;

    let policy = sitepulse_backend::app::route_policy(
        "POST",
        "/api/v1/bank/statements/reconciliation-queue/{match_id}/assign",
    );
    assert!(matches!(
        policy,
        Some(RoutePolicy::Require(Permission::ReconciliationConfirm))
    ));
}

#[tokio::test]
async fn when_confirm_reconciliation_runs_then_suggested_matched_due_id_is_overwritten_by_allocation(
) {
    let mut earlier_due = due("due-1", DebtorType::Owner, "500.00");
    earlier_due.due_date = chrono::NaiveDate::from_ymd_opt(2027, 1, 10).unwrap();
    earlier_due.period = "2027-01".to_string();
    let mut later_due = due("due-2", DebtorType::Owner, "500.00");
    later_due.due_date = chrono::NaiveDate::from_ymd_opt(2027, 2, 10).unwrap();
    later_due.period = "2027-02".to_string();

    // Both debts are not yet due, so no late fee takes part of the payment.
    let state = state_with(vec![earlier_due, later_due])
        .await
        .with_clock(crate::support::clock_at(2026, 12, 1));
    let match_id = import_unmatched(&state, "TXN-SUGGEST-1", "500.00").await;
    assign(&state, &match_id, SITE, UNIT, DebtorType::Owner)
        .await
        .expect("assignment succeeds");
    {
        let mut inner = state.inner.write().await;
        let item = inner
            .reconciliation_queue
            .iter_mut()
            .find(|m| m.match_id == match_id)
            .expect("the fixture item exists");
        // Simulate a stale or changed suggestion on the statement row.
        item.matched_due_id = Some("due-2".to_string());
    }

    let response = confirm(&state, &match_id).await.expect("confirm succeeds");
    assert_eq!(response.confirmed_count, 1);
    assert_eq!(paid_principal(&state, "due-1").await, d("500.00"));
    assert_eq!(paid_principal(&state, "due-2").await, d("0.00"));
    let inner = state.inner.read().await;
    let item = inner
        .reconciliation_queue
        .iter()
        .find(|m| m.match_id == match_id)
        .expect("the fixture item exists");
    assert_eq!(item.matched_due_id.as_deref(), Some("due-1"));
}

#[tokio::test]
async fn when_transfer_exceeds_named_period_balance_then_preview_notes_show_scoped_surplus() {
    let mut oct_due = due("due-oct", DebtorType::Owner, "500.00");
    oct_due.due_date = chrono::NaiveDate::from_ymd_opt(2026, 10, 10).unwrap();
    oct_due.period = "2026-10".to_string();
    let mut nov_due = due("due-nov", DebtorType::Owner, "500.00");
    nov_due.due_date = chrono::NaiveDate::from_ymd_opt(2026, 11, 10).unwrap();
    nov_due.period = "2026-11".to_string();

    let state = AppState::new();
    let unit = state
        .inner
        .read()
        .await
        .units
        .iter()
        .find(|u| u.id == UNIT)
        .expect("fixture unit exists")
        .clone();
    let txn = BankTransactionItem {
        transaction_id: "TXN-PREVIEW-1".to_string(),
        date: chrono::NaiveDate::from_ymd_opt(2026, 10, 5).unwrap(),
        amount: d("650.00"),
        currency: "TRY".to_string(),
        description: format!("Daire {} Ekim 2026 aidatı", unit.unit_number),
        sender_name: None,
        sender_iban: None,
        reference_no: None,
    };

    let svc = sitepulse_backend::services::ReconciliationService::new();
    let matched = svc.match_single_transaction(
        &txn,
        &[unit],
        &[],
        &[oct_due, nov_due],
        chrono::NaiveDate::from_ymd_opt(2026, 10, 5).unwrap(),
    );
    let notes = matched.notes.as_deref().unwrap_or("");
    assert!(
        notes.contains("500,00") && notes.contains("150,00"),
        "expected named-period-scoped surplus hint, got: {notes}"
    );
}

// covers: SC-13-09-07
// covers: SC-11-09-05
#[tokio::test]
async fn when_unmatched_item_is_assigned_in_confirmation_then_it_is_approved() {
    let state = state_with(vec![due("manual-due-1209", DebtorType::Tenant, "100.00")]).await;
    let match_id = import_unmatched(&state, "TX-MANUAL-1209", "100.00").await;
    let mut submitted = state
        .inner
        .read()
        .await
        .reconciliation_queue
        .iter()
        .find(|item| item.match_id == match_id)
        .expect("queued item")
        .clone();
    submitted.assigned_unit_id = Some(UNIT.to_string());
    submitted.assigned_debtor_role = Some(DebtorType::Tenant);
    let (_, axum::Json(result)) = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![match_id.clone()],
            matches: vec![submitted],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .expect("manual assignment settles");
    assert_eq!(result.confirmed_count, 1);
    let inner = state.inner.read().await;
    let item = inner
        .reconciliation_queue
        .iter()
        .find(|item| item.match_id == match_id)
        .expect("queued item");
    assert_eq!(item.status, ReconciliationStatus::Approved);
    assert_eq!(item.assigned_unit_id.as_deref(), Some(UNIT));
    assert_eq!(item.assigned_debtor_role, Some(DebtorType::Tenant));
    assert_eq!(inner.payment_receipts.len(), 1);
}

#[tokio::test]
async fn when_confirming_unknown_match_id_then_returns_404_and_writes_no_receipt() {
    let state = state_with(vec![due("unknown-match-due", DebtorType::Tenant, "100.00")]).await;
    let err = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec!["MATCH-DOES-NOT-EXIST".to_string()],
            matches: Vec::new(),
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .expect_err("unknown match id must return 404");
    assert_eq!(err.0, axum::http::StatusCode::NOT_FOUND);
    let inner = state.inner.read().await;
    assert!(inner.payment_receipts.is_empty());
}

#[tokio::test]
async fn when_confirming_unmatched_item_without_assignment_then_returns_422_and_writes_no_receipt()
{
    let state = state_with(vec![due(
        "unassigned-match-due",
        DebtorType::Tenant,
        "100.00",
    )])
    .await;
    let match_id = import_unmatched(&state, "TX-UNASSIGNED-1209", "100.00").await;
    let err = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![match_id.clone()],
            matches: Vec::new(),
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .expect_err("unassigned match must return 422");
    assert_eq!(err.0, axum::http::StatusCode::UNPROCESSABLE_ENTITY);
    let inner = state.inner.read().await;
    assert!(inner.payment_receipts.is_empty());
    let item = inner
        .reconciliation_queue
        .iter()
        .find(|item| item.match_id == match_id)
        .expect("queued item");
    assert_eq!(item.status, ReconciliationStatus::Unmatched);
}

#[tokio::test]
async fn when_unmatched_item_is_confirmed_with_submitted_matched_unit_id_then_it_is_approved() {
    let state = state_with(vec![due("manual-due-1214", DebtorType::Tenant, "100.00")]).await;
    let match_id = import_unmatched(&state, "TX-MANUAL-1214", "100.00").await;
    let mut submitted = state
        .inner
        .read()
        .await
        .reconciliation_queue
        .iter()
        .find(|item| item.match_id == match_id)
        .expect("queued item")
        .clone();
    submitted.matched_unit_id = Some(UNIT.to_string());
    let (_, axum::Json(result)) = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![match_id.clone()],
            matches: vec![submitted],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .expect("submitted matched_unit_id settles");
    assert_eq!(result.confirmed_count, 1);
    let inner = state.inner.read().await;
    let item = inner
        .reconciliation_queue
        .iter()
        .find(|item| item.match_id == match_id)
        .expect("queued item");
    assert_eq!(item.status, ReconciliationStatus::Approved);
    assert_eq!(item.assigned_unit_id.as_deref(), Some(UNIT));
    assert_eq!(inner.payment_receipts.len(), 1);
}

#[tokio::test]
async fn when_unmatched_item_is_confirmed_with_other_site_matched_unit_id_then_returns_403_and_writes_no_receipt(
) {
    let state = state_with(vec![due(
        "other-site-due-1214",
        DebtorType::Tenant,
        "100.00",
    )])
    .await;
    let other_unit_id = {
        let mut inner = state.inner.write().await;
        let mut other = inner.units.first().expect("seeded unit").clone();
        other.id = "other-site-unit-1214".to_string();
        other.site_id = "site-other-1214".to_string();
        let id = other.id.clone();
        inner.units.push(other);
        id
    };
    let match_id = import_unmatched(&state, "TX-OTHER-SITE-1214", "100.00").await;
    let mut submitted = state
        .inner
        .read()
        .await
        .reconciliation_queue
        .iter()
        .find(|item| item.match_id == match_id)
        .expect("queued item")
        .clone();
    submitted.matched_unit_id = Some(other_unit_id);
    let err = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![match_id.clone()],
            matches: vec![submitted],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .expect_err("other-site matched_unit_id must return 403");
    assert_eq!(err.0, StatusCode::FORBIDDEN);
    let inner = state.inner.read().await;
    assert!(inner.payment_receipts.is_empty());
    let item = inner
        .reconciliation_queue
        .iter()
        .find(|item| item.match_id == match_id)
        .expect("queued item");
    assert_eq!(item.status, ReconciliationStatus::Unmatched);
}

#[tokio::test]
async fn when_confirm_reconciliation_runs_for_duplicate_reimport_and_distinct_statement_then_receipt_counts_match(
) {
    let state = state_with(vec![]).await;

    let base_id = import_unmatched(&state, "TXN-BASE-000", "100.00").await;
    let base = state
        .inner
        .read()
        .await
        .reconciliation_queue
        .iter()
        .find(|m| m.match_id == base_id)
        .expect("base item")
        .clone();

    let make_match = |match_id: &str, txn_id: &str, amount: &str| {
        let mut m = base.clone();
        m.match_id = match_id.to_string();
        m.site_id = SITE.to_string();
        m.transaction.transaction_id = txn_id.to_string();
        m.transaction.amount = d(amount);
        m.transaction.sender_name = Some("Ahmet Yılmaz".to_string());
        m.transaction.reference_no = Some(txn_id.to_string());
        m.matched_unit_id = Some(UNIT.to_string());
        m.matched_block = Some("A".to_string());
        m.matched_unit_number = Some(14);
        m.matched_resident_name = Some("Ahmet Yılmaz".to_string());
        m.confidence_score = 100;
        m.status = ReconciliationStatus::PendingApproval;
        m.status_code = "ONAY_BEKLIYOR".to_string();
        m
    };

    // 1. Repeat within a file (two matches sharing TXN-20261115-001 for UNIT, 100.00) -> 1 receipt
    let m1 = make_match("MATCH-DUP-1", "TXN-20261115-001", "100.00");
    let m2 = make_match("MATCH-DUP-2", "TXN-20261115-001", "100.00");
    let _ = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![m1.match_id.clone(), m2.match_id.clone()],
            matches: vec![m1, m2],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .unwrap();
    assert_eq!(state.inner.read().await.payment_receipts.len(), 1);

    // 2. Re-import of same transaction ID -> no new receipt
    let m_reimport = make_match("MATCH-REIMPORT-1", "TXN-20261115-001", "100.00");
    let _ = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![m_reimport.match_id.clone()],
            matches: vec![m_reimport],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .unwrap();
    assert_eq!(state.inner.read().await.payment_receipts.len(), 1);

    // 3. Second statement with a different first row (TXN-20261116-001) -> new receipt (total 2)
    let m_second = make_match("MATCH-SECOND-1", "TXN-20261116-001", "100.00");
    let _ = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![m_second.match_id.clone()],
            matches: vec![m_second],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .unwrap();
    assert_eq!(state.inner.read().await.payment_receipts.len(), 2);

    // 4. Replayed transaction ID with a different amount -> 409 Conflict, still 2 receipts
    let m_mismatch = make_match("MATCH-MISMATCH-1", "TXN-20261115-001", "150.00");
    let err = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![m_mismatch.match_id.clone()],
            matches: vec![m_mismatch],
            optional_message: None,
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .unwrap_err();
    assert_eq!(err.0, StatusCode::CONFLICT);
    assert_eq!(state.inner.read().await.payment_receipts.len(), 2);
}

// covers: SC-09-10-22
#[tokio::test]
async fn when_a_batch_partly_fails_then_error_carries_settled_count_and_notification_summary() {
    let state = state_with(vec![due("partial-due", DebtorType::Tenant, "100.00")]).await;
    let first = import_unmatched(&state, "TXN-PARTIAL-1", "40.00").await;
    let second = import_unmatched(&state, "TXN-PARTIAL-2", "40.00").await;
    for id in [&first, &second] {
        assign(&state, id, SITE, UNIT, DebtorType::Tenant)
            .await
            .expect("assignment is accepted");
    }
    // A zero amount is refused at ingestion, after the first line has settled.
    for m in state.inner.write().await.reconciliation_queue.iter_mut() {
        if m.match_id == second {
            m.transaction.amount = Decimal::ZERO;
        }
    }
    let err = sitepulse_backend::handlers::confirm_reconciliation(
        axum::extract::State(state.clone()),
        sitepulse_backend::tenancy::TenantScope::platform(),
        axum::Json(ConfirmReconciliationRequest {
            site_id: SITE.to_string(),
            match_ids: vec![first, second],
            matches: Vec::new(),
            optional_message: Some("Ödemeniz alındı".to_string()),
            remember_sender_iban: None,
            owner_capital_match_ids: Vec::new(),
            debtor_assignments: Default::default(),
        }),
    )
    .await
    .expect_err("the second line fails");

    let response = axum::response::IntoResponse::into_response(err);
    let bytes = axum::body::to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("error body");
    let body: serde_json::Value = serde_json::from_slice(&bytes).expect("JSON error body");
    assert_eq!(body["error"]["code"], "BATCH_PARTLY_SETTLED");
    assert_eq!(body["error"]["details"]["settled_count"], 1);
    assert!(body["error"]["details"]["notification_summary"]
        .as_str()
        .is_some_and(|s| s.contains("bildirim")));
}

// covers: SC-07-02-10
#[tokio::test]
async fn when_parsing_compact_a_dash_1_with_numeric_block_id_then_route_resolves_unit_and_debt() {
    use tower::ServiceExt;

    let state = AppState::new();
    let site_id = "site-1970";
    let unit_id = "unit-1970-a1";
    let user_id = "user-1970-ayse";
    let block_id = "77";
    {
        let mut inner = state.inner.write().await;
        let mut site = inner.sites[0].clone();
        site.id = site_id.to_string();
        site.name = "Güneş Sitesi".to_string();
        site.slug = "gunes-1970".to_string();
        site.status = SiteStatus::Active;
        inner.sites.push(site);
        inner.blocks.push(BlockDto {
            id: block_id.to_string(),
            site_id: site_id.to_string(),
            block_name: "A Blok".to_string(),
            total_floors: 5,
        });
        let mut user = inner.users[0].clone();
        user.id = user_id.to_string();
        user.site_id = site_id.to_string();
        user.full_name = "Ayşe Kaya".to_string();
        user.email = "ayse1970@example.com".to_string();
        user.role = Role::HomeOwner;
        inner.users.push(user);
        inner.units.push(IndependentUnit {
            id: unit_id.to_string(),
            site_id: site_id.to_string(),
            block_id: block_id.to_string(),
            unit_number: 1,
            floor: 1,
            land_share: 100,
            owner_user_id: Some(user_id.to_string()),
            tenant_user_id: None,
            virtual_iban: None,
            house_type: None,
            monthly_tariff_override: None,
            created_on: None,
        });
        inner.dues.push(DuesLiability {
            id: "due-1970-a1".to_string(),
            unit_id: unit_id.to_string(),
            period: "Kasım 2026".to_string(),
            principal_amount: d("1520.00"),
            delay_penalty: Decimal::ZERO,
            total_amount: d("1520.00"),
            due_date: crate::support::site_today() + chrono::Days::new(10),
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
    }

    let app = sitepulse_backend::app::build_router(state.clone());
    let token = crate::support::token(&state, "mgr-1970", Role::SiteManager, site_id, None).await;
    let body = serde_json::json!({
        "site_id": site_id,
        "content": "2026-11-18;TR120001000000000000000001;A-1 Ayşe Kaya aidat;1500.00;REF-AUD5-001"
    });
    let resp = app
        .oneshot(
            Request::post("/api/v1/bank/statements/parse")
                .header("authorization", format!("Bearer {token}"))
                .header("content-type", "application/json")
                .body(Body::from(serde_json::to_vec(&body).expect("json body")))
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(resp.status(), StatusCode::OK);
    let bytes = axum::body::to_bytes(resp.into_body(), usize::MAX)
        .await
        .expect("body bytes");
    let parsed: ParseBankStatementResponse =
        serde_json::from_slice(&bytes).expect("parse response json");
    assert_eq!(parsed.matched_count, 1);
    assert_eq!(parsed.unmatched_count, 0);
    let item = &parsed.matches[0];
    assert_eq!(item.matched_unit_id.as_deref(), Some(unit_id));
    assert_eq!(item.matched_block.as_deref(), Some("A Blok"));
    assert_eq!(item.matched_unit_number, Some(1));
    assert_eq!(item.outstanding_balance, Some(d("1520.00")));
    assert_eq!(item.status, ReconciliationStatus::PendingApproval);
    assert!(
        !item.notes.as_deref().unwrap_or("").contains("₺0"),
        "unexpected zero-debt note: {:?}",
        item.notes
    );
}

// covers: SC-07-02-11
#[tokio::test]
async fn when_parsing_name_only_statement_line_then_route_leaves_it_unmatched_without_advance_note()
{
    use tower::ServiceExt;

    let state = AppState::new();
    let site_id = "site-1971";
    let unit_id = "unit-1971";
    let user_id = "user-1971";
    {
        let mut inner = state.inner.write().await;
        let mut site = inner.sites[0].clone();
        site.id = site_id.to_string();
        site.name = "Çınar Sitesi".to_string();
        site.slug = "cinar-1971".to_string();
        site.status = SiteStatus::Active;
        inner.sites.push(site);
        inner.blocks.push(BlockDto {
            id: "88".to_string(),
            site_id: site_id.to_string(),
            block_name: "A Blok".to_string(),
            total_floors: 5,
        });
        let mut user = inner.users[0].clone();
        user.id = user_id.to_string();
        user.site_id = site_id.to_string();
        user.full_name = "Ayşe Kaya".to_string();
        user.email = "ayse-name@example.com".to_string();
        user.role = Role::HomeOwner;
        inner.users.push(user);
        inner.units.push(IndependentUnit {
            id: unit_id.to_string(),
            site_id: site_id.to_string(),
            block_id: "88".to_string(),
            unit_number: 1,
            floor: 1,
            land_share: 100,
            owner_user_id: Some(user_id.to_string()),
            tenant_user_id: None,
            virtual_iban: None,
            house_type: None,
            monthly_tariff_override: None,
            created_on: None,
        });
    }

    let app = sitepulse_backend::app::build_router(state.clone());
    let token = crate::support::token(&state, "mgr-1971", Role::SiteManager, site_id, None).await;
    let body = serde_json::json!({
        "site_id": site_id,
        "content": "2026-11-18;TR120001000000000000000001;Ayşe Kaya aidat;1500.00;REF-NAME-ONLY"
    });
    let resp = app
        .oneshot(
            Request::post("/api/v1/bank/statements/parse")
                .header("authorization", format!("Bearer {token}"))
                .header("content-type", "application/json")
                .body(Body::from(serde_json::to_vec(&body).expect("json body")))
                .expect("request"),
        )
        .await
        .expect("response");
    let status = resp.status();
    let bytes = axum::body::to_bytes(resp.into_body(), usize::MAX)
        .await
        .expect("body bytes");
    assert_eq!(
        status,
        StatusCode::OK,
        "unexpected body: {}",
        String::from_utf8_lossy(&bytes)
    );
    let parsed: ParseBankStatementResponse =
        serde_json::from_slice(&bytes).expect("parse response json");
    assert_eq!(parsed.matched_count, 0);
    assert_eq!(parsed.unmatched_count, 1);
    let item = &parsed.matches[0];
    assert_eq!(item.status, ReconciliationStatus::Unmatched);
    assert_eq!(item.status_code, "ESLESTIRILEMEDI");
    assert!(item.matched_unit_id.is_none());
    assert_eq!(item.matched_resident_name.as_deref(), Some("Ayşe Kaya"));
    assert!(item.confidence_score < 70);
    assert!(item.outstanding_balance.is_none());
    let notes = item.notes.as_deref().unwrap_or("");
    assert!(!notes.contains("₺0") && !notes.contains("avans"), "{notes}");
    assert!(notes.contains("yalnızca isim"), "{notes}");
}

#[test]
fn find_unit_by_block_and_flat_handles_block_variants_and_rejects_empty() {
    use sitepulse_backend::services::ReconciliationService;

    let unit = IndependentUnit {
        id: "u-1".to_string(),
        site_id: "s-1".to_string(),
        block_id: "42".to_string(),
        unit_number: 1,
        floor: 1,
        land_share: 10,
        owner_user_id: None,
        tenant_user_id: None,
        virtual_iban: None,
        house_type: None,
        monthly_tariff_override: None,
        created_on: None,
    };
    let units = [unit];
    for block_name in ["A Blok", "A-Blok", "Blok A", "A Block"] {
        let blocks = vec![BlockDto {
            id: "42".to_string(),
            site_id: "s-1".to_string(),
            block_name: block_name.to_string(),
            total_floors: 3,
        }];
        let found = ReconciliationService::find_unit_by_block_and_flat(&units, &blocks, "A", 1);
        assert_eq!(
            found.map(|u| u.id.as_str()),
            Some("u-1"),
            "for {block_name}"
        );
    }
    let blocks = vec![BlockDto {
        id: "42".to_string(),
        site_id: "s-1".to_string(),
        block_name: "B Blok".to_string(),
        total_floors: 3,
    }];
    assert!(ReconciliationService::find_unit_by_block_and_flat(&units, &blocks, "A", 1).is_none());
    assert!(ReconciliationService::find_unit_by_block_and_flat(&units, &blocks, " ", 1).is_none());
}

#[tokio::test]
async fn when_partial_payment_is_confirmed_then_response_reports_applied_and_remaining_debt() {
    use tower::ServiceExt;

    let mut tenant_due = due("tenant-due", DebtorType::Tenant, "1250.50");
    tenant_due.delay_penalty = d("18.76");
    tenant_due.total_amount = d("1269.26");
    tenant_due.due_date = crate::support::site_today() - chrono::Days::new(10);
    tenant_due.penalty_accrued_through = Some(crate::support::site_today());
    tenant_due.status = DebtStatus::Overdue;
    let mut owner_capital_due = due("owner-due", DebtorType::Owner, "500.00");
    owner_capital_due.expense_type = ExpenseType::CapitalDues;

    let state = state_with(vec![tenant_due, owner_capital_due]).await;
    let match_id = import_unmatched(&state, "TXN-PARTIAL-1971", "1250.50").await;
    assign(&state, &match_id, SITE, UNIT, DebtorType::Tenant)
        .await
        .expect("assignment accepted");

    let app = sitepulse_backend::app::build_router(state.clone());
    let token = crate::support::token(&state, "mgr-site-1", Role::SiteManager, SITE, None).await;
    let payload = ConfirmReconciliationRequest {
        site_id: SITE.to_string(),
        match_ids: vec![match_id],
        matches: Vec::new(),
        optional_message: None,
        remember_sender_iban: None,
        owner_capital_match_ids: Vec::new(),
        debtor_assignments: Default::default(),
    };
    let req = Request::builder()
        .method("POST")
        .uri("/api/v1/bank/statements/confirm-reconciliation")
        .header("authorization", format!("Bearer {}", token))
        .header("content-type", "application/json")
        .body(Body::from(serde_json::to_vec(&payload).unwrap()))
        .unwrap();
    let resp = app.oneshot(req).await.unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let bytes = axum::body::to_bytes(resp.into_body(), usize::MAX)
        .await
        .unwrap();
    let res: ConfirmReconciliationResponse = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(res.total_amount_cleared, d("1250.50"));
    assert_eq!(res.total_debt_applied, Some(d("1250.50")));
    assert_eq!(res.total_remaining_debt, Some(d("18.76")));
    assert_eq!(res.total_advance_credited, Some(Decimal::ZERO));
}

#[tokio::test]
async fn when_overpayment_or_advance_is_confirmed_then_response_reports_advance_and_zero_remaining()
{
    let mut tenant_due = due("tenant-due", DebtorType::Tenant, "1250.50");
    tenant_due.delay_penalty = d("18.76");
    tenant_due.total_amount = d("1269.26");
    tenant_due.due_date = crate::support::site_today() - chrono::Days::new(10);
    tenant_due.penalty_accrued_through = Some(crate::support::site_today());
    tenant_due.status = DebtStatus::Overdue;

    let state = state_with(vec![tenant_due]).await;
    let overpay_id = import_unmatched(&state, "TXN-OVER-1971", "1500.00").await;
    assign(&state, &overpay_id, SITE, UNIT, DebtorType::Tenant)
        .await
        .expect("assignment accepted");
    let overpay_res = confirm(&state, &overpay_id)
        .await
        .expect("overpay succeeds");
    assert_eq!(overpay_res.total_amount_cleared, d("1500.00"));
    assert_eq!(overpay_res.total_debt_applied, Some(d("1269.26")));
    assert_eq!(overpay_res.total_remaining_debt, Some(Decimal::ZERO));
    assert_eq!(overpay_res.total_advance_credited, Some(d("230.74")));

    // An auto-matched transfer with no open debt credits the full amount to advance.
    let advance_id = import_unmatched(&state, "TXN-ADV-1971", "400.00").await;
    {
        let mut inner = state.inner.write().await;
        let item = inner
            .reconciliation_queue
            .iter_mut()
            .find(|m| m.match_id == advance_id)
            .expect("queued transfer");
        item.matched_unit_id = Some(UNIT.to_string());
        item.matched_block = Some("A".to_string());
        item.matched_unit_number = Some(14);
        item.status = ReconciliationStatus::PendingApproval;
        item.status_code = "ONAY_BEKLIYOR".to_string();
    }
    let adv_res = confirm(&state, &advance_id)
        .await
        .expect("advance succeeds");
    assert_eq!(adv_res.total_amount_cleared, d("400.00"));
    assert_eq!(adv_res.total_debt_applied, Some(Decimal::ZERO));
    assert_eq!(adv_res.total_remaining_debt, Some(Decimal::ZERO));
    assert_eq!(adv_res.total_advance_credited, Some(d("400.00")));
}
