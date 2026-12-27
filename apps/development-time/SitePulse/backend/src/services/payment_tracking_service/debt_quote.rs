//! What each unit owes if a transfer is booked with a given bank value date.

use super::*;
use crate::models::{DebtQuote, DebtQuoteItem};
use crate::services::reconciliation_store::ReconciliationStore;

/// Unit/debtor scope settled by a confirmed bank statement line.
pub(crate) struct SettledDebtTarget {
    pub unit_id: String,
    pub debtor_role: DebtorType,
    pub payer_person_id: Option<i64>,
    pub capital_only: bool,
    pub value_date: NaiveDate,
    pub touched_due_ids: std::collections::HashSet<String>,
}

impl PaymentTrackingService {
    /// Loads open liabilities for `site_id` with delay penalties accrued as of
    /// the bank arrival date corresponding to `value_date` (KMK 20).
    pub(crate) async fn accrued_open_dues(
        &self,
        site_id: &str,
        value_date: NaiveDate,
    ) -> PaymentResult<(NaiveDate, Vec<DuesLiability>)> {
        let calc = crate::services::DuesCalculationService::new();
        let as_of = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::payment_arrival_date(&inner, site_id, value_date)
        };
        let store = crate::services::reconciliation_store::reconciliation_store(&self.state);
        let unavailable = |e: crate::error::AppError| PaymentError::Unavailable(e.to_string());
        let mut dues: Vec<DuesLiability> = store
            .open_dues(site_id)
            .await
            .map_err(unavailable)?
            .into_iter()
            .map(|d| calc.calculate_delay_penalty(d, as_of))
            .collect();
        let later: Vec<(String, bool)> = dues
            .iter()
            .filter(|d| d.penalty_accrued_through.is_some_and(|t| t > as_of))
            .map(|d| (d.id.clone(), d.paid_principal > Decimal::ZERO))
            .collect();
        let histories = store
            .principal_histories(site_id, &later)
            .await
            .map_err(unavailable)?;
        let openings = opening_fees(&*self.state.inner.read().await, site_id);
        rewind_penalties(&calc, &mut dues, &histories, as_of, &openings);
        Ok((as_of, dues))
    }

    /// Remaining open debt across the settled `targets` after confirmation,
    /// deduplicated by liability id so batch lines for the same unit do not
    /// double-count open balances.
    pub(crate) async fn open_debt_for_targets(
        &self,
        site_id: &str,
        targets: &[SettledDebtTarget],
    ) -> PaymentResult<Decimal> {
        if targets.is_empty() {
            return Ok(Decimal::ZERO);
        }
        let mut dates: std::collections::BTreeSet<NaiveDate> = std::collections::BTreeSet::new();
        for target in targets {
            dates.insert(target.value_date);
        }
        let mut by_date: std::collections::HashMap<NaiveDate, Vec<DuesLiability>> =
            std::collections::HashMap::with_capacity(dates.len());
        for date in dates {
            let (_, dues) = self.accrued_open_dues(site_id, date).await?;
            by_date.insert(date, dues);
        }

        let mut seen_due_ids: std::collections::HashSet<String> = std::collections::HashSet::new();
        let mut total_remaining = Decimal::ZERO;
        for target in targets {
            let Some(dues) = by_date.get(&target.value_date) else {
                continue;
            };
            for due in dues {
                if !crate::auth::same_id(&due.unit_id, &target.unit_id) {
                    continue;
                }
                let touched = target.touched_due_ids.contains(&due.id);
                let role_matches = due.debtor_type == target.debtor_role
                    && (!target.capital_only || due.expense_type == ExpenseType::CapitalDues)
                    && match (due.liable_person_id, target.payer_person_id) {
                        (Some(dp), Some(pp)) => dp == pp,
                        (Some(_), None) => target.capital_only,
                        (None, _) => true,
                    };
                if !touched && !role_matches {
                    continue;
                }
                let outstanding = dues_ledger::outstanding(due);
                if outstanding > Decimal::ZERO && seen_due_ids.insert(due.id.clone()) {
                    total_remaining += outstanding;
                }
            }
        }
        Ok(total_remaining)
    }

    /// Principal and late fee owed per unit and debtor as a payment with
    /// `value_date` would find them: the same date and late-fee evaluation the
    /// recording path uses (KMK 20). Nothing is written.
    pub async fn debt_quote(
        &self,
        site_id: &str,
        value_date: NaiveDate,
    ) -> PaymentResult<DebtQuote> {
        let (as_of, dues) = self.accrued_open_dues(site_id, value_date).await?;

        let mut totals: std::collections::BTreeMap<(String, &'static str), DebtQuoteItem> =
            std::collections::BTreeMap::new();
        for due in &dues {
            let total = dues_ledger::outstanding(due);
            if total <= Decimal::ZERO {
                continue;
            }
            let principal = dues_ledger::outstanding_principal(due);
            let item = totals
                .entry((due.unit_id.clone(), due.debtor_type.as_str()))
                .or_insert_with(|| DebtQuoteItem {
                    unit_id: due.unit_id.clone(),
                    debtor_type: due.debtor_type,
                    principal: Decimal::ZERO,
                    delay_fee: Decimal::ZERO,
                    total: Decimal::ZERO,
                });
            item.principal += principal;
            item.delay_fee += total - principal;
            item.total += total;
        }
        Ok(DebtQuote {
            as_of,
            items: totals.into_values().collect(),
        })
    }
}
