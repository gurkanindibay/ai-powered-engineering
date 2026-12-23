//! Lifecycle operations for closing and reopening a billing period.

#[path = "billing_period_close_evaluation.rs"]
mod close_evaluation;
pub(crate) use close_evaluation::has_occupancy_between;
mod closing_pack;
mod history;
mod ledger_tieout;
mod reopen_impact;
mod year_checks;

use crate::{
    db::billing_period_repository::{BillingActor, BillingPeriodRepository, ReopenDecision},
    domain::{billing_period::BillingPeriod, fiscal_year::FiscalYear},
    models::{
        AcceptedCloseWarning, CloseCheckResult, CloseCheckSeverity, CloseCheckStatus,
        CloseEvaluation, DecidePeriodReopen, DuesPeriod, DuesPeriodCollection,
        DuesPeriodReopenRequest, DuesPeriodSnapshot, DuesPeriodStatus, DuesPeriodSummary,
        DuesPeriodUnitSnapshot, RequestPeriodReopen, SiteMode,
    },
    services::{accounting_service::AccountingService, finance_common::*, site_mode_service},
    state::{AppState, AppStateInner},
};
use sitepulse_domain::domain::reopen_approval::{
    authorize_reopen_approval, ReopenApprovalContext, ReopenApprover,
};

pub use crate::services::finance_common::ensure_open_for_accrual;

#[derive(Clone)]
pub struct BillingPeriodService<'a> {
    state: &'a AppState,
    repository: BillingPeriodRepository,
}

impl<'a> BillingPeriodService<'a> {
    pub fn new(state: &'a AppState) -> Self {
        Self {
            state,
            repository: BillingPeriodRepository::for_pool(state.db_pool()),
        }
    }

    pub async fn summary(
        &self,
        site_id: &str,
        period_id: &str,
    ) -> FinanceResult<DuesPeriodSummary> {
        let inner = self.state.inner.read().await;
        summary_for(&inner, site_id, period_id)
    }

    pub async fn close(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
    ) -> FinanceResult<DuesPeriodSnapshot> {
        self.close_with_warnings(caller, period_id, request_id, &[], None, true)
            .await
    }

    pub async fn close_with_request(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
        request: &crate::models::ClosePeriodRequest,
    ) -> FinanceResult<DuesPeriodSnapshot> {
        self.close_with_warnings(
            caller,
            period_id,
            request_id,
            &request.accepted_warnings,
            request.change_note.as_deref(),
            true,
        )
        .await
    }

    pub async fn request_reopen(
        &self,
        caller: &Caller,
        period_id: &str,
        req: RequestPeriodReopen,
        request_id: &str,
    ) -> FinanceResult<DuesPeriodReopenRequest> {
        self.request_reopen_covering(caller, period_id, req, request_id, false)
            .await
    }

    /// RO-1 / RC-7: requests the month and every later closed month as one request.
    pub async fn request_reopen_with_later_months(
        &self,
        caller: &Caller,
        period_id: &str,
        req: RequestPeriodReopen,
        request_id: &str,
    ) -> FinanceResult<DuesPeriodReopenRequest> {
        self.request_reopen_covering(caller, period_id, req, request_id, true)
            .await
    }

