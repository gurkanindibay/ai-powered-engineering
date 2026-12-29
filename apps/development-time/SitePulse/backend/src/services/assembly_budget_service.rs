//! The budget an assembly record adopts (TM-5, TM-11).
//!
//! The adopted budget applies from the month the decision names. Dues already
//! accrued under another basis from that month on, and earlier months only when
//! the decision orders it, are adjusted: an extra charge posted in the open month
//! or a credit note dated today. Closed snapshots are never rewritten.

use std::collections::BTreeMap;

use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use sitepulse_domain::domain::round_money;

use crate::domain::billing_period::BillingPeriod;
use crate::models::{
    AccrualCorrection, AdjustmentCharge, AdjustmentCredit, AdoptedBudget, AdoptionPlan,
    AssemblyBudgetAdoption, DebtStatus, DuesLiability, DuesPeriodStatus, ExpenseType,
    HouseTypeTariff, OperatingBudget, BUDGET_APPROVED, BUDGET_DRAFT, BUDGET_FINAL, BUDGET_INTERIM,
    BUDGET_SUPERSEDED, CORRECTION_CREDIT_NOTE, REQUEST_APPROVED,
};
use crate::services::correction_service::{apply_plan, credit_note_plan};
use crate::services::finance_common::{conflict, invalid, not_found, FinanceResult};
use crate::services::operating_budget_service::budget_in_force;
use crate::services::supplementary_charge_service::billed_period;
use crate::state::AppStateInner;

/// What the plan is decided against.
pub struct AdoptionContext<'a> {
    pub site_id: &'a str,
    /// Last day of the fiscal year the assembly decides on.
    pub year_end: NaiveDate,
    pub decision_number: i32,
    pub decided_on: NaiveDate,
    pub today: NaiveDate,
    pub now: DateTime<Utc>,
    pub actor: &'a str,
    pub house_types: &'a [HouseTypeTariff],
}

/// Unit, billed month, debtor type and liable person of one adjustment charge.
type ChargeKey = (String, String, &'static str, Option<i64>);

fn round2(value: Decimal) -> Decimal {
    round_money(value)
}

fn month_start(date: NaiveDate) -> NaiveDate {
    BillingPeriod::of_date(date).first_day()
}

/// The budget to adopt and the month it applies from, checked against the site's budgets.
fn adopted_budget<'a>(
    inner: &'a AppStateInner,
    context: &AdoptionContext<'_>,
    input: &AssemblyBudgetAdoption,
) -> FinanceResult<(&'a OperatingBudget, BillingPeriod)> {
    let budget = inner
        .operating_budgets
        .iter()
        .find(|b| crate::auth::same_id(&b.site_id, context.site_id) && b.id == input.budget_id)
        .ok_or_else(|| not_found("Operating budget was not found"))?;
    if budget.status != BUDGET_DRAFT && budget.status != BUDGET_INTERIM {
        return Err(conflict(
            "Only a draft or provisional budget can be adopted with the assembly decision",
        ));
    }
    if budget.period_end <= context.year_end {
        return Err(invalid(
            "The adopted budget must cover the period after the fiscal year being decided",
        ));
    }
    if inner.operating_budgets.iter().any(|other| {
        other.id != budget.id
            && crate::auth::same_id(&other.site_id, context.site_id)
            && other.fiscal_year == budget.fiscal_year
            && (other.status == BUDGET_APPROVED || other.status == BUDGET_FINAL)
    }) {
        return Err(conflict(
            "An approved budget already exists for that year; the assembly record cannot replace it",
        ));
    }
    let month = BillingPeriod::parse(input.effective_month.trim())
        .map_err(|_| invalid("effective_month must be a month written as YYYY-MM"))?;
    if month.first_day() < month_start(budget.period_start) || month.first_day() > budget.period_end
    {
        return Err(invalid(
            "The effective month must fall inside the adopted budget's period",
        ));
    }
    Ok((budget, month))
}

/// The full monthly amount a liability was accrued from: its recorded budget,
/// else the budget then in force, else the legacy tariff.
fn accrued_monthly_amount(
    inner: &AppStateInner,
    context: &AdoptionContext<'_>,
    due: &DuesLiability,
    month: BillingPeriod,
) -> Option<Decimal> {
    let recorded = inner
        .dues_budget_basis
        .get(&due.id)
        .and_then(|id| inner.operating_budgets.iter().find(|b| &b.id == id));
    if let Some(budget) =
        recorded.or_else(|| budget_in_force(inner, context.site_id, month.first_day()))
    {
        return budget.share_of(&due.unit_id).map(|s| s.monthly_amount);
    }
    let unit = inner
        .units
        .iter()
        .find(|u| crate::auth::same_id(&u.id, &due.unit_id))?;
    crate::scheduler::tariff_for_with_house_types(unit, context.house_types)
}

