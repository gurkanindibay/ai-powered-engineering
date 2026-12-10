//! Lifecycle operations for closing and reopening a billing period.

use crate::{
    db::billing_period_repository::{BillingActor, BillingPeriodRepository, ReopenDecision},
    domain::billing_period::BillingPeriod,
    models::{
        DecidePeriodReopen, DuesPeriod, DuesPeriodCollection, DuesPeriodReopenRequest,
        DuesPeriodSnapshot, DuesPeriodStatus, DuesPeriodSummary, DuesPeriodUnitSnapshot,
        RequestPeriodReopen,
    },
    services::{accounting_service::AccountingService, finance_common::*},
    state::{AppState, AppStateInner},
};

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

    /// Live collection figures for a period; the close snapshot itself is never changed.
    pub async fn collection(
        &self,
        site_id: &str,
        period_id: &str,
    ) -> FinanceResult<DuesPeriodCollection> {
        let inner = self.state.inner.read().await;
        collection_for(&inner, site_id, period_id)
    }

    pub async fn close(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
    ) -> FinanceResult<DuesPeriodSnapshot> {
        self.close_with_refresh(caller, period_id, request_id, true)
            .await
    }

    async fn close_with_refresh(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
        refresh_state: bool,
    ) -> FinanceResult<DuesPeriodSnapshot> {
        require_manager(caller)?;
        let mut client = if let Some(pool) = self.state.db_pool() {
            Some(
                pool.get()
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?,
            )
        } else {
            None
        };
        let tx = if let Some(client) = client.as_mut() {
            Some(
                client
                    .transaction()
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?,
            )
        } else {
            None
        };
        if let Some(tx) = tx.as_ref() {
            let site_id = caller
                .site_id
                .parse::<i64>()
                .map_err(|_| invalid("Invalid site id"))?;
            crate::db::tenant_guard::tx_bind_tenant(tx, site_id)
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            crate::db::billing_period_repository::lock_site_period_lifecycle(tx, site_id)
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            if refresh_state {
                self.state
                    .reload_from_db()
                    .await
                    .map_err(FinanceError::Unavailable)?;
            }
        }
        let actor_display = if caller.kind() == CallerKind::System {
            "system".to_string()
        } else {
            caller.actor()
        };
        let actor = BillingActor {
            actor_kind: if caller.kind() == CallerKind::System {
                "SERVICE"
            } else {
                "USER"
            },
            site_id: &caller.site_id,
            user_id: &caller.user_id,
            role_str: caller.role.as_str(),
            actor_display: &actor_display,
        };
        let summary = self.summary(&caller.site_id, period_id).await?;
        if !summary.status.is_open() {
            if let Some(tx) = tx {
                BillingPeriodRepository::close_blocked_in_transaction(
                    &tx,
                    actor,
                    period_id,
                    &["PERIOD_NOT_OPEN"],
                    request_id,
                )
                .await?;
                tx.commit()
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            }
            return Err(conflict("Only an open period can be closed"));
        }
        let command = if summary.status == DuesPeriodStatus::Reopened {
            sitepulse_domain::domain::PeriodTransition::Reclose
        } else {
            sitepulse_domain::domain::PeriodTransition::Close
        };
        summary
            .status
            .transition(command)
            .map_err(|_| conflict("Only an open period can be closed"))?;
        let period = {
            let inner = self.state.inner.read().await;
            find_period(&inner, &caller.site_id, period_id)
                .cloned()
                .ok_or_else(|| not_found("Billing period was not found"))?
        };
        let billing_period = BillingPeriod::parse(&period.period_name)
            .map_err(|_| invalid("The billing period does not have a valid month key"))?;
        {
            let inner = self.state.inner.read().await;
            if inner.dues_periods.iter().any(|earlier| {
                crate::auth::same_id(&earlier.site_id, &caller.site_id)
                    && earlier.status.is_open()
                    && BillingPeriod::parse(&earlier.period_name)
                        .is_ok_and(|candidate| candidate < billing_period)
            }) {
                drop(inner);
                if let Some(tx) = tx {
                    BillingPeriodRepository::close_blocked_in_transaction(
                        &tx,
                        actor,
                        period_id,
                        &["EARLIER_PERIOD_OPEN"],
                        request_id,
                    )
                    .await?;
                    tx.commit()
                        .await
                        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
                }
                return Err(conflict("Close earlier billing periods first"));
            }
        }
        let start = billing_period.first_day();
        let end = billing_period.last_day();
        let trial_balance = AccountingService::new(self.state)
            .trial_balance(&caller.site_id, Some(start), Some(end))
            .await;
        let journal_entries = AccountingService::new(self.state)
            .journal(&caller.site_id, Some(start), Some(end))
            .await;
        let mut report_snapshot = summary.clone();
        report_snapshot.status = DuesPeriodStatus::Closed;
        if command == sitepulse_domain::domain::PeriodTransition::Reclose {
            report_snapshot.review_status = Default::default();
        }
        let snapshot = {
            let inner = self.state.inner.read().await;
            let version = inner
                .dues_period_snapshots
                .iter()
                .filter(|snapshot| {
                    crate::auth::same_id(&snapshot.site_id, &caller.site_id)
                        && crate::auth::same_id(&snapshot.period_id, period_id)
                })
                .map(|snapshot| snapshot.snapshot_version)
                .max()
                .unwrap_or(0)
                + 1;
            DuesPeriodSnapshot {
                site_id: caller.site_id.clone(),
                period_id: period_id.to_string(),
                period_key: billing_period.key(),
                accrued: summary.accrued,
                collected: summary.collected,
                outstanding: summary.outstanding,
                corrections: summary.corrections,
                per_unit: summary.per_unit.clone(),
                trial_balance,
                account_report: report_snapshot,
                journal_entries,
                snapshot_version: version,
                closed_by: if caller.kind() == CallerKind::System {
                    "system".to_string()
                } else {
                    caller.actor()
                },
                closed_at: self.state.now(),
            }
        };

        if let Some(tx) = tx {
            BillingPeriodRepository::close_in_transaction(&tx, actor, &snapshot, request_id)
                .await?;
            tx.commit()
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        } else {
            self.repository.close(actor, &snapshot, request_id).await?;
        }

        let mut inner = self.state.inner.write().await;
        if let Some(period) = inner.dues_periods.iter_mut().find(|p| {
            crate::auth::same_id(&p.site_id, &caller.site_id)
                && crate::auth::same_id(&p.id, period_id)
        }) {
            if !period.status.is_open() {
                return Err(conflict("The period is no longer open"));
            }
            period.status = period
                .status
                .transition(command)
                .map_err(|_| conflict("The period transition is not allowed"))?;
            if command == sitepulse_domain::domain::PeriodTransition::Reclose {
                period.review_status = Default::default();
            }
        } else {
            return Err(not_found("Billing period was not found"));
        }
        inner.dues_period_snapshots.push(snapshot.clone());
        Ok(snapshot)
    }

    /// Closes every currently open period through the requested month, oldest first.
    pub async fn close_through(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
    ) -> FinanceResult<Vec<DuesPeriodSnapshot>> {
        require_manager(caller)?;
        let target = {
            let inner = self.state.inner.read().await;
            find_period(&inner, &caller.site_id, period_id)
                .cloned()
                .ok_or_else(|| not_found("Billing period was not found"))?
        };
        let target_month = BillingPeriod::parse(&target.period_name)
            .map_err(|_| invalid("The billing period does not have a valid month key"))?;
        let mut periods = {
            let inner = self.state.inner.read().await;
            let mut rows = inner
                .dues_periods
                .iter()
                .filter_map(|period| {
                    if !crate::auth::same_id(&period.site_id, &caller.site_id)
                        || !period.status.is_open()
                    {
                        return None;
                    }
                    let month = BillingPeriod::parse(&period.period_name).ok()?;
                    (month <= target_month).then(|| (month, period.id.clone()))
                })
                .collect::<Vec<_>>();
            rows.sort_by_key(|(month, _)| *month);
            rows
        };
        let mut snapshots = Vec::with_capacity(periods.len());
        let mut refresh_state = true;
        for (_, id) in periods.drain(..) {
            snapshots.push(
                self.close_with_refresh(caller, &id, request_id, refresh_state)
                    .await?,
            );
            refresh_state = false;
        }
        Ok(snapshots)
    }

    pub async fn request_reopen(
        &self,
        caller: &Caller,
        period_id: &str,
        req: RequestPeriodReopen,
        request_id: &str,
    ) -> FinanceResult<DuesPeriodReopenRequest> {
        require_manager(caller)?;
        let reason = req.reason.trim();
        if reason.chars().count() < 20 {
            return Err(invalid(
                "A reason of at least twenty characters is required",
            ));
        }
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
            if has_later_closed_period(&inner, &caller.site_id, period) {
                return Err(conflict("Reopen later billing periods first"));
            }
            if inner.dues_period_reopen_requests.iter().any(|request| {
                crate::auth::same_id(&request.site_id, &caller.site_id)
                    && crate::auth::same_id(&request.period_id, period_id)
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
            requested_by: caller.actor(),
            requested_by_user_id: Some(caller.user_id.clone()),
            requested_at: now,
            status: "PENDING".to_string(),
            decided_by: None,
            decided_at: None,
            decision_note: None,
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
            crate::auth::same_id(&existing.site_id, &caller.site_id)
                && crate::auth::same_id(&existing.period_id, period_id)
                && existing.status == "PENDING"
        }) {
            return Err(conflict("A reopen request is already pending"));
        }
        inner.dues_period_reopen_requests.push(request.clone());
        Ok(request)
    }

    /// Lists the site's reopen requests, oldest first, optionally by status.
    pub async fn list_reopen_requests(
        &self,
        caller: &Caller,
        status: Option<&str>,
    ) -> FinanceResult<Vec<DuesPeriodReopenRequest>> {
        require_manager(caller)?;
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
        audit_request_id: &str,
    ) -> FinanceResult<DuesPeriodReopenRequest> {
        require_manager(caller)?;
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
        // Four eyes: a requester may decide their own request only when they
        // are the site's sole manager. PostgreSQL verifies this against its
        // active manager roster inside the decision transaction; memory mode
        // uses the local state directly.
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
            if has_later_closed_period(&inner, &caller.site_id, period) {
                return Err(conflict("Reopen later billing periods first"));
            }
        }
        if self_decided && self.state.pool.is_none() {
            let inner = self.state.inner.read().await;
            if has_other_manager(&inner, &caller.site_id, &caller.user_id) {
                return Err(FinanceError::Forbidden(
                    "The requester cannot approve their own reopen request while the site has another manager".to_string(),
                ));
            }
        }
        let affected_fiscal_year = if req.approve {
            let inner = self.state.inner.read().await;
            let period = find_period(&inner, &caller.site_id, &current.period_id)
                .ok_or_else(|| not_found("Billing period was not found"))?;
            let month = BillingPeriod::parse(&period.period_name)
                .map_err(|_| invalid("The billing period does not have a valid month key"))?;
            let site = inner
                .sites
                .iter()
                .find(|site| crate::auth::same_id(&site.id, &caller.site_id))
                .ok_or_else(|| not_found("Site was not found"))?;
            let fiscal_year = sitepulse_domain::domain::FiscalYear::containing(
                month.first_day(),
                site.fiscal_year_start_month,
            )
            .ok_or_else(|| invalid("The site's fiscal year start month is invalid"))?;
            let record = inner.fiscal_years.iter().find(|year| {
                crate::auth::same_id(&year.site_id, &caller.site_id)
                    && year.year == fiscal_year.year
            });
            if record
                .is_some_and(|year| year.state == sitepulse_domain::domain::FiscalYearState::Locked)
            {
                return Err(conflict("A locked fiscal year cannot be reopened"));
            }
            record.map(|year| (year.id.clone(), year.year))
        } else {
            None
        };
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
                    decided_at: now,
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
        let response = request.clone();
        if req.approve {
            let period = inner
                .dues_periods
                .iter_mut()
                .find(|period| {
                    crate::auth::same_id(&period.site_id, &caller.site_id)
                        && crate::auth::same_id(&period.id, &current.period_id)
                })
                .ok_or_else(|| not_found("Billing period was not found"))?;
            period.status = period
                .status
                .transition(sitepulse_domain::domain::PeriodTransition::ApproveReopen)
                .map_err(|_| conflict("Only a closed period can be reopened"))?;
            if let Some((year_id, year_number)) = affected_fiscal_year {
                if let Some(year) = inner.fiscal_years.iter_mut().find(|year| {
                    crate::auth::same_id(&year.site_id, &caller.site_id)
                        && year.year == year_number
                        && year.id == year_id
                }) {
                    if matches!(
                        year.state,
                        sitepulse_domain::domain::FiscalYearState::Closed
                            | sitepulse_domain::domain::FiscalYearState::Audited
                    ) {
                        year.state = year
                            .state
                            .transition(sitepulse_domain::domain::FiscalYearTransition::Y5Reopen)
                            .map_err(|_| conflict("The fiscal year cannot be reopened"))?;
                    }
                    if year.state != sitepulse_domain::domain::FiscalYearState::Closing {
                        year.snapshot_voided = true;
                        year.audit_signature_voided = true;
                    }
                }
            }
        }
        Ok(response)
    }
}

