//! HTTP acceptance tests for the resident statement route (Issue #295, SPEC-007 R2).
//!
//! The statement is a historical record, so a former owner or tenant whose only
//! remaining tie to the unit is an unpaid charge keeps read access to it, and the
//! response carries only their own section. Every other unit route keeps the
//! current-relationship rule.

use crate::support;

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use axum::Router;
use chrono::{Days, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::services::finance_common::site_today;
use sitepulse_backend::{app::build_router, models::*, state::AppState};
use tower::ServiceExt;

const SITE: &str = "site-1";
const UNIT: &str = "d-14";

fn d(value: &str) -> Decimal {
    Decimal::from_str_exact(value).expect("decimal literal")
}

fn person(id: &str, person_id: i64, name: &str, role: Role) -> User {
    User {
        id: id.to_string(),
        site_id: SITE.to_string(),
        full_name: name.to_string(),
        email: format!("{id}@sitepulse.local"),
        phone: "05550000000".to_string(),
        password_hash: None,
        role,
        must_change_password: false,
        auth_provider: AuthProvider::Local,
        google_sub: None,
        avatar_url: None,
        created_at: Utc::now(),
        person_id: Some(person_id),
    }
}

fn due(
    due_id: &str,
    liable_person_id: i64,
    debtor_type: DebtorType,
    period: &str,
    today: chrono::NaiveDate,
) -> DuesLiability {
    DuesLiability {
        id: due_id.to_string(),
        unit_id: UNIT.to_string(),
        period: period.to_string(),
        principal_amount: d("1016.13"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1016.13"),
        due_date: today - Days::new(30),
        status: DebtStatus::Pending,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: Some(today),
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: Some(liable_person_id),
    }
}

/// An approved correction on `due_id`, attributed to whoever that liability
/// names as liable.
fn correction(
    id: i64,
    due_id: &str,
    debtor_type: DebtorType,
    period: &str,
    reason: &str,
) -> sitepulse_backend::models::AccrualCorrection {
    sitepulse_backend::models::AccrualCorrection {
        id,
        site_id: SITE.to_string(),
        unit_id: UNIT.to_string(),
        due_id: due_id.to_string(),
        period: period.to_string(),
        debtor_type: debtor_type.as_str().to_string(),
        kind: sitepulse_backend::models::CORRECTION_CANCEL.to_string(),
        amount: d("900.00"),
        new_due_date: None,
        new_debtor_type: None,
        reason: reason.to_string(),
        requested_by: "usr-site-manager-1".to_string(),
        requested_at: Utc::now(),
        status: sitepulse_backend::models::REQUEST_APPROVED.to_string(),
        decided_by: Some("usr-site-manager-2".to_string()),
        decided_at: Some(Utc::now()),
        decision_note: None,
        principal_before: Some(d("900.00")),
        penalty_before: None,
        paid_before: None,
        penalty_reversed: None,
        advance_credited: None,
        replacement_due_id: None,
        replacement_shares: Vec::new(),
        replacement_due_ids: Vec::new(),
        self_approved: false,
        occupancy_origin: false,
    }
}

/// Unit A-14 after Dan Yılmaz moved out: the unit is vacant, Ben Kaya owns it,
/// and Dan still owes his October tenant share.
pub(crate) async fn state_after_move_out() -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .retain(|due| !sitepulse_backend::auth::same_id(&due.unit_id, UNIT));
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner
            .users
            .push(person("person-102", 102, "Ben Kaya", Role::HomeOwner));
        inner
            .users
            .push(person("person-201", 201, "Dan Yılmaz", Role::HomeResident));
        inner
            .users
            .push(person("person-202", 202, "Mert Kılıç", Role::HomeResident));
        inner.users.push(person(
            "person-203",
            203,
            "Selin Arslan",
            Role::HomeResident,
        ));
        let today = site_today(&inner, SITE);
        let unit = inner
            .units
            .iter_mut()
            .find(|unit| unit.id == UNIT)
            .expect("fixture unit");
        unit.owner_user_id = Some("person-102".to_string());
        unit.tenant_user_id = None;
        inner.dues.push(due(
            "due-dan-oct",
            201,
            DebtorType::Tenant,
            "Ekim 2026",
            today,
        ));
        // Another tenant of this site still owes a charge carrying an approved
        // correction: Dan was a tenant too, but the correction is not his.
        inner.dues.push(due(
            "due-selin-dec",
            203,
            DebtorType::Tenant,
            "Aralık 2026",
            today,
        ));
        inner.finance.corrections.push(correction(
            9101,
            "due-selin-dec",
            DebtorType::Tenant,
            "Aralık 2026",
            "other-tenant-reason",
        ));
    }
    state
}

/// Unit A-14 after Mert Kılıç replaced Dan Yılmaz: Mert is the tenant now and
/// owes November, while Dan still owes his October share.
async fn state_after_tenant_replacement() -> AppState {
    let state = state_after_move_out().await;
    {
        let mut inner = state.inner.write().await;
        let today = site_today(&inner, SITE);
        inner
            .units
            .iter_mut()
            .find(|unit| unit.id == UNIT)
            .expect("fixture unit")
            .tenant_user_id = Some("person-202".to_string());
        let mut november = due("due-mert-nov", 202, DebtorType::Tenant, "Kasım 2026", today);
        november.principal_amount = d("800.00");
        november.total_amount = d("800.00");
        inner.dues.push(november);
    }
    state
}

