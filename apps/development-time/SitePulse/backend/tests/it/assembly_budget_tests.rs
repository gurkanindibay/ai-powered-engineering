//! STORY-07-26 the budget an assembly record adopts (TM-5, TM-11) and the
//! escalation warnings (TM-13).

use std::sync::Arc;

use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::domain::fiscal_year::FiscalYearState;
use sitepulse_backend::models::*;
use sitepulse_backend::services::finance_common::FinanceError;
use sitepulse_backend::services::fiscal_year_assembly_service::record_assembly_decision;
use sitepulse_backend::services::management_term_service;
use sitepulse_backend::services::operating_budget_service::budget_in_force;
use sitepulse_backend::state::AppState;

use crate::billing_period_lifecycle_tests::{liability, manager, SITE, UNIT};
use crate::fiscal_year_assembly_tests::{audited_year_fixture, release_managers};

const INTERIM: &str = "900";
const NEXT: &str = "901";

#[derive(Debug)]
struct FixedClock(DateTime<Utc>);

impl Clock for FixedClock {
    fn now(&self) -> DateTime<Utc> {
        self.0
    }
}

fn day(y: i32, m: u32, d: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(y, m, d).unwrap()
}

fn money(value: &str) -> Decimal {
    Decimal::from_str_exact(value).unwrap()
}

fn budget(id: &str, status: &str, monthly: &str) -> OperatingBudget {
    let monthly = money(monthly);
    let annual = monthly * Decimal::from(12);
    OperatingBudget {
        id: id.to_string(),
        site_id: SITE.to_string(),
        fiscal_year: 2027,
        period_start: day(2027, 1, 1),
        period_end: day(2027, 12, 31),
        status: status.to_string(),
        previous_budget_id: None,
        baseline_annual_amount: annual,
        total_annual_amount: annual,
        increase_rate: None,
        cap_rate: None,
        assembly_decision_ref: None,
        assembly_decision_date: None,
        interim_issued_on: (status == BUDGET_INTERIM).then(|| day(2027, 1, 1)),
        interim_deadline: (status == BUDGET_INTERIM).then(|| day(2027, 4, 1)),
        objection_deadline: None,
        effective_from: None,
        superseded_from: None,
        notes: None,
        created_by: "manager".to_string(),
        created_at: Utc.with_ymd_and_hms(2026, 11, 1, 9, 0, 0).unwrap(),
        lines: Vec::new(),
        unit_shares: vec![OperatingBudgetUnitShare {
            unit_id: UNIT.to_string(),
            unit_label: "D:14".to_string(),
            land_share: 1,
            annual_amount: annual,
            monthly_amount: monthly,
        }],
        service_records: Vec::new(),
        objections: Vec::new(),
    }
}

/// 10 March 2027: January to March are accrued at 100 under the provisional
/// budget, January and February are closed, and a draft for the year waits.
async fn provisional_year(next_monthly: &str, january_paid: &str) -> AppState {
    let state = audited_year_fixture(FiscalYearState::Audited)
        .await
        .with_clock(Arc::new(FixedClock(
            Utc.with_ymd_and_hms(2027, 3, 10, 9, 0, 0).unwrap(),
        )));
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.operating_budgets = vec![
            budget(INTERIM, BUDGET_INTERIM, "100.00"),
            budget(NEXT, BUDGET_DRAFT, next_monthly),
        ];
        for month in 1..=3 {
            let mut due = liability(&format!("due-{month}"), "100.00", "0.00");
            due.period = format!("2027-{month:02}");
            due.due_date = day(2027, month, 15);
            if month == 1 {
                due.paid_principal = money(january_paid);
                due.total_amount = due.principal_amount - due.paid_principal;
            }
            inner
                .dues_budget_basis
                .insert(due.id.clone(), INTERIM.to_string());
            inner.dues.push(due);
            inner.dues_periods.push(DuesPeriod {
                id: format!("p-2027-{month:02}"),
                site_id: SITE.to_string(),
                period_name: format!("2027-{month:02}"),
                due_date: day(2027, month, 15),
                status: if month == 3 {
                    DuesPeriodStatus::Active
                } else {
                    DuesPeriodStatus::Closed
                },
                review_status: Default::default(),
                created_at: None,
            });
        }
    }
    state
}

async fn adopt(
    state: &AppState,
    effective_month: &str,
    correct_earlier_months: bool,
) -> Result<FiscalYearAssemblyDecision, FinanceError> {
    let request = RecordFiscalYearAssemblyDecisionRequest {
        outcome: AssemblyDecisionOutcome::Approved,
        decision_id: None,
        decided_on: Some(day(2027, 3, 10)),
        call_number: Some(1),
        title: None,
        text: None,
        notes: None,
        manager_releases: release_managers(state).await,
        election: None,
        budget: Some(AssemblyBudgetAdoption {
            budget_id: NEXT.to_string(),
            effective_month: effective_month.to_string(),
            correct_earlier_months,
        }),
    };
    record_assembly_decision(state, &manager("mgr-1"), 2026, request, "adopt").await
}

/// `(billed month, principal)` of the charges posted by the adoption.
async fn adjustments(state: &AppState) -> Vec<(String, Decimal)> {
    let inner = state.inner.read().await;
    let mut found: Vec<_> = inner
        .dues
        .iter()
        .filter(|due| inner.dues_budget_basis.get(&due.id).map(String::as_str) == Some(NEXT))
        .map(|due| {
            assert_eq!(due.due_date, day(2027, 3, 10), "posted in the open month");
            (
                inner.dues_source_period[&due.id].clone(),
                due.principal_amount,
            )
        })
        .collect();
    found.sort();
    found
}

