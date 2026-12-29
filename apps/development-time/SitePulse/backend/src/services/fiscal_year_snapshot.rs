//! Builds the figures a year close freezes, from the same books the account report reads.

mod adjustments;
mod advances;

use std::collections::{BTreeMap, HashMap};

use chrono::NaiveDate;
use rust_decimal::Decimal;

use crate::{
    domain::fiscal_year::FiscalYear,
    models::{
        DebtStatus, FiscalYearAccountLine, FiscalYearDebtor, FiscalYearMonth,
        FiscalYearPersonBalance, FiscalYearProjectBalance, FiscalYearUnitBalance,
    },
    services::{
        accounting_service::{accrual_date, book_lines, BookLine},
        dues_ledger::{DEBTOR_OWNER, DEBTOR_TENANT},
        finance_common::label_of,
        resident_statement::due_debtors,
    },
    state::AppStateInner,
};
use sitepulse_domain::domain::double_entry as de;

/// Builds an isolated fiscal read model. With PostgreSQL, its ledger and
/// governance book are loaded under one tenant-bound repeatable-read snapshot;
/// the shared process cache is never overwritten by this read.
///
/// Cost: it clones the whole state and reloads the core, ledger and finance
/// tables. Build it once per request and pass the view on.
pub(crate) async fn fiscal_read_view(
    state: &crate::state::AppState,
    site_id: &str,
) -> crate::services::finance_common::FinanceResult<AppStateInner> {
    use crate::services::finance_common::FinanceError;
    let mut view = state.inner.read().await.clone();
    let pool = match state.db_pool() {
        Some(pool) => pool,
        None => return Ok(view),
    };
    let site = crate::db::require_id("site", site_id).map_err(FinanceError::Invalid)?;
    let mut client = pool
        .get()
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    let tx = client
        .build_transaction()
        .isolation_level(tokio_postgres::IsolationLevel::RepeatableRead)
        .read_only(true)
        .start()
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    crate::db::tx_bind_tenant(&tx, site)
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    let mut snapshot = crate::db::sync_snapshot::DbLoadedSnapshot::default();
    crate::db::sync_loaders_core::load_core_tables(&tx, &mut snapshot)
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    crate::db::sync_loaders_ledger::load_ledger_tables(&tx, &mut snapshot)
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    let finance = crate::db::finance_store::load_finance_book_in_transaction(&tx)
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    tx.commit()
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    view.sites = snapshot.sites;
    view.users = snapshot.users;
    view.units = snapshot.units;
    view.blocks = snapshot.blocks;
    view.dues = snapshot.dues;
    view.dues_source_period = snapshot.dues_source_period;
    view.joint_liability_owners = snapshot.joint_liability_owners;
    view.dues_periods = snapshot.dues_periods;
    view.dues_period_snapshots = snapshot.dues_period_snapshots;
    view.dues_period_reopen_requests = snapshot.dues_period_reopen_requests;
    view.fiscal_years = snapshot.fiscal_years;
    view.fiscal_year_snapshots = snapshot.fiscal_year_snapshots;
    view.fiscal_year_audit_reports = snapshot.fiscal_year_audit_reports;
    view.fiscal_year_assembly_decisions = snapshot.fiscal_year_assembly_decisions;
    view.management_terms = snapshot.management_terms;
    view.payment_entries = snapshot.payment_entries;
    view.payment_receipts = snapshot.payment_receipts;
    view.capital_projects = snapshot.capital_projects;
    view.capital_disbursements = snapshot.capital_disbursements;
    view.advance_balances.clear();
    for (unit, debtor, balance) in snapshot.advance_balances {
        view.adjust_advance(&unit, &debtor, balance);
    }
    view.finance = finance;
    view.openings = snapshot.openings;
    Ok(view)
}

/// The money part of a year snapshot.
pub(crate) struct YearFigures {
    pub total_income: Decimal,
    pub total_expense: Decimal,
    pub income: Vec<FiscalYearAccountLine>,
    pub expense: Vec<FiscalYearAccountLine>,
    pub units: Vec<FiscalYearUnitBalance>,
    pub unassigned_receivables: Decimal,
    pub opening_balances: Option<crate::models::OpeningBlock>,
    pub debtors: Vec<FiscalYearDebtor>,
    pub reserve_balance: Decimal,
    pub projects: Vec<FiscalYearProjectBalance>,
}

