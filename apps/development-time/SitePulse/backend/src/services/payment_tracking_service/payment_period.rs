use chrono::{DateTime, NaiveDate, Utc};

use super::PaymentError;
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
    let value_date = value_date.unwrap_or(requested_local_date);
    Some(PaymentError::Conflict(format!(
        "RC-1 (CL-1): Billing period {period_name} is closed. Record the payment on today's date, retain bank value date {value_date}, and settle the debt. Alternative: payment_date today, value_date {value_date}."
    )))
}

pub(super) async fn recording_dates(
    state: &AppState,
    site_id: &str,
    issued_at: DateTime<Utc>,
) -> (NaiveDate, NaiveDate) {
    let inner = state.inner.read().await;
    let today = crate::services::finance_common::local_date(&inner, site_id, issued_at);
    let operating_date = crate::services::finance_common::site_today(&inner, site_id);
    let booked_on =
        crate::services::finance_common::open_period_booking_date(&inner, site_id, operating_date);
    (today, booked_on)
}