    async fn request_reopen_covering(
        &self,
        caller: &Caller,
        period_id: &str,
        req: RequestPeriodReopen,
        request_id: &str,
        include_later_months: bool,
    ) -> FinanceResult<DuesPeriodReopenRequest> {
        require_manager_or_accountant(caller)?;
        let reason = req.reason.trim();
        if reason.chars().count() < 20 {
            return Err(invalid(
                "A reason of at least twenty characters is required",
            ));
        }
        let anchor_year = super::fiscal_year_service::period_reopen_target_for_period(
            self.state, caller, period_id,
        )
        .await?;
        let additional_period_ids: Vec<String>;
        {
            let inner = self.state.inner.read().await;
            let period = find_period(&inner, &caller.site_id, period_id)
                .ok_or_else(|| not_found("Billing period was not found"))?;
            if period
                .status
                .transition(sitepulse_domain::domain::PeriodTransition::RequestReopen)
                .is_err()
            {
                return Err(conflict("Only a closed period can be reopened"));
            }
            super::fiscal_year_service::reopenable_year_of(
                &inner,
                &caller.site_id,
                &period.period_name,
            )?;
            additional_period_ids = reopen_impact::later_months_to_request_together(
                &inner,
                &caller.site_id,
                period,
                include_later_months,
                anchor_year.as_ref(),
            )?;
            if inner.dues_period_reopen_requests.iter().any(|request| {
                crate::auth::same_id(&request.site_id, &caller.site_id)
                    && request.status == "PENDING"
            }) {
                return Err(conflict("A reopen request is already pending"));
            }
        }
        let now = self.state.now();
        let normalized_request = RequestPeriodReopen {
            reason: reason.to_string(),
        };
        let actor_display = caller.actor();
        let db_id = self
            .repository
            .request_reopen(
                BillingActor {
                    actor_kind: "USER",
                    site_id: &caller.site_id,
                    user_id: &caller.user_id,
                    role_str: caller.role.as_str(),
                    actor_display: &actor_display,
                },
                period_id,
                &normalized_request,
                &additional_period_ids,
                now,
                request_id,
            )
            .await?;
        let memory_id = self
            .state
            .inner
            .read()
            .await
            .dues_period_reopen_requests
            .iter()
            .filter_map(|request| request.id.parse::<i64>().ok())
            .max()
            .unwrap_or(0)
            + 1;
        let request = DuesPeriodReopenRequest {
            id: db_id.unwrap_or_else(|| memory_id.to_string()),
            site_id: caller.site_id.clone(),
            period_id: period_id.to_string(),
            period_name: None,
            reason: reason.to_string(),
            additional_period_ids,
            requested_by: caller.actor(),
            requested_by_user_id: Some(caller.user_id.clone()),
            requested_at: now,
            status: "PENDING".to_string(),
            decided_by: None,
            decided_at: None,
            decision_note: None,
            self_approved: false,
        };
        let mut inner = self.state.inner.write().await;
        let period = find_period(&inner, &caller.site_id, period_id)
            .ok_or_else(|| not_found("Billing period was not found"))?;
        if period
            .status
            .transition(sitepulse_domain::domain::PeriodTransition::RequestReopen)
            .is_err()
        {
            return Err(conflict("Only a closed period can be reopened"));
        }
        if inner.dues_period_reopen_requests.iter().any(|existing| {
            crate::auth::same_id(&existing.site_id, &caller.site_id) && existing.status == "PENDING"
        }) {
            return Err(conflict("A reopen request is already pending"));
        }
        inner.dues_period_reopen_requests.push(request.clone());
        let planned = super::period_notification_service::prepare_role_notifications(
            &inner,
            &caller.site_id,
            super::period_notification_service::PeriodNotificationEvent::ReopenRequested,
            super::period_notification_service::RoleNotificationPayload {
                today: crate::services::management_term_service::today_for(
                    self.state,
                    &inner,
                    &caller.site_id,
                ),
                reference_key: &request.id,
                subject: &format!("Yeniden açma talebi: {}", period_id),
                body: &request.reason,
                requester_ref: Some(&caller.user_id),
                closer_ref: None,
            },
        );
        drop(inner);
        super::period_notification_service::deliver_prepared_notifications(self.state, planned)
            .await;
        Ok(request)
    }

