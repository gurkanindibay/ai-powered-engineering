//! What an approver needs to see on a waiver, correction or seller-pays card
//! (#1851, #1858, #1859): the flat, the person, the month and the money.

use chrono::NaiveDate;
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

use super::{
    AccrualCorrection, AdvanceExitSettlement, LedgerAdjustment, LedgerDispute, SellerPaysOverride,
};

/// A waiver or write-off with the liability it concerns.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct AdjustmentView {
    #[serde(flatten)]
    pub adjustment: LedgerAdjustment,
    pub unit_label: String,
    pub debtor_name: String,
    pub period: String,
    pub expense_type: String,
    /// Outstanding debt of the liability today and after approval; only while pending.
    pub debt_before: Option<Decimal>,
    pub debt_after: Option<Decimal>,
    /// True when the caller made this request (their own action withdraws it).
    #[serde(default)]
    pub is_own_request: bool,
    /// False on the caller's own request unless the sole-manager exception applies.
    pub caller_can_approve: bool,
    /// Who may decide a pending request, from the site roster and permissions.
    #[serde(default)]
    pub approver_label: String,
}

/// One debt an approved correction created.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct CorrectionNewDebt {
    pub debtor_type: super::DebtorType,
    /// Empty when no person is on record.
    pub debtor_name: String,
    pub amount: Decimal,
    /// Late fee left on the replacement debt at approval.
    #[serde(default)]
    pub late_fee: Decimal,
}

/// An accrual correction with its flat and debtor.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct AccrualCorrectionView {
    #[serde(flatten)]
    pub correction: AccrualCorrection,
    pub unit_label: String,
    pub debtor_name: String,
    /// The person behind each replacement share, in the same order; empty when unknown.
    pub share_names: Vec<String>,
    /// The debts an approval created, so the card never shows their ids.
    pub new_debts: Vec<CorrectionNewDebt>,
    /// Principal left after a pending request is approved.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub remaining_principal: Option<Decimal>,
    /// What a pending request would move to the debtor's advance balance.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub advance_credit_estimate: Option<Decimal>,
    /// Late fee a pending request would cancel.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub penalty_reversed_estimate: Option<Decimal>,
    /// True when the caller made this request (their own action withdraws it).
    #[serde(default)]
    pub is_own_request: bool,
    /// False on the caller's own request unless the sole-manager exception applies.
    pub caller_can_approve: bool,
    /// Who may decide a pending request, from the site roster and permissions.
    #[serde(default)]
    pub approver_label: String,
}

/// A capital installment an approved seller-pays override would bill to the seller.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SellerPaysInstallment {
    pub project_title: String,
    pub installment_number: i32,
    pub due_date: NaiveDate,
    pub amount: Decimal,
}

/// A seller-pays request with its flat, parties and the money it moves.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SellerPaysOverrideView {
    #[serde(flatten)]
    pub request: SellerPaysOverride,
    pub unit_label: String,
    pub seller_name: String,
    pub buyer_name: String,
    /// Installments not yet accrued; empty once the request is decided.
    pub installments: Vec<SellerPaysInstallment>,
    pub installments_total: Decimal,
    /// False on the caller's own request: another manager has to decide it.
    pub caller_can_approve: bool,
}

/// An exit settlement with whether the caller may approve it under four-eyes.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct AdvanceExitSettlementView {
    #[serde(flatten)]
    pub settlement: AdvanceExitSettlement,
    /// False on the caller's own request unless the sole-manager exception applies.
    pub caller_can_approve: bool,
}

/// A ledger dispute with the flat, person, month and money of the disputed
/// liability (#1862).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct DisputeView {
    #[serde(flatten)]
    pub dispute: LedgerDispute,
    pub unit_label: String,
    pub debtor_name: String,
    pub period: String,
    pub expense_type: String,
    /// What the liability still owes today, including late penalty.
    pub open_amount: Option<Decimal>,
}

/// An approval queue that holds requests the caller can decide (#1863).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ApprovalQueue {
    ExpenseInvoices,
    Adjustments,
    Corrections,
    PeriodReopens,
    VirmanRequests,
    Disputes,
    SellerPaysOverrides,
    AdvanceExitSettlements,
    PaymentPlans,
    PaymentReassignments,
}

/// How many requests of one queue wait for the caller.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct WaitingApproval {
    pub queue: ApprovalQueue,
    pub count: usize,
}