/// Unit A-14 after Ben Kaya sold it to Gül Tanrıverdi on 2026-12-20 with Dan
/// still renting: Ben owes his December owner share, Gül owns the unit now, and
/// Dan owes his December tenant share.
async fn state_after_sale() -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .retain(|due| !sitepulse_backend::auth::same_id(&due.unit_id, UNIT));
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner
            .users
            .push(person("person-102", 102, "Ben Kaya", Role::HomeOwner));
        inner
            .users
            .push(person("person-201", 201, "Dan Yılmaz", Role::HomeResident));
        inner
            .users
            .push(person("person-300", 300, "Gül Tanrıverdi", Role::HomeOwner));
        let today = site_today(&inner, SITE);
        let unit = inner
            .units
            .iter_mut()
            .find(|unit| unit.id == UNIT)
            .expect("fixture unit");
        unit.owner_user_id = Some("person-300".to_string());
        unit.tenant_user_id = Some("person-201".to_string());
        inner.dues.push(due(
            "due-ben-dec",
            102,
            DebtorType::Owner,
            "Aralık 2026",
            today,
        ));
        inner.dues.push(due(
            "due-gul-dec",
            300,
            DebtorType::Owner,
            "Aralık 2026",
            today,
        ));
        inner.dues.push(due(
            "due-dan-dec",
            201,
            DebtorType::Tenant,
            "Aralık 2026",
            today,
        ));
        // One approved correction on each owner charge: the seller must see only
        // his own, the buyer only hers, and staff both.
        inner.finance.corrections.push(correction(
            9001,
            "due-gul-dec",
            DebtorType::Owner,
            "Aralık 2026",
            "secret-reason-current-owner",
        ));
        inner.finance.corrections.push(correction(
            9002,
            "due-ben-dec",
            DebtorType::Owner,
            "Aralık 2026",
            "seller-reason",
        ));
    }
    state
}

/// The former owner, current owner, current tenant, and their open items expose
/// both liable-person grouping and the separate joint-exposure totals.
async fn state_for_statement_liability_probes() -> AppState {
    let state = state_after_sale().await;
    {
        let mut inner = state.inner.write().await;
        let today = site_today(&inner, SITE);
        for (due_id, principal, penalty) in [
            ("due-ben-dec", "600.00", "12.00"),
            ("due-gul-dec", "700.00", "14.00"),
            ("due-dan-dec", "300.00", "6.00"),
        ] {
            let liability = inner
                .dues
                .iter_mut()
                .find(|liability| liability.id == due_id)
                .expect("statement probe liability");
            liability.principal_amount = d(principal);
            liability.delay_penalty = d(penalty);
            liability.total_amount = d(principal) + d(penalty);
            liability.penalty_accrued_through = Some(today);
        }
        inner.joint_liability_owners.insert(
            "due-dan-dec".to_string(),
            vec![JointLiabilityOwner {
                person_id: 300,
                tenant_person_id: Some(201),
                start_date: today - Days::new(120),
                end_date: None,
            }],
        );
    }
    state
}

/// Unit A-14 after Ben Kaya sold it to Gül Tanrıverdi, with Dan still renting.
/// Ben's only remaining tie is joint liability for Dan's tenant charge, and his
/// account role is the resident one — so the role he owes under must come from
/// the joint liability, not from his login.
async fn state_after_joint_only_former_owner() -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .retain(|due| !sitepulse_backend::auth::same_id(&due.unit_id, UNIT));
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner
            .users
            .push(person("person-102", 102, "Ben Kaya", Role::HomeResident));
        inner
            .users
            .push(person("person-201", 201, "Dan Yılmaz", Role::HomeResident));
        inner
            .users
            .push(person("person-300", 300, "Gül Tanrıverdi", Role::HomeOwner));
        let today = site_today(&inner, SITE);
        let unit = inner
            .units
            .iter_mut()
            .find(|unit| unit.id == UNIT)
            .expect("fixture unit");
        unit.owner_user_id = Some("person-300".to_string());
        unit.tenant_user_id = Some("person-201".to_string());
        inner.dues.push(due(
            "due-dan-jan",
            201,
            DebtorType::Tenant,
            "Ocak 2027",
            today,
        ));
        inner.joint_liability_owners.insert(
            "due-dan-jan".to_string(),
            vec![JointLiabilityOwner {
                person_id: 102,
                tenant_person_id: Some(201),
                start_date: today - Days::new(60),
                end_date: None,
            }],
        );
    }
    state
}