    /// Lists the site's reopen requests, oldest first, optionally by status.
    pub async fn list_reopen_requests(
        &self,
        caller: &Caller,
        status: Option<&str>,
    ) -> FinanceResult<Vec<DuesPeriodReopenRequest>> {
        if !caller.is_staff()
            && caller.role != crate::models::Role::Accountant
            && !caller.is_auditor()
        {
            return Err(FinanceError::Forbidden(
                "Only site finance roles can view reopen requests".to_string(),
            ));
        }
        let status = match status.map(str::trim).filter(|value| !value.is_empty()) {
            None => None,
            Some(value) => {
                let upper = value.to_ascii_uppercase();
                if !matches!(
                    upper.as_str(),
                    "PENDING" | "APPROVED" | "REJECTED" | "WITHDRAWN"
                ) {
                    return Err(invalid(
                        "status must be PENDING, APPROVED, REJECTED or WITHDRAWN",
                    ));
                }
                Some(upper)
            }
        };
        let inner = self.state.inner.read().await;
        let mut requests: Vec<DuesPeriodReopenRequest> = inner
            .dues_period_reopen_requests
            .iter()
            .filter(|request| {
                crate::auth::same_id(&request.site_id, &caller.site_id)
                    && status
                        .as_ref()
                        .is_none_or(|wanted| &request.status == wanted)
            })
            .cloned()
            .collect();
        for request in &mut requests {
            request.period_name = inner
                .dues_periods
                .iter()
                .find(|period| {
                    crate::auth::same_id(&period.site_id, &request.site_id)
                        && crate::auth::same_id(&period.id, &request.period_id)
                })
                .map(|period| period.period_name.clone());
        }
        requests.sort_by_key(|request| request.requested_at);
        Ok(requests)
    }

    pub async fn decide_reopen(
        &self,
        caller: &Caller,
        request_id: &str,
        req: DecidePeriodReopen,
        stepped_up: bool,
        audit_request_id: &str,
    ) -> FinanceResult<DuesPeriodReopenRequest> {
        let current = {
            let inner = self.state.inner.read().await;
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
            return Err(conflict("The reopen request has already been decided"));
        }
        // Four-eyes approval permits self-approval only for a sole manager.
        let self_decided = current
            .requested_by_user_id
            .as_deref()
            .map(|requester_id| crate::auth::same_id(requester_id, &caller.user_id))
            .unwrap_or_else(|| {
                crate::services::finance_common::same_actor(&current.requested_by, &caller.actor())
            });
        if req.approve && self.state.pool.is_none() {
            let inner = self.state.inner.read().await;
            let period = find_period(&inner, &caller.site_id, &current.period_id)
                .ok_or_else(|| not_found("Billing period was not found"))?;
            if later_closed_periods(&inner, &caller.site_id, period)
                .iter()
                .any(|later| {
                    !current
                        .additional_period_ids
                        .iter()
                        .any(|id| crate::auth::same_id(id, &later.id))
                })
            {
                return Err(conflict(
                    sitepulse_domain::domain::PeriodRefusalCode::Rc7
                        .format_conflict("Reopen later billing periods first"),
                ));
            }
            // Every month the request carries must still be closed, as in the DB path.
            if current.additional_period_ids.iter().any(|id| {
                find_period(&inner, &caller.site_id, id)
                    .is_none_or(|later| later.status != DuesPeriodStatus::Closed)
            }) {
                return Err(conflict("A later period is no longer closed"));
            }
        }
        if self.state.pool.is_none() {
            let inner = self.state.inner.read().await;
            let today =
                super::management_term_service::today_for(self.state, &inner, &caller.site_id);
            authorize_reopen(
                caller,
                &inner,
                today,
                self_decided && req.approve,
                stepped_up,
            )?;
        }
        let affected_fiscal_year = super::fiscal_year_service::period_reopen_target(
            self.state,
            caller,
            &current,
            req.approve,
        )
        .await?;
        let now = self.state.now();
        let actor_display = caller.actor();
        self.repository
            .decide_reopen(
                BillingActor {
                    actor_kind: "USER",
                    site_id: &caller.site_id,
                    user_id: &caller.user_id,
                    role_str: caller.role.as_str(),
                    actor_display: &actor_display,
                },
                &current,
                ReopenDecision {
                    approve: req.approve,
                    self_approved: self_decided,
                    stepped_up,
                    decided_at: now,
                    today: super::management_term_service::today(self.state, &caller.site_id).await,
                    decision_note: req.decision_note.as_deref(),
                },
                audit_request_id,
            )
            .await?;
        let mut inner = self.state.inner.write().await;
        let request = inner
            .dues_period_reopen_requests
            .iter_mut()
            .find(|request| {
                crate::auth::same_id(&request.site_id, &caller.site_id)
                    && crate::auth::same_id(&request.id, request_id)
            })
            .ok_or_else(|| not_found("Reopen request was not found"))?;
        request.status = if req.approve { "APPROVED" } else { "REJECTED" }.to_string();
        request.decided_by = Some(caller.actor());
        request.decided_at = Some(now);
        request.decision_note = req.decision_note;
        request.self_approved = self_decided;
        let response = request.clone();
        let today = crate::services::management_term_service::today_for(
            self.state,
            &inner,
            &caller.site_id,
        );
        let mut planned = super::fiscal_year_service::approve_billing_period_reopen(
            &mut inner,
            caller,
            &current,
            req.approve,
            affected_fiscal_year.as_ref(),
            today,
        )?;
        let event = if req.approve {
            super::period_notification_service::PeriodNotificationEvent::ReopenApproved
        } else {
            super::period_notification_service::PeriodNotificationEvent::ReopenRejected
        };
        let requester_ref = response
            .requested_by_user_id
            .as_deref()
            .unwrap_or(&response.requested_by);
        let superseded_closer = req
            .approve
            .then(|| {
                inner
                    .dues_period_snapshots
                    .iter()
                    .filter(|s| {
                        crate::auth::same_id(&s.site_id, &caller.site_id)
                            && crate::auth::same_id(&s.period_id, &current.period_id)
                    })
                    .max_by_key(|s| s.snapshot_version)
                    .map(|s| s.closed_by.clone())
            })
            .flatten();
        planned.extend(
            super::period_notification_service::prepare_role_notifications(
                &inner,
                &caller.site_id,
                event,
                super::period_notification_service::RoleNotificationPayload {
                    today: crate::services::management_term_service::today_for(
                        self.state,
                        &inner,
                        &caller.site_id,
                    ),
                    reference_key: &response.id,
                    subject: if req.approve {
                        "Yeniden açma talebi onaylandı"
                    } else {
                        "Yeniden açma talebi reddedildi"
                    },
                    body: response
                        .decision_note
                        .as_deref()
                        .unwrap_or(&response.reason),
                    requester_ref: Some(requester_ref),
                    closer_ref: superseded_closer.as_deref(),
                },
            ),
        );
        drop(inner);
        super::period_notification_service::deliver_prepared_notifications(self.state, planned)
            .await;
        Ok(response)
    }
}

