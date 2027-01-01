//! Site mode (#1001, SM-1–SM-4). The mode changes defaults and presentation only,
//! never a lock, a check result, a correction path or a year transition.

use sitepulse_domain::domain::FinanceError;
use tokio::sync::Mutex;

use crate::{
    authorization::{same_site, SiteId},
    db::site_mode_repository as repo,
    domain::billing_period::BillingPeriod,
    models::{ModeActor, Site, SiteMode, SiteModeResponse, SiteModeState},
    services::{accountant_service, finance_common::FinanceResult},
    state::{AppState, AppStateInner},
};

/// Serialises check-and-store, so an assignment and a removal at the same time
/// cannot leave the mode of the earlier one.
static MODE_CHANGES: Mutex<()> = Mutex::const_new(());

fn key(site_id: &str) -> String {
    SiteId::parse(site_id).map_or_else(|_| site_id.to_string(), |id| id.as_i64().to_string())
}

/// The recorded mode, or the one that follows the accountant when nothing is recorded.
pub(crate) fn recorded(inner: &AppStateInner, site_id: &str) -> SiteModeState {
    inner
        .site_modes
        .get(&key(site_id))
        .copied()
        .unwrap_or_else(|| {
            let present = accountant_service::site_has_accountant_in_memory(inner, site_id);
            SiteModeState {
                mode: SiteMode::following_accountant(present),
                accountant_present: present,
                auto_close_chosen: false,
            }
        })
}

/// Auto-close is on by default in simple mode until somebody saves the policy (SM-3).
pub(crate) fn auto_close_enabled_in(inner: &AppStateInner, site: &Site) -> bool {
    let record = recorded(inner, &site.id);
    site.auto_close_enabled || (!record.auto_close_chosen && record.mode == SiteMode::Simple)
}

/// Records that the close policy was saved; PostgreSQL stores it with the policy.
pub(crate) fn mark_auto_close_chosen(inner: &mut AppStateInner, site_id: &str) {
    let mut record = recorded(inner, site_id);
    record.auto_close_chosen = true;
    inner.site_modes.insert(key(site_id), record);
}

async fn has_accountant(state: &AppState, site_id: &str) -> FinanceResult<bool> {
    accountant_service::site_has_accountant(state, site_id)
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))
}

async fn store(
    state: &AppState,
    site_id: &str,
    record: SiteModeState,
    actor: &ModeActor,
) -> FinanceResult<()> {
    let previous = recorded(&*state.inner.read().await, site_id).mode;
    if let (Some(pool), Ok(site)) = (state.db_pool(), SiteId::parse(site_id)) {
        repo::save(pool, site.as_i64(), record, actor)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    }
    state
        .inner
        .write()
        .await
        .site_modes
        .insert(key(site_id), record);
    if previous != record.mode {
        tracing::info!(
            site_id = %site_id,
            from = previous.as_str(),
            to = record.mode.as_str(),
            request_id = %actor.request_id,
            "SITE_MODE_CHANGED"
        );
    }
    Ok(())
}

/// The record when it already reflects who has an accountant now.
async fn up_to_date(state: &AppState, site_id: &str, present: bool) -> Option<SiteModeState> {
    let inner = state.inner.read().await;
    inner
        .site_modes
        .get(&key(site_id))
        .copied()
        .filter(|record| record.accountant_present == present)
}

/// Switches the mode when the site gained or lost its accountant (SM-1). A manual
/// switch stands until that happens.
///
/// # Errors
/// Storage failure.
pub async fn follow_accountant(
    state: &AppState,
    site_id: &str,
    actor: &ModeActor,
) -> FinanceResult<SiteModeState> {
    let _changes = MODE_CHANGES.lock().await;
    let present = has_accountant(state, site_id).await?;
    if let Some(current) = up_to_date(state, site_id, present).await {
        return Ok(current);
    }
    let current = recorded(&*state.inner.read().await, site_id);
    let record = SiteModeState {
        mode: SiteMode::following_accountant(present),
        accountant_present: present,
        ..current
    };
    store(state, site_id, record, actor).await?;
    Ok(record)
}

/// `follow_accountant` after an assignment that already succeeded: a failure is
/// logged, and the next read of the mode applies the change.
pub async fn after_accountant_change(state: &AppState, site_id: &str, actor: ModeActor) {
    if let Err(error) = follow_accountant(state, site_id, &actor).await {
        tracing::error!(site_id = %site_id, error = %error, "Site mode could not follow the accountant");
    }
}

