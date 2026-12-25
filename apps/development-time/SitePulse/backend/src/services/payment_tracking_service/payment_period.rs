use chrono::{DateTime, NaiveDate, Utc};

use super::{PaymentError, PaymentResult};
use crate::state::{AppState, AppStateInner};

pub(super) fn closed_period_error(
    inner: &AppStateInner,
    site_id: &str,
    requested_at: DateTime<Utc>,
    value_date: Option<NaiveDate>,
) -> Option<PaymentError> {
    let requested_local_date =
        crate::services::finance_common::local_date(inner, site_id, requested_at);
    let period_name = inner.dues_periods.iter().find_map(|period| {
        let is_closed = crate::auth::same_id(&period.site_id, site_id)
            && matches!(
                period.status,
                crate::models::DuesPeriodStatus::Closed | crate::models::DuesPeriodStatus::Locked
            );
        let billing_period =
            crate::domain::billing_period::BillingPeriod::parse(&period.period_name).ok()?;
        (is_closed
            && requested_local_date >= billing_period.first_day()
            && requested_local_date <= billing_period.last_day())
        .then(|| period.period_name.clone())
    })?;
    Some(closed_period_conflict(
        &period_name,
        value_date.unwrap_or(requested_local_date),
    ))
}

/// The RC-1 refusal, with the alternative the caller can send instead.
fn closed_period_conflict(period_name: &str, value_date: NaiveDate) -> PaymentError {
    PaymentError::Conflict(format!(
        "RC-1 (CL-1): Billing period {period_name} is closed. Record the payment on today's date, retain bank value date {value_date}, and settle the debt. Alternative: payment_date today, value_date {value_date}."
    ))
}

/// Re-checks RC-1 inside the payment transaction. The check against memory can
/// miss a close that commits after it; this one locks the month's period row,
/// so a concurrent close is either seen here or waits for the payment.
pub(super) async fn ensure_month_open_in_transaction(
    state: &AppState,
    tx: &deadpool_postgres::Transaction<'_>,
    site_id: &str,
    site_num: i64,
    requested_at: DateTime<Utc>,
    value_date: Option<NaiveDate>,
) -> PaymentResult<()> {
    let requested_local_date = {
        let inner = state.inner.read().await;
        crate::services::finance_common::local_date(&inner, site_id, requested_at)
    };
    let period_key = requested_local_date.format("%Y-%m").to_string();
    let frozen = crate::db::tx_lock_period_month_is_frozen(tx, site_num, &period_key)
        .await
        .map_err(|error| {
            PaymentError::Unavailable(format!(
                "Payment was not recorded: {}",
                crate::db::describe_db_error(&error)
            ))
        })?;
    if frozen {
        return Err(closed_period_conflict(
            &period_key,
            value_date.unwrap_or(requested_local_date),
        ));
    }
    Ok(())
}

pub(super) async fn recording_dates(
    state: &AppState,
    site_id: &str,
    issued_at: DateTime<Utc>,
) -> (NaiveDate, NaiveDate) {
    let inner = state.inner.read().await;
    let today = crate::services::finance_common::local_date(&inner, site_id, issued_at);
    let operating_date =
        crate::services::finance_common::local_date(&inner, site_id, state.clock.now());
    let booked_on =
        crate::services::finance_common::open_period_booking_date(&inner, site_id, operating_date);
    (today, booked_on)
}

/// A statement line is stamped at noon of its arrival day. One that arrives today
/// takes the recording time instead, so a month closed earlier or later the same
/// day counts it exactly once (#1810). `value_date` keeps the bank day.
pub(super) async fn recorded_at(
    state: &crate::state::AppState,
    req: &crate::models::RecordManualPaymentRequest,
    issued_at: DateTime<Utc>,
    now: DateTime<Utc>,
) -> DateTime<Utc> {
    if !matches!(
        req.payment_channel,
        crate::models::PaymentChannel::BankStatement
    ) {
        return issued_at;
    }
    let inner = state.inner.read().await;
    let site_id = req.site_id.as_deref().unwrap_or_default();
    let day = |at| crate::services::finance_common::local_date(&inner, site_id, at);
    if day(issued_at) == day(now) {
        now
    } else {
        issued_at
    }
}