pub(crate) fn summary_for(
    inner: &AppStateInner,
    site_id: &str,
    period_id: &str,
) -> FinanceResult<DuesPeriodSummary> {
    let period = find_period(inner, site_id, period_id)
        .ok_or_else(|| not_found("Billing period was not found"))?;
    if period.status == DuesPeriodStatus::Closed {
        if let Some(snapshot) = inner
            .dues_period_snapshots
            .iter()
            .filter(|snapshot| {
                crate::auth::same_id(&snapshot.site_id, site_id)
                    && crate::auth::same_id(&snapshot.period_id, period_id)
            })
            .max_by_key(|snapshot| snapshot.snapshot_version)
        {
            return Ok(snapshot.account_report.clone());
        }
    }
    let key = BillingPeriod::parse(&period.period_name)
        .map_err(|_| invalid("The billing period does not have a valid month key"))?;
    summary_for_live(inner, site_id, &period.id, key, period.status)
}

/// The figures computed from today's liabilities and corrections, ignoring any snapshot.
fn summary_for_live(
    inner: &AppStateInner,
    site_id: &str,
    period_id: &str,
    key: BillingPeriod,
    status: DuesPeriodStatus,
) -> FinanceResult<DuesPeriodSummary> {
    let mut by_unit = std::collections::BTreeMap::<String, DuesPeriodUnitSnapshot>::new();
    let mut corrections = rust_decimal::Decimal::ZERO;
    for due in inner.dues.iter().filter(|due| {
        inner.units.iter().any(|unit| {
            crate::auth::same_id(&unit.id, &due.unit_id)
                && crate::auth::same_id(&unit.site_id, site_id)
        }) && BillingPeriod::parse(&due.period).ok() == Some(key)
            && due.status != crate::models::DebtStatus::Cancelled
    }) {
        let row = by_unit
            .entry(due.unit_id.clone())
            .or_insert_with(|| DuesPeriodUnitSnapshot {
                unit_id: due.unit_id.clone(),
                accrued: rust_decimal::Decimal::ZERO,
                collected: rust_decimal::Decimal::ZERO,
                outstanding: rust_decimal::Decimal::ZERO,
            });
        row.accrued += due.principal_amount + due.delay_penalty;
        row.collected += due.paid_principal + due.paid_penalty;
        row.outstanding +=
            (due.principal_amount + due.delay_penalty - due.paid_principal - due.paid_penalty)
                .max(rust_decimal::Decimal::ZERO);
    }
    for correction in inner.finance.corrections.iter().filter(|correction| {
        correction.status == crate::models::REQUEST_APPROVED
            && BillingPeriod::parse(&correction.period).ok() == Some(key)
            && inner.dues.iter().any(|due| {
                crate::auth::same_id(&due.id, &correction.due_id)
                    && inner.units.iter().any(|unit| {
                        crate::auth::same_id(&unit.id, &due.unit_id)
                            && crate::auth::same_id(&unit.site_id, site_id)
                    })
            })
    }) {
        corrections += correction.amount;
    }
    let per_unit: Vec<DuesPeriodUnitSnapshot> = by_unit.into_values().collect();
    let accrued = per_unit.iter().map(|unit| unit.accrued).sum();
    let collected = per_unit.iter().map(|unit| unit.collected).sum();
    let outstanding = per_unit.iter().map(|unit| unit.outstanding).sum();
    Ok(DuesPeriodSummary {
        period_id: period_id.to_string(),
        period_key: key.key(),
        status,
        review_status: find_period(inner, site_id, period_id)
            .map(|period| period.review_status)
            .unwrap_or_default(),
        accrued,
        collected,
        outstanding,
        corrections,
        per_unit,
    })
}

