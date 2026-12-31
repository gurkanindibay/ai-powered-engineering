//! Joint-liability (KMK 22) helpers for the resident account statement.

use chrono::NaiveDate;
use rust_decimal::Decimal;
use std::collections::HashSet;

use crate::models::{
    DebtStatus, IndependentUnit, StatementJointPaidItem, StatementOpenItem, LEDGER_KIND_COLLECTION,
};
use crate::services::dues_ledger::{self, DEBTOR_TENANT};
use crate::services::finance_common::{period_status_of, site_today_at};
use crate::services::resident_statement_timeline::money;
use crate::services::DuesCalculationService;
use crate::state::AppStateInner;

/// A person's exposure to the unit's tenant charges as a joint owner. It is
/// resolved per person, never suppressed by the viewer's primary role: a
/// former owner who now rents the same unit owes in both roles and must see
/// each obligation in its own section. Scoping the response to the caller's
/// sections is the final retain in `resident_statement`.
pub(super) fn joint_items_for_owner(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    calc: &DuesCalculationService,
    today: NaiveDate,
    limitation_days: i64,
    owner_pid: i64,
    opening_ids: &HashSet<&str>,
) -> Vec<StatementOpenItem> {
    let mut joint_items: Vec<StatementOpenItem> = inner
        .dues
        .iter()
        .filter(|due| {
            crate::auth::same_id(&due.unit_id, &unit.id)
                && due.status.is_collectable()
                && due.debtor_type.as_str() == DEBTOR_TENANT
                && inner
                    .joint_liability_owners
                    .get(&due.id)
                    .is_some_and(|owners| owners.iter().any(|owner| owner.person_id == owner_pid))
        })
        .map(|stored| {
            let due = calc.calculate_delay_penalty(stored.clone(), today);
            let principal = dues_ledger::outstanding_principal(&due);
            let penalty = dues_ledger::outstanding_penalty(&due);
            let effective_due_date = due.fee_due_date();
            let days_overdue = (today - effective_due_date).num_days().max(0);
            StatementOpenItem {
                opening_balance: opening_ids.contains(due.id.as_str()),
                due_id: due.id.clone(),
                period: due.period.clone(),
                period_status: period_status_of(inner, &unit.site_id, &due.period),
                expense_type: due.expense_type.as_str().to_string(),
                due_date: due.due_date,
                effective_due_date,
                charge_created_late: effective_due_date != due.due_date,
                days_overdue,
                principal_amount: due.principal_amount,
                principal_outstanding: principal,
                penalty_outstanding: penalty,
                total_outstanding: principal + penalty,
                paid_total: money(due.paid_principal + due.paid_penalty),
                charged_penalty: money(due.delay_penalty),
                operating_budget_id: inner.dues_budget_basis.get(&due.id).cloned(),
                limitation_warning: days_overdue > limitation_days,
                is_jointly_liable: true,
            }
        })
        .filter(|item| item.total_outstanding > Decimal::ZERO)
        .collect();
    joint_items.sort_by_key(|item| item.due_date);
    joint_items
}

const PAID_BY_UNKNOWN: &str = "UNKNOWN";

/// Settled tenant charges that `owner_pid` was jointly liable for, without
/// exposing the tenant's payment receipt PII.
pub(super) fn joint_paid_items_for_owner(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    owner_pid: i64,
) -> Vec<StatementJointPaidItem> {
    let mut settled_dues: Vec<_> = inner
        .dues
        .iter()
        .filter(|due| {
            crate::auth::same_id(&due.unit_id, &unit.id)
                && due.status != DebtStatus::Cancelled
                && due.debtor_type.as_str() == DEBTOR_TENANT
                && inner
                    .joint_liability_owners
                    .get(&due.id)
                    .is_some_and(|owners| owners.iter().any(|owner| owner.person_id == owner_pid))
        })
        .filter(|due| {
            let amount_paid = due.paid_principal + due.paid_penalty;
            let outstanding = dues_ledger::outstanding(due);
            amount_paid > Decimal::ZERO && outstanding <= Decimal::ZERO
        })
        .collect();
    settled_dues.sort_by_key(|due| due.due_date);

    let mut paid_items = Vec::new();
    for due in settled_dues {
        let amount_paid = due.paid_principal + due.paid_penalty;
        let mut matching_receipts: Vec<_> = inner
            .payment_receipts
            .iter()
            .filter(|r| {
                crate::auth::same_id(&r.unit_id, &unit.id)
                    && r.receipt_type == LEDGER_KIND_COLLECTION
                    && !inner
                        .payment_receipts
                        .iter()
                        .any(|x| x.reverses_receipt_id == Some(r.id))
                    && r.allocation_breakdown.iter().any(|line| {
                        line.due_id
                            .as_deref()
                            .is_some_and(|id| crate::auth::same_id(id, &due.id))
                    })
            })
            .collect();
        matching_receipts.sort_by_key(|r| r.issued_at);

        let mut attributed_total = Decimal::ZERO;
        for receipt in matching_receipts {
            let allocated: Decimal = receipt
                .allocation_breakdown
                .iter()
                .filter(|line| {
                    line.due_id
                        .as_deref()
                        .is_some_and(|id| crate::auth::same_id(id, &due.id))
                })
                .map(|line| line.principal_paid + line.penalty_paid)
                .filter(|&amt| amt > Decimal::ZERO)
                .sum();
            if allocated <= Decimal::ZERO {
                continue;
            }
            attributed_total += allocated;
            paid_items.push(StatementJointPaidItem {
                due_id: due.id.clone(),
                period: due.period.clone(),
                expense_type: due.expense_type.as_str().to_string(),
                amount_paid: allocated,
                paid_by_role: receipt.payer_role.as_str().to_string(),
                paid_at: Some(site_today_at(inner, &unit.site_id, receipt.issued_at)),
            });
        }

        if attributed_total < amount_paid {
            paid_items.push(StatementJointPaidItem {
                due_id: due.id.clone(),
                period: due.period.clone(),
                expense_type: due.expense_type.as_str().to_string(),
                amount_paid: amount_paid - attributed_total,
                paid_by_role: PAID_BY_UNKNOWN.to_string(),
                paid_at: None,
            });
        }
    }
    paid_items
}