/// Unit A-14 after Ben Kaya sold it to Gül Tanrıverdi and now rents it back:
/// Ben is the current tenant and still a joint owner of the unpaid tenant
/// charge of Dan, who rented the unit from him before the sale.
async fn state_after_former_owner_rents_back() -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .retain(|due| !sitepulse_backend::auth::same_id(&due.unit_id, UNIT));
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner
            .users
            .push(person("person-102", 102, "Ben Kaya", Role::HomeResident));
        inner
            .users
            .push(person("person-201", 201, "Dan Yılmaz", Role::HomeResident));
        inner
            .users
            .push(person("person-300", 300, "Gül Tanrıverdi", Role::HomeOwner));
        let today = site_today(&inner, SITE);
        let unit = inner
            .units
            .iter_mut()
            .find(|unit| unit.id == UNIT)
            .expect("fixture unit");
        unit.owner_user_id = Some("person-300".to_string());
        unit.tenant_user_id = Some("person-102".to_string());
        // Dan's charge from the tenancy he held while Ben still owned the unit.
        inner.dues.push(due(
            "due-dan-old",
            201,
            DebtorType::Tenant,
            "Kasım 2026",
            today,
        ));
        inner.dues.push(due(
            "due-ben-nov",
            102,
            DebtorType::Tenant,
            "Kasım 2026",
            today,
        ));
        inner.joint_liability_owners.insert(
            "due-dan-old".to_string(),
            vec![JointLiabilityOwner {
                person_id: 102,
                tenant_person_id: Some(201),
                start_date: today - Days::new(120),
                end_date: None,
            }],
        );
    }
    state
}

async fn call(
    app: Router,
    method: &str,
    path: &str,
    bearer: Option<&str>,
    body: Option<serde_json::Value>,
) -> (StatusCode, String) {
    let mut builder = Request::builder()
        .method(method)
        .uri(path)
        .header("content-type", "application/json");
    if let Some(token) = bearer {
        builder = builder.header("authorization", format!("Bearer {token}"));
    }
    let body = body
        .map(|value| Body::from(value.to_string()))
        .unwrap_or_else(|| Body::from("{}"));
    let response = app
        .oneshot(builder.body(body).expect("request"))
        .await
        .unwrap();
    let status = response.status();
    let bytes = to_bytes(response.into_body(), 1 << 20).await.unwrap();
    (status, String::from_utf8_lossy(&bytes).into_owned())
}

#[tokio::test]
// covers: SC-13-10-07 (Issue #295: a former debtor reads only their own statement)
async fn former_tenant_reads_only_their_own_section_after_move_out() {
    let state = state_after_move_out().await;
    let dan = support::token(&state, "person-201", Role::HomeResident, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&dan),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "former tenant statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    assert_eq!(statement["block"], "A Blok", "{body}");
    assert_eq!(statement["unit_number"], 14, "{body}");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only Dan's own section: {body}");
    assert_eq!(debtors[0]["name"], "Dan Yılmaz", "{body}");
    assert_eq!(debtors[0]["is_former"], true, "{body}");
    assert_eq!(debtors[0]["liable_person_id"], 201, "{body}");
    let items = debtors[0]["open_items"].as_array().expect("open items");
    assert_eq!(items.len(), 1, "Dan's own charge only: {body}");
    assert_eq!(items[0]["due_id"], "due-dan-oct", "{body}");
    let corrections = statement["corrections"].as_array().expect("corrections");
    assert!(
        corrections.is_empty(),
        "no other tenant's correction: {body}"
    );
    assert!(!body.contains("other-tenant-reason"), "{body}");
}

#[tokio::test]
// covers: SC-13-03-03 (the former and the new tenant each read only their own debt)
async fn former_and_current_tenant_read_only_their_own_debt() {
    let state = state_after_tenant_replacement().await;

    let dan = support::token(&state, "person-201", Role::HomeResident, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&dan),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "former tenant statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only Dan's own section: {body}");
    assert_eq!(debtors[0]["name"], "Dan Yılmaz", "{body}");
    assert_eq!(debtors[0]["is_former"], true, "{body}");
    let items = debtors[0]["open_items"].as_array().expect("open items");
    assert_eq!(items.len(), 1, "Dan owes October only: {body}");
    assert_eq!(items[0]["period"], "Ekim 2026", "{body}");
    assert_eq!(items[0]["principal_outstanding"], "1016.13", "{body}");

    let mert = support::token(&state, "person-202", Role::HomeResident, SITE, None).await;
    let (status, body) = call(
        build_router(state),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&mert),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "current tenant statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only Mert's own section: {body}");
    assert_eq!(debtors[0]["name"], "Mert Kılıç", "{body}");
    assert_eq!(debtors[0]["is_former"], false, "{body}");
    let items = debtors[0]["open_items"].as_array().expect("open items");
    assert_eq!(items.len(), 1, "Mert owes November only: {body}");
    assert_eq!(items[0]["period"], "Kasım 2026", "{body}");
    assert_eq!(items[0]["principal_outstanding"], "800.00", "{body}");
    assert!(
        !body.contains("dan-oct") && !body.contains("1016.13"),
        "the former tenant's debt is not his: {body}"
    );
}

#[tokio::test]
// covers: SC-13-10-05 (Issue #295: historical statement access does not widen other unit routes)
async fn former_tenant_keeps_no_access_to_other_unit_routes() {
    let state = state_after_move_out().await;
    let dan = support::token(&state, "person-201", Role::HomeResident, SITE, None).await;
    for path in [
        "/api/v1/residents/d-14/dashboard",
        "/api/v1/units/d-14/virtual-iban",
    ] {
        let (status, body) = call(build_router(state.clone()), "GET", path, Some(&dan), None).await;
        assert_eq!(
            status,
            StatusCode::NOT_FOUND,
            "{path} for a former tenant: {body}"
        );
    }
}

