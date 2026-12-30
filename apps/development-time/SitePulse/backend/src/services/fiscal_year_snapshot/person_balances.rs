//! Person-level year lines, including opening debts and their booked late fees.

use super::*;
use crate::models::FiscalYearPersonBalance;
use crate::services::resident_statement::due_debtors;

pub(crate) fn person_balances(
    inner: &AppStateInner,
    site_id: &str,
    start: NaiveDate,
    end: NaiveDate,
) -> Vec<FiscalYearPersonBalance> {
    let before = start.pred_opt().unwrap_or(start);
    let paid_after_start = paid_after(inner, site_id, before);
    let paid_after_end = paid_after(inner, site_id, end);
    let units: HashMap<&str, String> = inner
        .units
        .iter()
        .filter(|unit| crate::auth::same_id(&unit.site_id, site_id))
        .map(|unit| (unit.id.as_str(), label_of(inner, &unit.id)))
        .collect();
    let mut rows = BTreeMap::<(&str, i64, &str), FiscalYearPersonBalance>::new();
    let mut advances = BTreeMap::<(&str, i64, &str), Decimal>::new();
    // The books post the original opening debt, including its entered fee,
    // to opening balance. Only subsequent fees belong to the year's fees.
    let opening_in_year =
        crate::services::opening_balance_service::confirmed_opening(inner, site_id)
            .filter(|opening| (start..=end).contains(&opening.opening_date))
            .map(|opening| {
                opening
                    .lines
                    .iter()
                    .filter_map(|line| {
                        Some((line.due_id.as_deref()?, (line.principal, line.late_fee)))
                    })
                    .collect::<HashMap<_, _>>()
            })
            .unwrap_or_default();

    if let Some(opening) =
        crate::services::opening_balance_service::confirmed_opening(inner, site_id)
            .filter(|o| o.opening_date <= end)
    {
        for ((unit_id, debtor), amount) in opening.credits_until(end) {
            let Some((&unit_key, _)) = units.get_key_value(unit_id) else {
                continue;
            };
            if amount.is_zero() {
                continue;
            }
            let role = debtor.as_str();
            if let Some(pid) = opening
                .credit_holder(unit_key, debtor)
                .or_else(|| unit_holder_person_id(inner, unit_key, role))
            {
                *advances.entry((unit_key, pid, role)).or_default() += amount;
            }
        }
    }

    let mut receipt_alloc_by_end = HashMap::<&str, Decimal>::new();
    for r in inner.payment_receipts.iter().filter(|r| {
        crate::auth::same_id(&r.site_id, site_id)
            && crate::services::finance_common::local_date(inner, site_id, r.issued_at) <= end
    }) {
        let sign = if r.receipt_type == crate::models::LEDGER_KIND_REVERSAL {
            -Decimal::ONE
        } else {
            Decimal::ONE
        };
        for item in &r.allocation_breakdown {
            if let Some(due_id) = item.due_id.as_deref() {
                *receipt_alloc_by_end.entry(due_id).or_default() +=
                    sign * (item.principal_paid + item.penalty_paid);
            }
        }
        let Some((&unit_key, _)) = units.get_key_value(r.unit_id.as_str()) else {
            continue;
        };
        if r.payment_channel == crate::models::PaymentChannel::InterLedger {
            let role = r.payer_role.as_str();
            if let Some(pid) = r
                .payer_person_id
                .or_else(|| unit_holder_person_id(inner, unit_key, role))
            {
                *advances.entry((unit_key, pid, role)).or_default() -=
                    sign * (r.allocated_principal + r.allocated_penalty);
            }
        } else if !r.allocated_advance.is_zero() {
            let role = r
                .advance_debtor_type
                .as_deref()
                .unwrap_or_else(|| r.payer_role.as_str());
            let pid = if role == r.payer_role.as_str() {
                r.payer_person_id
                    .or(r.on_behalf_of_person_id)
                    .or_else(|| unit_holder_person_id(inner, unit_key, role))
            } else {
                r.on_behalf_of_person_id
                    .or_else(|| unit_holder_person_id(inner, unit_key, role))
            };
            if let Some(pid) = pid {
                let role_key = if role == DEBTOR_TENANT {
                    DEBTOR_TENANT
                } else {
                    DEBTOR_OWNER
                };
                *advances.entry((unit_key, pid, role_key)).or_default() +=
                    sign * r.allocated_advance;
            }
        }
    }

    advances::apply_exit_payouts(
        &mut advances,
        inner,
        site_id,
        &units,
        end,
        unit_holder_person_id,
    );

    for due in adjustments::accrued_by(inner, site_id, end)
        .iter()
        .map(|due| &**due)
    {
        let Some((&unit_key, label)) = units.get_key_value(due.unit_id.as_str()) else {
            continue;
        };
        let adjusted = adjustments::of_due(inner, site_id, due, start, end);
        // A cancelled debt shows what it charged and what took it back.
        let cancelled = due.status == DebtStatus::Cancelled;
        // A debt cancelled by `end` moves its payment to the advance balance, so
        // it is not counted as paid here; `advance_offsets` treats the staff
        // unit row the same way. `as_of` leaves a later cancellation live.
        let paid_total = match cancelled {
            true => Decimal::ZERO,
            false => due.paid_principal + due.paid_penalty,
        };
        let paid_by = |later: &HashMap<&str, Decimal>| {
            paid_total - later.get(due.id.as_str()).copied().unwrap_or_default()
        };
        let paid_end = if cancelled {
            Decimal::ZERO
        } else {
            paid_by(&paid_after_end)
        };
        // Paid without a receipt is taken from the advance pool; what receipts
        // put on a cancelled debt returns to it.
        let alloc_by_end = receipt_alloc_by_end
            .get(due.id.as_str())
            .copied()
            .unwrap_or_default();
        advances::charge_unexplained_offset(
            &mut advances,
            inner,
            unit_key,
            due,
            paid_end - alloc_by_end,
            unit_holder_person_id,
        );
        if cancelled && adjusted.principal + adjusted.fee == Decimal::ZERO {
            continue;
        }
        // The debt as it accrued, before adjustments lowered it.
        let mut gross = due.clone();
        if cancelled {
            gross.principal_amount = adjusted.principal;
            gross.delay_penalty = adjusted.fee;
        } else {
            gross.principal_amount += adjusted.principal;
            gross.delay_penalty += adjusted.fee;
        }
        // The books also include the evaluation for today before the daily
        // accrual job runs. Include that same segment in the person's line.
        let today = crate::services::finance_common::site_today(inner, site_id);
        let was_cancelled = inner
            .dues
            .iter()
            .any(|stored| stored.id == due.id && stored.status == DebtStatus::Cancelled);
        let live_fee = if was_cancelled {
            Decimal::ZERO
        } else {
            crate::services::DuesCalculationService::new()
                .calculate_delay_penalty(due.clone(), today)
                .delay_penalty
                - due.delay_penalty
        };
        let fee_by = |date| {
            gross.delay_penalty - late_fees_after(inner, site_id, &gross, date)
                + if today.max(due.due_date) <= date {
                    live_fee.max(Decimal::ZERO)
                } else {
                    Decimal::ZERO
                }
        };
        let carried = accrual_date(due) < start;
        let (fee_before, paid_before) = if carried {
            (fee_by(before), paid_by(&paid_after_start))
        } else {
            (Decimal::ZERO, Decimal::ZERO)
        };
        let fee_end = fee_by(end);
        for person_id in due_debtors(inner, &due.id) {
            let role = due.debtor_type.as_str();
            let row = rows.entry((unit_key, person_id, role)).or_insert_with(|| {
                FiscalYearPersonBalance {
                    unit_id: due.unit_id.clone(),
                    unit_label: label.clone(),
                    person_id,
                    debtor_type: role.to_string(),
                    opening_balance: Decimal::ZERO,
                    charges: Decimal::ZERO,
                    late_fees: Decimal::ZERO,
                    adjustments: Decimal::ZERO,
                    paid: Decimal::ZERO,
                    closing_balance: Decimal::ZERO,
                    advance_balance: Decimal::ZERO,
                }
            });
            if let Some((principal, fee)) = opening_in_year.get(due.id.as_str()) {
                row.opening_balance += principal + fee;
                row.late_fees += fee_end - fee;
                row.paid += paid_end;
            } else if carried {
                row.opening_balance +=
                    gross.principal_amount + fee_before - adjusted.before_year - paid_before;
                row.late_fees += fee_end - fee_before;
                row.paid += paid_end - paid_before;
            } else {
                row.charges += gross.principal_amount;
                row.late_fees += fee_end - fee_before;
                row.paid += paid_end - paid_before;
            }
            row.adjustments -= adjusted.in_year;
        }
    }

    for ((unit_key, person_id, role), balance) in advances {
        let balance = balance.max(Decimal::ZERO);
        if balance.is_zero() {
            continue;
        }
        let Some(label) = units.get(unit_key) else {
            continue;
        };
        let row =
            rows.entry((unit_key, person_id, role))
                .or_insert_with(|| FiscalYearPersonBalance {
                    unit_id: unit_key.to_string(),
                    unit_label: label.clone(),
                    person_id,
                    debtor_type: role.to_string(),
                    opening_balance: Decimal::ZERO,
                    charges: Decimal::ZERO,
                    late_fees: Decimal::ZERO,
                    adjustments: Decimal::ZERO,
                    paid: Decimal::ZERO,
                    closing_balance: Decimal::ZERO,
                    advance_balance: Decimal::ZERO,
                });
        row.advance_balance = balance;
    }

    rows.into_values()
        .map(|mut row| {
            row.closing_balance =
                row.opening_balance + row.charges + row.late_fees + row.adjustments - row.paid;
            row
        })
        .filter(|row| {
            [
                row.opening_balance,
                row.charges,
                row.late_fees,
                row.adjustments,
                row.paid,
                row.advance_balance,
            ]
            .iter()
            .any(|amount| !amount.is_zero())
        })
        .collect()
}
