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
        let (as_of, mut dues) = {
            let inner = self.state.inner.read().await;
            let as_of =
                crate::services::finance_common::payment_arrival_date(&inner, site_id, value_date);
            let units: std::collections::HashSet<&str> = inner
                .units
                .iter()
                .filter(|u| crate::auth::same_id(&u.site_id, site_id))
                .map(|u| u.id.as_str())
                .collect();
            let dues: Vec<DuesLiability> = inner
                .dues
                .iter()
                .filter(|d| d.status.is_collectable() && units.contains(d.unit_id.as_str()))
                .cloned()
                .map(|d| calc.calculate_delay_penalty(d, as_of))
                .collect();
            (as_of, dues)
        };
        let later: Vec<(String, bool)> = dues
            .iter()
            .filter(|d| d.penalty_accrued_through.is_some_and(|t| t > as_of))
            .map(|d| (d.id.clone(), d.paid_principal > Decimal::ZERO))
            .collect();
        let histories = crate::services::reconciliation_store::reconciliation_store(&self.state)
            .principal_histories(site_id, &later)
            .await
            .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
        rewind_penalties(&calc, &mut dues, &histories, as_of);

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