#[tokio::test]
async fn a_person_without_a_charge_on_the_unit_gets_no_statement() {
    let state = state_after_move_out().await;
    let mert = support::token(&state, "person-202", Role::HomeResident, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&mert),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND, "unrelated person: {body}");
}

#[tokio::test]
async fn site_staff_still_read_every_section() {
    let state = state_after_move_out().await;
    let manager = support::token(
        &state,
        "usr-statement-manager",
        Role::SiteManager,
        SITE,
        None,
    )
    .await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&manager),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "manager statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    let names: Vec<&str> = debtors
        .iter()
        .map(|debtor| debtor["name"].as_str().unwrap_or_default())
        .collect();
    assert!(names.contains(&"Ben Kaya"), "current owner section: {body}");
    assert!(
        names.contains(&"Dan Yılmaz"),
        "former tenant section: {body}"
    );
    let corrections = statement["corrections"].as_array().expect("corrections");
    assert_eq!(
        corrections.len(),
        1,
        "staff keep the tenant correction too: {body}"
    );
}

#[tokio::test]
async fn open_items_remain_grouped_under_their_liable_people() {
    let state = state_for_statement_liability_probes().await;
    let manager = support::token(
        &state,
        "usr-statement-manager",
        Role::SiteManager,
        SITE,
        None,
    )
    .await;
    let (status, body) = call(
        build_router(state),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&manager),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "manager statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    let former_owner = debtors
        .iter()
        .find(|debtor| debtor["debtor_type"] == "OWNER" && debtor["liable_person_id"] == 102)
        .expect("former owner's section");
    let current_owner = debtors
        .iter()
        .find(|debtor| debtor["debtor_type"] == "OWNER" && debtor["liable_person_id"] == 300)
        .expect("current owner's section");
    let current_tenant = debtors
        .iter()
        .find(|debtor| debtor["debtor_type"] == "TENANT" && debtor["liable_person_id"] == 201)
        .expect("current tenant's section");

    let former_items = former_owner["open_items"].as_array().expect("former items");
    assert_eq!(former_items.len(), 1, "former owner's exact item: {body}");
    assert_eq!(former_items[0]["due_id"], "due-ben-dec", "{body}");
    let current_owner_items = current_owner["open_items"]
        .as_array()
        .expect("current owner items");
    assert_eq!(
        current_owner_items.len(),
        1,
        "current owner's exact item: {body}"
    );
    assert_eq!(current_owner_items[0]["due_id"], "due-gul-dec", "{body}");
    let current_tenant_items = current_tenant["open_items"]
        .as_array()
        .expect("current tenant items");
    assert_eq!(
        current_tenant_items.len(),
        1,
        "current tenant's exact item: {body}"
    );
    assert_eq!(current_tenant_items[0]["due_id"], "due-dan-dec", "{body}");
}

#[tokio::test]
async fn joint_exposure_is_separate_from_principal_penalty_and_total() {
    let state = state_for_statement_liability_probes().await;
    let manager = support::token(
        &state,
        "usr-statement-manager",
        Role::SiteManager,
        SITE,
        None,
    )
    .await;
    let (status, body) = call(
        build_router(state),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&manager),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "manager statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let owner = statement["debtors"]
        .as_array()
        .expect("debtors")
        .iter()
        .find(|debtor| debtor["debtor_type"] == "OWNER" && debtor["liable_person_id"] == 300)
        .expect("current owner's section");

    assert_eq!(owner["principal_outstanding"], "700.00", "{body}");
    assert_eq!(owner["penalty_outstanding"], "14.00", "{body}");
    assert_eq!(owner["total_outstanding"], "714.00", "{body}");
    assert_eq!(owner["jointly_liable_total"], "306.00", "{body}");
    let own_items = owner["open_items"].as_array().expect("owner's own items");
    assert_eq!(own_items.len(), 1, "one owner liability: {body}");
    assert_eq!(own_items[0]["due_id"], "due-gul-dec", "{body}");
    let joint_items = owner["jointly_liable_open_items"]
        .as_array()
        .expect("joint items");
    assert_eq!(joint_items.len(), 1, "one joint item: {body}");
    assert_eq!(joint_items[0]["due_id"], "due-dan-dec", "{body}");
    assert_eq!(joint_items[0]["principal_outstanding"], "300.00", "{body}");
    assert_eq!(joint_items[0]["penalty_outstanding"], "6.00", "{body}");
    assert_eq!(joint_items[0]["total_outstanding"], "306.00", "{body}");
}

