//! Issue #1448: the resident "Dekontlar" list shows every collected payment of
//! the unit once, with its receipt number, whatever channel collected it.

use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::*;
use sitepulse_backend::state::AppState;

const UNIT: &str = "d-14";
const OWNER: &str = "usr-home-owner-1";
const OWNER_PERSON: i64 = 9101;
const TENANT: &str = "usr-tenant-1448";
const TENANT_PERSON: i64 = 9102;

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

/// d-14 let to a tenant, owing one owner and one tenant charge, with an empty ledger.
async fn let_unit() -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner.homeowner_payments.clear();
        inner.reconciliation_queue.clear();
        let mut tenant = inner.users.iter().find(|u| u.id == OWNER).unwrap().clone();
        tenant.id = TENANT.to_string();
        tenant.email = "tenant1448@test.example".to_string();
        tenant.full_name = "Zeynep Kaya".to_string();
        tenant.person_id = Some(TENANT_PERSON);
        inner.users.push(tenant);
        inner
            .users
            .iter_mut()
            .find(|u| u.id == OWNER)
            .unwrap()
            .person_id = Some(OWNER_PERSON);
        inner
            .units
            .iter_mut()
            .find(|u| u.id == UNIT)
            .unwrap()
            .tenant_user_id = Some(TENANT.to_string());
        let today = crate::support::site_today();
        let due = |id: &str, debtor_type: DebtorType, person: i64| DuesLiability {
            id: id.to_string(),
            unit_id: UNIT.to_string(),
            period: "Eylül 2026".to_string(),
            principal_amount: d("1000.00"),
            delay_penalty: Decimal::ZERO,
            total_amount: d("1000.00"),
            due_date: today,
            status: DebtStatus::Pending,
            paid_principal: Decimal::ZERO,
            paid_penalty: Decimal::ZERO,
            debtor_type,
            expense_type: ExpenseType::OperationalDues,
            penalty_accrued_through: None,
            grace_days: 0,
            effective_due_date: None,
            liable_person_id: Some(person),
        };
        inner.dues = vec![
            due("own-1448", DebtorType::Owner, OWNER_PERSON),
            due("ten-1448", DebtorType::Tenant, TENANT_PERSON),
        ];
    }
    state
}

/// The dashboard served to `user`.
async fn dashboard(state: &AppState, user: &str, role: Role) -> serde_json::Value {
    let token =
        sitepulse_backend::auth::issue_token(user, "u@test.example", role, "site-1", Some(UNIT))
            .unwrap();
    let mut claims = sitepulse_backend::auth::verify_token(&token).unwrap();
    claims.role = role;
    let res = axum::response::IntoResponse::into_response(
        sitepulse_backend::handlers::get_resident_dashboard(
            axum::extract::Path(UNIT.to_string()),
            axum::extract::State(state.clone()),
            sitepulse_backend::authorization::AuthzContext {
                claims,
                permissions: Permission::permissions_for_role(role),
                request_id: "resident-receipts-test".to_string(),
                stepped_up: false,
            },
        )
        .await,
    );
    assert_eq!(res.status(), axum::http::StatusCode::OK);
    let body = axum::body::to_bytes(res.into_body(), usize::MAX)
        .await
        .unwrap();
    serde_json::from_slice(&body).unwrap()
}

/// The credit rows the dashboard serves to `user`.
async fn paid_rows(state: &AppState, user: &str, role: Role) -> Vec<serde_json::Value> {
    dashboard(state, user, role).await["transactions"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|t| t["is_credit"] == true)
        .cloned()
        .collect()
}

fn receipt_numbers(rows: &[serde_json::Value]) -> Vec<String> {
    rows.iter()
        .map(|r| r["receipt_number"].as_str().unwrap_or("-").to_string())
        .collect()
}

async fn pay_at_the_desk(state: &AppState, role: DebtorType, channel: PaymentChannel) -> String {
    PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some("site-1".to_string()),
            unit_id: UNIT.to_string(),
            amount: d("1000.00"),
            payer_name: "Zeynep Kaya".to_string(),
            payer_role: role,
            payer_person_id: Some(match role {
                DebtorType::Owner => OWNER_PERSON,
                _ => TENANT_PERSON,
            }),
            payment_channel: channel,
            ..Default::default()
        })
        .await
        .unwrap()
        .receipt_number
}

