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

/// Site-scoped liabilities and principal histories used for date-specific quotes.
pub(crate) struct OpenDuesSnapshot {
    pub(crate) dues: Vec<DuesLiability>,
    pub(crate) histories: crate::services::reconciliation_store::PrincipalHistories,
    pub(crate) openings: super::OpeningFees,
}

impl OpenDuesSnapshot {
    pub(crate) fn accrue(&self, as_of: NaiveDate) -> Vec<DuesLiability> {
        let calc = crate::services::DuesCalculationService::new();
        let mut dues: Vec<_> = self
            .dues
            .iter()
            .cloned()
            .map(|due| calc.calculate_delay_penalty(due, as_of))
            .collect();
        rewind_penalties(&calc, &mut dues, &self.histories, as_of, &self.openings);
        dues
    }
}

/// Evaluates one unit's open liabilities as of `as_of` and rewinds any
/// penalties accrued past `as_of`, returning the rewind handles needed if a
/// simulated payment settles any of them.
pub(crate) fn prepare_unit_dues_for_date(
    unit_dues: &mut [DuesLiability],
    histories: &std::collections::HashMap<String, Vec<(NaiveDate, Decimal)>>,
    openings: &super::OpeningFees,
    as_of: NaiveDate,
) -> Vec<super::PenaltyRewind> {
    let calc = crate::services::DuesCalculationService::new();
    for due in unit_dues.iter_mut() {
        *due = calc.calculate_delay_penalty(due.clone(), as_of);
    }
    rewind_penalties(&calc, unit_dues, histories, as_of, openings)
}