#[tokio::test]
// covers: SC-13-10-07 (Issue #295: a seller reads only their own historical statement)
async fn former_owner_reads_only_their_own_section_after_sale() {
    let state = state_after_sale().await;
    let ben = support::token(&state, "person-102", Role::HomeOwner, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&ben),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "former owner statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only Ben's own section: {body}");
    assert_eq!(debtors[0]["name"], "Ben Kaya", "{body}");
    assert_eq!(debtors[0]["is_former"], true, "{body}");
    assert_eq!(debtors[0]["liable_person_id"], 102, "{body}");
    let items = debtors[0]["open_items"].as_array().expect("open items");
    assert_eq!(items.len(), 1, "Ben's own charge only: {body}");
    assert_eq!(items[0]["due_id"], "due-ben-dec", "{body}");
    let corrections = statement["corrections"].as_array().expect("corrections");
    assert_eq!(corrections.len(), 1, "only Ben's own correction: {body}");
    assert_eq!(
        corrections[0]["correction_id"], 9002,
        "seller's own correction: {body}"
    );
    assert!(!body.contains("secret-reason-current-owner"), "{body}");
}

#[tokio::test]
// covers: SC-13-10-07 (Issue #295: the new owner never inherits the seller's history)
async fn current_owner_does_not_see_the_former_owner_section() {
    let state = state_after_sale().await;
    let gul = support::token(&state, "person-300", Role::HomeOwner, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&gul),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "current owner statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only Gül's own section: {body}");
    assert_eq!(debtors[0]["name"], "Gül Tanrıverdi", "{body}");
    assert_eq!(debtors[0]["is_former"], false, "{body}");
    assert!(!body.contains("Ben Kaya"), "seller section hidden: {body}");
    assert!(
        !body.contains("due-ben-dec"),
        "seller charge hidden: {body}"
    );
    let corrections = statement["corrections"].as_array().expect("corrections");
    assert_eq!(corrections.len(), 1, "only Gül's own correction: {body}");
    assert_eq!(corrections[0]["correction_id"], 9001, "{body}");
    assert!(
        !body.contains("seller-reason"),
        "seller correction hidden: {body}"
    );
}

#[tokio::test]
// covers: SC-13-03-22 (Issue #489: seller can read only their held advance)
async fn former_owner_reads_their_held_advance_without_open_debt() {
    let state = state_after_sale().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .retain(|due| !sitepulse_backend::auth::same_id(&due.unit_id, UNIT));
        inner.finance.corrections.clear();
        inner.hold_advance(UNIT, "102", "OWNER", d("425.75"));
    }

    let ben = support::token(&state, "person-102", Role::HomeOwner, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&ben),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "held advance statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only the former owner's section: {body}");
    assert_eq!(debtors[0]["name"], "Ben Kaya", "seller identity: {body}");
    assert_eq!(debtors[0]["is_former"], true, "former role: {body}");
    assert_eq!(
        debtors[0]["advance_balance"], "0",
        "role advance stays empty: {body}"
    );
    assert_eq!(
        debtors[0]["held_advance_balance"], "425.75",
        "held balance: {body}"
    );
    assert_eq!(
        statement["unit_label"], "A Blok D:14",
        "source unit: {body}"
    );

    let gul = support::token(&state, "person-300", Role::HomeOwner, SITE, None).await;
    let (status, body) = call(
        build_router(state),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&gul),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "current owner statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only the buyer's section: {body}");
    assert_eq!(
        debtors[0]["advance_balance"], "0",
        "buyer's own advance: {body}"
    );
    assert_eq!(
        debtors[0]["held_advance_balance"], "0",
        "no seller hold: {body}"
    );
    assert!(
        !body.contains("Ben Kaya"),
        "seller stays hidden from buyer: {body}"
    );
    assert!(
        !body.contains("425.75"),
        "seller's balance stays private: {body}"
    );
}

#[tokio::test]
// covers: SC-13-10-07 (Issue #295: staff still read every correction after a sale)
async fn site_staff_read_every_correction_after_a_sale() {
    let state = state_after_sale().await;
    let manager = support::token(
        &state,
        "usr-statement-manager",
        Role::SiteManager,
        SITE,
        None,
    )
    .await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&manager),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "manager statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let corrections = statement["corrections"].as_array().expect("corrections");
    assert_eq!(corrections.len(), 2, "both corrections: {body}");
}

#[tokio::test]
// covers: SC-13-10-07 (Issue #295: a joint-only predecessor reads their own section)
async fn joint_only_former_owner_reads_only_their_joint_section() {
    let state = state_after_joint_only_former_owner().await;
    let ben = support::token(&state, "person-102", Role::HomeResident, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&ben),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "joint-only former owner: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only Ben's own section: {body}");
    assert_eq!(debtors[0]["liable_person_id"], 102, "{body}");
    assert_eq!(debtors[0]["is_former"], true, "{body}");
    let joint = debtors[0]["jointly_liable_open_items"]
        .as_array()
        .expect("joint items");
    assert_eq!(joint.len(), 1, "joint liability: {body}");
    assert_eq!(joint[0]["due_id"], "due-dan-jan", "{body}");
    assert!(
        debtors[0]["open_items"]
            .as_array()
            .expect("open items")
            .is_empty(),
        "no owner charge of his own: {body}"
    );
}

