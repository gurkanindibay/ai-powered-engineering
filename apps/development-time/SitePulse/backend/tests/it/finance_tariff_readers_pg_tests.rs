//! Regression coverage for PostgreSQL-backed tariff and receiving-account reads.

use axum::http::StatusCode;
use chrono::Datelike;
use rust_decimal::Decimal;
use sitepulse_backend::handlers::process_bank_incoming_webhook;
use sitepulse_backend::models::{
    BankIncomingWebhookRequest, BudgetLineInput, CreateOperatingBudgetRequest, DebtStatus,
    DebtorType, DuesLiability, ExpenseType,
};
use sitepulse_backend::services::analytics_service::AnalyticsService;
use sitepulse_backend::services::operating_budget_service::OperatingBudgetService;
use sitepulse_backend::services::reconciliation_store::{
    reconciliation_store, ReconciliationStore,
};
use sitepulse_backend::services::unit_store::UnitStore;
use sitepulse_backend::services::SiteBankAccountService;
use sitepulse_backend::state::AppState;

fn d(value: &str) -> Decimal {
    Decimal::from_str_exact(value).expect("valid decimal")
}

// covers: SC-07-03-08
#[tokio::test]
#[ignore = "needs PostgreSQL; run by the rust-db-test gate"]
async fn when_unmatched_webhook_targets_postgres_account_then_it_queues_without_account_mirror() {
    let database = crate::test_db::create("unmatched_webhook_account").await;
    let account_iban = "TR620020500009863791699999";
    sitepulse_backend::db::replace_active_site_bank_account(
        &database.pool,
        1,
        "KUVEYT_TURK",
        "Kuveyt Türk Katılım Bankası",
        account_iban,
        "Begonya Sitesi Yönetimi",
        "EXCEL",
        None,
        chrono::DateTime::from_timestamp(1_767_000_000, 0).expect("valid fixed fixture timestamp"),
    )
    .await
    .expect("configure a receiving account distinct from the seeded unit IBAN");
    let state = AppState::with_pool(Some(database.pool.clone()));
    state
        .reload_from_db()
        .await
        .expect("load database snapshot");
    assert!(state.inner.read().await.site_bank_accounts.is_empty());
    let account = SiteBankAccountService::new(state.clone())
        .get_active_account("1")
        .await
        .expect("read active account")
        .expect("seeded account");
    assert_eq!(account.iban, account_iban);
    let transaction_id = format!("pg-unmatched-{}", uuid::Uuid::new_v4());

    let (status, response) = process_bank_incoming_webhook(
        state.clone(),
        BankIncomingWebhookRequest {
            transaction_id: transaction_id.clone(),
            virtual_iban: account.iban,
            amount: d("123.45"),
            currency: Some("TRY".to_string()),
            sender_name: Some("Unknown sender".to_string()),
            sender_iban: None,
            description: Some("PG unmatched transfer".to_string()),
            value_date: None,
            signature: None,
        },
    )
    .await
    .expect("process transfer to configured account");
    assert_eq!(status, StatusCode::OK);
    assert_eq!(response.0.status, "UNMATCHED");
    let rows = reconciliation_store(&state)
        .get_queue(Some("1"))
        .await
        .expect("read persisted reconciliation queue");
    assert!(rows
        .iter()
        .any(|row| row.transaction.transaction_id == transaction_id));
    assert!(state.inner.read().await.site_bank_accounts.is_empty());
    database.drop_db().await;
}

// covers: SC-03-03-03
#[tokio::test]
#[ignore = "needs PostgreSQL; run by the rust-db-test gate"]
async fn when_database_backed_budget_and_analytics_run_then_they_use_house_type_tariffs() {
    let database = crate::test_db::create("finance_tariff_readers").await;
    let state = AppState::with_pool(Some(database.pool.clone()));
    state
        .reload_from_db()
        .await
        .expect("load database snapshot");
    assert!(state.inner.read().await.house_types.is_empty());

    let house_types = sitepulse_backend::services::unit_store::unit_store(&state)
        .get_house_types_for_site("1")
        .await
        .expect("load house-type tariffs");
    assert!(!house_types.is_empty(), "seed site has tariffs");
    let budget = OperatingBudgetService::new(state.clone())
        .create_draft(
            "1",
            CreateOperatingBudgetRequest {
                site_id: None,
                fiscal_year: crate::support::site_today().year(),
                period_start: None,
                period_end: None,
                notes: None,
                lines: vec![BudgetLineInput {
                    category: "CLEANING".to_string(),
                    description: None,
                    annual_amount: d("12000.00"),
                    allocation_key: Some("HOUSE_TYPE".to_string()),
                    unit_weights: Vec::new(),
                }],
            },
            "1",
        )
        .await
        .expect("create tariff-weighted PostgreSQL budget");
    assert!(budget.baseline_annual_amount > Decimal::ZERO);
    assert!(budget
        .unit_shares
        .iter()
        .any(|share| share.annual_amount > Decimal::ZERO));

    let as_of = crate::support::site_today();
    let unit = state
        .inner
        .read()
        .await
        .units
        .iter()
        .find(|unit| unit.site_id == "1")
        .cloned()
        .expect("seeded unit");
    let house_type = unit.house_type.as_deref().expect("seeded house type");
    let monthly_dues = house_types
        .iter()
        .find(|tariff| tariff.type_name.eq_ignore_ascii_case(house_type))
        .expect("tariff for seeded unit")
        .dues_amount;
    state.inner.write().await.dues.push(DuesLiability {
        id: "pg-tariff-overdue".to_string(),
        unit_id: unit.id.clone(),
        period: "2020-01".to_string(),
        principal_amount: d("1000.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1000.00"),
        due_date: as_of - chrono::Days::new(60),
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

    let analytics = AnalyticsService::new(&state)
        .collections("1", Some(1), Some(as_of))
        .await
        .expect("compute tariff-based PostgreSQL analytics");
    assert!(analytics.cash_flow_forecast[0].expected_inflow > Decimal::ZERO);
    let expected_score = sitepulse_backend::domain::collection_metrics::risk_score(
        &sitepulse_backend::domain::collection_metrics::RiskInput {
            overdue_amount: d("1000.00"),
            monthly_dues,
            oldest_days_overdue: 60,
            broken_plans: 0,
            open_disputes: 0,
            in_collection: false,
        },
    )
    .0;
    assert_eq!(
        analytics
            .at_risk_units
            .iter()
            .find(|risk| risk.unit_id == unit.id)
            .expect("overdue unit in at-risk analytics")
            .score,
        expected_score,
        "at-risk monthly dues should use PostgreSQL house-type tariff"
    );
    assert!(state.inner.read().await.house_types.is_empty());
    database.drop_db().await;
}
