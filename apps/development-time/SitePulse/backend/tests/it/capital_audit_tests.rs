//! EPIC-10 capital project audit trail, automatic accrual and audit export (#1321).

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use rust_decimal::Decimal;
use sitepulse_backend::{
    app::build_router,
    daily_scheduler::run_daily_collections,
    models::{
        CreateCapitalProjectRequest, CreateInstallmentItem, Role, UpdateCapitalProjectRequest,
    },
    services::capital_project_service::{CapitalProjectError, CapitalProjectService},
    state::AppState,
};
use tower::ServiceExt;

use crate::support;

async fn call(
    state: &AppState,
    method: &str,
    path: &str,
    bearer: &str,
    body: Option<serde_json::Value>,
) -> (StatusCode, String, String) {
    let request = Request::builder()
        .method(method)
        .uri(path)
        .header("content-type", "application/json")
        .header("authorization", format!("Bearer {bearer}"))
        .body(Body::from(body.map(|b| b.to_string()).unwrap_or_default()))
        .unwrap();
    let resp = build_router(state.clone()).oneshot(request).await.unwrap();
    let status = resp.status();
    let content_type = resp
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default()
        .to_string();
    let bytes = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
    (
        status,
        content_type,
        String::from_utf8_lossy(&bytes).into_owned(),
    )
}

fn project_request(due_offset_days: i64) -> CreateCapitalProjectRequest {
    CreateCapitalProjectRequest {
        site_id: Some("site-1".to_string()),
        title: "Audit roof".to_string(),
        category: None,
        description: None,
        total_budget: Decimal::from(1200),
        allocation_basis: None,
        target_start_date: Some(support::site_today()),
        target_completion_date: None,
        contractor_name: None,
        contractor_tax_no: None,
        contractor_iban: None,
        contract_amount: None,
        installments: Some(vec![CreateInstallmentItem {
            installment_number: 1,
            total_installments: 1,
            due_date: support::site_today() + chrono::Duration::days(due_offset_days),
            installment_budget: Decimal::from(1200),
            percentage: Some(Decimal::from(100)),
        }]),
    }
}