fn collection_for(
    inner: &AppStateInner,
    site_id: &str,
    period_id: &str,
) -> FinanceResult<DuesPeriodCollection> {
    use rust_decimal::Decimal;
    let period = find_period(inner, site_id, period_id)
        .ok_or_else(|| not_found("Billing period was not found"))?;
    let key = BillingPeriod::parse(&period.period_name)
        .map_err(|_| invalid("The billing period does not have a valid month key"))?;
    let live = summary_for_live(inner, site_id, &period.id, key, period.status)?;
    let snapshot = (period.status == DuesPeriodStatus::Closed)
        .then(|| {
            inner
                .dues_period_snapshots
                .iter()
                .filter(|snapshot| {
                    crate::auth::same_id(&snapshot.site_id, site_id)
                        && crate::auth::same_id(&snapshot.period_id, period_id)
                })
                .max_by_key(|snapshot| snapshot.snapshot_version)
        })
        .flatten();
    let (accrued, collected_by_close) = snapshot
        .map(|snapshot| (snapshot.accrued, snapshot.collected))
        .unwrap_or((live.accrued, live.collected));
    let mut collected_after_close = Decimal::ZERO;
    let mut late_fees_after_close = Decimal::ZERO;
    let mut corrections_after_close = Decimal::ZERO;
    if let Some(snapshot) = snapshot {
        for receipt in inner.payment_receipts.iter().filter(|receipt| {
            crate::auth::same_id(&receipt.site_id, site_id)
                && receipt.issued_at > snapshot.closed_at
        }) {
            let sign = if receipt.receipt_type == crate::models::LEDGER_KIND_REVERSAL {
                -Decimal::ONE
            } else {
                Decimal::ONE
            };
            for item in receipt
                .allocation_breakdown
                .iter()
                .filter(|item| BillingPeriod::parse(&item.period).ok() == Some(key))
            {
                collected_after_close += sign * (item.principal_paid + item.penalty_paid);
                late_fees_after_close += sign * item.penalty_paid;
            }
        }
        corrections_after_close = inner
            .finance
            .corrections
            .iter()
            .filter(|correction| {
                correction.status == crate::models::REQUEST_APPROVED
                    && crate::auth::same_id(&correction.site_id, site_id)
                    && BillingPeriod::parse(&correction.period).ok() == Some(key)
                    && correction
                        .decided_at
                        .is_some_and(|decided_at| decided_at > snapshot.closed_at)
            })
            .map(|correction| correction.amount)
            .sum();
    }
    let units_owing = u32::try_from(
        live.per_unit
            .iter()
            .filter(|unit| unit.outstanding > Decimal::ZERO)
            .count(),
    )
    .unwrap_or(u32::MAX);
    let collected_percent = if accrued > Decimal::ZERO {
        ((collected_by_close + collected_after_close) * Decimal::from(100) / accrued)
            .round_dp_with_strategy(1, rust_decimal::RoundingStrategy::MidpointNearestEven)
    } else {
        Decimal::ZERO
    };
    let finding = inner
        .dues_period_reviews
        .iter()
        .rev()
        .find(|review| {
            crate::auth::same_id(&review.site_id, site_id)
                && crate::auth::same_id(&review.period_id, period_id)
                && review.status
                    == sitepulse_domain::domain::PeriodReviewStatus::FindingRaised.as_str()
        })
        .and_then(|review| {
            Some(crate::models::PeriodFinding {
                comment: review.comment.clone()?,
                author_name: super::finance_common::actor_display_name(inner, &review.reviewer_id),
                recorded_at: review.reviewed_at,
            })
        });
    let mut per_unit: Vec<_> = live
        .per_unit
        .iter()
        .map(|row| crate::models::PeriodUnitCollection {
            unit_label: inner
                .units
                .iter()
                .find(|unit| {
                    crate::auth::same_id(&unit.site_id, site_id)
                        && crate::auth::same_id(&unit.id, &row.unit_id)
                })
                .map_or_else(
                    || row.unit_id.clone(),
                    |unit| super::finance_common::unit_label(inner, unit),
                ),
            accrued: row.accrued,
            collected: row.collected,
            outstanding: row.outstanding,
        })
        .collect();
    per_unit.sort_by(|a, b| a.unit_label.cmp(&b.unit_label));
    let accrued_late_fees = if snapshot.is_some() {
        Decimal::ZERO
    } else {
        inner
            .dues
            .iter()
            .filter(|due| {
                due.status != crate::models::DebtStatus::Cancelled
                    && BillingPeriod::parse(&due.period).ok() == Some(key)
                    && inner.units.iter().any(|unit| {
                        crate::auth::same_id(&unit.id, &due.unit_id)
                            && crate::auth::same_id(&unit.site_id, site_id)
                    })
            })
            .map(|due| due.delay_penalty)
            .sum()
    };
    Ok(DuesPeriodCollection {
        accrued_late_fees,
        finding,
        per_unit,
        period_id: period.id.clone(),
        period_key: key.key(),
        status: period.status,
        accrued,
        collected_by_close,
        collected_after_close,
        late_fees_after_close,
        corrections_after_close,
        current_outstanding: live.outstanding,
        units_owing,
        collected_percent,
    })
}