/// Summarizes open principal and delay fee per debtor role for one unit.
pub(crate) fn unit_debt_quote_items(
    unit_id: &str,
    unit_dues: &[DuesLiability],
) -> Vec<DebtQuoteItem> {
    let mut totals: std::collections::BTreeMap<&'static str, DebtQuoteItem> =
        std::collections::BTreeMap::new();
    for due in unit_dues {
        if !crate::auth::same_id(&due.unit_id, unit_id) {
            continue;
        }
        let total = dues_ledger::outstanding(due);
        if total <= Decimal::ZERO {
            continue;
        }
        let principal = dues_ledger::outstanding_principal(due);
        let item = totals
            .entry(due.debtor_type.as_str())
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
    totals.into_values().collect()
}

/// Simulates settling one statement line on `unit_dues` in memory using the same
/// allocation and penalty re-evaluation rules as `confirm_reconciliation`.
#[allow(clippy::too_many_arguments)]
pub(crate) fn simulate_statement_line_settlement(
    unit_dues: &mut [DuesLiability],
    histories: &mut std::collections::HashMap<String, Vec<(NaiveDate, Decimal)>>,
    openings: &super::OpeningFees,
    rewinds: Vec<super::PenaltyRewind>,
    as_of: NaiveDate,
    settling_role: DebtorType,
    payer_person_id: Option<i64>,
    on_behalf_of_owner: bool,
    description: Option<&str>,
    amount: Decimal,
) {
    let calc = crate::services::DuesCalculationService::new();
    let mut candidates = dues_ledger::open_dues_for(unit_dues, |_| true, settling_role.as_str());
    if on_behalf_of_owner {
        candidates.retain(|&i| unit_dues[i].expense_type == ExpenseType::CapitalDues);
    }
    let transfer_designation = description.and_then(dues_ledger::transfer_period_designation);
    let designated =
        dues_ledger::designated_dues(unit_dues, &candidates, transfer_designation.as_ref(), None);
    if !on_behalf_of_owner {
        candidates =
            dues_ledger::filter_candidates_by_payer(unit_dues, &candidates, &[], payer_person_id);
    }
    if let Ok((lines, _, _)) = super::payment_input::allocate_payment(
        unit_dues,
        &candidates,
        &designated,
        amount,
        None,
        transfer_designation.is_some(),
        true,
    ) {
        for alloc in &lines {
            if alloc.settlement.principal > Decimal::ZERO {
                histories
                    .entry(unit_dues[alloc.due_index].id.clone())
                    .or_default()
                    .push((as_of, alloc.settlement.principal));
            }
        }
        finish_penalty_reevaluation(&calc, unit_dues, rewinds, &lines, as_of, openings);
    } else {
        finish_penalty_reevaluation(&calc, unit_dues, rewinds, &[], as_of, openings);
    }
}

impl PaymentTrackingService {
    /// Loads open liabilities for `site_id` with delay penalties accrued as of
    /// the bank arrival date corresponding to `value_date` (KMK 20).
    pub(crate) async fn accrued_open_dues(
        &self,
        site_id: &str,
        value_date: NaiveDate,
    ) -> PaymentResult<(NaiveDate, Vec<DuesLiability>)> {
        let as_of = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::payment_arrival_date(&inner, site_id, value_date)
        };
        let snapshot = self.open_dues_snapshot(site_id, as_of).await?;
        Ok((as_of, snapshot.accrue(as_of)))
    }

    /// Load one site-scoped basis and the histories needed by the earliest
    /// requested arrival date. Later dates can reuse the same basis.
    pub(crate) async fn open_dues_snapshot(
        &self,
        site_id: &str,
        earliest: NaiveDate,
    ) -> PaymentResult<OpenDuesSnapshot> {
        self.open_dues_snapshot_with_history(site_id, earliest, false)
            .await
    }

    /// Like [`Self::open_dues_snapshot`], optionally loading principal payment
    /// histories for all partially paid dues (used when out-of-order batch
    /// simulation advances and then rewinds a liability).
    pub(crate) async fn open_dues_snapshot_with_history(
        &self,
        site_id: &str,
        earliest: NaiveDate,
        include_all_paid: bool,
    ) -> PaymentResult<OpenDuesSnapshot> {
        let store = crate::services::reconciliation_store::reconciliation_store(&self.state);
        let unavailable = |e: crate::error::AppError| PaymentError::Unavailable(e.to_string());
        let dues = store.open_dues(site_id).await.map_err(unavailable)?;
        let later: Vec<_> = dues
            .iter()
            .filter(|due| {
                due.penalty_accrued_through
                    .is_some_and(|through| through > earliest)
                    || (include_all_paid && due.paid_principal > Decimal::ZERO)
            })
            .map(|due| (due.id.clone(), due.paid_principal > Decimal::ZERO))
            .collect();
        let histories = store
            .principal_histories(site_id, &later)
            .await
            .map_err(unavailable)?;
        let openings = opening_fees(&*self.state.inner.read().await, site_id);
        Ok(OpenDuesSnapshot {
            dues,
            histories,
            openings,
        })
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snapshot_rewinds_each_date_with_principal_history_without_mutating_the_basis() {
        let day = |day| NaiveDate::from_ymd_opt(2026, 9, day).expect("valid fixture date");
        let due = DuesLiability {
            id: "partially-paid".to_string(),
            unit_id: "unit-1".to_string(),
            period: "2026-09".to_string(),
            principal_amount: Decimal::new(1000, 0),
            delay_penalty: Decimal::new(3567, 2),
            total_amount: Decimal::new(63567, 2),
            due_date: day(1),
            status: DebtStatus::Overdue,
            paid_principal: Decimal::new(400, 0),
            paid_penalty: Decimal::ZERO,
            debtor_type: DebtorType::Tenant,
            expense_type: ExpenseType::OperationalDues,
            penalty_accrued_through: Some(day(30)),
            grace_days: 0,
            effective_due_date: None,
            liable_person_id: None,
        };
        let snapshot = OpenDuesSnapshot {
            dues: vec![due],
            histories: [(
                "partially-paid".to_string(),
                vec![(day(11), Decimal::new(400, 0))],
            )]
            .into_iter()
            .collect(),
            openings: Default::default(),
        };
        assert_eq!(
            snapshot.accrue(day(21))[0].delay_penalty,
            Decimal::new(2667, 2)
        );
        assert_eq!(
            snapshot.accrue(day(6))[0].delay_penalty,
            Decimal::new(833, 2)
        );
        assert_eq!(
            snapshot.accrue(day(30))[0].delay_penalty,
            Decimal::new(3567, 2)
        );
        assert_eq!(snapshot.dues[0].penalty_accrued_through, Some(day(30)));
    }
}