// covers: SC-09-04-11
#[tokio::test]
async fn when_a_card_payment_is_captured_then_dekontlar_lists_its_receipt_once() {
    let state = let_unit().await;
    let service = CardPaymentService::new(state.clone());
    let intent = service
        .create_intent(
            UNIT,
            CreatePaymentIntentRequest {
                amount: d("1000.00"),
                ..Default::default()
            },
            Some("TENANT"),
            TENANT,
        )
        .await
        .unwrap();
    let number = service
        .apply_provider_event(ProviderWebhookEvent {
            provider: intent.provider.clone(),
            provider_ref: intent.provider_ref.clone(),
            status: "CAPTURED".to_string(),
            amount: intent.amount,
            fee_amount: None,
            three_ds_status: Some("Y".to_string()),
            failure_reason: None,
        })
        .await
        .unwrap()
        .receipt_number
        .unwrap();

    let rows = paid_rows(&state, TENANT, Role::HomeResident).await;
    assert_eq!(receipt_numbers(&rows), vec![number]);
    assert_eq!(rows[0]["title"], "Kart ile Aidat Ödemesi");
}

// covers: SC-09-04-11
#[tokio::test]
async fn when_cash_or_transfer_is_recorded_then_dekontlar_lists_each_receipt_once() {
    let state = let_unit().await;
    let cash = pay_at_the_desk(&state, DebtorType::Tenant, PaymentChannel::ManualCash).await;
    let transfer = pay_at_the_desk(&state, DebtorType::Tenant, PaymentChannel::BankTransfer).await;

    let mut listed = receipt_numbers(&paid_rows(&state, TENANT, Role::HomeResident).await);
    listed.sort();
    assert_eq!(listed, vec![cash, transfer]);
}

// covers: SC-09-04-11
#[tokio::test]
async fn when_cash_is_recorded_through_the_site_payment_endpoint_then_its_row_has_the_receipt() {
    let state = let_unit().await;
    let scope = sitepulse_backend::tenancy::TenantScope::site("site-1");
    let (_, axum::Json(res)) = sitepulse_backend::handlers::record_homeowner_payment(
        axum::extract::State(state.clone()),
        scope,
        axum::Json(RecordHomeownerPaymentRequest {
            unit_id: UNIT.to_string(),
            amount: d("1000.00"),
            payment_method: PaymentChannel::ManualCash,
            reference_code: None,
            note: None,
            homeowner_name: Some("Zeynep Kaya".to_string()),
        }),
    )
    .await
    .unwrap();

    let rows = paid_rows(&state, OWNER, Role::SiteManager).await;
    assert_eq!(receipt_numbers(&rows), vec![res.payment_id]);
}

// covers: SC-09-04-12
#[tokio::test]
async fn when_a_payment_is_reversed_then_dekontlar_no_longer_shows_it_as_paid() {
    let state = let_unit().await;
    let number = pay_at_the_desk(&state, DebtorType::Tenant, PaymentChannel::ManualCash).await;
    let token = sitepulse_backend::auth::issue_token(
        "usr-admin-1448",
        "a@test.example",
        Role::SiteManager,
        "site-1",
        None,
    )
    .unwrap();
    let mut claims = sitepulse_backend::auth::verify_token(&token).unwrap();
    claims.role = Role::SiteManager;
    claims.site_id = "site-1".to_string();
    PaymentTrackingService::new(state.clone())
        .reverse_payment(
            ReversePaymentRequest {
                site_id: Some("site-1".to_string()),
                receipt: number,
                reason: "Recorded on the wrong unit".to_string(),
            },
            &sitepulse_backend::authorization::AuthzContext {
                claims,
                permissions: Permission::permissions_for_role(Role::SiteManager),
                request_id: "resident-receipts-test".to_string(),
                stepped_up: true,
            },
        )
        .await
        .unwrap();

    assert!(paid_rows(&state, TENANT, Role::HomeResident)
        .await
        .is_empty());
}