/// The liabilities the decision corrects, with their billed month.
fn adjustable_dues<'a>(
    inner: &'a AppStateInner,
    context: &AdoptionContext<'_>,
    budget: &OperatingBudget,
    effective: BillingPeriod,
    correct_earlier: bool,
) -> Vec<(&'a DuesLiability, BillingPeriod)> {
    let first = month_start(budget.period_start);
    inner
        .dues
        .iter()
        .filter(|due| {
            due.expense_type == ExpenseType::OperationalDues
                && due.status != DebtStatus::Cancelled
                && inner
                    .dues_budget_basis
                    .get(&due.id)
                    .is_none_or(|basis| basis != &budget.id)
                && inner.units.iter().any(|u| {
                    crate::auth::same_id(&u.id, &due.unit_id)
                        && crate::auth::same_id(&u.site_id, context.site_id)
                })
        })
        .filter_map(|due| Some((due, billed_period(inner, due)?)))
        .filter(|(_, month)| {
            month.first_day() >= first
                && month.first_day() <= budget.period_end
                && (correct_earlier || *month >= effective)
        })
        .collect()
}

fn open_posting_month(
    inner: &AppStateInner,
    context: &AdoptionContext<'_>,
) -> FinanceResult<BillingPeriod> {
    let current = BillingPeriod::of_date(context.today);
    let closed = inner.dues_periods.iter().any(|row| {
        crate::auth::same_id(&row.site_id, context.site_id)
            && BillingPeriod::parse(&row.period_name).ok() == Some(current)
            && matches!(
                row.status,
                DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
            )
    });
    if closed {
        return Err(conflict(format!(
            "RC-3: Billing period {} is closed; open a period before posting the budget adjustments",
            current.key()
        )));
    }
    Ok(current)
}

fn credit_for(
    context: &AdoptionContext<'_>,
    due: &DuesLiability,
    amount: Decimal,
) -> AdjustmentCredit {
    let plan = credit_note_plan(due, amount);
    let correction = AccrualCorrection {
        id: 0,
        site_id: context.site_id.to_string(),
        unit_id: due.unit_id.clone(),
        due_id: due.id.clone(),
        period: due.period.clone(),
        debtor_type: due.debtor_type.as_str().to_string(),
        kind: CORRECTION_CREDIT_NOTE.to_string(),
        amount,
        new_due_date: None,
        new_debtor_type: None,
        reason: format!(
            "Assembly decision #{} adopted a new budget (TM-11)",
            context.decision_number
        ),
        requested_by: context.actor.to_string(),
        requested_at: context.now,
        status: REQUEST_APPROVED.to_string(),
        // The assembly, not a second user, authorises this credit.
        decided_by: Some(format!("assembly-decision-{}", context.decision_number)),
        decided_at: Some(context.now),
        decision_note: None,
        principal_before: Some(due.principal_amount),
        penalty_before: Some(due.delay_penalty),
        paid_before: Some(due.paid_principal + due.paid_penalty),
        penalty_reversed: Some(plan.penalty_reversed),
        advance_credited: Some(plan.advance_credit),
        replacement_due_id: None,
        replacement_shares: Vec::new(),
        replacement_due_ids: Vec::new(),
        self_approved: false,
        occupancy_origin: false,
    };
    AdjustmentCredit {
        correction,
        plan,
        before: due.clone(),
    }
}

fn charge_for(
    inner: &AppStateInner,
    context: &AdoptionContext<'_>,
    due: &DuesLiability,
    month: BillingPeriod,
    posting: BillingPeriod,
    amount: Decimal,
) -> AdjustmentCharge {
    let mut next = due.clone();
    next.id.clear();
    next.period = posting.label();
    next.principal_amount = amount;
    next.total_amount = amount;
    next.delay_penalty = Decimal::ZERO;
    next.paid_principal = Decimal::ZERO;
    next.paid_penalty = Decimal::ZERO;
    next.status = DebtStatus::Pending;
    next.due_date = context.today;
    next.effective_due_date = Some(context.today);
    next.penalty_accrued_through = None;
    AdjustmentCharge {
        due: next,
        source_period_key: inner
            .dues_source_period
            .get(&due.id)
            .cloned()
            .unwrap_or_else(|| month.key()),
        adjusts_due_id: due.id.clone(),
    }
}

