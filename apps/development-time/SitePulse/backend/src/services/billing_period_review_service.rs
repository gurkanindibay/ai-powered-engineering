//! Auditor review and requester withdrawal operations for billing periods.

use crate::{
    db::billing_period_repository::{
        BillingActor, BillingPeriodRepository, BoardReviewOutcome, BoardReviewRequest,
    },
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
    // Closing a finding is part of the audit trail: it says what was done (#1720).
    if request.status == sitepulse_domain::domain::PeriodReviewStatus::FindingResolved
        && comment.is_none()
    {
        return Err(crate::domain::finance_error::invalid(
            "Resolving a finding requires a resolution note",
        ));
    }
    if comment.is_some_and(|value| value.chars().count() > 500) {
        return Err(crate::domain::finance_error::invalid(
            "A review comment cannot exceed 500 characters",
        ));
    }
    let (current_state, current_review, board_size, unanimity) = {
        let inner = state.inner.read().await;
        let period = inner
            .dues_periods
            .iter()
            .find(|period| {
                crate::auth::same_id(&period.site_id, &caller.site_id)
                    && crate::auth::same_id(&period.id, period_id)
            })
            .ok_or_else(|| not_found("Billing period was not found"))?;
        // RL-5: the audit board is the site's active auditors. A one-auditor site
        // keeps the single-signature behaviour.
        let board_size =
            crate::services::profile_service::auditor_accounts(&inner, &caller.site_id).len();
        let unanimity = inner
            .audit_board_unanimity_sites
            .iter()
            .any(|site| crate::auth::same_id(site, &caller.site_id));
        (period.status, period.review_status, board_size, unanimity)
    };
    current_state
        .transition(sitepulse_domain::domain::PeriodTransition::Review)
        .map_err(|_| conflict("Only a closed period can be reviewed"))?;
    current_review
        .transition(request.status)
        .map_err(|_| conflict("The review status transition is not allowed"))?;
    let caller_vote = sitepulse_domain::domain::PeriodBoardVote {
        user_id: caller.user_id.clone(),
        target: request.status,
        note: comment.map(ToString::to_string),
    };
    let actor_display = caller.actor();
    let reviewed_at = state.now();
    let actor = BillingActor {
        actor_kind: "USER",
        site_id: &caller.site_id,
        user_id: &caller.user_id,
        role_str: caller.role.as_str(),
        actor_display: &actor_display,
    };
    let repository = BillingPeriodRepository::for_pool(state.db_pool());
    let outcome = repository
        .board_review(
            actor,
            BoardReviewRequest {
                period_id,
                expected_status: current_review,
                caller_vote: caller_vote.clone(),
                board_size,
                unanimity,
                voted_at: reviewed_at,
                request_id,
            },
        )
        .await?;
    let mut inner = state.inner.write().await;
    let position = inner
        .dues_periods
        .iter()
        .position(|period| {
            crate::auth::same_id(&period.site_id, &caller.site_id)
                && crate::auth::same_id(&period.id, period_id)
        })
        .ok_or_else(|| not_found("Billing period was not found"))?;
    if inner.dues_periods[position].status != DuesPeriodStatus::Closed {
        return Err(conflict(
            "The period review changed before the update completed",
        ));
    }
    let outcome = match outcome {
        Some(outcome) => {
            if inner.dues_periods[position].review_status != current_review {
                // A later call on this instance already moved the state past this
                // round. The vote (and any outcome) is committed in PostgreSQL, so
                // the call is not failed and the newer round is not overwritten.
                let result = inner.dues_periods[position].clone();
                drop(inner);
                return Ok(result);
            }
            outcome
        }
        None => {
            // Memory-only mode: decide the round under the same write lock, from
            // the current state, so two votes cannot plan against one snapshot.
            let board_size =
                crate::services::profile_service::auditor_accounts(&inner, &caller.site_id).len();
            let unanimity = inner
                .audit_board_unanimity_sites
                .iter()
                .any(|site| crate::auth::same_id(site, &caller.site_id));
            let round = inner
                .dues_period_review_votes
                .iter()
                .filter(|vote| {
                    crate::auth::same_id(&vote.site_id, &caller.site_id)
                        && crate::auth::same_id(&vote.period_id, period_id)
                })
                .map(|vote| sitepulse_domain::domain::PeriodBoardVote {
                    user_id: vote.user_id.clone(),
                    target: vote.target_status,
                    note: vote.note.clone(),
                })
                .collect::<Vec<_>>();
            let plan = sitepulse_domain::domain::plan_board_review(
                inner.dues_periods[position].review_status,
                board_size,
                unanimity,
                &round,
                caller_vote,
            )
            .map_err(|_| conflict("The review status transition is not allowed"))?;
            BoardReviewOutcome {
                review_status: plan
                    .applied
                    .as_ref()
                    .map_or(inner.dues_periods[position].review_status, |applied| {
                        applied.status
                    }),
                votes: if plan.applied.is_some() {
                    Vec::new()
                } else {
                    plan.votes
                },
                applied: plan.applied,
            }
        }
    };
    if let Some(applied) = &outcome.applied {
        inner.dues_periods[position].review_status = applied.status;
    }
    let result = inner.dues_periods[position].clone();
    // The committed round replaces the stored one, so memory and PostgreSQL agree.
    inner.dues_period_review_votes.retain(|vote| {
        !(crate::auth::same_id(&vote.site_id, &caller.site_id)
            && crate::auth::same_id(&vote.period_id, period_id))
    });
    for vote in &outcome.votes {
        inner
            .dues_period_review_votes
            .push(crate::models::DuesPeriodReviewVote {
                site_id: caller.site_id.clone(),
                period_id: period_id.to_string(),
                user_id: vote.user_id.clone(),
                target_status: vote.target,
                note: vote.note.clone(),
            });
    }
    let planned = if let Some(applied) = &outcome.applied {
        inner
            .dues_period_reviews
            .push(crate::models::DuesPeriodReviewRecord {
                site_id: caller.site_id.clone(),
                period_id: period_id.to_string(),
                status: applied.status.as_str().to_string(),
                reviewer_id: caller.user_id.clone(),
                comment: applied.note.clone(),
                reviewed_at,
            });
        if applied.status == sitepulse_domain::domain::PeriodReviewStatus::FindingRaised {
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
                    body: applied.note.as_deref().unwrap_or_default(),
                    requester_ref: None,
                    closer_ref: closer,
                },
            )
        } else {
            Vec::new()
        }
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
    // The accountant may ask for a reopen (PeriodClose), so may also take it
    // back; the requester check below keeps everyone else out (#1744).
    if !caller.is_staff() && caller.role != Role::Accountant {
        return Err(FinanceError::Forbidden(
            "Only a site manager or the accountant can withdraw a reopen request".to_string(),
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