// covers: SC-09-04-13
#[tokio::test]
async fn when_owner_and_tenant_both_pay_then_each_sees_only_their_own_receipt() {
    let state = let_unit().await;
    let owners = pay_at_the_desk(&state, DebtorType::Owner, PaymentChannel::ManualCash).await;
    let tenants = pay_at_the_desk(&state, DebtorType::Tenant, PaymentChannel::ManualCash).await;

    let owner_rows = paid_rows(&state, OWNER, Role::HomeOwner).await;
    let tenant_rows = paid_rows(&state, TENANT, Role::HomeResident).await;
    assert_eq!(receipt_numbers(&owner_rows), vec![owners]);
    assert_eq!(receipt_numbers(&tenant_rows), vec![tenants]);
}

/// Delivers a signed bank webhook of ₺1,000 to the unit's virtual IBAN.
async fn transfer_from(state: &mut AppState, sender: &str) -> String {
    let secret = format!("receipts-webhook-{}", uuid::Uuid::new_v4());
    state.settings.bank_webhook_secret = Some(secret.clone());
    let virtual_iban = state
        .inner
        .read()
        .await
        .units
        .iter()
        .find(|u| u.id == UNIT)
        .and_then(|u| u.virtual_iban.clone())
        .unwrap();
    let body = serde_json::to_vec(&BankIncomingWebhookRequest {
        transaction_id: "TXN-1448".to_string(),
        virtual_iban,
        amount: d("1000.00"),
        currency: Some("TRY".to_string()),
        sender_name: Some(sender.to_string()),
        sender_iban: None,
        description: Some("Eylül 2026 aidatı".to_string()),
        value_date: None,
        signature: None,
    })
    .unwrap();
    let mut headers = axum::http::HeaderMap::new();
    headers.insert(
        sitepulse_backend::handlers::BANK_WEBHOOK_SIGNATURE_HEADER,
        sitepulse_backend::auth::sign_webhook_body(&secret, &body)
            .parse()
            .unwrap(),
    );
    let (_, axum::Json(res)) = sitepulse_backend::handlers::handle_bank_incoming_webhook(
        axum::extract::State(state.clone()),
        headers,
        axum::body::Bytes::from(body),
    )
    .await
    .unwrap();

    res.receipt_id
}

// covers: SC-09-04-11
#[tokio::test]
async fn when_a_bank_transfer_arrives_by_webhook_then_its_receipt_is_listed_exactly_once() {
    let mut state = let_unit().await;
    let number = transfer_from(&mut state, "Zeynep Kaya").await;

    let rows = paid_rows(&state, TENANT, Role::HomeResident).await;
    assert_eq!(receipt_numbers(&rows), vec![number]);
    assert_eq!(rows[0]["title"], "FAST ile Aidat Ödemesi");
}

// covers: SC-09-04-13
#[tokio::test]
async fn when_a_relative_transfers_the_money_then_only_the_debtor_sees_the_receipt() {
    let mut state = let_unit().await;
    state
        .inner
        .write()
        .await
        .dues
        .retain(|due| due.id == "ten-1448");
    let number = transfer_from(&mut state, "Mehmet Demir").await;

    let tenant_rows = paid_rows(&state, TENANT, Role::HomeResident).await;
    assert_eq!(receipt_numbers(&tenant_rows), vec![number]);
    assert!(paid_rows(&state, OWNER, Role::HomeOwner).await.is_empty());
}

// covers: SC-09-04-13
#[tokio::test]
async fn when_an_unnamed_advance_predates_the_holder_then_the_successor_does_not_see_it() {
    let mut state = let_unit().await;
    state.inner.write().await.dues.clear();
    transfer_from(&mut state, "Mehmet Demir").await;
    {
        let mut inner = state.inner.write().await;
        let next_week = crate::support::site_today() + chrono::Days::new(7);
        inner.unit_occupancies.insert(
            UNIT.to_string(),
            vec![OccupancyHistoryItem {
                id: 1,
                unit_id: 14,
                person_id: TENANT_PERSON,
                person_name: "Zeynep Kaya".to_string(),
                person_phone: None,
                person_email: None,
                role: DebtorType::Tenant,
                start_date: next_week.to_string(),
                end_date: None,
                is_active: true,
                created_at: chrono::DateTime::UNIX_EPOCH,
                exit_balance: Decimal::ZERO,
                notes: None,
            }],
        );
    }

    assert!(paid_rows(&state, TENANT, Role::HomeResident)
        .await
        .is_empty());
}