/// The manager's manual switch (PM-1).
///
/// # Errors
/// Storage failure.
pub async fn switch(
    state: &AppState,
    site_id: &str,
    mode: SiteMode,
    actor: &ModeActor,
) -> FinanceResult<SiteModeResponse> {
    let _changes = MODE_CHANGES.lock().await;
    let present = has_accountant(state, site_id).await?;
    let current = recorded(&*state.inner.read().await, site_id);
    let record = SiteModeState {
        mode,
        accountant_present: present,
        ..current
    };
    store(state, site_id, record, actor).await?;
    Ok(describe_in(
        &*state.inner.read().await,
        site_id,
        state.now(),
    ))
}

/// The site's mode and what it means for the manager today. A change the
/// assignment missed is applied here and audited as the system's, not the reader's.
///
/// # Errors
/// Storage failure.
pub async fn describe(
    state: &AppState,
    site_id: &str,
    request_id: &str,
) -> FinanceResult<SiteModeResponse> {
    let present = has_accountant(state, site_id).await?;
    if up_to_date(state, site_id, present).await.is_none() {
        follow_accountant(state, site_id, &ModeActor::service(request_id)).await?;
    }
    Ok(describe_in(
        &*state.inner.read().await,
        site_id,
        state.now(),
    ))
}

fn describe_in(
    inner: &AppStateInner,
    site_id: &str,
    now: chrono::DateTime<chrono::Utc>,
) -> SiteModeResponse {
    let record = recorded(inner, site_id);
    let site = inner.sites.iter().find(|site| same_site(&site.id, site_id));
    let auto_close = site.is_some_and(|site| auto_close_enabled_in(inner, site));
    let attention = site.filter(|_| auto_close).and_then(|site| {
        crate::services::automatic_close_policy::automatic_close_attention(inner, site, now)
    });
    let auto_close_retry_date = if attention
        == Some(crate::models::AutoCloseAttention::ReminderPending)
    {
        site.and_then(|site| {
            crate::services::automatic_close_policy::automatic_close_retry_date(inner, site, now)
                .map(|date| date.format("%Y-%m-%d").to_string())
        })
    } else {
        None
    };
    SiteModeResponse {
        mode: record.mode,
        has_accountant: record.accountant_present,
        auto_close_enabled: auto_close,
        can_switch: false,
        period_task_due: period_task_due(inner, site_id),
        auto_close_attention: attention,
        auto_close_retry_date,
    }
}

/// Whether closing the oldest open month is a task for a person yet (FB-1).
pub(crate) fn period_task_due(inner: &AppStateInner, site_id: &str) -> bool {
    match inner.sites.iter().find(|site| same_site(&site.id, site_id)) {
        Some(site)
            if recorded(inner, site_id).mode == SiteMode::Simple
                && auto_close_enabled_in(inner, site)
                && !oldest_open_is_reopened(inner, site) =>
        {
            auto_close_has_passed(inner, site)
        }
        _ => true,
    }
}

/// Automatic close skips a reopened month, so closing it again is always a
/// person's task (#1758).
fn oldest_open_is_reopened(inner: &AppStateInner, site: &Site) -> bool {
    inner
        .dues_periods
        .iter()
        .filter(|period| same_site(&period.site_id, &site.id) && period.status.is_open())
        .filter_map(|period| {
            BillingPeriod::parse(&period.period_name)
                .ok()
                .map(|month| (month.first_day(), period.status))
        })
        .min_by_key(|(first_day, _)| *first_day)
        .is_some_and(|(_, status)| status == crate::models::DuesPeriodStatus::Reopened)
}

/// Whether the oldest open month is past the day it should have closed by itself.
fn auto_close_has_passed(inner: &AppStateInner, site: &Site) -> bool {
    let today = crate::services::finance_common::site_today(inner, &site.id);
    inner
        .dues_periods
        .iter()
        .filter(|period| same_site(&period.site_id, &site.id) && period.status.is_open())
        .filter_map(|period| BillingPeriod::parse(&period.period_name).ok())
        .min_by_key(|month| month.first_day())
        .and_then(|month| {
            crate::services::accountant_board_service::close_deadline(
                month,
                u32::from(site.auto_close_day),
            )
        })
        .is_some_and(|deadline| deadline <= today)
}
