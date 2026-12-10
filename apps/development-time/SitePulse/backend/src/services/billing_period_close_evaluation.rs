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

    pub async fn evaluate_year_close(
        &self,
        site_id: &str,
        year: i32,
    ) -> FinanceResult<CloseEvaluation> {
        let end = chrono::NaiveDate::from_ymd_opt(year, 12, 31)
            .ok_or_else(|| invalid("Invalid fiscal year"))?;
        let mut month_keys = Vec::with_capacity(12);
        for month in 1..=12 {
            month_keys.push(
                BillingPeriod::parse(&format!("{year}-{month:02}"))
                    .map_err(|_| invalid("Invalid fiscal year"))?,
            );
        }
        let account_report = AccountingService::new(self.state)
            .account_report(site_id, year)
            .await?;
        let reserve = AccountingService::new(self.state)
            .reserve_fund(site_id, year)
            .await;
        let inner = self.state.inner.read().await;
        let year_periods = inner
            .dues_periods
            .iter()
            .filter(|period| {
                crate::auth::same_id(&period.site_id, site_id)
                    && BillingPeriod::parse(&period.period_name)
                        .is_ok_and(|month| month_keys.contains(&month))
            })
            .collect::<Vec<_>>();
        let all_months_closed = month_keys.iter().all(|key| {
            year_periods.iter().any(|period| {
                BillingPeriod::parse(&period.period_name).ok() == Some(*key)
                    && matches!(
                        period.status,
                        DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
                    )
            })
        });
        let period_ids = year_periods
            .iter()
            .map(|period| period.id.as_str())
            .collect::<std::collections::HashSet<_>>();
        let pending_reopen = inner.dues_period_reopen_requests.iter().any(|request| {
            crate::auth::same_id(&request.site_id, site_id)
                && request.status == "PENDING"
                && period_ids.contains(request.period_id.as_str())
        });
        let bank_connected = inner
            .site_bank_accounts
            .iter()
            .any(|account| crate::auth::same_id(&account.site_id, site_id) && account.is_active);
        let bank_reconciled = !bank_connected
            || inner.finance.bank_reconciliations.iter().any(|run| {
                crate::auth::same_id(&run.site_id, site_id)
                    && run.business_date == end
                    && run.difference == rust_decimal::Decimal::ZERO
            });
        let projects_reconcile = inner
            .capital_projects
            .iter()
            .filter(|project| {
                crate::auth::same_id(&project.site_id, site_id)
                    && project.status != crate::models::CapitalProjectStatus::Cancelled
            })
            .all(|project| {
                project.remaining_fund_balance
                    == project.collected_amount - project.disbursed_amount
            })
            && reserve.balance >= rust_decimal::Decimal::ZERO
            && account_report.trial_balance_balanced;
        let review_intervals_complete = [3, 6, 9, 12].iter().all(|month| {
            let key = BillingPeriod::parse(&format!("{year}-{month:02}"));
            year_periods.iter().any(|period| {
                key.as_ref()
                    .is_ok_and(|key| BillingPeriod::parse(&period.period_name).ok() == Some(*key))
                    && period.review_status
                        == sitepulse_domain::domain::PeriodReviewStatus::Reviewed
            })
        });
        let next_budget_exists = inner.operating_budgets.iter().any(|budget| {
            crate::auth::same_id(&budget.site_id, site_id)
                && budget.fiscal_year == year + 1
                && budget.status == "DRAFT"
        });
        let checks = vec![
            year_check(
                "YC1",
                CloseCheckSeverity::Blocking,
                all_months_closed,
                "Every month in the fiscal year must be closed.",
            ),
            year_check(
                "YC2",
                CloseCheckSeverity::Blocking,
                !pending_reopen,
                "No month may have a pending reopen request.",
            ),
            year_check(
                "YC3",
                CloseCheckSeverity::Blocking,
                bank_reconciled,
                "Year-end bank balances must reconcile to the bank statement.",
            ),
            year_check(
                "YC4",
                CloseCheckSeverity::Blocking,
                projects_reconcile,
                "Reserve and capital project balances must agree with the ledger.",
            ),
            year_check(
                "YC5",
                CloseCheckSeverity::Warning,
                review_intervals_complete,
                "Every review interval needs an auditor review and no open finding.",
            ),
            year_check(
                "YC6",
                CloseCheckSeverity::Warning,
                next_budget_exists,
                "The next year's operating budget draft should exist.",
            ),
        ];
        let can_close = checks
            .iter()
            .all(|check| check.status != CloseCheckStatus::Blocked);
        Ok(CloseEvaluation {
            period_id: format!("fiscal-year-{year}"),
            period_key: format!("{year}"),
            fiscal_year: Some(year),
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
        if let Some(year) = fiscal_year {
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
        refresh_state: bool,
    ) -> FinanceResult<DuesPeriodSnapshot> {
        self.close_with_refresh(
            caller,
            period_id,
            request_id,
            accepted_warnings,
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

    pub async fn close_through_with_warnings(
        &self,
        caller: &Caller,
        period_id: &str,
        request_id: &str,
        accepted_warnings: &[AcceptedCloseWarning],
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
                self.close_with_refresh(caller, &id, request_id, &period_warnings, refresh_state)
                    .await?,
            );
            refresh_state = false;
        }
        Ok(snapshots)
    }
}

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
                && inner.unit_occupancies.get(&unit.id).is_some_and(|history| {
                    history.iter().any(|occupancy| {
                        let active_from =
                            chrono::NaiveDate::parse_from_str(&occupancy.start_date, "%Y-%m-%d")
                                .map_or(occupancy.is_active, |date| date <= end);
                        let active_through =
                            occupancy
                                .end_date
                                .as_deref()
                                .map_or(occupancy.is_active, |date| {
                                    chrono::NaiveDate::parse_from_str(date, "%Y-%m-%d")
                                        .map_or(occupancy.is_active, |date| date >= start)
                                });
                        active_from && active_through
                    })
                })
        })
        .collect::<Vec<_>>();
    let accrued_units = inner
        .dues
        .iter()
        .filter(|due| {
            BillingPeriod::parse(&due.period).ok() == Some(month)
                && due.status != crate::models::DebtStatus::Cancelled
                && eligible_units
                    .iter()
                    .any(|unit| crate::auth::same_id(&unit.id, &due.unit_id))
        })
        .map(|due| due.unit_id.as_str())
        .collect::<std::collections::HashSet<_>>();
    let all_units_accrued = eligible_units
        .iter()
        .all(|unit| accrued_units.contains(unit.id.as_str()));

    let bank_connected = inner
        .site_bank_accounts
        .iter()
        .any(|account| crate::auth::same_id(&account.site_id, site_id) && account.is_active);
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
            !bank_connected || !unmatched_bank_lines,
            "Bank lines must be matched or explicitly parked.",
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

fn year_check(
    check_id: &str,
    severity: CloseCheckSeverity,
    passed: bool,
    message: &str,
) -> CloseCheckResult {
    let warning = severity == CloseCheckSeverity::Warning;
    CloseCheckResult {
        check_id: check_id.to_string(),
        severity,
        status: if passed {
            CloseCheckStatus::Passed
        } else if warning {
            CloseCheckStatus::Warning
        } else {
            CloseCheckStatus::Blocked
        },
        message: message.to_string(),
        reason_required: warning && !passed,
        accepted_reason: None,
    }
}
