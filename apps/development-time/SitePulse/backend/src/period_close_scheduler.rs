use chrono::{Datelike, Utc};

use crate::domain::billing_period::BillingPeriod;
use crate::state::AppState;

/// Emits the open-period limit warning only for a month opened by a successful
/// accrual. Callers pass the period actually accrued so manual and scheduled
/// accruals share the same limit check and deduplication key.
pub async fn emit_open_period_warning(state: &AppState, site_id: &str, period: BillingPeriod) {
    let warning = {
        let inner = state.inner.read().await;
        let Some(site) = inner
            .sites
            .iter()
            .find(|site| crate::auth::same_id(&site.id, site_id))
        else {
            return;
        };
        let opened = inner.dues_periods.iter().any(|candidate| {
            crate::auth::same_id(&candidate.site_id, site_id)
                && candidate.status.is_open()
                && BillingPeriod::parse(&candidate.period_name).ok() == Some(period)
        });
        if !opened {
            return;
        }
        let open_count = inner
            .dues_periods
            .iter()
            .filter(|candidate| {
                crate::auth::same_id(&candidate.site_id, site_id) && candidate.status.is_open()
            })
            .count();
        if open_count > usize::from(site.max_open_periods) {
            Some((open_count, site.max_open_periods))
        } else {
            None
        }
    };
    let Some((count, max_open)) = warning else {
        return;
    };
    let period_key = period.key();
    {
        let dedupe_key = format!("open-period-limit:{}:{}", site_id, period_key);
        let message = format!("{} billing periods are open. The configured maximum is {}. Close periods in order to keep the ledger current.", count, max_open);
        if let Err(error) = crate::services::notification_service::NotificationService::new(state)
            .notify_staff(
                site_id,
                "SYSTEM",
                "Open billing period limit exceeded",
                &message,
                &dedupe_key,
            )
            .await
        {
            tracing::error!(site_id, error = %error, "Open billing period warning failed");
        }
    }
}