// covers: SC-09-04-10
#[tokio::test]
async fn when_a_jointly_liable_charge_is_paid_unnamed_then_the_joint_owner_cannot_read_it() {
    let mut state = let_unit().await;
    {
        let mut inner = state.inner.write().await;
        inner.dues.retain(|due| due.id == "ten-1448");
        inner.joint_liability_owners.insert(
            "ten-1448".to_string(),
            vec![JointLiabilityOwner {
                person_id: OWNER_PERSON,
                tenant_person_id: Some(TENANT_PERSON),
                start_date: crate::support::site_today(),
                end_date: None,
            }],
        );
    }
    let number = transfer_from(&mut state, "Mehmet Demir").await;

    let tenant_rows = paid_rows(&state, TENANT, Role::HomeResident).await;
    assert_eq!(receipt_numbers(&tenant_rows), vec![number]);
    assert!(paid_rows(&state, OWNER, Role::HomeOwner).await.is_empty());
}

/// Books an advance offset of ₺100 against `due_id` in the in-memory read model.
async fn offset_advance_against(state: &AppState, due_id: &str) {
    let mut inner = state.inner.write().await;
    let mut due = inner.dues.iter().find(|d| d.id == due_id).unwrap().clone();
    due.status = DebtStatus::Paid;
    ledger_application::record_offset_match(&mut inner, "site-1", UNIT, &due, d("100.00"));
}

// covers: SC-09-04-13
#[tokio::test]
async fn when_an_advance_settles_a_jointly_liable_charge_then_the_joint_owner_sees_no_row() {
    let state = let_unit().await;
    state.inner.write().await.joint_liability_owners.insert(
        "ten-1448".to_string(),
        vec![JointLiabilityOwner {
            person_id: OWNER_PERSON,
            tenant_person_id: Some(TENANT_PERSON),
            start_date: crate::support::site_today(),
            end_date: None,
        }],
    );
    offset_advance_against(&state, "ten-1448").await;

    assert_eq!(paid_rows(&state, TENANT, Role::HomeResident).await.len(), 1);
    assert!(paid_rows(&state, OWNER, Role::HomeOwner).await.is_empty());
}

// covers: SC-09-04-11
#[tokio::test]
async fn when_an_offset_is_newer_than_a_receipt_then_it_is_listed_first() {
    let state = let_unit().await;
    let number = pay_at_the_desk(&state, DebtorType::Tenant, PaymentChannel::ManualCash).await;
    for receipt in &mut state.inner.write().await.payment_receipts {
        receipt.issued_at = chrono::DateTime::UNIX_EPOCH;
    }
    offset_advance_against(&state, "ten-1448").await;

    let rows = paid_rows(&state, TENANT, Role::HomeResident).await;
    assert_eq!(receipt_numbers(&rows), vec!["-".to_string(), number]);
}

/// What the dashboard says is owed: due ids, debit row ids, total and advance.
fn debt_view(view: &serde_json::Value) -> (Vec<String>, Vec<String>, Decimal, Decimal) {
    let ids = |rows: &serde_json::Value, debit_only: bool| -> Vec<String> {
        rows.as_array()
            .unwrap()
            .iter()
            .filter(|r| !debit_only || r["is_credit"] == false)
            .map(|r| r["id"].as_str().unwrap().to_string())
            .collect()
    };
    let money = |key: &str| d(view[key].as_str().unwrap());
    (
        ids(&view["dues"], false),
        ids(&view["transactions"], true),
        money("total_debt"),
        money("advance_payment"),
    )
}

/// The let unit with a different advance held for the owner and the tenant,
/// and an overdue owner charge.
async fn let_unit_with_advances() -> AppState {
    let state = let_unit().await;
    {
        let mut inner = state.inner.write().await;
        inner.advance_balances.insert(
            UNIT.to_string(),
            UnitAdvance {
                owner: d("70.00"),
                tenant: d("30.00"),
            },
        );
        let owner_due = inner.dues.iter_mut().find(|x| x.id == "own-1448").unwrap();
        owner_due.status = DebtStatus::Overdue;
        owner_due.due_date = crate::support::site_today() - chrono::Duration::days(90);
    }
    state
}

