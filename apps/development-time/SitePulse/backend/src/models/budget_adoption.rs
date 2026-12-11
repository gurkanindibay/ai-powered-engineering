//! What adopting a budget with the assembly record writes (TM-11): the
//! charges, top-ups and credit notes planned in memory and then stored in the
//! decision's transaction.

use rust_decimal::Decimal;

use super::{AccrualCorrection, AdoptedBudget, DuesLiability, OperatingBudget};

/// What approving a correction does to one liability.
#[derive(Debug, Clone, PartialEq)]
pub struct CorrectionPlan {
    pub cancel: bool,
    pub principal: Decimal,
    pub penalty: Decimal,
    pub paid_principal: Decimal,
    pub paid_penalty: Decimal,
    /// Late fee taken off the liability.
    pub penalty_reversed: Decimal,
    /// Paid amount that moves to the debtor's advance balance.
    pub advance_credit: Decimal,
}

/// An extra charge posted in the open month for an earlier month.
#[derive(Debug, Clone)]
pub struct AdjustmentCharge {
    pub due: DuesLiability,
    /// Canonical key (`2027-01`) of the month the charge bills.
    pub source_period_key: String,
    /// The liability it adjusts; its joint liability carries over (KMK 22).
    pub adjusts_due_id: String,
}

/// A credit note the adopted budget requires on one liability.
#[derive(Debug, Clone)]
pub struct AdjustmentCredit {
    pub correction: AccrualCorrection,
    pub plan: CorrectionPlan,
    /// The liability as it was read, so a concurrent payment is never overwritten.
    pub before: DuesLiability,
}

/// Everything adopting a budget writes.
#[derive(Debug, Clone)]
pub struct AdoptionPlan {
    pub adopted: AdoptedBudget,
    pub budget_id: String,
    /// The adopted budget and the budgets it supersedes.
    pub budgets: Vec<OperatingBudget>,
    pub charges: Vec<AdjustmentCharge>,
    /// Open-month charges that already exist for the same month and debtor.
    pub top_ups: Vec<(String, Decimal)>,
    pub credits: Vec<AdjustmentCredit>,
}