pub(crate) fn year_figures(
    inner: &AppStateInner,
    site_id: &str,
    start: NaiveDate,
    end: NaiveDate,
) -> YearFigures {
    let lines = book_lines(inner, site_id);
    let in_year = |line: &&BookLine| line.date >= start && line.date <= end;
    let income = account_lines(lines.iter().filter(in_year), is_income, true);
    let expense = account_lines(lines.iter().filter(in_year), is_expense, false);
    let units = unit_balances(inner, site_id, &lines, start, end);
    let receivables: Decimal = lines
        .iter()
        .filter(|line| line.account == de::DUES_RECEIVABLE && line.date <= end)
        .map(|line| line.debit - line.credit)
        .sum();
    let carried_by_units: Decimal = units.iter().map(|unit| unit.closing_balance).sum();
    // Offsets from an advance without a receipt are posted without a unit.
    let offsets: Decimal = advance_offsets(inner, site_id, end).values().copied().sum();
    YearFigures {
        total_income: income.iter().map(|line| line.amount).sum(),
        total_expense: expense.iter().map(|line| line.amount).sum(),
        debtors: debtors(inner, &units, end),
        unassigned_receivables: receivables - offsets - carried_by_units,
        opening_balances: first_year_opening(inner, site_id, start, end)
            .map(|opening| opening.block(end)),
        reserve_balance: lines
            .iter()
            .filter(|line| line.account == de::RESERVE_FUND && line.date <= end)
            .map(|line| line.credit - line.debit)
            .sum(),
        projects: inner
            .capital_projects
            .iter()
            .filter(|project| {
                crate::auth::same_id(&project.site_id, site_id)
                    && project.status != crate::models::CapitalProjectStatus::Cancelled
            })
            .map(|project| FiscalYearProjectBalance {
                project_id: project.id.clone(),
                name: project.title.clone(),
                collected: project.collected_amount,
                disbursed: project.disbursed_amount,
                remaining: project.remaining_fund_balance,
            })
            .collect(),
        income,
        expense,
        units,
    }
}

fn is_income(code: &str) -> bool {
    [
        de::OPERATING_DUES_REVENUE,
        de::CAPITAL_DUES_REVENUE,
        de::PENALTY_REVENUE,
    ]
    .contains(&code)
}

fn is_expense(code: &str) -> bool {
    code.starts_with('7') || code == de::PENALTY_WAIVED || code == de::WRITE_OFF_EXPENSE
}

fn account_lines<'a>(
    lines: impl Iterator<Item = &'a BookLine>,
    wanted: impl Fn(&str) -> bool,
    credit_side: bool,
) -> Vec<FiscalYearAccountLine> {
    let mut totals = BTreeMap::<&str, Decimal>::new();
    for line in lines.filter(|line| wanted(&line.account)) {
        let amount = if credit_side {
            line.credit - line.debit
        } else {
            line.debit - line.credit
        };
        *totals.entry(line.account.as_str()).or_default() += amount;
    }
    totals
        .into_iter()
        .filter(|(_, amount)| !amount.is_zero())
        .map(|(code, amount)| FiscalYearAccountLine {
            account_code: code.to_string(),
            account_name: de::account(code).map_or(code, |a| a.name).to_string(),
            amount,
        })
        .collect()
}

/// What each unit's debts show as paid beyond its receipts: offsets from an
/// advance carry no date or receipt of their own.
pub(crate) fn advance_offsets(
    inner: &AppStateInner,
    site_id: &str,
    end: NaiveDate,
) -> HashMap<String, Decimal> {
    let dues: HashMap<&str, _> = inner
        .dues
        .iter()
        .filter(|due| accrual_date(due) <= end)
        .filter(|due| {
            inner.units.iter().any(|unit| {
                crate::auth::same_id(&unit.id, &due.unit_id)
                    && crate::auth::same_id(&unit.site_id, site_id)
            })
        })
        .map(|due| {
            (
                due.id.as_str(),
                adjustments::as_of(inner, site_id, due, end),
            )
        })
        .collect();
    let mut offsets = HashMap::<String, Decimal>::new();
    for due in dues
        .values()
        .filter(|due| due.status != DebtStatus::Cancelled)
    {
        *offsets.entry(due.unit_id.clone()).or_default() += due.paid_principal + due.paid_penalty;
    }
    for receipt in inner
        .payment_receipts
        .iter()
        .filter(|receipt| crate::auth::same_id(&receipt.site_id, site_id))
    {
        let sign = if receipt.receipt_type == crate::models::LEDGER_KIND_REVERSAL {
            -Decimal::ONE
        } else {
            Decimal::ONE
        };
        for item in &receipt.allocation_breakdown {
            let Some(due) = item.due_id.as_deref().and_then(|id| dues.get(id)) else {
                continue;
            };
            *offsets.entry(due.unit_id.clone()).or_default() -=
                sign * (item.principal_paid + item.penalty_paid);
        }
    }
    offsets
}