// covers: SC-13-10-10
#[tokio::test]
async fn when_a_tenant_reads_the_dashboard_then_no_owner_figure_is_shown() {
    let state = let_unit_with_advances().await;

    let view = dashboard(&state, TENANT, Role::HomeResident).await;

    let (dues, debits, total, advance) = debt_view(&view);
    assert_eq!(dues, ["ten-1448"]);
    assert_eq!(debits, ["ten-1448"]);
    assert_eq!(total, d("1000.00"));
    assert_eq!(advance, d("30.00"));
    assert_eq!(view["is_overdue"], false);
}

// covers: SC-13-10-10
#[tokio::test]
async fn when_an_owner_reads_the_dashboard_then_no_tenant_figure_is_shown() {
    let state = let_unit_with_advances().await;

    let view = dashboard(&state, OWNER, Role::HomeOwner).await;

    let (dues, debits, total, advance) = debt_view(&view);
    assert_eq!(dues, ["own-1448"]);
    assert!(
        debits.iter().all(|id| id.starts_with("own-1448")),
        "{debits:?}"
    );
    assert!(
        total > d("1000.00"),
        "own charge with its late fee: {total}"
    );
    assert_eq!(advance, d("70.00"));
    assert_eq!(view["is_overdue"], true);
}

// covers: SC-13-10-10
#[tokio::test]
async fn when_a_household_member_reads_the_dashboard_then_the_tenants_figures_are_shown() {
    let state = let_unit_with_advances().await;

    let view = dashboard(&state, "usr-household-1463", Role::HomeResident).await;

    let (dues, _, total, advance) = debt_view(&view);
    assert_eq!(dues, ["ten-1448"]);
    assert_eq!(total, d("1000.00"));
    assert_eq!(advance, d("30.00"));
}

// covers: SC-13-10-10
#[tokio::test]
async fn when_staff_read_the_dashboard_then_the_whole_unit_is_shown() {
    let state = let_unit_with_advances().await;

    let view = dashboard(&state, "usr-site-manager-1", Role::SiteManager).await;

    let (dues, _, total, advance) = debt_view(&view);
    assert_eq!(dues, ["own-1448", "ten-1448"]);
    assert!(total > d("2000.00"), "{total}");
    assert_eq!(advance, d("100.00"));
}

// covers: SC-13-10-11
#[tokio::test]
async fn when_an_owner_is_jointly_liable_then_the_tenant_charge_stays_out_of_their_totals() {
    let state = let_unit().await;
    state.inner.write().await.joint_liability_owners.insert(
        "ten-1448".to_string(),
        vec![JointLiabilityOwner {
            person_id: OWNER_PERSON,
            tenant_person_id: Some(TENANT_PERSON),
            start_date: crate::support::site_today(),
            end_date: None,
        }],
    );

    let view = dashboard(&state, OWNER, Role::HomeOwner).await;

    let (dues, _, total, _) = debt_view(&view);
    assert_eq!(dues, ["own-1448"]);
    assert_eq!(total, d("1000.00"));
    assert_eq!(view["jointly_liable_total"], "1000.00");
    let tenant = dashboard(&state, TENANT, Role::HomeResident).await;
    assert_eq!(
        d(tenant["jointly_liable_total"].as_str().unwrap()),
        Decimal::ZERO
    );
}

// covers: SC-13-10-10
#[tokio::test]
async fn when_a_tenant_reads_the_dashboard_then_the_owners_capital_balance_is_hidden() {
    let state = let_unit().await;
    {
        let mut inner = state.inner.write().await;
        let project: CapitalProject = serde_json::from_value(serde_json::json!({
            "id": "cproj-1463",
            "site_id": "site-1",
            "title": "Roof",
            "category": CapitalProjectCategory::Elevator,
            "total_budget": "12000.00",
            "allocation_basis": AllocationBasis::ByLandShare,
            "target_start_date": crate::support::site_today(),
            "status": CapitalProjectStatus::Active,
            "collected_amount": "0.00",
            "disbursed_amount": "0.00",
            "remaining_fund_balance": "0.00",
            "total_units_count": 1,
            "installments_count": 1,
        }))
        .expect("project");
        inner.capital_projects = vec![project];
        let owner_due = inner.dues.iter_mut().find(|x| x.id == "own-1448").unwrap();
        owner_due.expense_type = ExpenseType::CapitalDues;
        owner_due.period = "Roof: Taksit 1".to_string();
        inner
            .capital_due_links
            .insert("own-1448".to_string(), "cproj-1463".to_string());
    }

    let staff = dashboard(&state, "usr-site-manager-1", Role::SiteManager).await;
    assert_eq!(staff["capital_dues"].as_array().unwrap().len(), 1);

    // A tenant signed in under the owner role still holds the unit as tenant.
    let view = dashboard(&state, TENANT, Role::HomeOwner).await;

    assert_eq!(view["capital_dues"].as_array().unwrap().len(), 0);
}