#[tokio::test]
async fn creating_and_disbursing_record_the_authenticated_actor() {
    let state = AppState::new_with_test_fixtures();
    let token = support::token(&state, "mgr-audit", Role::SiteManager, "site-1", None).await;
    let (status, _, body) = call(
        &state,
        "POST",
        "/api/v1/capital-projects",
        &token,
        Some(serde_json::to_value(project_request(30)).unwrap()),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{body}");
    let project: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(project["created_by"], "mgr-audit");

    // Fund the project so a disbursement is allowed, then authorize one.
    let id = project["id"].as_str().unwrap().to_string();
    {
        let mut inner = state.inner.write().await;
        let p = inner
            .capital_projects
            .iter_mut()
            .find(|p| p.id == id)
            .unwrap();
        p.collected_amount = Decimal::from(500);
    }
    let (status, _, body) = call(
        &state,
        "POST",
        &format!("/api/v1/capital-projects/{id}/disbursements"),
        &token,
        Some(serde_json::json!({
            "milestone_name": "Advance", "amount": "100.00",
            "disbursement_date": "2026-11-01", "recipient_name": "Contractor",
            "recipient_iban": "TR120006200000000000000099",
            "disbursement_method": "BANK_TRANSFER"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{body}");
    let disbursement: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(disbursement["authorized_by"], "mgr-audit");
}

// covers: SC-10-02-90
#[tokio::test]
async fn the_daily_scheduler_accrues_due_installments_once() {
    let state = AppState::new_with_test_fixtures();
    let service = CapitalProjectService::new(state.clone());
    let due = service.create_project(project_request(0)).await.unwrap();
    let future = service.create_project(project_request(30)).await.unwrap();

    assert_eq!(service.accrue_due_installments().await, 1);
    assert!(service.list_installments(&due.id).await[0].is_accrued);
    assert!(!service.list_installments(&future.id).await[0].is_accrued);
    let dues_after_first = state.inner.read().await.dues.len();

    // A second pass (scheduler restart) and the manual trigger accrue nothing more.
    run_daily_collections(&state).await;
    assert_eq!(service.accrue_due_installments().await, 0);
    assert!(matches!(
        service.accrue_installment(&due.id, 1).await,
        Err(CapitalProjectError::Conflict(_))
    ));
    assert_eq!(state.inner.read().await.dues.len(), dues_after_first);
}

// covers: SC-10-07-03
#[tokio::test]
async fn the_audit_export_is_tenant_scoped_and_offers_json_and_csv() {
    let state = AppState::new_with_test_fixtures();
    state.inner.write().await.accrue_test_due(); // seeds cproj-1 in site-1
    let own = support::token(&state, "mgr-1", Role::SiteManager, "site-1", None).await;
    let other = support::token(&state, "mgr-2", Role::SiteManager, "site-2", None).await;
    let path = "/api/v1/capital-projects/cproj-1/audit-export";

    let (status, _, body) = call(&state, "GET", path, &own, None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let report: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(report["project"]["id"], "cproj-1");
    assert!(!report["disbursements"].as_array().unwrap().is_empty());

    let (status, content_type, csv) =
        call(&state, "GET", &format!("{path}?format=csv"), &own, None).await;
    assert_eq!(status, StatusCode::OK);
    assert!(content_type.starts_with("text/csv"));
    assert!(csv.starts_with("Bölüm,Referans,Açıklama,Tutar,Ödenen,Tarih,İşlemi yapan,Durum\n"));
    assert!(
        csv.lines()
            .any(|l| l.starts_with("Proje,") && l.ends_with(",Aktif")),
        "status is shown in Turkish: {csv}"
    );
    assert!(csv.contains("\nÖdeme,"));
    for raw in ["ACTIVE", "ACCRUED", "PENDING", "Installment"] {
        assert!(!csv.contains(raw), "{raw} in {csv}");
    }

    let (status, _, _) = call(&state, "GET", &format!("{path}?format=pdf"), &own, None).await;
    assert_ne!(status, StatusCode::OK, "unsupported formats are refused");

    let (status, _, _) = call(&state, "GET", path, &other, None).await;
    assert_eq!(status, StatusCode::NOT_FOUND, "another tenant sees nothing");
}

// covers: SC-10-02-91
#[tokio::test]
async fn partial_payments_show_in_the_owner_table_and_the_audit_report() {
    let state = AppState::new_with_test_fixtures();
    let service = CapitalProjectService::new(state.clone());
    let project = service.create_project(project_request(0)).await.unwrap();
    service.accrue_installment(&project.id, 1).await.unwrap();
    let unit_id = {
        let mut inner = state.inner.write().await;
        let due = inner
            .dues
            .iter_mut()
            .find(|d| d.period.starts_with("Audit roof: "))
            .unwrap();
        due.paid_principal = Decimal::from(25);
        // A paid late fee does not reduce the share still owed.
        due.paid_penalty = Decimal::from(7);
        due.unit_id.clone()
    };

    let shares = service.get_unit_capital_shares(&project.id).await.unwrap();
    let share = shares.iter().find(|s| s.unit_id == unit_id).unwrap();
    assert_eq!(share.total_paid, Decimal::from(25));
    assert_eq!(
        share.remaining_debt,
        share.total_project_share - Decimal::from(25)
    );

    let project = service.get_project(&project.id).await.unwrap();
    let csv = CapitalProjectService::audit_report_csv(&service.audit_report(project).await);
    assert!(
        csv.lines()
            .any(|l| l.starts_with("Kat maliki,") && l.contains("\"25,00\"")),
        "{csv}"
    );
}

async fn fund_accrued_dues(state: &AppState, project_id: &str) {
    let mut inner = state.inner.write().await;
    let linked: Vec<String> = inner
        .capital_due_links
        .iter()
        .filter(|(_, project)| project.as_str() == project_id)
        .map(|(due, _)| due.clone())
        .collect();
    for due in inner.dues.iter_mut().filter(|d| linked.contains(&d.id)) {
        due.paid_principal = due.principal_amount;
    }
}

// covers: SC-10-01-05
#[tokio::test]
async fn projects_with_the_same_title_keep_their_collections_apart() {
    let state = AppState::new_with_test_fixtures();
    let service = CapitalProjectService::new(state.clone());
    let first = service.create_project(project_request(0)).await.unwrap();
    let second = service.create_project(project_request(0)).await.unwrap();
    service.accrue_installment(&first.id, 1).await.unwrap();
    fund_accrued_dues(&state, &first.id).await;

    let collected = |id: String| {
        let service = service.clone();
        async move { service.get_project(&id).await.unwrap().collected_amount }
    };
    assert_eq!(collected(first.id.clone()).await, Decimal::from(1200));
    assert_eq!(collected(second.id.clone()).await, Decimal::ZERO);
}

// covers: SC-10-01-06
#[tokio::test]
async fn a_project_is_edited_freely_before_the_first_accrual() {
    let state = AppState::new_with_test_fixtures();
    let token = support::token(&state, "mgr-edit", Role::SiteManager, "site-1", None).await;
    let service = CapitalProjectService::new(state.clone());
    let project = service.create_project(project_request(30)).await.unwrap();
    let path = format!("/api/v1/capital-projects/{}", project.id);

    let (status, _, body) = call(
        &state,
        "PUT",
        &path,
        &token,
        Some(serde_json::json!({"title": "New roof", "total_budget": "900.00"})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let installments = service.list_installments(&project.id).await;
    assert_eq!(installments[0].installment_budget, Decimal::from(900));

    let (status, _, body) = call(
        &state,
        "POST",
        &format!("{path}/cancel"),
        &token,
        Some(serde_json::json!({"reason": "Not needed"})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(
        service
            .accrue_installment(&project.id, 1)
            .await
            .unwrap_err(),
        CapitalProjectError::Conflict(
            "İptal edilmiş demirbaş projesinde işlem yapılamaz.".to_string()
        )
    );
}

// covers: SC-10-01-07
#[tokio::test]
async fn after_an_accrual_budget_needs_a_decision_and_cancel_needs_reversal() {
    let state = AppState::new_with_test_fixtures();
    let service = CapitalProjectService::new(state.clone());
    let mut request = project_request(0);
    request.installments = Some(
        (1..=2)
            .map(|number| CreateInstallmentItem {
                installment_number: number,
                total_installments: 2,
                due_date: support::site_today(),
                installment_budget: Decimal::from(600),
                percentage: None,
            })
            .collect(),
    );
    let project = service.create_project(request).await.unwrap();
    service.accrue_installment(&project.id, 1).await.unwrap();

    let mut update = UpdateCapitalProjectRequest {
        total_budget: Some(Decimal::from(1500)),
        ..Default::default()
    };
    assert!(matches!(
        service.update_project(&project.id, update.clone()).await,
        Err(CapitalProjectError::Invalid(_))
    ));
    update.decision_reference = Some("2026/04".to_string());
    service.update_project(&project.id, update).await.unwrap();
    let budgets: Vec<Decimal> = service
        .list_installments(&project.id)
        .await
        .iter()
        .map(|i| i.installment_budget)
        .collect();
    assert_eq!(budgets, vec![Decimal::from(600), Decimal::from(900)]);

    assert!(matches!(
        service.cancel_project(&project.id, "Stop").await,
        Err(CapitalProjectError::Conflict(_))
    ));
    for due in state.inner.write().await.dues.iter_mut() {
        due.status = sitepulse_backend::models::DebtStatus::Cancelled;
    }
    service.cancel_project(&project.id, "Stop").await.unwrap();
}

// covers: SC-10-01-08
#[tokio::test]
async fn a_budget_edit_keeps_the_contract_amount() {
    let state = AppState::new_with_test_fixtures();
    let service = CapitalProjectService::new(state.clone());
    let mut request = project_request(30);
    request.contract_amount = Some(Decimal::from(800));
    let project = service.create_project(request).await.unwrap();

    let update = UpdateCapitalProjectRequest {
        total_budget: Some(Decimal::from(1500)),
        ..Default::default()
    };
    service.update_project(&project.id, update).await.unwrap();

    let stored = service.get_project(&project.id).await.unwrap();
    assert_eq!(stored.total_budget, Decimal::from(1500));
    assert_eq!(stored.contract_amount, Some(Decimal::from(800)));
}

// covers: SC-10-01-09
#[tokio::test]
async fn a_stale_edit_cannot_undo_a_budget_revision() {
    let state = AppState::new_with_test_fixtures();
    let service = CapitalProjectService::new(state.clone());
    let mut request = project_request(0);
    request.installments = Some(
        (1..=2)
            .map(|number| CreateInstallmentItem {
                installment_number: number,
                total_installments: 2,
                due_date: support::site_today(),
                installment_budget: Decimal::from(600),
                percentage: None,
            })
            .collect(),
    );
    let project = service.create_project(request).await.unwrap();
    service.accrue_installment(&project.id, 1).await.unwrap();

    let title_only = UpdateCapitalProjectRequest {
        title: Some("Renamed".to_string()),
        ..Default::default()
    };
    let stale = service.plan_update(&project.id, title_only).await.unwrap();
    let revision = UpdateCapitalProjectRequest {
        total_budget: Some(Decimal::from(1500)),
        decision_reference: Some("2026/04".to_string()),
        ..Default::default()
    };
    service.update_project(&project.id, revision).await.unwrap();

    assert!(matches!(
        service.commit_update(stale).await,
        Err(CapitalProjectError::Conflict(_))
    ));
    let stored = service.get_project(&project.id).await.unwrap();
    assert_eq!(stored.total_budget, Decimal::from(1500));
    assert_eq!(stored.decision_reference.as_deref(), Some("2026/04"));
    let budgets: Vec<Decimal> = service
        .list_installments(&project.id)
        .await
        .iter()
        .map(|i| i.installment_budget)
        .collect();
    assert_eq!(budgets, vec![Decimal::from(600), Decimal::from(900)]);
}

// covers: SC-10-01-11
#[tokio::test]
async fn over_long_decision_references_and_cancel_reasons_are_refused() {
    let state = AppState::new_with_test_fixtures();
    let service = CapitalProjectService::new(state.clone());
    let project = service.create_project(project_request(30)).await.unwrap();

    let update = UpdateCapitalProjectRequest {
        decision_reference: Some("x".repeat(101)),
        ..Default::default()
    };
    assert!(matches!(
        service.update_project(&project.id, update).await,
        Err(CapitalProjectError::Invalid(_))
    ));
    assert!(matches!(
        service.cancel_project(&project.id, &"x".repeat(501)).await,
        Err(CapitalProjectError::Invalid(_))
    ));
    let stored = service.get_project(&project.id).await.unwrap();
    assert_eq!(stored.decision_reference, None);
    assert_eq!(stored.status, project.status);
}

// covers: SC-10-07-06
#[tokio::test]
async fn audit_csv_keeps_accrued_shares_with_the_liable_owner() {
    let state = AppState::new_with_test_fixtures();
    state.inner.write().await.accrue_test_due();
    let service = CapitalProjectService::new(state);
    let project = service.get_project("cproj-1").await.unwrap();
    let mut report = service.audit_report(project).await;
    let share = report.unit_shares.first_mut().unwrap();
    share.owner_name = "Buyer".into();
    share.previous_owner_name = Some("Seller".into());
    share.total_accrued = Decimal::from(5000);
    share.previous_owner_share = Decimal::from(5000);
    share.total_paid = Decimal::from(1000);
    share.previous_owner_paid = Decimal::from(1000);
    let csv = CapitalProjectService::audit_report_csv(&report);
    assert!(csv.lines().any(|line| line.starts_with("Eski malik,")
        && line.contains("Seller")
        && line.contains("5.000,00")));
    assert!(!csv.lines().any(|line| line.starts_with("Kat maliki,")
        && line.contains("Buyer")
        && line.contains("5.000,00")));
}

#[tokio::test]
async fn audit_csv_keeps_the_seller_share_after_a_real_title_transfer() {
    use sitepulse_backend::models::TransferOwnershipRequest;
    use sitepulse_backend::services::PaymentTrackingService;

    let state = AppState::new_with_test_fixtures();
    let capital = CapitalProjectService::new(state.clone());
    let project = capital.create_project(project_request(0)).await.unwrap();
    capital.accrue_installment(&project.id, 1).await.unwrap();
    let (unit_id, seller_id, seller_name, share) = {
        let inner = state.inner.read().await;
        let due = inner
            .dues
            .iter()
            .find(|d| d.period.starts_with("Audit roof: "))
            .unwrap();
        let seller_id = due.liable_person_id.unwrap();
        let seller_name = inner
            .users
            .iter()
            .find(|u| u.person_id == Some(seller_id))
            .unwrap()
            .full_name
            .clone();
        (
            due.unit_id.clone(),
            seller_id,
            seller_name,
            due.principal_amount,
        )
    };
    let transfers = PaymentTrackingService::new(state.clone());
    let result = transfers
        .transfer_ownership(TransferOwnershipRequest {
            new_owner: None,
            site_id: Some("site-1".into()),
            unit_id: unit_id.clone(),
            new_owner_name: "New Buyer".into(),
            new_owner_national_id: None,
            new_owner_phone: None,
            new_owner_email: Some("buyer@example.com".into()),
            transfer_date: Some(support::site_today()),
            notes: None,
            new_owner_person_id: None,
            new_owner_moves_in: false,
            seller_pays_override_reason: None,
        })
        .await
        .unwrap();
    assert!(result.success);
    let report = capital
        .audit_report(capital.get_project(&project.id).await.unwrap())
        .await;
    let unit = report
        .unit_shares
        .iter()
        .find(|s| s.unit_id == unit_id)
        .unwrap();
    assert_eq!(
        unit.previous_owner_name.as_deref(),
        Some(seller_name.as_str())
    );
    assert_eq!(unit.previous_owner_share, share);
    let csv = CapitalProjectService::audit_report_csv(&report);
    assert!(
        csv.lines()
            .any(|line| line.starts_with("Eski malik,") && line.contains(&seller_name)),
        "{csv}"
    );
    let inner = state.inner.read().await;
    assert!(inner
        .dues
        .iter()
        .any(|d| d.unit_id == unit_id && d.liable_person_id == Some(seller_id)));
}

// covers: SC-10-06-08
#[tokio::test]
async fn residents_do_not_receive_contractor_tax_number_or_iban() {
    let state = AppState::new_with_test_fixtures();
    let manager = support::token(&state, "mgr-2152", Role::SiteManager, "site-1", None).await;
    let mut request = project_request(30);
    request.contractor_name = Some("Roof Works".to_string());
    request.contractor_tax_no = Some("6480029182".to_string());
    request.contractor_iban = Some("TR120006200000000000000099".to_string());
    let (status, _, body) = call(
        &state,
        "POST",
        "/api/v1/capital-projects",
        &manager,
        Some(serde_json::to_value(request).unwrap()),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{body}");
    let created: serde_json::Value = serde_json::from_str(&body).unwrap();
    let id = created["id"].as_str().unwrap().to_string();
    let detail = format!("/api/v1/capital-projects/{id}");
    let list = "/api/v1/capital-projects?site_id=site-1";
    let find = |body: &str| -> serde_json::Value {
        let value: serde_json::Value = serde_json::from_str(body).unwrap();
        match value.as_array() {
            Some(items) => items
                .iter()
                .find(|p| p["id"] == id.as_str())
                .unwrap()
                .clone(),
            None => value,
        }
    };

    for (user, role) in [
        ("own-2152", Role::HomeOwner),
        ("ten-2152", Role::HomeResident),
    ] {
        let resident = support::token(&state, user, role, "site-1", None).await;
        for path in [detail.as_str(), list] {
            let (status, _, body) = call(&state, "GET", path, &resident, None).await;
            assert_eq!(status, StatusCode::OK, "{role:?} {path}: {body}");
            let project = find(&body);
            let fields = project.as_object().unwrap();
            assert!(!fields.contains_key("contractor_tax_no"), "{body}");
            assert!(!fields.contains_key("contractor_iban"), "{body}");
            assert!(!body.contains("6480029182"), "{body}");
            assert!(!body.contains("TR120006200000000000000099"), "{body}");
            assert_eq!(project["contractor_name"], "Roof Works");
            assert!(fields.contains_key("collected_amount"), "{body}");
        }
        for suffix in ["disbursements", "audit-export", "audit-export?format=csv"] {
            let path = format!("{detail}/{suffix}");
            let (status, _, body) = call(&state, "GET", &path, &resident, None).await;
            assert_eq!(status, StatusCode::FORBIDDEN, "{role:?} {path}: {body}");
        }
    }

    for path in [detail.as_str(), list] {
        let (status, _, body) = call(&state, "GET", path, &manager, None).await;
        assert_eq!(status, StatusCode::OK, "{body}");
        let project = find(&body);
        assert_eq!(project["contractor_tax_no"], "6480029182");
        assert_eq!(project["contractor_iban"], "TR120006200000000000000099");
    }
}