/// The part of a debt's stored late fee the books date after `end`.
fn late_fees_after(
    inner: &AppStateInner,
    site_id: &str,
    due: &crate::models::DuesLiability,
    end: NaiveDate,
) -> Decimal {
    let mut booked = Decimal::ZERO;
    let mut after = Decimal::ZERO;
    let mut first_booked: Option<NaiveDate> = None;
    for accrual in inner
        .finance
        .late_fee_accruals
        .iter()
        .filter(|a| a.due_id == due.id)
    {
        let day = accrual.booked_on.unwrap_or(accrual.accrual_date);
        first_booked = Some(first_booked.map_or(day, |first| first.min(day)));
        if accrual.daily_amount > Decimal::ZERO {
            booked += accrual.daily_amount;
            if day > end {
                after += accrual.daily_amount;
            }
        }
    }
    // What the daily rows do not explain stays on the first accrual row's
    // booking date (or the accrued-through date when no daily rows exist yet).
    let rest = (due.delay_penalty - booked).max(Decimal::ZERO);
    let rest_date =
        crate::services::accounting_service::penalty_rest_date(due, first_booked, || {
            crate::services::finance_common::site_today(inner, site_id)
        });
    if rest_date > end {
        after += rest;
    }
    after.min(due.delay_penalty)
}

/// What receipts issued after `end` put on each debt.
fn paid_after<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    end: NaiveDate,
) -> HashMap<&'a str, Decimal> {
    let mut paid = HashMap::<&str, Decimal>::new();
    for receipt in inner.payment_receipts.iter().filter(|r| {
        crate::auth::same_id(&r.site_id, site_id)
            && crate::services::finance_common::local_date(inner, site_id, r.issued_at) > end
    }) {
        let sign = if receipt.receipt_type == crate::models::LEDGER_KIND_REVERSAL {
            -Decimal::ONE
        } else {
            Decimal::ONE
        };
        for item in &receipt.allocation_breakdown {
            if let Some(id) = item.due_id.as_deref() {
                *paid.entry(id).or_default() += sign * (item.principal_paid + item.penalty_paid);
            }
        }
    }
    paid
}

/// The confirmed opening balances, when they are dated within the year.
fn first_year_opening<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    start: NaiveDate,
    end: NaiveDate,
) -> Option<&'a crate::models::SiteOpening> {
    crate::services::opening_balance_service::confirmed_opening(inner, site_id)
        .filter(|opening| (start..=end).contains(&opening.opening_date))
}