fn claims_of(user: &str, role: Role) -> sitepulse_backend::auth::Claims {
    let token = sitepulse_backend::auth::issue_token(user, "", role, "site-1", None).unwrap();
    let mut claims = sitepulse_backend::auth::verify_token(&token).unwrap();
    claims.role = role;
    claims.site_id = "site-1".to_string();
    claims
}

// covers: SC-07-16-05
#[tokio::test]
async fn when_the_owner_pays_the_tenants_debt_then_the_tenant_can_read_the_receipt() {
    let state = let_unit().await;
    state.inner.write().await.joint_liability_owners.insert(
        "ten-1448".to_string(),
        vec![JointLiabilityOwner {
            person_id: OWNER_PERSON,
            tenant_person_id: Some(TENANT_PERSON),
            start_date: crate::support::site_today(),
            end_date: Some(crate::support::site_today()),
        }],
    );
    let paid = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some("site-1".to_string()),
            unit_id: UNIT.to_string(),
            amount: d("100.00"),
            payer_name: "Owner".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            settles_tenant_joint_liability: true,
            ..Default::default()
        })
        .await
        .unwrap();
    assert_eq!(paid.on_behalf_of_person_id, Some(TENANT_PERSON));
    sitepulse_backend::authorization::resource(
        &state,
        &claims_of(TENANT, Role::HomeResident),
        "receipt",
        &paid.receipt_number,
    )
    .await
    .expect("the debtor reads the proof that her debt was paid");
}

// covers: SC-01-05-02
#[tokio::test]
async fn when_the_owner_pays_the_tenants_debt_then_the_tenants_row_names_the_payer() {
    let state = let_unit().await;
    state.inner.write().await.joint_liability_owners.insert(
        "ten-1448".to_string(),
        vec![JointLiabilityOwner {
            person_id: OWNER_PERSON,
            tenant_person_id: Some(TENANT_PERSON),
            start_date: crate::support::site_today(),
            end_date: Some(crate::support::site_today()),
        }],
    );
    PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some("site-1".to_string()),
            unit_id: UNIT.to_string(),
            amount: d("100.00"),
            payer_name: "Owner".to_string(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            settles_tenant_joint_liability: true,
            ..Default::default()
        })
        .await
        .unwrap();

    let view = dashboard(&state, TENANT, Role::HomeResident).await;

    let row = view["transactions"]
        .as_array()
        .expect("transactions")
        .iter()
        .find(|row| row["is_credit"] == true)
        .expect("the paid row");
    assert!(
        row["subtitle"]
            .as_str()
            .is_some_and(|text| text.ends_with("Ödeyen: Owner")),
        "row {row}"
    );
}

// covers: SC-07-16-06
#[tokio::test]
async fn when_the_accountant_picks_a_debt_then_the_flats_debts_are_listed() {
    let state = let_unit().await;
    let claims = claims_of("usr-accountant-1780", Role::Accountant);
    let listed = sitepulse_backend::handlers::list_correction_debts(
        axum::extract::State(state),
        sitepulse_backend::authorization::AuthzContext {
            claims,
            permissions: Permission::permissions_for_role(Role::Accountant),
            request_id: "correction-debts".to_string(),
            stepped_up: false,
        },
        axum::extract::Query(sitepulse_backend::handlers::CorrectionDebtsQuery {
            unit_id: UNIT.to_string(),
        }),
    )
    .await
    .expect("debts");
    assert!(listed.0.receipts.is_empty());
    assert!(listed
        .0
        .debtors
        .iter()
        .flat_map(|debtor| &debtor.open_items)
        .any(|item| item.due_id == "ten-1448"));
}