#[tokio::test]
// covers: SC-13-10-07 (Issue #295: a joint-only predecessor does not read the tenant's section)
async fn current_tenant_does_not_see_the_joint_owners_section() {
    let state = state_after_joint_only_former_owner().await;
    let dan = support::token(&state, "person-201", Role::HomeResident, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&dan),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "current tenant statement: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 1, "only Dan's own section: {body}");
    assert_eq!(debtors[0]["liable_person_id"], 201, "{body}");
    assert!(!body.contains("Ben Kaya"), "joint owner hidden: {body}");
}

#[tokio::test]
// covers: SC-13-10-05 (Issue #295: a former owner keeps no access to other unit routes)
async fn former_owner_keeps_no_access_to_other_unit_routes() {
    let state = state_after_sale().await;
    let ben = support::token(&state, "person-102", Role::HomeOwner, SITE, None).await;
    for path in [
        "/api/v1/residents/d-14/dashboard",
        "/api/v1/units/d-14/virtual-iban",
    ] {
        let (status, body) = call(build_router(state.clone()), "GET", path, Some(&ben), None).await;
        assert_eq!(
            status,
            StatusCode::NOT_FOUND,
            "{path} for a former owner: {body}"
        );
    }
}

#[tokio::test]
// covers: SC-13-10-07 (Issue #295: a historical grant never widens to a current holder's section)
async fn historical_grant_without_an_open_section_reads_nothing() {
    let state = state_after_sale().await;
    {
        // The charge the historical grant rests on is settled, but its row is
        // still collectable, so the guard grants access while the statement
        // construction no longer produces a section for Ben.
        let mut inner = state.inner.write().await;
        let due = inner
            .dues
            .iter_mut()
            .find(|due| due.id == "due-ben-dec")
            .expect("seller charge");
        due.paid_principal = due.principal_amount;
    }
    let ben = support::token(&state, "person-102", Role::HomeOwner, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&ben),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "historical grant: {body}");
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert!(
        debtors.is_empty(),
        "no section of Ben's own to show, so nothing else either: {body}"
    );
    assert!(
        !body.contains("Gül Tanrıverdi"),
        "the current owner's section never leaks: {body}"
    );
    assert!(
        !body.contains("due-gul-dec"),
        "the current owner's charge never leaks: {body}"
    );
}

#[tokio::test]
// covers: SC-13-10-07 (Issue #295: a former owner who rents the unit reads both roles)
async fn former_owner_who_now_rents_reads_their_owner_and_tenant_sections() {
    let state = state_after_former_owner_rents_back().await;
    let ben = support::token(&state, "person-102", Role::HomeResident, SITE, None).await;
    let (status, body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/statement",
        Some(&ben),
        None,
    )
    .await;
    assert_eq!(
        status,
        StatusCode::OK,
        "tenant and former joint owner: {body}"
    );
    let statement: serde_json::Value = serde_json::from_str(&body).expect("statement JSON");
    let debtors = statement["debtors"].as_array().expect("debtors");
    assert_eq!(debtors.len(), 2, "one section per role Ben owes on: {body}");
    let owner = debtors
        .iter()
        .find(|debtor| debtor["debtor_type"] == "OWNER")
        .expect("owner section");
    assert_eq!(owner["liable_person_id"], 102, "{body}");
    assert_eq!(owner["is_former"], true, "{body}");
    let joint = owner["jointly_liable_open_items"]
        .as_array()
        .expect("joint items");
    assert_eq!(joint.len(), 1, "his joint liability: {body}");
    assert_eq!(joint[0]["due_id"], "due-dan-old", "{body}");
    let tenant = debtors
        .iter()
        .find(|debtor| debtor["debtor_type"] == "TENANT")
        .expect("tenant section");
    assert_eq!(tenant["liable_person_id"], 102, "{body}");
    assert_eq!(tenant["is_former"], false, "{body}");
    assert_eq!(
        tenant["open_items"].as_array().expect("open items")[0]["due_id"],
        "due-ben-nov",
        "{body}"
    );
    assert!(!body.contains("Gül Tanrıverdi"), "{body}");
    assert!(!body.contains("Dan Yılmaz"), "{body}");
}

// covers: SC-07-21-10
#[tokio::test]
async fn when_a_debt_list_is_read_then_each_debt_reports_the_state_of_its_month() {
    let state = state_after_sale().await;
    state.inner.write().await.dues_periods.push(DuesPeriod {
        id: "period-2026-12".to_string(),
        site_id: SITE.to_string(),
        period_name: "2026-12".to_string(),
        due_date: support::site_today(),
        status: DuesPeriodStatus::Closed,
        review_status: Default::default(),
        created_at: None,
    });
    let manager = support::token(&state, "usr-site-manager-1", Role::SiteManager, SITE, None).await;
    let read = |path: String| {
        let (app, bearer) = (build_router(state.clone()), manager.clone());
        async move {
            let (status, body) = call(app, "GET", &path, Some(&bearer), None).await;
            assert_eq!(status, StatusCode::OK, "{path}: {body}");
            serde_json::from_str::<serde_json::Value>(&body).expect("JSON body")
        }
    };

    let dashboard = read(format!("/api/v1/residents/{UNIT}/dashboard")).await;
    let dues = dashboard["dues"].as_array().expect("dashboard dues");
    assert_eq!(dues.len(), 3);
    assert!(dues.iter().all(|due| due["period_status"] == "CLOSED"));

    let clearance = read(format!("/api/v1/site-admin/units/{UNIT}/sale-clearance")).await;
    let debts = clearance["debts"].as_array().expect("clearance debts");
    assert!(!debts.is_empty());
    assert!(debts.iter().all(|debt| debt["period_status"] == "CLOSED"));

    let workspace = read("/api/v1/collections/workspace".to_string()).await;
    let periods: Vec<&serde_json::Value> = workspace["rows"]
        .as_array()
        .expect("debtor rows")
        .iter()
        .filter(|row| row["unit_id"] == UNIT)
        .flat_map(|row| row["periods"].as_array().expect("row periods"))
        .collect();
    assert!(!periods.is_empty());
    assert!(periods
        .iter()
        .all(|month| month["period_status"] == "CLOSED"));
}

