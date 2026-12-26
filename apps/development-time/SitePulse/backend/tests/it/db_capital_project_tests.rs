//! PostgreSQL coverage for the capital project figures YC4 compares.
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_capital_project_tests::/)' --run-ignored ignored-only`.

use rust_decimal::Decimal;
use sitepulse_backend::state::AppState;

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-07-12-75
async fn a_reload_loads_projects_and_payments_without_cancelled_dues() {
    let db = crate::test_db::create("capital_tieout").await;
    let client = db.owner.get().await.expect("test connection");
    let unit_row = client
        .query_one(
            "SELECT u.id, u.site_id FROM units u JOIN sites s ON s.id = u.site_id
             WHERE s.slug = 'begonya-sitesi' AND u.deleted_at IS NULL ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seed unit");
    let (unit, site): (i64, i64) = (unit_row.get(0), unit_row.get(1));
    let project: i64 = client
        .query_one(
            "INSERT INTO capital_projects
                 (site_id, title, category, total_budget, target_start_date)
             VALUES ($1, 'Tie-out roof', 'OTHER', 200, '2000-01-01') RETURNING id",
            &[&site],
        )
        .await
        .expect("project")
        .get(0);
    for (number, status, paid) in [(1_i32, "PARTIALLY_PAID", 25_i64), (2, "CANCELLED", 40)] {
        client
            .execute(
                "INSERT INTO dues_liabilities
                     (unit_id, period, debtor_type, expense_type, principal_amount, due_date,
                      status, delay_penalty, paid_amount, paid_principal, capital_project_id,
                      installment_number)
                 VALUES ($1, $2, 'OWNER', 'CAPITAL_DUES', 100, '2000-01-15', $3, 0, $4, $4, $5, $6)",
                &[
                    &unit,
                    &format!("Tie-out roof: Taksit {number}/2"),
                    &status,
                    &Decimal::from(paid),
                    &project,
                    &number,
                ],
            )
            .await
            .expect("installment due");
    }
    client
        .execute(
            "INSERT INTO capital_contractor_disbursements
                 (project_id, milestone_name, amount, disbursement_date, recipient_name,
                  recipient_iban)
             VALUES ($1, 'Advance', 10, '2000-01-20', 'Contractor', 'TR00')",
            &[&project],
        )
        .await
        .expect("contractor payment");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload");

    let inner = state.inner.read().await;
    let id = project.to_string();
    let loaded = inner
        .capital_projects
        .iter()
        .find(|item| item.id == id)
        .expect("project is loaded");
    assert_eq!(loaded.collected_amount, Decimal::from(25));
    assert_eq!(loaded.disbursed_amount, Decimal::from(10));
    assert!(inner
        .capital_disbursements
        .iter()
        .any(|item| item.project_id == id && item.amount == Decimal::from(10)));

    drop(inner);
    drop(client);
    drop(state);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-10-01-01
async fn project_and_disbursement_persist_the_authenticated_actor() {
    use sitepulse_backend::models::CreateCapitalProjectRequest;
    use sitepulse_backend::services::capital_project_service::CapitalProjectService;

    let db = crate::test_db::create("capital_actor").await;
    let client = db.owner.get().await.expect("test connection");
    let row = client
        .query_one(
            "SELECT u.id AS user_id, u.site_id FROM users u WHERE u.site_id IS NOT NULL \
             ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seed user");
    let (user, site): (i64, i64) = (row.get("user_id"), row.get("site_id"));
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload");
    let service = CapitalProjectService::new(state.clone());
    let request: CreateCapitalProjectRequest = serde_json::from_value(serde_json::json!({
        "site_id": site.to_string(), "title": "Actor roof", "total_budget": "1000.00",
        "target_start_date": "2026-01-01"
    }))
    .expect("request");
    let project = service
        .create_project_as(request, Some(&user.to_string()))
        .await
        .expect("project");
    assert_eq!(
        project.created_by.as_deref(),
        Some(user.to_string().as_str())
    );
    let stored: Option<i64> = client
        .query_one(
            "SELECT created_by FROM capital_projects WHERE id = $1",
            &[&project.id.parse::<i64>().unwrap()],
        )
        .await
        .expect("stored project")
        .get(0);
    assert_eq!(stored, Some(user));

    // Fund the project with a paid capital due, then authorize a disbursement.
    let unit: i64 = client
        .query_one(
            "SELECT id FROM units WHERE site_id = $1 AND deleted_at IS NULL ORDER BY id LIMIT 1",
            &[&site],
        )
        .await
        .expect("seed unit")
        .get(0);
    let project_num: i64 = project.id.parse().unwrap();
    client
        .execute(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, expense_type, principal_amount, due_date,
                  status, delay_penalty, paid_amount, paid_principal, capital_project_id,
                  installment_number)
             VALUES ($1, 'Actor roof: Taksit 1/1', 'OWNER', 'CAPITAL_DUES', 100, '2000-01-15',
                     'PAID', 0, 100, 100, $2, 1)",
            &[&unit, &project_num],
        )
        .await
        .expect("paid due");
    let disbursement = service
        .record_disbursement_as(
            &project.id,
            &site.to_string(),
            serde_json::from_value(serde_json::json!({
                "milestone_name": "Advance", "amount": "50.00",
                "recipient_name": "Contractor",
                "recipient_iban": "TR120006200000000000000099"
            }))
            .expect("disbursement request"),
            Some(&user.to_string()),
        )
        .await
        .expect("disbursement");
    let authorized: Option<i64> = client
        .query_one(
            "SELECT authorized_by FROM capital_contractor_disbursements WHERE id = $1",
            &[&disbursement.id.parse::<i64>().unwrap()],
        )
        .await
        .expect("stored disbursement")
        .get(0);
    assert_eq!(authorized, Some(user));
    drop(client);
    drop(state);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-10-01-01
async fn in_memory_actor_matches_the_database_for_a_non_site_actor() {
    use sitepulse_backend::models::CreateCapitalProjectRequest;
    use sitepulse_backend::services::capital_project_service::CapitalProjectService;

    let db = crate::test_db::create("capital_actor_mem").await;
    let client = db.owner.get().await.expect("test connection");
    let row = client
        .query_one(
            "SELECT u.id AS user_id, u.site_id FROM users u WHERE u.site_id IS NOT NULL \
             ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seed user");
    let (user, site): (i64, i64) = (row.get("user_id"), row.get("site_id"));
    let outsider = (user + 1_000_000).to_string(); // no such user: the INSERT stores NULL
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload");
    let service = CapitalProjectService::new(state.clone());
    let request: CreateCapitalProjectRequest = serde_json::from_value(serde_json::json!({
        "site_id": site.to_string(), "title": "Outsider roof", "total_budget": "1000.00",
        "target_start_date": "2026-01-01"
    }))
    .expect("request");
    let project = service
        .create_project_as(request, Some(&outsider))
        .await
        .expect("project");
    let stored: Option<i64> = client
        .query_one(
            "SELECT created_by FROM capital_projects WHERE id = $1",
            &[&project.id.parse::<i64>().unwrap()],
        )
        .await
        .expect("stored project")
        .get(0);
    assert_eq!(stored, None);
    assert_eq!(project.created_by, None, "memory must mirror the DB value");

    let unit: i64 = client
        .query_one(
            "SELECT id FROM units WHERE site_id = $1 AND deleted_at IS NULL ORDER BY id LIMIT 1",
            &[&site],
        )
        .await
        .expect("seed unit")
        .get(0);
    let project_num: i64 = project.id.parse().unwrap();
    client
        .execute(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, expense_type, principal_amount, due_date,
                  status, delay_penalty, paid_amount, paid_principal, capital_project_id,
                  installment_number)
             VALUES ($1, 'Outsider roof: Taksit 1/1', 'OWNER', 'CAPITAL_DUES', 100,
                     '2000-01-15', 'PAID', 0, 100, 100, $2, 1)",
            &[&unit, &project_num],
        )
        .await
        .expect("paid due");
    let disbursement = service
        .record_disbursement_as(
            &project.id,
            &site.to_string(),
            serde_json::from_value(serde_json::json!({
                "milestone_name": "Advance", "amount": "50.00",
                "recipient_name": "Contractor",
                "recipient_iban": "TR120006200000000000000099"
            }))
            .expect("disbursement request"),
            Some(&outsider),
        )
        .await
        .expect("disbursement");
    let authorized: Option<i64> = client
        .query_one(
            "SELECT authorized_by FROM capital_contractor_disbursements WHERE id = $1",
            &[&disbursement.id.parse::<i64>().unwrap()],
        )
        .await
        .expect("stored disbursement")
        .get(0);
    assert_eq!(authorized, None);
    assert_eq!(
        disbursement.authorized_by, None,
        "memory must mirror the DB value"
    );
    drop(client);
    drop(state);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn accruing_a_capital_project_with_a_180_char_title_succeeds() {
    use sitepulse_backend::models::CreateCapitalProjectRequest;
    use sitepulse_backend::services::capital_project_service::CapitalProjectService;

    let db = crate::test_db::create("capital_long_title").await;
    let client = db.owner.get().await.expect("test connection");
    let row = client
        .query_one(
            "SELECT u.id AS user_id, u.site_id FROM users u WHERE u.site_id IS NOT NULL \
             ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seed user");
    let (user, site): (i64, i64) = (row.get("user_id"), row.get("site_id"));
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload");
    let service = CapitalProjectService::new(state.clone());

    let title = "A".repeat(180);
    assert_eq!(title.len(), 180);
    let expected_period = format!("{title}: Taksit 1/1");

    let request: CreateCapitalProjectRequest = serde_json::from_value(serde_json::json!({
        "site_id": site.to_string(),
        "title": title,
        "total_budget": "1000.00",
        "target_start_date": "2026-01-01",
        "installments": [{
            "installment_number": 1,
            "total_installments": 1,
            "due_date": "2026-02-01",
            "installment_budget": "1000.00",
            "percentage": "100.00"
        }]
    }))
    .expect("request");

    let project = service
        .create_project_as(request, Some(&user.to_string()))
        .await
        .expect("project");
    let project_num: i64 = project.id.parse().expect("project id");

    let accrued = service
        .accrue_installment(&project.id, 1)
        .await
        .expect("capital accrual with 180-char title must succeed");
    assert!(accrued.charged_units_count > 0);

    let stored_periods: Vec<String> = client
        .query(
            "SELECT period FROM dues_liabilities WHERE capital_project_id = $1",
            &[&project_num],
        )
        .await
        .expect("stored dues")
        .into_iter()
        .map(|r| r.get(0))
        .collect();
    assert_eq!(stored_periods.len(), accrued.charged_units_count as usize);
    assert!(stored_periods.iter().all(|p| p == &expected_period));

    let view_period: String = client
        .query_one(
            "SELECT period FROM v_dues_effective_status WHERE id = \
             (SELECT id FROM dues_liabilities WHERE capital_project_id = $1 LIMIT 1)",
            &[&project_num],
        )
        .await
        .expect("v_dues_effective_status query")
        .get(0);
    assert_eq!(view_period, expected_period);

    let _drift_rows = client
        .query("SELECT fact FROM v_duplicated_fact_drift", &[])
        .await
        .expect("v_duplicated_fact_drift query");

    drop(client);
    drop(state);
    db.drop_db().await;
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-10-01-10
async fn an_edit_is_stored_and_a_stale_edit_conflicts() {
    use sitepulse_backend::models::{CreateCapitalProjectRequest, UpdateCapitalProjectRequest};
    use sitepulse_backend::services::capital_project_service::{
        CapitalProjectError, CapitalProjectService,
    };

    let db = crate::test_db::create("capital_edit").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one(
            "SELECT u.site_id FROM users u WHERE u.site_id IS NOT NULL ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seed user")
        .get(0);
    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload");
    let service = CapitalProjectService::new(state.clone());
    let installment = |number: i32| {
        serde_json::json!({
            "installment_number": number, "total_installments": 2,
            "due_date": "2026-02-01", "installment_budget": "600.00"
        })
    };
    let request: CreateCapitalProjectRequest = serde_json::from_value(serde_json::json!({
        "site_id": site.to_string(), "title": "  Stored roof ", "total_budget": "1200.00",
        "target_start_date": "2026-01-01", "contract_amount": "800.00",
        "installments": [installment(1), installment(2)]
    }))
    .expect("request");
    let project = service.create_project(request).await.expect("project");
    service
        .accrue_installment(&project.id, 1)
        .await
        .expect("accrual");

    let title_only = |title: &str| UpdateCapitalProjectRequest {
        title: Some(title.to_string()),
        ..Default::default()
    };
    service
        .update_project(&project.id, title_only("Renamed roof"))
        .await
        .expect("edit of an unchanged project");
    let stale = service
        .plan_update(&project.id, title_only("Stale roof"))
        .await
        .expect("plan");
    let revision = UpdateCapitalProjectRequest {
        total_budget: Some(Decimal::from(1500)),
        decision_reference: Some("2026/04".to_string()),
        ..Default::default()
    };
    service
        .update_project(&project.id, revision)
        .await
        .expect("budget revision");
    assert!(matches!(
        service.commit_update(stale).await,
        Err(CapitalProjectError::Conflict(_))
    ));

    let project_num: i64 = project.id.parse().expect("project id");
    let row = client
        .query_one(
            "SELECT title, total_budget, decision_reference FROM capital_projects WHERE id = $1",
            &[&project_num],
        )
        .await
        .expect("stored project");
    assert_eq!(row.get::<_, String>(0), "Renamed roof");
    assert_eq!(row.get::<_, Decimal>(1), Decimal::from(1500));
    assert_eq!(row.get::<_, Option<String>>(2).as_deref(), Some("2026/04"));
    let stored: Vec<(String, Decimal)> = client
        .query(
            "SELECT id::text, installment_budget FROM capital_project_installments
             WHERE project_id = $1 ORDER BY installment_number",
            &[&project_num],
        )
        .await
        .expect("stored schedule")
        .iter()
        .map(|r| (r.get(0), r.get(1)))
        .collect();
    let budgets: Vec<Decimal> = stored.iter().map(|(_, budget)| *budget).collect();
    assert_eq!(budgets, vec![Decimal::from(600), Decimal::from(900)]);
    let inner = state.inner.read().await;
    let open_id = inner
        .capital_installments
        .iter()
        .find(|i| i.project_id == project.id && !i.is_accrued)
        .map(|i| i.id.clone());
    assert_eq!(
        open_id.as_ref(),
        Some(&stored[1].0),
        "memory keeps the database id"
    );

    drop(inner);
    drop(client);
    drop(state);
    db.drop_db().await;
}