/// The open-month liability a new adjustment charge would collide with.
fn existing_charge<'a>(
    inner: &'a AppStateInner,
    charge: &AdjustmentCharge,
    posting: BillingPeriod,
) -> Option<&'a DuesLiability> {
    inner.dues.iter().find(|due| {
        due.status != DebtStatus::Cancelled
            && due.expense_type == ExpenseType::OperationalDues
            && due.unit_id == charge.due.unit_id
            && due.debtor_type == charge.due.debtor_type
            && due.liable_person_id == charge.due.liable_person_id
            && BillingPeriod::parse(&due.period).ok() == Some(posting)
            && inner.dues_source_period.get(&due.id) == Some(&charge.source_period_key)
    })
}

/// The extra charges and credit notes the adopted budget requires.
fn plan_adjustments(
    inner: &AppStateInner,
    context: &AdoptionContext<'_>,
    budget: &OperatingBudget,
    dues: Vec<(&DuesLiability, BillingPeriod)>,
) -> FinanceResult<(
    Option<BillingPeriod>,
    Vec<AdjustmentCharge>,
    Vec<AdjustmentCredit>,
)> {
    let mut charges: BTreeMap<ChargeKey, AdjustmentCharge> = BTreeMap::new();
    let mut credits = Vec::new();
    let mut posting = None;
    for (due, month) in dues {
        let new_monthly = budget
            .share_of(&due.unit_id)
            .map(|share| share.monthly_amount)
            .ok_or_else(|| {
                conflict("A billed unit has no share in the adopted budget; revise the budget")
            })?;
        let old_monthly = accrued_monthly_amount(inner, context, due, month)
            .filter(|amount| *amount > Decimal::ZERO)
            .ok_or_else(|| {
                conflict(format!(
                    "The basis of the dues accrued for {} cannot be determined",
                    month.key()
                ))
            })?;
        // Scaling keeps a prorated or already corrected liability's share of the month.
        let target = due
            .principal_amount
            .checked_mul(new_monthly)
            .and_then(|scaled| scaled.checked_div(old_monthly))
            .map(round2)
            .ok_or_else(|| invalid("The adjusted dues amount is too large"))?;
        let difference = target - due.principal_amount;
        if difference == Decimal::ZERO {
            continue;
        }
        let current = match posting {
            Some(current) => current,
            None => *posting.insert(open_posting_month(inner, context)?),
        };
        if difference < Decimal::ZERO {
            credits.push(credit_for(context, due, -difference));
            continue;
        }
        let charge = charge_for(inner, context, due, month, current, difference);
        let key = (
            charge.due.unit_id.clone(),
            charge.source_period_key.clone(),
            charge.due.debtor_type.as_str(),
            charge.due.liable_person_id,
        );
        charges
            .entry(key)
            .and_modify(|existing| {
                existing.due.principal_amount += difference;
                existing.due.total_amount += difference;
            })
            .or_insert(charge);
    }
    Ok((posting, charges.into_values().collect(), credits))
}