// covers: SC-13-10-13
#[tokio::test]
async fn when_an_owner_has_two_flats_then_the_dashboard_lists_both_with_their_debts() {
    let state = let_unit().await;
    {
        let mut inner = state.inner.write().await;
        let mut second = inner.units.iter().find(|u| u.id == UNIT).unwrap().clone();
        second.id = "d-99".to_string();
        second.unit_number = 99;
        second.owner_user_id = Some(OWNER.to_string());
        second.tenant_user_id = None;
        inner.units.push(second);
        inner
            .units
            .iter_mut()
            .find(|u| u.id == UNIT)
            .unwrap()
            .owner_user_id = Some(OWNER.to_string());
        let mut due = inner
            .dues
            .iter()
            .find(|x| x.id == "own-1448")
            .unwrap()
            .clone();
        due.id = "own-99".to_string();
        due.unit_id = "d-99".to_string();
        inner.dues.push(due);
        inner.joint_liability_owners.insert(
            "ten-1448".to_string(),
            vec![JointLiabilityOwner {
                person_id: OWNER_PERSON,
                tenant_person_id: Some(TENANT_PERSON),
                start_date: crate::support::site_today(),
                end_date: None,
            }],
        );
    }

    let view = dashboard(&state, OWNER, Role::HomeOwner).await;

    let listed: Vec<(&str, Decimal)> = view["my_units"]
        .as_array()
        .unwrap()
        .iter()
        .map(|u| {
            (
                u["unit_id"].as_str().unwrap(),
                d(u["outstanding"].as_str().unwrap()),
            )
        })
        .collect();
    assert!(listed.contains(&(UNIT, d("1000.00"))), "{listed:?}");
    assert!(listed.contains(&("d-99", d("1000.00"))), "{listed:?}");
    let flat = |id: &str| {
        view["my_units"]
            .as_array()
            .unwrap()
            .iter()
            .find(|u| u["unit_id"] == id)
            .unwrap()
            .clone()
    };
    // The tenant's open charge is named beside the owner's own debt, not in it.
    assert_eq!(
        d(flat(UNIT)["jointly_liable"].as_str().unwrap()),
        d(view["jointly_liable_total"].as_str().unwrap())
    );
    assert!(d(flat(UNIT)["jointly_liable"].as_str().unwrap()) > Decimal::ZERO);
    assert_eq!(
        d(flat("d-99")["jointly_liable"].as_str().unwrap()),
        Decimal::ZERO
    );
    assert!(flat("d-99")["oldest_due_date"].is_string());

    let tenant = dashboard(&state, TENANT, Role::HomeResident).await;
    assert!(tenant["my_units"].as_array().unwrap().is_empty());
}

// covers: SC-08-03-05
#[tokio::test]
async fn when_a_tenant_leaves_then_their_advance_does_not_pass_to_the_next_tenant() {
    let state = let_unit_with_advances().await;
    let mut inner = state.inner.write().await;

    inner.hold_role_advance(UNIT, &TENANT_PERSON.to_string(), "TENANT");

    assert_eq!(inner.advance_of(UNIT, "TENANT"), Decimal::ZERO);
    assert_eq!(
        inner.held_advance_of(UNIT, &TENANT_PERSON.to_string(), "TENANT"),
        d("30.00")
    );
    assert_eq!(inner.advance_of(UNIT, "OWNER"), d("70.00"));
}

// covers: SC-09-03-91
#[tokio::test]
async fn only_a_charge_past_its_due_day_is_labelled_late() {
    let state = let_unit().await;
    {
        let mut inner = state.inner.write().await;
        let today = crate::support::site_today();
        inner.dues[0].due_date = today - chrono::Days::new(20);
        inner.dues[0].status = DebtStatus::Overdue;
        inner.dues[1].due_date = today + chrono::Days::new(20);
    }

    let body = dashboard(&state, "usr-site-manager-1", Role::SiteManager).await;
    let subtitle = |id: &str| {
        body["transactions"]
            .as_array()
            .unwrap()
            .iter()
            .find(|row| row["id"] == id)
            .map(|row| row["subtitle"].clone())
    };

    assert_eq!(subtitle("own-1448"), Some("Gecikmeli Aidat Borcu".into()));
    assert_eq!(subtitle("ten-1448"), Some("Ödeme Bekleniyor".into()));
}