/// Applies each opted-in site's close policy once per local calendar day.
/// Successful persisted notifications provide the durable three-day notice.
pub async fn run_automatic_period_closes(state: &AppState, now: chrono::DateTime<Utc>) -> usize {
    let configured = {
        let inner = state.inner.read().await;
        inner
            .sites
            .iter()
            .filter(|site| crate::services::site_mode_service::auto_close_enabled_in(&inner, site))
            .map(|site| (site.id.clone(), site.timezone.clone(), site.auto_close_day))
            .collect::<Vec<_>>()
    };
    let mut closed = 0;
    for (site_id, timezone, close_day) in configured {
        let local = crate::domain::clock::local_date(&timezone, now);
        let current = BillingPeriod::of_date(local);
        let target = crate::domain::accrual_schedule::previous_period(current);
        let target_id = {
            let inner = state.inner.read().await;
            inner
                .dues_periods
                .iter()
                .find(|period| {
                    crate::auth::same_id(&period.site_id, &site_id)
                        && BillingPeriod::parse(&period.period_name).ok() == Some(target)
                        && period.status.is_open()
                })
                .map(|period| period.id.clone())
        };
        let reminder_day = u32::from(close_day.saturating_sub(3));
        if local.day() >= reminder_day {
            if let Some(period_id) = &target_id {
                let prefix = format!("period-close-reminder:{}:{}:", site_id, target.key());
                let notified_at = {
                    let inner = state.inner.read().await;
                    let notifications = inner
                        .finance
                        .notifications
                        .iter()
                        .filter(|notice| {
                            notice.dedupe_key.starts_with(&prefix)
                                && notice.status == crate::models::NOTIFY_SENT
                        })
                        .filter_map(|notice| notice.sent_at.or(Some(notice.created_at)))
                        .max();
                    notifications
                };
                if notified_at.is_none() {
                    let key = format!("{}{}", prefix, local);
                    match crate::services::notification_service::NotificationService::new(state)
                        .notify_staff(
                            &site_id,
                            crate::services::period_notification_service::PeriodNotificationEvent::CloseDeadline.category(),
                            "Billing period closes soon",
                            "The previous billing period is scheduled to close in three days. Review it before the automatic close.",
                            &key,
                        )
                        .await
                    {
                        Ok(notices) if !notices.is_empty() && notices.iter().all(|n| n.status == crate::models::NOTIFY_SENT) => {}
                        Ok(_) => {}
                        Err(error) => tracing::error!(site_id, period_id, error = %error, "Billing period close reminder failed"),
                    }
                }
            }
        }
        if local.day() >= u32::from(close_day) {
            if let Some(period_id) = target_id {
                let reminder_prefix =
                    format!("period-close-reminder:{}:{}:", site_id, target.key());
                let notice_is_old_enough = {
                    let inner = state.inner.read().await;
                    inner
                        .finance
                        .notifications
                        .iter()
                        .filter(|notice| {
                            notice.dedupe_key.starts_with(&reminder_prefix)
                                && notice.status == crate::models::NOTIFY_SENT
                        })
                        .filter_map(|notice| notice.sent_at.or(Some(notice.created_at)))
                        .max()
                        .is_some_and(|sent_at| {
                            local
                                >= crate::domain::clock::local_date(&timezone, sent_at)
                                    + chrono::Days::new(3)
                        })
                };
                if !notice_is_old_enough {
                    continue;
                }
                let should_close = {
                    let inner = state.inner.read().await;
                    !inner.dues_periods.iter().any(|candidate| {
                        if !crate::auth::same_id(&candidate.site_id, &site_id)
                            || !candidate.status.is_open()
                            || !BillingPeriod::parse(&candidate.period_name)
                                .is_ok_and(|month| month <= target)
                        {
                            return false;
                        }
                        let last_close = inner
                            .dues_period_snapshots
                            .iter()
                            .filter(|snapshot| {
                                crate::auth::same_id(&snapshot.site_id, &site_id)
                                    && crate::auth::same_id(&snapshot.period_id, &candidate.id)
                            })
                            .map(|snapshot| snapshot.closed_at)
                            .max();
                        last_close.is_some_and(|closed_at| {
                            inner.dues_period_reopen_requests.iter().any(|request| {
                                crate::auth::same_id(&request.site_id, &site_id)
                                    && crate::auth::same_id(&request.period_id, &candidate.id)
                                    && request.status == "APPROVED"
                                    && request
                                        .decided_at
                                        .is_some_and(|decided_at| decided_at > closed_at)
                            })
                        })
                    })
                };
                if !should_close {
                    continue;
                }
                match crate::services::billing_period_service::BillingPeriodService::new(state)
                    .close_through(
                        &crate::services::finance_common::Caller::system(
                            &site_id,
                            "dues-scheduler",
                        ),
                        &period_id,
                        &format!("auto-close:{}:{}", site_id, local),
                    )
                    .await
                {
                    Ok(snapshots) => closed += snapshots.len(),
                    Err(error) => {
                        tracing::error!(site_id, period_id, error = %error, "Automatic billing period close failed");
                        let planned = {
                            let inner = state.inner.read().await;
                            let ref_key = format!("{}:{}", period_id, local);
                            crate::services::period_notification_service::prepare_role_notifications(
                                &inner,
                                &site_id,
                                crate::services::period_notification_service::PeriodNotificationEvent::AutoCloseFailed,
                                crate::services::period_notification_service::RoleNotificationPayload {
                                    today: crate::services::management_term_service::today_for(state, &inner, &site_id),
                                    reference_key: &ref_key,
                                    subject: "Otomatik dönem kapanışı başarısız",
                                    body: &format!(
                                        "{} dönemi otomatik kapatılamadı. Lütfen dönem kapanış koşullarını kontrol edin.",
                                        target.key()
                                    ),
                                    requester_ref: None,
                                    closer_ref: None,
                                },
                            )
                        };
                        crate::services::period_notification_service::deliver_prepared_notifications(
                            state, planned,
                        )
                        .await;
                    }
                }
            }
        }
    }
    closed
}