async fn principal(state: &AppState, due_id: &str) -> Decimal {
    let inner = state.inner.read().await;
    inner
        .dues
        .iter()
        .find(|due| due.id == due_id)
        .unwrap()
        .principal_amount
}

async fn basis_on(state: &AppState, date: NaiveDate) -> String {
    let inner = state.inner.read().await;
    budget_in_force(&inner, SITE, date).unwrap().id.clone()
}

// covers: SC-07-26-10
#[tokio::test]
async fn adopted_dues_apply_from_the_named_month() {
    let state = provisional_year("120.00", "0.00").await;

    let record = adopt(&state, "2027-03", false).await.unwrap();

    let adopted = record.adopted_budget.expect("the record keeps the budget");
    assert_eq!(adopted.budget_id, NEXT);
    assert_eq!(adopted.total_annual_amount, money("1440.00"));
    assert_eq!(adopted.effective_month, "2027-03");
    assert_eq!(adopted.charged_total, money("20.00"));
    assert_eq!(
        adjustments(&state).await,
        [("2027-03".to_string(), money("20.00"))]
    );
    assert_eq!(principal(&state, "due-1").await, money("100.00"));
    assert_eq!(basis_on(&state, day(2027, 2, 15)).await, INTERIM);
    assert_eq!(basis_on(&state, day(2027, 3, 15)).await, NEXT);
}

// covers: SC-07-26-11
#[tokio::test]
async fn ordered_correction_posts_earlier_months_in_the_open_month() {
    let state = provisional_year("120.00", "0.00").await;

    let record = adopt(&state, "2027-03", true).await.unwrap();

    let adopted = record.adopted_budget.unwrap();
    assert_eq!(adopted.adjustment_count, 3);
    assert_eq!(adopted.charged_total, money("60.00"));
    assert_eq!(
        adjustments(&state).await,
        [
            ("2027-01".to_string(), money("20.00")),
            ("2027-02".to_string(), money("20.00")),
            ("2027-03".to_string(), money("20.00")),
        ]
    );
    for due in ["due-1", "due-2", "due-3"] {
        assert_eq!(principal(&state, due).await, money("100.00"), "{due}");
    }
    assert_eq!(basis_on(&state, day(2027, 1, 15)).await, NEXT);
}

// covers: SC-07-26-14
#[tokio::test]
async fn lower_adopted_dues_are_credited_and_a_paid_excess_becomes_an_advance() {
    let state = provisional_year("80.00", "100.00").await;

    let record = adopt(&state, "2027-01", false).await.unwrap();

    let adopted = record.adopted_budget.unwrap();
    assert_eq!(adopted.credited_total, money("60.00"));
    assert_eq!(adopted.charged_total, Decimal::ZERO);
    assert_eq!(principal(&state, "due-1").await, money("80.00"));
    let inner = state.inner.read().await;
    let credits: Vec<_> = inner
        .finance
        .corrections
        .iter()
        .filter(|c| c.kind == CORRECTION_CREDIT_NOTE && c.status == REQUEST_APPROVED)
        .collect();
    assert_eq!(credits.len(), 3);
    let january = credits.iter().find(|c| c.due_id == "due-1").unwrap();
    assert_eq!(january.advance_credited, Some(money("20.00")));
}

// covers: SC-07-26-15
#[tokio::test]
async fn adoption_refusals_leave_the_year_and_the_dues_unchanged() {
    let state = provisional_year("120.00", "0.00").await;
    assert!(matches!(
        adopt(&state, "2026-12", false).await,
        Err(FinanceError::Invalid(_))
    ));
    state
        .inner
        .write()
        .await
        .dues_periods
        .iter_mut()
        .filter(|p| p.period_name == "2027-03")
        .for_each(|p| p.status = DuesPeriodStatus::Closed);
    let closed = adopt(&state, "2027-03", false).await;
    assert!(
        matches!(&closed, Err(FinanceError::Conflict(message)) if message.starts_with("RC-3")),
        "{closed:?}"
    );
    let inner = state.inner.read().await;
    assert!(inner.fiscal_year_assembly_decisions.is_empty());
    assert_eq!(inner.dues.len(), 3);
    assert!(inner
        .operating_budgets
        .iter()
        .any(|b| b.id == NEXT && b.status == BUDGET_DRAFT));
}

// covers: SC-07-26-12
#[tokio::test]
async fn warnings_follow_the_deadline_until_the_assembly_is_recorded() {
    let state = provisional_year("120.00", "0.00").await;
    state
        .inner
        .write()
        .await
        .operating_budgets
        .iter_mut()
        .filter(|b| b.id == INTERIM)
        .for_each(|b| b.interim_deadline = Some(day(2027, 3, 1)));

    let before = management_term_service::describe(&state, SITE)
        .await
        .unwrap();
    assert_eq!(before.assembly_deadline, Some(day(2027, 1, 31)));
    assert_eq!(
        before.warnings,
        ["ASSEMBLY_OVERDUE", "PROVISIONAL_BUDGET_OVERDUE"]
    );

    adopt(&state, "2027-03", false).await.unwrap();

    let after = management_term_service::describe(&state, SITE)
        .await
        .unwrap();
    assert!(after.warnings.is_empty(), "{:?}", after.warnings);
    assert_eq!(after.provisional_budget_deadline, None);
}