/// Decides what adopting the budget changes. Nothing is written.
///
/// # Errors
/// Refuses a budget that cannot be adopted, a month outside its period, an
/// adjustment that cannot be computed and a closed posting month.
pub fn plan_adoption(
    inner: &AppStateInner,
    context: &AdoptionContext<'_>,
    input: &AssemblyBudgetAdoption,
) -> FinanceResult<AdoptionPlan> {
    let (budget, effective) = adopted_budget(inner, context, input)?;
    let applies_from_start =
        input.correct_earlier_months || effective.first_day() <= month_start(budget.period_start);
    let effective_from = (!applies_from_start).then(|| effective.first_day());

    let mut budgets: Vec<OperatingBudget> = inner
        .operating_budgets
        .iter()
        .filter(|other| {
            other.id != budget.id
                && crate::auth::same_id(&other.site_id, context.site_id)
                && other.fiscal_year == budget.fiscal_year
                && other.is_in_force()
        })
        .map(|other| {
            let mut other = other.clone();
            other.status = BUDGET_SUPERSEDED.to_string();
            other.superseded_from = effective_from;
            other
        })
        .collect();
    let mut approved = budget.clone();
    approved.status = BUDGET_APPROVED.to_string();
    approved.assembly_decision_ref = Some(format!("Karar #{}", context.decision_number));
    approved.assembly_decision_date = Some(context.decided_on);
    approved.effective_from = effective_from;
    budgets.push(approved);

    let dues = adjustable_dues(
        inner,
        context,
        budget,
        effective,
        input.correct_earlier_months,
    );
    let (posting, planned, credits) = plan_adjustments(inner, context, budget, dues)?;
    let mut charges = Vec::new();
    let mut top_ups = Vec::new();
    let mut charged_total = Decimal::ZERO;
    for charge in planned {
        charged_total += charge.due.principal_amount;
        match posting.and_then(|current| existing_charge(inner, &charge, current)) {
            Some(existing) => top_ups.push((existing.id.clone(), charge.due.principal_amount)),
            None => charges.push(charge),
        }
    }
    let adopted = AdoptedBudget {
        budget_id: budget.id.clone(),
        total_annual_amount: budget.total_annual_amount,
        effective_month: effective.key(),
        correct_earlier_months: input.correct_earlier_months,
        adjustment_count: u32::try_from(charges.len() + top_ups.len() + credits.len())
            .unwrap_or(u32::MAX),
        charged_total,
        credited_total: credits.iter().map(|c| c.correction.amount).sum(),
    };
    Ok(AdoptionPlan {
        adopted,
        budget_id: budget.id.clone(),
        budgets,
        charges,
        top_ups,
        credits,
    })
}

fn apply_charges(
    inner: &mut AppStateInner,
    budget_id: &str,
    charges: Vec<AdjustmentCharge>,
    charge_ids: &[String],
) {
    for (index, charge) in charges.into_iter().enumerate() {
        let mut due = charge.due;
        due.id = charge_ids
            .get(index)
            .cloned()
            .unwrap_or_else(|| format!("due-{}", uuid::Uuid::new_v4().simple()));
        if let Some(mut joint) = inner
            .joint_liability_owners
            .get(&charge.adjusts_due_id)
            .cloned()
        {
            for owner in &mut joint {
                owner.tenant_person_id = due.liable_person_id.or(owner.tenant_person_id);
            }
            inner.joint_liability_owners.insert(due.id.clone(), joint);
        }
        inner
            .dues_budget_basis
            .insert(due.id.clone(), budget_id.to_string());
        inner
            .dues_source_period
            .insert(due.id.clone(), charge.source_period_key);
        inner.dues.push(due);
    }
}

/// Without a database the plan was made under an earlier read lock and is not
/// compared with `credit.before`; that mode (tests and local runs) accepts the
/// race, while the stored path checks the amounts it overwrites.
fn apply_credits(
    inner: &mut AppStateInner,
    credits: Vec<AdjustmentCredit>,
    correction_ids: &[i64],
    today: NaiveDate,
) {
    let mut next_id = inner
        .finance
        .corrections
        .iter()
        .map(|c| c.id)
        .max()
        .unwrap_or(0);
    for (index, credit) in credits.into_iter().enumerate() {
        let mut correction = credit.correction;
        next_id += 1;
        correction.id = correction_ids.get(index).copied().unwrap_or(next_id);
        if let Some(due) = inner.dues.iter_mut().find(|d| d.id == correction.due_id) {
            apply_plan(due, &credit.plan, today);
        }
        if credit.plan.advance_credit > Decimal::ZERO {
            inner.adjust_advance(
                &correction.unit_id,
                &correction.debtor_type,
                credit.plan.advance_credit,
            );
        }
        inner.finance.corrections.push(correction);
    }
}

/// Mirrors a stored plan into memory. `charge_ids` and `correction_ids` are the
/// stored ids in plan order; without a database they are generated here.
pub fn apply_to_memory(
    inner: &mut AppStateInner,
    plan: AdoptionPlan,
    charge_ids: &[String],
    correction_ids: &[i64],
    today: NaiveDate,
) {
    for budget in plan.budgets {
        if let Some(slot) = inner
            .operating_budgets
            .iter_mut()
            .find(|b| b.id == budget.id)
        {
            *slot = budget;
        }
    }
    apply_charges(inner, &plan.budget_id, plan.charges, charge_ids);
    for (due_id, amount) in plan.top_ups {
        if let Some(due) = inner.dues.iter_mut().find(|d| d.id == due_id) {
            due.principal_amount += amount;
            due.total_amount += amount;
            if due.status == DebtStatus::Paid {
                due.status = DebtStatus::Pending;
            }
        }
    }
    apply_credits(inner, plan.credits, correction_ids, today);
}
