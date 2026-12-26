//! YC1–YC6: the checks of a fiscal year close, over the year's own months (FY-7).

use super::*;
use crate::models::{CapitalProject, SiteBankAccount, BUDGET_LIVE_STATUSES};
use crate::services::bank_matching_service::statement_closing_balance;
use crate::services::fiscal_year_close_service::fiscal_window;
use crate::services::site_bank_account_service::SiteBankAccountService;

impl<'a> BillingPeriodService<'a> {
    pub async fn evaluate_year_close(
        &self,
        site_id: &str,
        year: i32,
    ) -> FinanceResult<CloseEvaluation> {
        let (start, end) = {
            let inner = self.state.inner.read().await;
            fiscal_window(&inner, site_id, year)?
        };
        let month_keys = FiscalYear::months_between(start, end);
        let account_report = AccountingService::new(self.state)
            .account_report(site_id, year)
            .await?;
        let bank_ledger_balance = AccountingService::new(self.state)
            .bank_ledger_balance(site_id, end)
            .await;
        let timezone = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::site_timezone(&inner, site_id)
        };
        let bank_accounts = SiteBankAccountService::new(self.state.clone())
            .accounts_held_on(site_id, end, &timezone)
            .await
            .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
        let balances = AccountingService::new(self.state)
            .tie_out_balances(site_id, end)
            .await;
        let records = self.project_records(site_id).await?;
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
        // Months before the site's first billing period have nothing to close.
        let go_live = crate::services::fiscal_year_snapshot::first_billing_month(&inner, site_id);
        let mut billed_months = month_keys
            .iter()
            .filter(|key| go_live.is_none_or(|first| **key >= first))
            .peekable();
        let all_months_closed = billed_months.peek().is_some()
            && billed_months.all(|key| {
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
        let bank_failure =
            bank_balance_failure(&inner, &bank_accounts, site_id, end, bank_ledger_balance);
        let projects = records.unwrap_or_else(|| inner.capital_projects.clone());
        let mut differences =
            ledger_tieout::ledger_differences(&inner, &projects, site_id, &balances);
        if !account_report.trial_balance_balanced {
            differences.push("Mizan dengede değil".to_string());
        }
        let review_intervals_complete =
            super::super::fiscal_year_pack_service::missing_review_intervals(
                &inner, site_id, start, end,
            )
            .is_empty()
                && !year_periods.iter().any(|period| {
                    period.review_status
                        == sitepulse_domain::domain::PeriodReviewStatus::FindingRaised
                });
        let next_budget_exists = inner.operating_budgets.iter().any(|budget| {
            crate::auth::same_id(&budget.site_id, site_id)
                && budget.fiscal_year == year + 1
                && BUDGET_LIVE_STATUSES.contains(&budget.status.as_str())
        });
        let mut checks = vec![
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
                bank_failure.is_none(),
                bank_failure.as_ref().map_or(
                    "Year-end bank balances must reconcile to the bank statement.",
                    |(message, _)| message.as_str(),
                ),
            ),
            year_check(
                "YC4",
                CloseCheckSeverity::Blocking,
                differences.is_empty(),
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
                "The next year's operating budget should exist, as a draft or adopted.",
            ),
        ];
        if let (Some((_, accounts)), Some(yc3)) = (
            bank_failure,
            checks.iter_mut().find(|check| check.check_id == "YC3"),
        ) {
            yc3.accounts = accounts;
        }
        if let Some(yc4) = checks.iter_mut().find(|check| check.check_id == "YC4") {
            yc4.accounts = differences;
        }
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

    /// Project records as PostgreSQL holds them now; `None` without a database,
    /// where the in-memory projects are the record.
    async fn project_records(&self, site_id: &str) -> FinanceResult<Option<Vec<CapitalProject>>> {
        let Some(pool) = self.state.db_pool() else {
            return Ok(None);
        };
        let unavailable = |error: String| FinanceError::Unavailable(error);
        let site = site_id
            .parse::<i64>()
            .map_err(|_| invalid("Invalid site id"))?;
        let mut client = pool.get().await.map_err(|e| unavailable(e.to_string()))?;
        let tx = crate::db::begin_tenant_read(&mut client, site)
            .await
            .map_err(|e| unavailable(e.to_string()))?;
        let projects = crate::db::capital_project_repository::load_projects(&tx, Some(site))
            .await
            .map_err(|e| unavailable(e.to_string()))?;
        tx.commit().await.map_err(|e| unavailable(e.to_string()))?;
        Ok(Some(projects))
    }
}

/// YC3: why the year-end bank balances do not match the statements, if they do not.
///
/// Every site bank account held at the year end needs a reconciliation run on the year-end date
/// that carries its statement closing balance. The ledger keeps one bank balance for
/// the site, so those statement balances together must equal it.
fn bank_balance_failure(
    inner: &crate::state::AppStateInner,
    accounts: &[SiteBankAccount],
    site_id: &str,
    year_end: chrono::NaiveDate,
    ledger_balance: rust_decimal::Decimal,
) -> Option<(String, Vec<String>)> {
    if accounts.is_empty() {
        return None;
    }
    let mut missing = Vec::new();
    let mut statement_total = rust_decimal::Decimal::ZERO;
    for account in accounts {
        let statement = statement_closing_balance(inner, site_id, &account.id, year_end);
        match statement {
            Some(balance) => statement_total += balance,
            None => missing.push(format!("{} ({})", account.bank_name, account.iban)),
        }
    }
    if !missing.is_empty() {
        let message = format!("No year-end statement balance for: {}.", missing.join(", "));
        return Some((message, missing));
    }
    if statement_total == ledger_balance {
        return None;
    }
    let names = accounts
        .iter()
        .map(|account| format!("{} ({})", account.bank_name, account.iban))
        .collect::<Vec<_>>();
    let message = format!(
        "Year-end statement balances {statement_total} differ from the ledger bank balance {ledger_balance} for: {}.",
        names.join(", ")
    );
    Some((message, names))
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
        accounts: Vec::new(),
    }
}