fn unit_balances(
    inner: &AppStateInner,
    site_id: &str,
    lines: &[BookLine],
    start: NaiveDate,
    end: NaiveDate,
) -> Vec<FiscalYearUnitBalance> {
    let mut rows = BTreeMap::<String, FiscalYearUnitBalance>::new();
    for unit in inner
        .units
        .iter()
        .filter(|unit| crate::auth::same_id(&unit.site_id, site_id))
    {
        rows.insert(
            unit.id.clone(),
            FiscalYearUnitBalance {
                unit_id: unit.id.clone(),
                unit_label: label_of(inner, &unit.id),
                opening_balance: Decimal::ZERO,
                accrued: Decimal::ZERO,
                late_fees: Decimal::ZERO,
                adjustments: Decimal::ZERO,
                paid: Decimal::ZERO,
                closing_balance: Decimal::ZERO,
                opening_credit: Decimal::ZERO,
                carried_forward_debts: Vec::new(),
            },
        );
    }
    for line in lines.iter().filter(|line| line.date <= end) {
        let Some(row) = line.unit_id.as_ref().and_then(|id| rows.get_mut(id)) else {
            continue;
        };
        let net = line.debit - line.credit;
        // OB-15: opening debt is dated on the first day but is part of the opening balance.
        if line.date < start || line.source == "OPENING" {
            row.opening_balance += net;
            continue;
        }
        match line.source {
            "ACCRUAL" => row.accrued += net,
            "PENALTY" => row.late_fees += net,
            "RECEIPT" | "REVERSAL" => row.paid -= net,
            _ => row.adjustments += net,
        }
    }
    if let Some(opening) = first_year_opening(inner, site_id, start, end) {
        for (unit_id, credit) in opening.unit_credits_at_opening() {
            if let Some(row) = rows.get_mut(unit_id) {
                row.opening_credit = credit;
            }
        }
    }
    for (unit_id, offset) in advance_offsets(inner, site_id, end) {
        if let Some(row) = rows.get_mut(&unit_id) {
            row.paid += offset;
        }
    }
    let paid_later = paid_after(inner, site_id, end);
    for due in inner
        .dues
        .iter()
        .map(|d| adjustments::as_of(inner, site_id, d, end))
        .filter(|d| d.status != DebtStatus::Cancelled)
    {
        if accrual_date(&due) < start {
            // As of year end, like the closing balance: late fees and payments
            // booked afterwards are left out (#1814).
            let owed = due.principal_amount + due.delay_penalty
                - late_fees_after(inner, site_id, &due, end);
            let paid = due.paid_principal + due.paid_penalty
                - paid_later.get(due.id.as_str()).copied().unwrap_or_default();
            let remaining = (owed - paid).max(Decimal::ZERO);
            if remaining > Decimal::ZERO {
                if let Some(row) = rows.get_mut(&due.unit_id) {
                    row.carried_forward_debts
                        .push(crate::models::CarriedForwardDebt {
                            due_id: due.id.clone(),
                            period_key: due.period.clone(),
                            due_date: due.due_date,
                            original_amount: owed,
                            remaining_amount: remaining,
                        });
                }
            }
        }
    }
    let mut rows: Vec<_> = rows.into_values().collect();
    for row in &mut rows {
        row.closing_balance =
            row.opening_balance + row.accrued + row.late_fees + row.adjustments - row.paid;
    }
    rows.sort_by(|a, b| {
        sitepulse_domain::domain::flat_key(&a.unit_label)
            .cmp(&sitepulse_domain::domain::flat_key(&b.unit_label))
    });
    rows
}

fn unit_holder_person_id(inner: &AppStateInner, unit_id: &str, role: &str) -> Option<i64> {
    let unit = inner
        .units
        .iter()
        .find(|u| crate::auth::same_id(&u.id, unit_id))?;
    let uid = if role == DEBTOR_TENANT {
        unit.tenant_user_id.as_deref()
    } else {
        unit.owner_user_id.as_deref()
    }?;
    inner
        .users
        .iter()
        .find(|u| u.id == uid)
        .and_then(|u| u.person_id)
        .or_else(|| {
            uid.strip_prefix("person-")
                .and_then(|p| p.parse::<i64>().ok())
        })
}

