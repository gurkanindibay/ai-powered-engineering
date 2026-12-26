//! What each unit owes if a transfer is booked with a given bank value date.

use super::*;
use crate::models::{DebtQuote, DebtQuoteItem};
use crate::services::reconciliation_store::ReconciliationStore;

impl PaymentTrackingService {
    /// Principal and late fee owed per unit and debtor as a payment with
    /// `value_date` would find them: the same date and late-fee evaluation the
    /// recording path uses (KMK 20). Nothing is written.
    pub async fn debt_quote(
        &self,
        site_id: &str,
        value_date: NaiveDate,
    ) -> PaymentResult<DebtQuote> {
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
