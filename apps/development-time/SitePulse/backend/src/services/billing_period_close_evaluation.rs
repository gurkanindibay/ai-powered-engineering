use super::*;

impl<'a> BillingPeriodService<'a> {
    pub async fn evaluate_close(
        &self,
        site_id: &str,
        period_id: &str,
    ) -> FinanceResult<CloseEvaluation> {
        // This advisory evaluation spans multiple reads and is not an atomic snapshot.
        // The close operation rechecks the current state before committing.
        let period = {
            let inner = self.state.inner.read().await;
            find_period(&inner, site_id, period_id)
                .cloned()
                .ok_or_else(|| not_found("Billing period was not found"))?
        };
        let month = BillingPeriod::parse(&period.period_name)
            .map_err(|_| invalid("The billing period does not have a valid month key"))?;
        let trial_balance = AccountingService::new(self.state)
            .trial_balance(site_id, Some(month.first_day()), Some(month.last_day()))
            .await;
        let inner = self.state.inner.read().await;
        let site_timezone = inner
            .sites
            .iter()
            .find(|site| crate::auth::same_id(&site.id, site_id))
            .map(|site| site.timezone.as_str())
            .unwrap_or("UTC");
        let today = crate::scheduler::site_local_date(site_timezone, self.state.now());
        let checks = evaluate_month_close_checks(
            &inner,
            site_id,
            month,
            site_timezone,
            today,
            &trial_balance,
        );
        let can_close = checks
            .iter()
            .all(|check| check.status != CloseCheckStatus::Blocked);
        Ok(CloseEvaluation {
            period_id: period.id,
            period_key: month.key(),
            fiscal_year: None,
            can_close,
            checks,
        })
    }

    pub async fn evaluate_close_checks(
        &self,
        site_id: &str,
        period_id: Option<&str>,
        fiscal_year: Option<i32>,
    ) -> FinanceResult<CloseEvaluation> {
        let mut evaluation = match (period_id, fiscal_year) {
            (Some(period_id), _) => self.evaluate_close(site_id, period_id).await?,
            (None, Some(year)) => self.evaluate_year_close(site_id, year).await?,
            (None, None) => return Err(invalid("A period id or fiscal year is required")),
        };
        if let (Some(_), Some(year)) = (period_id, fiscal_year) {
            let year_evaluation = self.evaluate_year_close(site_id, year).await?;
            evaluation.checks.extend(year_evaluation.checks);
            evaluation.fiscal_year = Some(year);
            evaluation.can_close = evaluation
                .checks
                .iter()
                .all(|check| check.status != CloseCheckStatus::Blocked);
        }
        Ok(evaluation)
    }
    pub(super) async fn close_with_warnings(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
        accepted_warnings: &[AcceptedCloseWarning],
        change_note: Option<&str>,
        refresh_state: bool,
    ) -> FinanceResult<DuesPeriodSnapshot> {
        self.close_with_refresh(
            caller,
            period_id,
            request_id,
            accepted_warnings,
            change_note,
            refresh_state,
        )
        .await
    }

