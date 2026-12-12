//! One test per month close check (C1–C10): the check passes on a clean month,
//! then one fact changes and it blocks or warns.

use std::sync::Arc;

use chrono::{DateTime, TimeZone, Utc};
use serde_json::json;
use sitepulse_backend::domain::clock::Clock;
use sitepulse_backend::models::*;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::state::AppState;

use crate::billing_period_lifecycle_tests::{fixture, PERIOD_ID, SITE, UNIT};

#[derive(Debug)]
struct FixedClock(DateTime<Utc>);

impl Clock for FixedClock {
    fn now(&self) -> DateTime<Utc> {
        self.0
    }
}

fn clock(year: i32, month: u32, day: u32) -> Arc<FixedClock> {
    Arc::new(FixedClock(
        Utc.with_ymd_and_hms(year, month, day, 12, 0, 0)
            .single()
            .expect("valid instant"),
    ))
}

/// October 2026, settled, seen from November: one unit, one accrual.
async fn clean_month() -> AppState {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "100.00")
        .await
        .with_clock(clock(2026, 11, 19));
    state
        .inner
        .write()
        .await
        .units
        .retain(|unit| unit.id == UNIT);
    state
}

async fn status_of(state: &AppState, check_id: &str) -> CloseCheckStatus {
    BillingPeriodService::new(state)
        .evaluate_close(SITE, PERIOD_ID)
        .await
        .expect("close checks")
        .checks
        .into_iter()
        .find(|check| check.check_id == check_id)
        .unwrap_or_else(|| panic!("{check_id} is missing"))
        .status
}

fn record<T: serde::de::DeserializeOwned>(value: serde_json::Value) -> T {
    serde_json::from_value(value).expect("test record")
}

// covers: SC-07-12-63
#[tokio::test]
async fn c1_blocks_before_the_month_has_ended() {
    let state = clean_month().await;
    assert_eq!(status_of(&state, "C1").await, CloseCheckStatus::Passed);

    let state = state.with_clock(clock(2026, 10, 31));
    assert_eq!(status_of(&state, "C1").await, CloseCheckStatus::Blocked);
}

// covers: SC-07-12-65
#[tokio::test]
async fn c3_blocks_when_an_occupied_unit_has_no_accrual() {
    let state = clean_month().await;
    assert_eq!(status_of(&state, "C3").await, CloseCheckStatus::Passed);

    state.inner.write().await.dues.clear();
    assert_eq!(status_of(&state, "C3").await, CloseCheckStatus::Blocked);
}

// covers: SC-07-12-66
#[tokio::test]
async fn c4_blocks_while_an_earlier_month_has_a_pending_reopen_request() {
    let state = clean_month().await;
    assert_eq!(status_of(&state, "C4").await, CloseCheckStatus::Passed);

    {
        let mut inner = state.inner.write().await;
        let mut september = inner.dues_periods[0].clone();
        september.id = "period-sep-2026".to_string();
        september.period_name = "2026-09".to_string();
        september.status = DuesPeriodStatus::Closed;
        inner.dues_periods.push(september);
        inner.dues_period_reopen_requests.push(record(json!({
            "id": "reopen-1", "site_id": SITE, "period_id": "period-sep-2026",
            "reason": "Late supplier invoice", "additional_period_ids": [],
            "requested_by": "manager", "requested_at": "2026-11-01T00:00:00Z",
            "status": "PENDING", "self_approved": false
        })));
    }
    assert_eq!(status_of(&state, "C4").await, CloseCheckStatus::Blocked);
}

// covers: SC-07-12-69
#[tokio::test]
async fn c7_warns_while_a_waiver_waits_for_approval() {
    let state = clean_month().await;
    assert_eq!(status_of(&state, "C7").await, CloseCheckStatus::Passed);

    state.inner.write().await.finance.adjustments.push(record(json!({
        "id": 1, "site_id": SITE, "unit_id": UNIT, "due_id": "due-oct", "kind": "WAIVE",
        "amount": "10.00", "reason": "Hardship", "source": "MANUAL", "requested_by": "manager",
        "requested_at": "2026-11-01T00:00:00Z", "status": REQUEST_PENDING, "self_approved": false
    })));
    assert_eq!(status_of(&state, "C7").await, CloseCheckStatus::Warning);
}

// covers: SC-07-12-70
#[tokio::test]
async fn c8_warns_while_an_expense_of_the_month_waits_for_approval() {
    let state = clean_month().await;
    assert_eq!(status_of(&state, "C8").await, CloseCheckStatus::Passed);

    state
        .inner
        .write()
        .await
        .finance
        .expenses
        .push(record(json!({
            "id": 1, "site_id": SITE, "vendor_id": 1, "invoice_number": "F-1",
            "invoice_date": "2026-10-05", "category": "CLEANING", "net_amount": "100.00",
            "vat_amount": "20.00", "total_amount": "120.00", "status": REQUEST_PENDING,
            "approvals": [], "created_by": "manager", "created_at": "2026-10-05T00:00:00Z"
        })));
    assert_eq!(status_of(&state, "C8").await, CloseCheckStatus::Warning);
}

// covers: SC-07-12-71
#[tokio::test]
async fn c10_blocks_when_the_trial_balance_does_not_balance() {
    let state = clean_month().await;
    assert_eq!(status_of(&state, "C10").await, CloseCheckStatus::Passed);

    {
        let mut inner = state.inner.write().await;
        inner.finance.journal_entries.push(record(json!({
            "id": 900, "site_id": SITE, "entry_date": "2026-10-10", "kind": "MANUAL",
            "description": "One-sided entry", "created_by": "manager",
            "created_at": "2026-10-10T00:00:00Z"
        })));
        inner.finance.journal_lines.push(record(json!({
            "id": 901, "entry_id": 900,
            "account_code": sitepulse_backend::domain::double_entry::BANK,
            "debit": "5.00", "credit": "0.00"
        })));
    }
    assert_eq!(status_of(&state, "C10").await, CloseCheckStatus::Blocked);
}
