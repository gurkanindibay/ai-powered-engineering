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
        let legacy_prefix = format!("period-close-reminder:{}:{}:", site_id, target.key());
        let deadline_prefix = format!(
            "{}:close-deadline:{}:",
            crate::services::period_notification_service::PeriodNotificationEvent::CloseDeadline
                .category(),
            target.key()
        );
        if local.day() >= reminder_day && target_id.is_some() {
            let already_notified = {
                let inner = state.inner.read().await;
                inner.finance.notifications.iter().any(|notice| {
                    notice.status == crate::models::NOTIFY_SENT
                        && (notice.dedupe_key.starts_with(&legacy_prefix)
                            || (crate::auth::same_id(&notice.site_id, &site_id)
                                && notice.dedupe_key.starts_with(&deadline_prefix)))
                })
            };
            if !already_notified {
                let planned = {
                    let inner = state.inner.read().await;
                    let ref_key = format!("close-deadline:{}:{}", target.key(), local);
                    crate::services::period_notification_service::prepare_role_notifications(
                        &inner,
                        &site_id,
                        crate::services::period_notification_service::PeriodNotificationEvent::CloseDeadline,
                        crate::services::period_notification_service::RoleNotificationPayload {
                            today: crate::services::management_term_service::today_for(
                                state, &inner, &site_id,
                            ),
                            reference_key: &ref_key,
                            subject: "Dönem kapanışı yaklaşıyor",
                            body: "Önceki aidat döneminin otomatik kapanışına 3 gün kaldı. Lütfen kapanış öncesi kontrol edin.",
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
        if local.day() >= u32::from(close_day) {
            if let Some(period_id) = target_id {
                let notice_is_old_enough = {
                    let inner = state.inner.read().await;
                    inner
                        .finance
                        .notifications
                        .iter()
                        .filter(|notice| {
                            notice.status == crate::models::NOTIFY_SENT
                                && (notice.dedupe_key.starts_with(&legacy_prefix)
                                    || (crate::auth::same_id(&notice.site_id, &site_id)
                                        && notice.dedupe_key.starts_with(&deadline_prefix)))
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
                        let failing = match crate::services::billing_period_service::BillingPeriodService::new(state)
                            .evaluate_close_checks(&site_id, Some(&period_id), None)
                            .await
                        {
                            Ok(eval) => eval
                                .checks
                                .into_iter()
                                .filter(|c| c.status != crate::models::CloseCheckStatus::Passed)
                                .map(|c| format!("{}: {}", c.check_id, c.message))
                                .collect::<Vec<_>>(),
                            Err(eval_error) => {
                                tracing::warn!(
                                    site_id,
                                    period_id,
                                    error = %eval_error,
                                    "Failed to evaluate close checks for auto-close failure notice"
                                );
                                Vec::new()
                            }
                        };
                        let body = if failing.is_empty() {
                            format!("{} dönemi otomatik kapatılamadı: {}", target.key(), error)
                        } else {
                            format!(
                                "{} dönemi otomatik kapatılamadı. Başarısız kontroller: {}",
                                target.key(),
                                failing.join("; ")
                            )
                        };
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
                                    body: &body,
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
    send_overdue_and_reopened_reminders(state, now).await;
    closed
}

/// Sends daily reminders to each site's closer for overdue open months (CL-6)
/// and reopened months waiting to be re-closed (RO-4, EC-14).
async fn send_overdue_and_reopened_reminders(state: &AppState, now: chrono::DateTime<Utc>) {
    use crate::models::DuesPeriodStatus;
    use crate::services::period_notification_service::{
        deliver_prepared_notifications, prepare_role_notifications, PeriodNotificationEvent,
        RoleNotificationPayload,
    };

    let sites: Vec<(String, String, u8)> = {
        let inner = state.inner.read().await;
        inner
            .sites
            .iter()
            .map(|s| (s.id.clone(), s.timezone.clone(), s.auto_close_day))
            .collect()
    };

    for (site_id, timezone, close_day) in sites {
        let local = crate::domain::clock::local_date(&timezone, now);
        let current = BillingPeriod::of_date(local);
        let target = crate::domain::accrual_schedule::previous_period(current);

        let (overdue_periods, reopened_periods) = {
            let inner = state.inner.read().await;
            let mut overdue = Vec::new();
            let mut reopened = Vec::new();
            for period in inner
                .dues_periods
                .iter()
                .filter(|p| crate::auth::same_id(&p.site_id, &site_id))
            {
                if period.status == DuesPeriodStatus::Reopened {
                    reopened.push(period.period_name.clone());
                } else if period.status.is_open()
                    && BillingPeriod::parse(&period.period_name).is_ok_and(|m| {
                        m < target || (m == target && local.day() >= u32::from(close_day))
                    })
                {
                    overdue.push(period.period_name.clone());
                }
            }
            overdue.sort();
            reopened.sort();
            (overdue, reopened)
        };

        if !overdue_periods.is_empty() {
            let planned = {
                let inner = state.inner.read().await;
                let ref_key = format!("overdue:{}:{}", site_id, local);
                let body = format!(
                    "Kapanışı geciken açık dönem(ler): {}. Lütfen dönem kapanışını tamamlayın.",
                    overdue_periods.join(", ")
                );
                prepare_role_notifications(
                    &inner,
                    &site_id,
                    PeriodNotificationEvent::CloseDeadline,
                    RoleNotificationPayload {
                        today: crate::services::management_term_service::today_for(
                            state, &inner, &site_id,
                        ),
                        reference_key: &ref_key,
                        subject: "Dönem kapanışı gecikti",
                        body: &body,
                        requester_ref: None,
                        closer_ref: None,
                    },
                )
            };
            deliver_prepared_notifications(state, planned).await;
        }

        if !reopened_periods.is_empty() {
            let planned = {
                let inner = state.inner.read().await;
                let ref_key = format!("reopened:{}:{}", site_id, local);
                let body = format!(
                    "Yeniden açılan dönem(ler) henüz tekrar kapatılmadı: {}. Lütfen düzeltme sonrası yeniden kapatın.",
                    reopened_periods.join(", ")
                );
                prepare_role_notifications(
                    &inner,
                    &site_id,
                    PeriodNotificationEvent::CloseDeadline,
                    RoleNotificationPayload {
                        today: crate::services::management_term_service::today_for(
                            state, &inner, &site_id,
                        ),
                        reference_key: &ref_key,
                        subject: "Yeniden açılan dönem kapatılmayı bekliyor",
                        body: &body,
                        requester_ref: None,
                        closer_ref: None,
                    },
                )
            };
            deliver_prepared_notifications(state, planned).await;
        }
    }
}
