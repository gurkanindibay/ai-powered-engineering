//! Shared automatic period close prerequisites.
use crate::domain::billing_period::BillingPeriod;
use crate::models::{AutoCloseAttention, Site};
use crate::state::AppStateInner;
use chrono::{Datelike, NaiveDate, Utc};

pub(crate) struct CloseDeadlineNotices<'a> {
    site_id: &'a str,
    legacy_prefix: String,
    deadline_prefix: String,
}

impl<'a> CloseDeadlineNotices<'a> {
    pub(crate) fn new(site_id: &'a str, target: BillingPeriod) -> Self {
        let category =
            crate::services::period_notification_service::PeriodNotificationEvent::CloseDeadline
                .category();
        Self {
            site_id,
            legacy_prefix: format!("period-close-reminder:{}:{}:", site_id, target.key()),
            deadline_prefix: format!("{}:close-deadline:{}:", category, target.key()),
        }
    }

    pub(crate) fn latest_sent(&self, inner: &AppStateInner) -> Option<chrono::DateTime<Utc>> {
        inner
            .finance
            .notifications
            .iter()
            .filter(|notice| {
                notice.status == crate::models::NOTIFY_SENT
                    && (notice.dedupe_key.starts_with(&self.legacy_prefix)
                        || (crate::auth::same_id(&notice.site_id, self.site_id)
                            && notice.dedupe_key.starts_with(&self.deadline_prefix)))
            })
            .map(|notice| notice.sent_at.unwrap_or(notice.created_at))
            .max()
    }

    pub(crate) fn has_waited(
        &self,
        inner: &AppStateInner,
        timezone: &str,
        today: NaiveDate,
    ) -> bool {
        self.latest_sent(inner).is_some_and(|sent_at| {
            today >= crate::domain::clock::local_date(timezone, sent_at) + chrono::Days::new(3)
        })
    }
}

pub(crate) fn has_reopened_period(
    inner: &AppStateInner,
    site_id: &str,
    target: BillingPeriod,
) -> bool {
    inner.dues_periods.iter().any(|candidate| {
        if !crate::auth::same_id(&candidate.site_id, site_id)
            || !candidate.status.is_open()
            || !BillingPeriod::parse(&candidate.period_name).is_ok_and(|month| month <= target)
        {
            return false;
        }
        let last_close = inner
            .dues_period_snapshots
            .iter()
            .filter(|snapshot| {
                crate::auth::same_id(&snapshot.site_id, site_id)
                    && crate::auth::same_id(&snapshot.period_id, &candidate.id)
            })
            .map(|snapshot| snapshot.closed_at)
            .max();
        last_close.is_some_and(|closed_at| {
            inner.dues_period_reopen_requests.iter().any(|request| {
                crate::auth::same_id(&request.site_id, site_id)
                    && crate::auth::same_id(&request.period_id, &candidate.id)
                    && request.status == "APPROVED"
                    && request
                        .decided_at
                        .is_some_and(|decided_at| decided_at > closed_at)
            })
        })
    })
}

/// Local date on which the pending close reminder's three-day wait ends.
pub(crate) fn automatic_close_retry_date(
    inner: &AppStateInner,
    site: &Site,
    now: chrono::DateTime<Utc>,
) -> Option<NaiveDate> {
    let today = crate::domain::clock::local_date(&site.timezone, now);
    let target = crate::domain::accrual_schedule::previous_period(BillingPeriod::of_date(today));
    let notices = CloseDeadlineNotices::new(&site.id, target);
    let sent = notices.latest_sent(inner)?;
    let retry = crate::domain::clock::local_date(&site.timezone, sent) + chrono::Days::new(3);
    (retry > today).then_some(retry)
}

/// Read-only view of the same prerequisites the scheduler uses.
pub(crate) fn automatic_close_attention(
    inner: &AppStateInner,
    site: &Site,
    now: chrono::DateTime<Utc>,
) -> Option<AutoCloseAttention> {
    let today = crate::domain::clock::local_date(&site.timezone, now);
    let target = crate::domain::accrual_schedule::previous_period(BillingPeriod::of_date(today));
    let mut open_months = inner
        .dues_periods
        .iter()
        .filter(|period| crate::auth::same_id(&period.site_id, &site.id) && period.status.is_open())
        .filter_map(|period| BillingPeriod::parse(&period.period_name).ok());
    let target_is_open = open_months.clone().any(|month| month == target);
    if !target_is_open {
        return open_months
            .any(|month| month < target)
            .then_some(AutoCloseAttention::EarlierPeriodStillOpen);
    }
    if today.day() < u32::from(site.auto_close_day) {
        return None;
    }
    let notices = CloseDeadlineNotices::new(&site.id, target);
    if !notices.has_waited(inner, &site.timezone, today) {
        return Some(AutoCloseAttention::ReminderPending);
    }
    if has_reopened_period(inner, &site.id, target) {
        return Some(AutoCloseAttention::ReopenedPeriod);
    }
    Some(AutoCloseAttention::ReviewChecks)
}