    async fn close_with_refresh(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
        accepted_warnings: &[AcceptedCloseWarning],
        change_note: Option<&str>,
        refresh_state: bool,
    ) -> FinanceResult<DuesPeriodSnapshot> {
        require_close_authority(self.state, caller).await?;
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
        let change_note = reclose_change_note(command, caller, change_note)?;
        let period = {
            let inner = self.state.inner.read().await;
            find_period(&inner, &caller.site_id, period_id)
                .cloned()
                .ok_or_else(|| not_found("Billing period was not found"))?
        };
        let billing_period = BillingPeriod::parse(&period.period_name)
            .map_err(|_| invalid("The billing period does not have a valid month key"))?;
        let evaluation = self.evaluate_close(&caller.site_id, period_id).await?;
        let checks_by_id = evaluation
            .checks
            .iter()
            .map(|check| (check.check_id.as_str(), check))
            .collect::<std::collections::HashMap<_, _>>();
        let mut accepted = Vec::new();
        for warning in accepted_warnings {
            if !warning.period_id.is_empty() && !crate::auth::same_id(&warning.period_id, period_id)
            {
                continue;
            }
            let check = checks_by_id
                .get(warning.check_id.as_str())
                .ok_or_else(|| invalid("Only a current warning check can be accepted"))?;
            if check.severity != CloseCheckSeverity::Warning
                || check.status != CloseCheckStatus::Warning
                || warning.reason.trim().chars().count() < 5
            {
                return Err(invalid("A warning acceptance needs its current check and a reason of at least 5 characters"));
            }
            accepted.push(AcceptedCloseWarning {
                period_id: period_id.to_string(),
                check_id: warning.check_id.clone(),
                reason: warning.reason.trim().to_string(),
            });
        }
        if caller.kind() == CallerKind::System {
            let inner = self.state.inner.read().await;
            if site_mode_service::recorded(&inner, &caller.site_id).mode == SiteMode::Simple {
                accept_simple_mode_warnings(&evaluation.checks, period_id, &mut accepted);
            }
        }
        let missing_warning = evaluation.checks.iter().any(|check| {
            check.status == CloseCheckStatus::Warning
                && !accepted
                    .iter()
                    .any(|warning| warning.check_id == check.check_id)
        });
        if !evaluation.can_close || missing_warning {
            let failed = evaluation
                .checks
                .iter()
                .filter(|check| {
                    check.status == CloseCheckStatus::Blocked
                        || check.status == CloseCheckStatus::Warning
                            && !accepted
                                .iter()
                                .any(|warning| warning.check_id == check.check_id)
                })
                .map(|check| check.check_id.clone())
                .collect::<Vec<_>>();
            if let Some(tx) = tx {
                let failed_refs = failed.iter().map(String::as_str).collect::<Vec<_>>();
                BillingPeriodRepository::close_blocked_in_transaction(
                    &tx,
                    actor,
                    period_id,
                    &failed_refs,
                    request_id,
                )
                .await?;
                tx.commit()
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            }
            let message = if failed.iter().any(|check| check == "C2") {
                sitepulse_domain::domain::PeriodRefusalCode::Rc9
                    .format_conflict("Close earlier billing periods first")
            } else {
                sitepulse_domain::domain::PeriodRefusalCode::Rc10.format_conflict(format!(
                    "Billing period close checks are not satisfied: {}",
                    failed.join(", ")
                ))
            };
            return Err(conflict(&message));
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
            report_snapshot.uncharged_units = Some(
                crate::services::billing_period_service::uncharged_unit_labels(
                    &inner,
                    &caller.site_id,
                    summary.per_unit.iter().map(|unit| unit.unit_id.as_str()),
                ),
            );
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
                accepted_warnings: accepted,
                change_note,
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
        if command == sitepulse_domain::domain::PeriodTransition::Reclose {
            // RL-5: a reclosed month starts a new review round, so earlier votes do not count.
            inner.dues_period_review_votes.retain(|vote| {
                !(crate::auth::same_id(&vote.site_id, &caller.site_id)
                    && crate::auth::same_id(&vote.period_id, period_id))
            });
        }
        let prev_snapshot = (snapshot.snapshot_version > 1)
            .then(|| {
                inner
                    .dues_period_snapshots
                    .iter()
                    .filter(|s| {
                        crate::auth::same_id(&s.site_id, &caller.site_id)
                            && crate::auth::same_id(&s.period_id, period_id)
                            && s.snapshot_version < snapshot.snapshot_version
                    })
                    .max_by_key(|s| s.snapshot_version)
                    .cloned()
            })
            .flatten();
        inner.dues_period_snapshots.push(snapshot.clone());
        let planned_notifications =
            crate::services::period_notification_service::prepare_period_close_notifications(
                &inner,
                &caller.site_id,
                prev_snapshot.as_ref(),
                &snapshot,
                &caller.user_id,
                crate::services::management_term_service::today_for(
                    self.state,
                    &inner,
                    &caller.site_id,
                ),
            );
        drop(inner);
        crate::services::period_notification_service::deliver_prepared_notifications(
            self.state,
            planned_notifications,
        )
        .await;
        Ok(snapshot)
    }

    /// Closes every currently open period through the requested month, oldest first.
    pub async fn close_through(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
    ) -> FinanceResult<Vec<DuesPeriodSnapshot>> {
        self.close_through_with_warnings(caller, period_id, request_id, &[])
            .await
    }

    pub async fn close_through_with_request(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
        request: &crate::models::ClosePeriodRequest,
    ) -> FinanceResult<Vec<DuesPeriodSnapshot>> {
        self.close_through_noted(
            caller,
            period_id,
            request_id,
            &request.accepted_warnings,
            request.change_note.as_deref(),
        )
        .await
    }

    pub async fn close_through_with_warnings(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
        accepted_warnings: &[AcceptedCloseWarning],
    ) -> FinanceResult<Vec<DuesPeriodSnapshot>> {
        self.close_through_noted(caller, period_id, request_id, accepted_warnings, None)
            .await
    }

    async fn close_through_noted(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
        accepted_warnings: &[AcceptedCloseWarning],
        change_note: Option<&str>,
    ) -> FinanceResult<Vec<DuesPeriodSnapshot>> {
        require_close_authority(self.state, caller).await?;
        if accepted_warnings
            .iter()
            .any(|warning| warning.period_id.is_empty())
        {
            return Err(invalid(
                "Every close-through warning must include a period id",
            ));
        }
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
        // Refused before the first month closes, so a missing note leaves nothing half done.
        let reopens_again = {
            let inner = self.state.inner.read().await;
            periods.iter().any(|(_, id)| {
                find_period(&inner, &caller.site_id, id)
                    .is_some_and(|period| period.status == DuesPeriodStatus::Reopened)
            })
        };
        if reopens_again {
            reclose_change_note(
                sitepulse_domain::domain::PeriodTransition::Reclose,
                caller,
                change_note,
            )?;
        }
        let mut snapshots = Vec::with_capacity(periods.len());
        let mut refresh_state = true;
        for (_, id) in periods.drain(..) {
            let period_warnings = accepted_warnings
                .iter()
                .filter(|warning| {
                    warning.period_id.is_empty() || crate::auth::same_id(&warning.period_id, &id)
                })
                .cloned()
                .collect::<Vec<_>>();
            snapshots.push(
                self.close_with_refresh(
                    caller,
                    &id,
                    request_id,
                    &period_warnings,
                    change_note,
                    refresh_state,
                )
                .await?,
            );
            refresh_state = false;
        }
        Ok(snapshots)
    }
}

/// T6: a re-close must say what changed; first closes and automatic closes carry no note.
fn reclose_change_note(
    command: sitepulse_domain::domain::PeriodTransition,
    caller: &Caller,
    change_note: Option<&str>,
) -> FinanceResult<Option<String>> {
    if command != sitepulse_domain::domain::PeriodTransition::Reclose {
        return Ok(None);
    }
    let note = change_note.map(str::trim).unwrap_or_default();
    if note.chars().count() >= MIN_CHANGE_NOTE_CHARS {
        return Ok(Some(note.to_string()));
    }
    if caller.kind() == CallerKind::System {
        return Ok(None);
    }
    Err(invalid(
        "A what-changed note of at least ten characters is required to close a reopened month",
    ))
}

const MIN_CHANGE_NOTE_CHARS: usize = 10;

fn evaluate_month_close_checks(
    inner: &AppStateInner,
    site_id: &str,
    month: BillingPeriod,
    timezone: &str,
    today: chrono::NaiveDate,
    trial_balance: &crate::models::TrialBalance,
) -> Vec<CloseCheckResult> {
    use crate::models::{CloseCheckSeverity as Severity, CloseCheckStatus as Status};

    let start = month.first_day();
    let end = month.last_day();
    let blocking = |check_id: &str, passed: bool, message: &str| CloseCheckResult {
        check_id: check_id.to_string(),
        severity: Severity::Blocking,
        status: if passed {
            Status::Passed
        } else {
            Status::Blocked
        },
        message: message.to_string(),
        reason_required: false,
        accepted_reason: None,
        accounts: Vec::new(),
    };
    let warning = |check_id: &str, clear: bool, message: &str| CloseCheckResult {
        check_id: check_id.to_string(),
        severity: Severity::Warning,
        status: if clear {
            Status::Passed
        } else {
            Status::Warning
        },
        message: message.to_string(),
        reason_required: !clear,
        accepted_reason: None,
        accounts: Vec::new(),
    };

    let earlier_open = inner.dues_periods.iter().any(|earlier| {
        crate::auth::same_id(&earlier.site_id, site_id)
            && earlier.status.is_open()
            && BillingPeriod::parse(&earlier.period_name).is_ok_and(|candidate| candidate < month)
    });
    let earlier_pending_reopen = inner.dues_period_reopen_requests.iter().any(|request| {
        crate::auth::same_id(&request.site_id, site_id)
            && request.status == "PENDING"
            && inner.dues_periods.iter().any(|earlier| {
                crate::auth::same_id(&earlier.id, &request.period_id)
                    && crate::auth::same_id(&earlier.site_id, site_id)
                    && BillingPeriod::parse(&earlier.period_name)
                        .is_ok_and(|candidate| candidate < month)
            })
    });
    let eligible_units = inner
        .units
        .iter()
        .filter(|unit| {
            crate::auth::same_id(&unit.site_id, site_id)
                && unit.created_on.is_none_or(|created| created <= end)
                && has_occupancy_between(inner, &unit.id, start, end)
        })
        .collect::<Vec<_>>();
    let accrued_units = inner
        .dues
        .iter()
        .filter(|due| {
            BillingPeriod::parse(&due.period).ok() == Some(month)
                && crate::services::fiscal_year_snapshot::adjustments::as_of(
                    inner, site_id, due, end,
                )
                .status
                    != crate::models::DebtStatus::Cancelled
                && eligible_units
                    .iter()
                    .any(|unit| crate::auth::same_id(&unit.id, &due.unit_id))
        })
        .map(|due| due.unit_id.as_str())
        .collect::<std::collections::HashSet<_>>();
    let all_units_accrued = eligible_units
        .iter()
        .all(|unit| accrued_units.contains(unit.id.as_str()));

    let unmatched_bank_lines = inner.reconciliation_queue.iter().any(|line| {
        crate::auth::same_id(&line.site_id, site_id)
            && line.transaction.date >= start
            && line.transaction.date <= end
            && matches!(
                line.status,
                crate::models::ReconciliationStatus::PendingApproval
                    | crate::models::ReconciliationStatus::Unmatched
            )
    });
    let unallocated_payments = inner.payment_entries.iter().any(|payment| {
        crate::auth::same_id(&payment.site_id, site_id)
            && crate::scheduler::site_local_date(timezone, payment.payment_date) >= start
            && crate::scheduler::site_local_date(timezone, payment.payment_date) <= end
            && matches!(
                payment.settlement_status,
                crate::models::SettlementStatus::Pending
                    | crate::models::SettlementStatus::Unmatched
            )
    });
    let pending_corrections = inner.finance.corrections.iter().any(|correction| {
        crate::auth::same_id(&correction.site_id, site_id)
            && correction.status == crate::models::REQUEST_PENDING
            && (BillingPeriod::parse(&correction.period).ok() == Some(month)
                || inner.dues.iter().any(|due| {
                    crate::auth::same_id(&due.id, &correction.due_id)
                        && BillingPeriod::parse(&due.period).ok() == Some(month)
                }))
    }) || inner.finance.adjustments.iter().any(|adjustment| {
        crate::auth::same_id(&adjustment.site_id, site_id)
            && adjustment.status == crate::models::REQUEST_PENDING
            && inner.dues.iter().any(|due| {
                crate::auth::same_id(&due.id, &adjustment.due_id)
                    && BillingPeriod::parse(&due.period).ok() == Some(month)
            })
    });
    let pending_expenses = inner.finance.expenses.iter().any(|expense| {
        crate::auth::same_id(&expense.site_id, site_id)
            && expense.invoice_date >= start
            && expense.invoice_date <= end
            && expense.status == crate::models::REQUEST_PENDING
    });
    let open_disputes = inner.finance.disputes.iter().any(|dispute| {
        crate::auth::same_id(&dispute.site_id, site_id)
            && dispute.status == "OPEN"
            && inner.dues.iter().any(|due| {
                crate::auth::same_id(&due.id, &dispute.due_id)
                    && BillingPeriod::parse(&due.period).ok() == Some(month)
            })
    });

    vec![
        blocking(
            "C1",
            today > end,
            "The month must have ended in the site's time zone.",
        ),
        blocking(
            "C2",
            !earlier_open,
            "Every earlier month must be closed or locked.",
        ),
        blocking(
            "C3",
            all_units_accrued,
            "Every unit with an active occupancy must have an accrual.",
        ),
        blocking(
            "C4",
            !earlier_pending_reopen,
            "No earlier month may have a pending reopen request.",
        ),
        blocking(
            "C5",
            !unmatched_bank_lines,
            "Bank lines must be approved or rejected (none may remain unmatched or pending approval).",
        ),
        blocking(
            "C6",
            !unallocated_payments,
            "Payments dated in the month must be allocated.",
        ),
        warning(
            "C7",
            !pending_corrections,
            "No correction or waiver on the month's debts may be waiting for approval.",
        ),
        warning(
            "C8",
            !pending_expenses,
            "No expense dated in the month may be waiting for approval.",
        ),
        warning(
            "C9",
            !open_disputes,
            "No dispute on the month's debts may remain open.",
        ),
        blocking(
            "C10",
            trial_balance.balanced,
            "The trial balance must balance.",
        ),
    ]
}

/// At a simple-mode auto-close C7 and C8 are accepted with the system reason
/// (SM-3); every other warning and every blocking check still stop the close.
fn accept_simple_mode_warnings(
    checks: &[CloseCheckResult],
    period_id: &str,
    accepted: &mut Vec<AcceptedCloseWarning>,
) {
    for check in checks {
        if matches!(check.check_id.as_str(), "C7" | "C8")
            && check.status == CloseCheckStatus::Warning
            && !accepted
                .iter()
                .any(|warning| warning.check_id == check.check_id)
        {
            accepted.push(AcceptedCloseWarning {
                period_id: period_id.to_string(),
                check_id: check.check_id.clone(),
                reason: SIMPLE_MODE_REASON.to_string(),
            });
        }
    }
}

/// Turkish on purpose: user-facing text printed in the closing pack.
const SIMPLE_MODE_REASON: &str = "Basit mod otomatik kapanışı: sistem tarafından kabul edildi.";

/// True when somebody occupies the unit at any time between `start` and `end`.
pub(crate) fn has_occupancy_between(
    inner: &crate::state::AppStateInner,
    unit_id: &str,
    start: chrono::NaiveDate,
    end: chrono::NaiveDate,
) -> bool {
    let day = |text: &str| chrono::NaiveDate::parse_from_str(text, "%Y-%m-%d");
    inner.unit_occupancies.get(unit_id).is_some_and(|history| {
        history.iter().any(|occupancy| {
            let active_from =
                day(&occupancy.start_date).map_or(occupancy.is_active, |date| date <= end);
            let active_through = occupancy
                .end_date
                .as_deref()
                .map_or(occupancy.is_active, |text| {
                    day(text).map_or(occupancy.is_active, |date| date >= start)
                });
            active_from && active_through
        })
    })
}
