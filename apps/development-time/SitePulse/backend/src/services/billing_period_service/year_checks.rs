//! YC1–YC6: the checks of a fiscal year close, over the year's own months (FY-7).

use super::*;
use crate::services::fiscal_year_close_service::fiscal_window;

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
        // RL-6: quarterly review, counted from the first month of the fiscal year.
        let review_intervals_complete = month_keys
            .iter()
            .enumerate()
            .filter(|(index, _)| index % 3 == 2 || index + 1 == month_keys.len())
            .all(|(_, key)| {
                year_periods.iter().any(|period| {
                    BillingPeriod::parse(&period.period_name).ok() == Some(*key)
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