/// Each liable person's own share of the year, from the debts that are theirs
/// and any unapplied advance held on their account at `end`.
/// A debt naming no person is left out rather than handed to a successor.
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

    let mut dues: Vec<_> = inner
        .dues
        .iter()
        .filter(|due| accrual_date(due) <= end)
        .map(|due| adjustments::as_of(inner, site_id, due, end))
        .collect();
    // Money a cancellation returned is in the pool before offsets draw on it.
    dues.sort_by_key(|due| due.status != DebtStatus::Cancelled);
    for due in &dues {
        let due: &crate::models::DuesLiability = due;
        let Some((&unit_key, label)) = units.get_key_value(due.unit_id.as_str()) else {
            continue;
        };
        let adjusted = adjustments::of_due(inner, site_id, due, start, end);
        // A cancelled debt shows what it charged and what took it back.
        let cancelled = due.status == DebtStatus::Cancelled;
        // A debt cancelled by `end` moves its payment to the advance balance, so
        // it is not counted as paid here; `advance_offsets` treats the staff
        // unit row the same way. `as_of` leaves a later cancellation live.
        let paid_total = if cancelled {
            Decimal::ZERO
        } else {
            due.paid_principal + due.paid_penalty
        };
        let paid_end = if cancelled {
            Decimal::ZERO
        } else {
            paid_total
                - paid_after_end
                    .get(due.id.as_str())
                    .copied()
                    .unwrap_or_default()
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
        let paid_by = |later: &HashMap<&str, Decimal>| {
            paid_total - later.get(due.id.as_str()).copied().unwrap_or_default()
        };
        let fee_by = |date| gross.delay_penalty - late_fees_after(inner, site_id, &gross, date);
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
            if carried {
                row.opening_balance +=
                    gross.principal_amount + fee_before - adjusted.before_year - paid_before;
            } else {
                row.charges += gross.principal_amount;
            }
            row.late_fees += fee_end - fee_before;
            row.adjustments -= adjusted.in_year;
            row.paid += paid_end - paid_before;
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

fn debtors(
    inner: &AppStateInner,
    units: &[FiscalYearUnitBalance],
    end: NaiveDate,
) -> Vec<FiscalYearDebtor> {
    let site_of = |unit_id: &str| {
        inner
            .units
            .iter()
            .find(|unit| unit.id == unit_id)
            .map_or("", |unit| unit.site_id.as_str())
    };
    let mut debtors: Vec<_> = units
        .iter()
        .filter(|unit| unit.closing_balance > Decimal::ZERO)
        .map(|unit| {
            // Use `accrual_date` for year inclusion so a December due with a
            // January `due_date` still supplies its `oldest_due_date`, while
            // keeping `due_date` for aging (`days_overdue`).
            let oldest = inner
                .dues
                .iter()
                .filter(|due| {
                    due.unit_id == unit.unit_id
                        && accrual_date(due) <= end
                        && adjustments::as_of(inner, site_of(&unit.unit_id), due, end)
                            .status
                            .is_collectable()
                })
                .map(|due| due.due_date)
                .min();
            FiscalYearDebtor {
                unit_id: unit.unit_id.clone(),
                unit_label: unit.unit_label.clone(),
                balance: unit.closing_balance,
                oldest_due_date: oldest,
                days_overdue: oldest.map_or(0, |date| (end - date).num_days().max(0)),
            }
        })
        .collect();
    debtors.sort_by(|a, b| {
        b.balance
            .cmp(&a.balance)
            .then_with(|| a.unit_label.cmp(&b.unit_label))
    });
    debtors
}

/// The first month the site was billed here; earlier months of a year are not
/// part of its books. A draft period was never activated, so it does not count.
pub(crate) fn first_billing_month(
    inner: &AppStateInner,
    site_id: &str,
) -> Option<crate::domain::billing_period::BillingPeriod> {
    inner
        .dues_periods
        .iter()
        .filter(|period| {
            crate::auth::same_id(&period.site_id, site_id)
                && period.status != crate::models::DuesPeriodStatus::Draft
        })
        .filter_map(|period| {
            crate::domain::billing_period::BillingPeriod::parse(&period.period_name).ok()
        })
        .min()
}

/// The year's months with the closing record of each (FY-6).
pub(crate) fn year_months(
    inner: &AppStateInner,
    site_id: &str,
    start: NaiveDate,
    end: NaiveDate,
) -> Vec<FiscalYearMonth> {
    let go_live = first_billing_month(inner, site_id);
    FiscalYear::months_between(start, end)
        .into_iter()
        .map(|month| {
            let period = inner.dues_periods.iter().find(|period| {
                crate::auth::same_id(&period.site_id, site_id)
                    && crate::domain::billing_period::BillingPeriod::parse(&period.period_name)
                        .is_ok_and(|key| key == month)
            });
            let snapshot = period.and_then(|period| {
                inner
                    .dues_period_snapshots
                    .iter()
                    .filter(|snapshot| {
                        crate::auth::same_id(&snapshot.site_id, site_id)
                            && crate::auth::same_id(&snapshot.period_id, &period.id)
                    })
                    .max_by_key(|snapshot| snapshot.snapshot_version)
            });
            FiscalYearMonth {
                period_key: month.key(),
                period_id: period.map(|period| period.id.clone()),
                status: period.map(|period| period.status),
                review_status: period.map(|period| period.review_status),
                snapshot_version: snapshot.map(|snapshot| snapshot.snapshot_version),
                closed_by: snapshot.map(|snapshot| snapshot.closed_by.clone()),
                closed_at: snapshot.map(|snapshot| snapshot.closed_at),
                before_start: go_live.is_some_and(|first| month < first),
            }
        })
        .collect()
}