#[tokio::test]
async fn when_moved_out_tenant_with_open_debt_pays_own_debt_then_intent_and_capture_succeed_without_touching_current_tenant(
) {
    let state = state_after_tenant_replacement().await;
    {
        let mut inner = state.inner.write().await;
        inner.finance.virman_requests.push(VirmanRequest {
            id: 7001,
            site_id: SITE.to_string(),
            unit_id: UNIT.to_string(),
            source_debtor: "TENANT".to_string(),
            target_debtor: "OWNER".to_string(),
            amount: d("100.00"),
            note: Some("Mert virman".to_string()),
            requested_by: "user:person-202 <person-202@sitepulse.local>".to_string(),
            status: REQUEST_PENDING.to_string(),
            decided_by: None,
            decided_at: None,
            decision_note: None,
            receipt_number: None,
            created_at: chrono::DateTime::from_timestamp(1_760_000_000, 0).unwrap_or_default(),
        });
        inner.finance.disputes.push(LedgerDispute {
            id: 8001,
            site_id: SITE.to_string(),
            unit_id: UNIT.to_string(),
            due_id: "due-mert-nov".to_string(),
            debtor_type: "TENANT".to_string(),
            reason: "Mert private dispute".to_string(),
            raised_by: "user:person-202 <person-202@sitepulse.local>".to_string(),
            status: DISPUTE_OPEN.to_string(),
            resolution_note: None,
            resolved_by: None,
            resolved_at: None,
            created_at: chrono::DateTime::from_timestamp(1_760_000_000, 0).unwrap_or_default(),
        });
    }
    let dan = support::token(&state, "person-201", Role::HomeResident, SITE, None).await;
    let mert = support::token(&state, "person-202", Role::HomeResident, SITE, None).await;

    // Dashboard stays 404 for former tenant (SC-13-10-05).
    let (dash_status, _) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/dashboard",
        Some(&dan),
        None,
    )
    .await;
    assert_eq!(dash_status, StatusCode::NOT_FOUND);

    // Past-units includes unit with unpaid debt even before any payment.
    let (past_status, past_body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/auth/past-units",
        Some(&dan),
        None,
    )
    .await;
    assert_eq!(past_status, StatusCode::OK, "past units: {past_body}");
    assert!(past_body.contains(UNIT), "expected {UNIT} in {past_body}");

    // Virman-requests and disputes succeed (200) without leaking Mert's records.
    for path in [
        "/api/v1/residents/d-14/virman-requests",
        "/api/v1/residents/d-14/disputes",
    ] {
        let (status, body) = call(build_router(state.clone()), "GET", path, Some(&dan), None).await;
        assert_eq!(status, StatusCode::OK, "{path}: {body}");
        assert_eq!(
            body.trim(),
            "[]",
            "{path} must not leak current tenant items: {body}"
        );
    }

    // Cannot create virman request on the flat after moving out.
    let (virman_post_status, _) = call(
        build_router(state.clone()),
        "POST",
        "/api/v1/residents/d-14/virman-requests",
        Some(&dan),
        Some(serde_json::json!({ "amount": "50.00" })),
    )
    .await;
    assert_eq!(virman_post_status, StatusCode::NOT_FOUND);

    // Cannot dispute Mert's liability, can dispute own liability.
    let (bad_dispute_status, _) = call(
        build_router(state.clone()),
        "POST",
        "/api/v1/residents/d-14/disputes",
        Some(&dan),
        Some(serde_json::json!({ "due_id": "due-mert-nov", "reason": "Not mine" })),
    )
    .await;
    assert_eq!(bad_dispute_status, StatusCode::FORBIDDEN);

    let (own_dispute_status, own_dispute_body) = call(
        build_router(state.clone()),
        "POST",
        "/api/v1/residents/d-14/disputes",
        Some(&dan),
        Some(serde_json::json!({ "due_id": "due-dan-oct", "reason": "Fatura hatalı" })),
    )
    .await;
    assert_eq!(
        own_dispute_status,
        StatusCode::CREATED,
        "{own_dispute_body}"
    );
    let (dan_disputes_status, dan_disputes_body) = call(
        build_router(state.clone()),
        "GET",
        "/api/v1/residents/d-14/disputes",
        Some(&dan),
        None,
    )
    .await;
    assert_eq!(dan_disputes_status, StatusCode::OK);
    assert!(
        dan_disputes_body.contains("due-dan-oct"),
        "{dan_disputes_body}"
    );
    assert!(
        !dan_disputes_body.contains("due-mert-nov"),
        "{dan_disputes_body}"
    );

    // Cannot pay Mert's liability or pay jointly liable tenant balance.
    let (bad_intent_status, _) = call(
        build_router(state.clone()),
        "POST",
        "/api/v1/residents/d-14/payment-intents",
        Some(&dan),
        Some(serde_json::json!({
            "amount": "800.00",
            "designation": { "due_ids": ["due-mert-nov"], "exact": true }
        })),
    )
    .await;
    assert_eq!(bad_intent_status, StatusCode::BAD_REQUEST);

    // Can create payment intent for own open liability ("due-dan-oct").
    let (intent_status, intent_body) = call(
        build_router(state.clone()),
        "POST",
        "/api/v1/residents/d-14/payment-intents",
        Some(&dan),
        Some(serde_json::json!({
            "amount": "1016.13",
            "designation": { "due_ids": ["due-dan-oct"], "exact": true }
        })),
    )
    .await;
    assert_eq!(
        intent_status,
        StatusCode::CREATED,
        "create intent: {intent_body}"
    );
    let intent: PaymentIntent = serde_json::from_str(&intent_body).expect("intent JSON");
    assert_eq!(intent.payer_name, "Dan Yılmaz");
    assert_eq!(intent.debtor_type, "TENANT");

    // Mert cannot read Dan's historical payment intent.
    let (mert_get_intent, _) = call(
        build_router(state.clone()),
        "GET",
        &format!("/api/v1/residents/d-14/payment-intents/{}", intent.id),
        Some(&mert),
        None,
    )
    .await;
    assert_eq!(mert_get_intent, StatusCode::NOT_FOUND);

    // Dan can still read his own intent even if his email changed after creation.
    {
        let mut inner = state.inner.write().await;
        let stored = inner
            .payment_intents
            .iter_mut()
            .find(|i| i.id == intent.id)
            .expect("stored payment intent");
        stored.created_by = "user:person-201 <old-email@sitepulse.local>".to_string();
    }
    let (dan_get_intent, _) = call(
        build_router(state.clone()),
        "GET",
        &format!("/api/v1/residents/d-14/payment-intents/{}", intent.id),
        Some(&dan),
        None,
    )
    .await;
    assert_eq!(dan_get_intent, StatusCode::OK);

    // Capture the payment and verify isolation.
    let captured = sitepulse_backend::services::CardPaymentService::new(state.clone())
        .apply_provider_event(ProviderWebhookEvent {
            provider: intent.provider.clone(),
            provider_ref: intent.provider_ref.clone(),
            status: "CAPTURED".into(),
            amount: intent.amount,
            fee_amount: None,
            three_ds_status: None,
            failure_reason: None,
        })
        .await
        .expect("capture Dan's payment");
    let receipt_no = captured.receipt_number.expect("receipt number");

    let inner = state.inner.read().await;
    let dan_due = inner
        .dues
        .iter()
        .find(|d| d.id == "due-dan-oct")
        .expect("dan due");
    let mert_due = inner
        .dues
        .iter()
        .find(|d| d.id == "due-mert-nov")
        .expect("mert due");
    assert_eq!(dan_due.status, DebtStatus::Paid);
    assert_eq!(mert_due.status, DebtStatus::Pending);
    let receipt = inner
        .payment_receipts
        .iter()
        .find(|r| r.receipt_number == receipt_no)
        .expect("receipt");
    assert_eq!(receipt.payer_name, "Dan Yılmaz");
    assert_eq!(receipt.payer_person_id, Some(201));
    drop(inner);

    // Once Dan's debt is settled, creating a new payment intent returns 404.
    let (after_paid_status, _) = call(
        build_router(state.clone()),
        "POST",
        "/api/v1/residents/d-14/payment-intents",
        Some(&dan),
        Some(serde_json::json!({
            "amount": "100.00",
            "designation": { "due_ids": ["due-dan-oct"], "exact": true }
        })),
    )
    .await;
    assert_eq!(after_paid_status, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn when_unit_is_vacant_after_move_out_then_former_tenant_can_still_pay_open_debt() {
    let state = state_after_move_out().await;
    let dan = support::token(&state, "person-201", Role::HomeResident, SITE, None).await;
    let (status, body) = call(
        build_router(state),
        "POST",
        "/api/v1/residents/d-14/payment-intents",
        Some(&dan),
        Some(serde_json::json!({
            "amount": "1016.13",
            "designation": { "due_ids": ["due-dan-oct"], "exact": true }
        })),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::CREATED,
        "vacant past unit payment: {body}"
    );
}

/// The staff view of the unit's statement, for the journey guards.
pub(crate) async fn staff_statement(state: &AppState) -> ResidentStatement {
    let inner = state.inner.read().await;
    let unit = inner
        .units
        .iter()
        .find(|unit| unit.id == UNIT)
        .expect("fixture unit");
    let today = site_today(&inner, SITE);
    sitepulse_backend::services::resident_statement::build_statement(&inner, unit, None, today)
}