fn find_period<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    period_id: &str,
) -> Option<&'a DuesPeriod> {
    inner.dues_periods.iter().find(|period| {
        crate::auth::same_id(&period.site_id, site_id)
            && crate::auth::same_id(&period.id, period_id)
    })
}

/// True when a month after `period` is closed. Periods reopen newest first,
/// mirroring the oldest-first close order, so such a period cannot reopen yet.
/// The site's months after `period` that are closed, locked or reopened (RC-7).
pub(crate) fn later_closed_periods<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    period: &DuesPeriod,
) -> Vec<&'a DuesPeriod> {
    let Ok(month) = BillingPeriod::parse(&period.period_name) else {
        return Vec::new();
    };
    let mut later: Vec<&DuesPeriod> = inner
        .dues_periods
        .iter()
        .filter(|later| {
            crate::auth::same_id(&later.site_id, site_id)
                && matches!(
                    later.status,
                    DuesPeriodStatus::Closed
                        | DuesPeriodStatus::Locked
                        | DuesPeriodStatus::Reopened
                )
                && BillingPeriod::parse(&later.period_name).is_ok_and(|candidate| candidate > month)
        })
        .collect();
    later.sort_by(|a, b| a.period_name.cmp(&b.period_name));
    later
}

/// Enforces the reopen approval policy against the site's in-memory roster.
fn authorize_reopen(
    caller: &Caller,
    inner: &AppStateInner,
    today: chrono::NaiveDate,
    self_approval: bool,
    stepped_up: bool,
) -> FinanceResult<()> {
    let terms: Vec<_> = inner
        .management_terms
        .iter()
        .filter(|t| crate::authorization::same_site(&t.site_id, &caller.site_id))
        .cloned()
        .collect();
    // Who holds a role: the term dates once an election is recorded, else the account.
    let holders = |role: crate::models::Role| -> Vec<String> {
        super::management_term_service::holders_on(&terms, role, today).unwrap_or_else(|| {
            inner
                .users
                .iter()
                .filter(|user| {
                    if role == crate::models::Role::SiteManager {
                        user.role == role && crate::auth::same_id(&user.site_id, &caller.site_id)
                    } else {
                        crate::services::profile_service::holds_site_role(
                            inner,
                            user,
                            &caller.site_id,
                            role,
                        )
                    }
                })
                .map(|user| user.id.clone())
                .collect()
        })
    };
    let managers = holders(crate::models::Role::SiteManager);
    if self_approval
        && !managers
            .iter()
            .any(|id| crate::auth::same_id(id, &caller.user_id))
    {
        return Err(FinanceError::Forbidden("Permission denied".to_string()));
    }
    let approver = match caller.role {
        crate::models::Role::Auditor => ReopenApprover::Auditor,
        crate::models::Role::SiteManager => ReopenApprover::Manager,
        _ => ReopenApprover::Other,
    };
    let has_accountant =
        crate::services::accountant_service::site_has_accountant_in_memory(inner, &caller.site_id);
    authorize_reopen_approval(ReopenApprovalContext {
        approver,
        has_auditor: !holders(crate::models::Role::Auditor).is_empty(),
        has_accountant,
        active_managers: managers.len(),
        is_requester: self_approval,
        stepped_up,
    })
    .map(|_| ())
    .map_err(FinanceError::from)
}

pub(crate) fn require_manager_or_accountant(caller: &Caller) -> FinanceResult<()> {
    if caller.is_staff() || caller.role == crate::models::Role::Accountant {
        Ok(())
    } else {
        Err(FinanceError::Forbidden(
            "Only a site manager or assigned accountant can perform this period action".to_string(),
        ))
    }
}

/// Enforces CL-3: system auto-close always runs; otherwise the accountant closes when assigned,
/// and the site manager is fallback.
pub async fn require_close_authority(state: &AppState, caller: &Caller) -> FinanceResult<()> {
    if caller.kind() == crate::services::finance_common::CallerKind::System
        || caller.role == crate::models::Role::Accountant
    {
        return Ok(());
    }
    if caller.is_staff() {
        let has_accountant =
            crate::services::accountant_service::site_has_accountant(state, &caller.site_id)
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if has_accountant {
            return Err(FinanceError::Forbidden(
                "An accountant is assigned to this site; only the accountant can close periods or years"
                    .to_string(),
            ));
        }
        return Ok(());
    }
    Err(FinanceError::Forbidden(
        "Only an assigned accountant or fallback site manager can close periods or years"
            .to_string(),
    ))
}