fn summary_for(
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
            .round_dp_with_strategy(1, rust_decimal::RoundingStrategy::MidpointAwayFromZero)
    } else {
        Decimal::ZERO
    };
    Ok(DuesPeriodCollection {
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
fn has_later_closed_period(inner: &AppStateInner, site_id: &str, period: &DuesPeriod) -> bool {
    let Ok(month) = BillingPeriod::parse(&period.period_name) else {
        return false;
    };
    inner.dues_periods.iter().any(|later| {
        crate::auth::same_id(&later.site_id, site_id)
            && matches!(
                later.status,
                DuesPeriodStatus::Closed | DuesPeriodStatus::Locked | DuesPeriodStatus::Reopened
            )
            && BillingPeriod::parse(&later.period_name).is_ok_and(|candidate| candidate > month)
    })
}

/// True when the site has an active manager other than `user_id`.
fn has_other_manager(inner: &AppStateInner, site_id: &str, user_id: &str) -> bool {
    inner.users.iter().any(|user| {
        user.role == crate::models::Role::SiteManager
            && crate::auth::same_id(&user.site_id, site_id)
            && !crate::auth::same_id(&user.id, user_id)
    })
}

fn require_manager(caller: &Caller) -> FinanceResult<()> {
    if caller.is_staff() {
        Ok(())
    } else {
        Err(FinanceError::Forbidden(
            "Only a site manager can change the billing period lifecycle".to_string(),
        ))
    }
}

/// Refuses to create any new liability in a closed month.
pub fn ensure_open_for_accrual(
    inner: &AppStateInner,
    site_id: &str,
    period: BillingPeriod,
) -> FinanceResult<()> {
    if inner.dues_periods.iter().any(|existing| {
        crate::auth::same_id(&existing.site_id, site_id)
            && BillingPeriod::parse(&existing.period_name).ok() == Some(period)
            && existing.status == DuesPeriodStatus::Closed
    }) {
        return Err(conflict(format!(
            "Billing period {} is closed and cannot be accrued",
            period.key()
        )));
    }
    Ok(())
}
