//! Auditor review and requester withdrawal operations for billing periods.

use crate::{
    db::billing_period_repository::{BillingActor, BillingPeriodRepository, PeriodReviewUpdate},
    domain::finance_error::{conflict, not_found, FinanceError, FinanceResult},
    models::{
        DuesPeriod, DuesPeriodReopenRequest, DuesPeriodStatus, ReviewDuesPeriodRequest, Role,
    },
    services::finance_common::Caller,
    state::AppState,
};

pub async fn review(
    state: &AppState,
    caller: &Caller,
    period_id: &str,
    request: ReviewDuesPeriodRequest,
    request_id: &str,
) -> FinanceResult<DuesPeriod> {
    if caller.role != Role::Auditor {
        return Err(FinanceError::Forbidden(
            "Only an auditor can review a closed period".to_string(),
        ));
    }
    let (current_state, current_review) = {
        let inner = state.inner.read().await;
        let period = inner
            .dues_periods
            .iter()
            .find(|period| {
                crate::auth::same_id(&period.site_id, &caller.site_id)
                    && crate::auth::same_id(&period.id, period_id)
            })
            .ok_or_else(|| not_found("Billing period was not found"))?;
        (period.status, period.review_status)
    };
    current_state
        .transition(sitepulse_domain::domain::PeriodTransition::Review)
        .map_err(|_| conflict("Only a closed period can be reviewed"))?;
    let next_review = current_review
        .transition(request.status)
        .map_err(|_| conflict("The review status transition is not allowed"))?;
    let comment = request.comment.as_deref().map(str::trim);
    if comment.is_some_and(str::is_empty) {
        return Err(crate::domain::finance_error::invalid(
            "A review comment cannot be blank",
        ));
    }
    if request.status == sitepulse_domain::domain::PeriodReviewStatus::FindingRaised
        && comment.is_none()
    {
        return Err(crate::domain::finance_error::invalid(
            "A finding requires a comment",
        ));
    }
    if comment.is_some_and(|value| value.chars().count() > 500) {
        return Err(crate::domain::finance_error::invalid(
            "A review comment cannot exceed 500 characters",
        ));
    }
    let actor_display = caller.actor();
    let reviewed_at = state.now();
    BillingPeriodRepository::for_pool(state.db_pool())
        .review(
            BillingActor {
                actor_kind: "USER",
                site_id: &caller.site_id,
                user_id: &caller.user_id,
                role_str: caller.role.as_str(),
                actor_display: &actor_display,
            },
            period_id,
            PeriodReviewUpdate {
                status: next_review,
                expected_status: current_review,
                comment,
                reviewed_at,
                request_id,
            },
        )
        .await?;
    let mut inner = state.inner.write().await;
    let period = inner
        .dues_periods
        .iter_mut()
        .find(|period| {
            crate::auth::same_id(&period.site_id, &caller.site_id)
                && crate::auth::same_id(&period.id, period_id)
        })
        .ok_or_else(|| not_found("Billing period was not found"))?;
    if period.status != DuesPeriodStatus::Closed || period.review_status != current_review {
        return Err(conflict(
            "The period review changed before the update completed",
        ));
    }
    period.review_status = next_review;
    let result = period.clone();
    inner
        .dues_period_reviews
        .push(crate::models::DuesPeriodReviewRecord {
            site_id: caller.site_id.clone(),
            period_id: period_id.to_string(),
            status: next_review.as_str().to_string(),
            comment: comment.map(ToString::to_string),
            reviewed_at,
        });
    let planned = if next_review == sitepulse_domain::domain::PeriodReviewStatus::FindingRaised {
        let closer = inner
            .dues_period_snapshots
            .iter()
            .filter(|snapshot| {
                crate::auth::same_id(&snapshot.site_id, &caller.site_id)
                    && crate::auth::same_id(&snapshot.period_id, period_id)
            })
            .max_by_key(|snapshot| snapshot.snapshot_version)
            .map(|snapshot| snapshot.closed_by.as_str());
        super::period_notification_service::prepare_role_notifications(
            &inner,
            &caller.site_id,
            super::period_notification_service::PeriodNotificationEvent::FindingRaised,
            super::period_notification_service::RoleNotificationPayload {
                today: crate::services::management_term_service::today_for(
                    state,
                    &inner,
                    &caller.site_id,
                ),
                reference_key: request_id,
                subject: "Dönem incelemesinde bulgu",
                body: comment.unwrap_or_default(),
                requester_ref: None,
                closer_ref: closer,
            },
        )
    } else {
        Vec::new()
    };
    drop(inner);
    super::period_notification_service::deliver_prepared_notifications(state, planned).await;
    Ok(result)
}

pub async fn withdraw_reopen(
    state: &AppState,
    caller: &Caller,
    request_id: &str,
    audit_request_id: &str,
) -> FinanceResult<DuesPeriodReopenRequest> {
    if !caller.is_staff() {
        return Err(FinanceError::Forbidden(
            "Only a site manager can change the billing period lifecycle".to_string(),
        ));
    }
    let current = {
        let inner = state.inner.read().await;
        inner
            .dues_period_reopen_requests
            .iter()
            .find(|request| {
                crate::auth::same_id(&request.site_id, &caller.site_id)
                    && crate::auth::same_id(&request.id, request_id)
            })
            .cloned()
            .ok_or_else(|| not_found("Reopen request was not found"))?
    };
    if current.status != "PENDING" {
        return Err(conflict("The reopen request is no longer pending"));
    }
    let requester = current
        .requested_by_user_id
        .as_deref()
        .map(|id| crate::auth::same_id(id, &caller.user_id))
        .unwrap_or_else(|| {
            crate::services::finance_common::same_actor(&current.requested_by, &caller.actor())
        });
    if !requester {
        return Err(FinanceError::Forbidden(
            "Only the requester can withdraw a reopen request".to_string(),
        ));
    }
    let now = state.now();
    let actor_display = caller.actor();
    BillingPeriodRepository::for_pool(state.db_pool())
        .withdraw_reopen(
            BillingActor {
                actor_kind: "USER",
                site_id: &caller.site_id,
                user_id: &caller.user_id,
                role_str: caller.role.as_str(),
                actor_display: &actor_display,
            },
            &current,
            now,
            audit_request_id,
        )
        .await?;
    let mut inner = state.inner.write().await;
    let request = inner
        .dues_period_reopen_requests
        .iter_mut()
        .find(|request| {
            crate::auth::same_id(&request.site_id, &caller.site_id)
                && crate::auth::same_id(&request.id, request_id)
        })
        .ok_or_else(|| not_found("Reopen request was not found"))?;
    request.status = "WITHDRAWN".to_string();
    request.decided_by = Some(actor_display);
    request.decided_at = Some(now);
    Ok(request.clone())
}
