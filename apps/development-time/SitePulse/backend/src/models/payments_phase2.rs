//! SPEC-007 models: işletme projesi (operating budget), card payment intents,
//! the resident account statement and public receipt verification.

use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

// ---------------------------------------------------------------------------
// İşletme projesi (KMK 35/37 as amended by Law 7579)
// ---------------------------------------------------------------------------

pub const BUDGET_DRAFT: &str = "DRAFT";
pub const BUDGET_INTERIM: &str = "INTERIM";
pub const BUDGET_APPROVED: &str = "APPROVED";
pub const BUDGET_FINAL: &str = "FINAL";
pub const BUDGET_REJECTED: &str = "REJECTED";
pub const BUDGET_SUPERSEDED: &str = "SUPERSEDED";
/// Statuses of a budget that still stands: not rejected and not replaced.
pub const BUDGET_LIVE_STATUSES: [&str; 4] =
    [BUDGET_DRAFT, BUDGET_INTERIM, BUDGET_APPROVED, BUDGET_FINAL];

/// Budget lines' expense categories (they match the future expense module).
pub const BUDGET_CATEGORIES: [&str; 12] = [
    "PERSONNEL",
    "CLEANING",
    "ENERGY",
    "HEATING",
    "WATER",
    "MAINTENANCE",
    "INSURANCE",
    "MANAGEMENT_FEE",
    "SECURITY",
    "GARDENING",
    "RESERVE",
    "OTHER",
];
/// `LAND_SHARE` (arsa payı, the KMK 20 default), `EQUAL` (costs the yönetim planı
/// shares equally), and SPEC-009 R1: `HOUSE_TYPE` (weighted by the unit's house-type
/// tariff), `METER` and `CUSTOM` (explicit per-unit weights on the line).
pub const ALLOCATION_KEYS: [&str; 6] = [
    "LAND_SHARE",
    "EQUAL",
    "HOUSE_TYPE",
    "METER",
    "CUSTOM",
    "AREA_M2",
];
pub const SERVICE_METHODS: [&str; 4] = [
    "IN_ASSEMBLY",
    "SIGNATURE",
    "REGISTERED_MAIL",
    "E_NOTIFICATION",
];

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct OperatingBudgetLine {
    pub id: String,
    pub category: String,
    pub description: Option<String>,
    pub annual_amount: Decimal,
    pub allocation_key: String,
    /// Per-unit weights of a `METER` or `CUSTOM` line (SPEC-009 R1).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub unit_weights: Vec<crate::models::UnitWeight>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct OperatingBudgetUnitShare {
    pub unit_id: String,
    pub unit_label: String,
    pub land_share: i32,
    pub annual_amount: Decimal,
    /// The monthly avans the unit owes under this budget (annual / 12, rounded to kuruş).
    pub monthly_amount: Decimal,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct BudgetServiceRecord {
    pub id: String,
    pub unit_id: String,
    pub recipient_name: String,
    pub method: String,
    pub served_on: NaiveDate,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct BudgetObjection {
    pub id: String,
    pub unit_id: String,
    pub objector_name: String,
    pub filed_on: NaiveDate,
    pub reason: String,
    /// `OPEN`, `UPHELD` or `DISMISSED`.
    pub status: String,
    pub resolved_on: Option<NaiveDate>,
    pub resolution_note: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct OperatingBudget {
    pub id: String,
    pub site_id: String,
    pub fiscal_year: i32,
    pub period_start: NaiveDate,
    pub period_end: NaiveDate,
    /// `DRAFT -> INTERIM` (manager, capped) or `DRAFT/INTERIM -> APPROVED` (assembly),
    /// `APPROVED -> FINAL` once served and the objection window closed; `REJECTED`,
    /// `SUPERSEDED` when a later budget of the same year came into force.
    pub status: String,
    pub previous_budget_id: Option<String>,
    /// Yearly amount the increase is measured against: the previous budget's total,
    /// or, for a site's first budget, the yearly run-rate of its current tariffs.
    pub baseline_annual_amount: Decimal,
    pub total_annual_amount: Decimal,
    /// Increase over the baseline, in percent (None when the baseline is zero).
    pub increase_rate: Option<Decimal>,
    /// The revaluation rate the interim increase was checked against, in percent.
    pub cap_rate: Option<Decimal>,
    pub assembly_decision_ref: Option<String>,
    pub assembly_decision_date: Option<NaiveDate>,
    pub interim_issued_on: Option<NaiveDate>,
    /// An interim budget must reach the assembly within 3 months (KMK 37/2).
    pub interim_deadline: Option<NaiveDate>,
    /// Last service date + 7 days (KMK 37/3 objection window).
    pub objection_deadline: Option<NaiveDate>,
    /// First day the budget applies, when the assembly named a month later than
    /// `period_start` without correcting earlier months (TM-11).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub effective_from: Option<NaiveDate>,
    /// A superseded budget stays the basis of due dates before this day (TM-11).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub superseded_from: Option<NaiveDate>,
    pub notes: Option<String>,
    pub created_by: String,
    pub created_at: DateTime<Utc>,
    pub lines: Vec<OperatingBudgetLine>,
    pub unit_shares: Vec<OperatingBudgetUnitShare>,
    pub service_records: Vec<BudgetServiceRecord>,
    pub objections: Vec<BudgetObjection>,
}

impl OperatingBudget {
    /// A budget dues may be accrued from.
    pub fn is_in_force(&self) -> bool {
        matches!(
            self.status.as_str(),
            BUDGET_INTERIM | BUDGET_APPROVED | BUDGET_FINAL
        )
    }

    pub fn covers(&self, date: NaiveDate) -> bool {
        self.period_start <= date && date <= self.period_end
    }

    pub fn share_of(&self, unit_id: &str) -> Option<&OperatingBudgetUnitShare> {
        self.unit_shares
            .iter()
            .find(|s| crate::domain::same_id(&s.unit_id, unit_id))
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct BudgetLineInput {
    pub category: String,
    #[serde(default)]
    pub description: Option<String>,
    pub annual_amount: Decimal,
    #[serde(default)]
    pub allocation_key: Option<String>,
    /// Required for `METER` and `CUSTOM` lines: a non-negative weight per unit.
    #[serde(default)]
    pub unit_weights: Vec<crate::models::UnitWeight>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct CreateOperatingBudgetRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    pub fiscal_year: i32,
    /// Defaults to 1 January / 31 December of `fiscal_year`.
    #[serde(default)]
    pub period_start: Option<NaiveDate>,
    #[serde(default)]
    pub period_end: Option<NaiveDate>,
    #[serde(default)]
    pub notes: Option<String>,
    pub lines: Vec<BudgetLineInput>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct IssueInterimBudgetRequest {
    #[serde(default)]
    pub issued_on: Option<NaiveDate>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct ApproveBudgetRequest {
    pub assembly_decision_ref: String,
    pub assembly_decision_date: NaiveDate,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct RejectBudgetRequest {
    pub reason: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct RecordBudgetServiceRequest {
    pub unit_id: String,
    pub recipient_name: String,
    pub method: String,
    pub served_on: NaiveDate,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct FileBudgetObjectionRequest {
    pub unit_id: String,
    pub objector_name: String,
    #[serde(default)]
    pub filed_on: Option<NaiveDate>,
    pub reason: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct ResolveBudgetObjectionRequest {
    /// `UPHELD` or `DISMISSED`.
    pub status: String,
    #[serde(default)]
    pub resolution_note: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RevaluationRate {
    pub year: i32,
    /// Percent, e.g. 25.49.
    pub rate: Decimal,
    pub source: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct BudgetPolicyRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    pub require_operating_budget: bool,
}

/// A site's işletme projesi compliance at a glance.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BudgetComplianceStatus {
    pub site_id: String,
    pub as_of: NaiveDate,
    pub require_operating_budget: bool,
    pub budget_in_force: Option<OperatingBudget>,
    /// Human-readable findings (missing budget, interim deadline passed, open objections, ...).
    pub warnings: Vec<String>,
}

// ---------------------------------------------------------------------------
// Card payments through a licensed provider (6493)
// ---------------------------------------------------------------------------

pub const INTENT_CREATED: &str = "CREATED";
pub const INTENT_AUTHORIZED: &str = "AUTHORIZED";
pub const INTENT_CAPTURED: &str = "CAPTURED";
pub const INTENT_FAILED: &str = "FAILED";
pub const INTENT_REFUNDED: &str = "REFUNDED";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct PaymentIntent {
    pub id: String,
    pub site_id: String,
    pub unit_id: String,
    pub debtor_type: String,
    /// The owner is the payer while the designated debtor is the tenant.
    #[serde(default)]
    pub pays_tenant_liability: bool,
    pub payer_name: String,
    pub amount: Decimal,
    pub currency: String,
    pub provider: String,
    pub provider_ref: String,
    pub status: String,
    /// The provider-hosted payment page; card data is entered there, never in SitePulse.
    pub checkout_url: Option<String>,
    pub three_ds_status: Option<String>,
    pub fee_amount: Option<Decimal>,
    pub failure_reason: Option<String>,
    /// The ledger's own reason for refusing a capture. For site staff only; the
    /// payer is told `failure_reason`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub refusal_detail: Option<String>,
    pub receipt_number: Option<String>,
    pub designation: Option<crate::models::PaymentDesignation>,
    pub created_by: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    pub captured_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct CreatePaymentIntentRequest {
    pub amount: Decimal,
    /// `OWNER` or `TENANT`; defaults to the caller's own role on the unit.
    #[serde(default)]
    pub debtor_type: Option<String>,
    /// Allows an owner to pay tenant liabilities for which their title is linked.
    #[serde(default)]
    pub pays_tenant_liability: bool,
    #[serde(default)]
    pub payer_name: Option<String>,
    #[serde(default)]
    pub designation: Option<crate::models::PaymentDesignation>,
}

/// The provider's signed notification (the sandbox provider sends the same shape).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProviderWebhookEvent {
    pub provider: String,
    pub provider_ref: String,
    /// `AUTHORIZED`, `CAPTURED`, `FAILED` or `REFUNDED`.
    pub status: String,
    pub amount: Decimal,
    #[serde(default)]
    pub fee_amount: Option<Decimal>,
    #[serde(default)]
    pub three_ds_status: Option<String>,
    #[serde(default)]
    pub failure_reason: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SandboxCheckoutCompletion {
    /// `APPROVE` or `DECLINE`.
    pub outcome: String,
}

// ---------------------------------------------------------------------------
// Resident account statement (hesap ekstresi) and receipt verification
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatementOpenItem {
    pub due_id: String,
    pub period: String,
    /// State of the billing month (UX-8); absent when the site has no such period.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub period_status: Option<super::DuesPeriodStatus>,
    pub expense_type: String,
    /// Period due date (month and FIFO order).
    pub due_date: NaiveDate,
    /// Date the late fee and `days_overdue` count from (never before `due_date`).
    pub effective_due_date: NaiveDate,
    /// The charge was created after its period due date, so the two dates differ.
    pub charge_created_late: bool,
    pub days_overdue: i64,
    /// The billed principal, after any credit note: the ceiling of a further one.
    #[serde(default)]
    pub principal_amount: Decimal,
    pub principal_outstanding: Decimal,
    pub penalty_outstanding: Decimal,
    pub total_outstanding: Decimal,
    /// Already paid (principal and late fee): what a cancellation moves to advance.
    #[serde(default)]
    pub paid_total: Decimal,
    /// Whole late fee charged, paid or not: what a cancellation reverses.
    #[serde(default)]
    pub charged_penalty: Decimal,
    /// The operating budget the liability was accrued from (its legal basis).
    pub operating_budget_id: Option<String>,
    /// Older than five years: the claim may be time-barred (TBK 147/1).
    pub limitation_warning: bool,
    /// True for a tenant liability that an owner is jointly liable for (KMK 22).
    #[serde(default)]
    pub is_jointly_liable: bool,
    /// A debt carried over from before the site's opening date (SPEC-010 OB-7).
    #[serde(default)]
    pub opening_balance: bool,
}

/// A settled tenant liability for which an owner was jointly liable (KMK 22).
/// Omits tenant name, receipt number and payment channel to avoid leaking PII.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct StatementJointPaidItem {
    pub due_id: String,
    pub period: String,
    pub expense_type: String,
    pub amount_paid: Decimal,
    /// Role of the party who settled the charge (`"TENANT"` or `"OWNER"`).
    pub paid_by_role: String,
    /// Settlement date in site timezone when known.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub paid_at: Option<NaiveDate>,
}

/// A titled owner who is jointly liable for a tenant's single liability
/// during this ownership interval (KMK m.22/1).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct JointLiabilityOwner {
    pub person_id: i64,
    #[serde(default)]
    pub tenant_person_id: Option<i64>,
    pub start_date: NaiveDate,
    pub end_date: Option<NaiveDate>,
}

/// One dues liability of a debtor, settled or open, in month order.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatementPeriodEntry {
    pub due_id: String,
    pub period: String,
    pub expense_type: String,
    pub due_date: NaiveDate,
    pub principal_charged: Decimal,
    pub penalty_charged: Decimal,
    /// Paid by payments and advance offsets.
    pub paid: Decimal,
    pub outstanding: Decimal,
    /// Outstanding balance after this and every earlier entry.
    pub running_balance: Decimal,
    /// A cancelled liability stays visible but adds nothing to the balance.
    #[serde(default)]
    pub cancelled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatementDebtor {
    pub debtor_type: String,
    pub name: String,
    /// The person liable for this section's open items, when the ledger knows it.
    #[serde(default)]
    pub liable_person_id: Option<i64>,
    /// A predecessor owner or tenant rather than the unit's current role holder.
    #[serde(default)]
    pub is_former: bool,
    pub current_due: Decimal,
    pub overdue_1_30_days: Decimal,
    pub overdue_31_60_days: Decimal,
    pub overdue_61_90_days: Decimal,
    pub overdue_90_plus_days: Decimal,
    pub principal_outstanding: Decimal,
    pub penalty_outstanding: Decimal,
    pub total_outstanding: Decimal,
    pub advance_balance: Decimal,
    /// The advance can be moved: the other account owes something and no
    /// request for this account is waiting.
    #[serde(default)]
    pub can_request_virman: bool,
    /// Advance still held for this former debtor after an ownership or occupancy change.
    #[serde(default)]
    pub held_advance_balance: Decimal,
    pub open_items: Vec<StatementOpenItem>,
    /// Tenant liabilities for which this owner is jointly liable. These are
    /// presented separately and do not inflate this debtor's ledger totals.
    #[serde(default)]
    pub jointly_liable_open_items: Vec<StatementOpenItem>,
    #[serde(default)]
    pub jointly_liable_total: Decimal,
    /// Settled tenant liabilities for which this owner was jointly liable,
    /// kept visible without exposing tenant PII or receipt details.
    #[serde(default)]
    pub jointly_liable_paid_items: Vec<StatementJointPaidItem>,
    /// The debtor's own liabilities, including settled months.
    #[serde(default)]
    pub timeline: Vec<StatementPeriodEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatementReceipt {
    pub receipt_number: String,
    pub receipt_type: String,
    pub issued_at: DateTime<Utc>,
    pub payer_role: String,
    pub payment_channel: String,
    pub total_amount: Decimal,
    pub reversed: bool,
    /// What this document did to the advance balance: a top-up is positive, a
    /// virman out of the advance negative, zero when the advance did not move.
    #[serde(default)]
    pub advance_change: Decimal,
    /// The months this document settled (period labels, oldest first); empty
    /// for a pure advance top-up.
    #[serde(default)]
    pub periods: Vec<String>,
}

impl StatementReceipt {
    /// The statement's line for `receipt`; `reversed` says a reversal cancels it.
    pub fn of(receipt: &crate::models::PaymentReceipt, reversed: bool) -> Self {
        // A virman spends the advance on debt; every other collection adds its
        // surplus to it; a reversal undoes either.
        let change = if receipt.payment_channel == crate::models::PaymentChannel::InterLedger {
            -(receipt.allocated_principal + receipt.allocated_penalty)
        } else {
            receipt.allocated_advance
        };
        Self {
            receipt_number: receipt.receipt_number.clone(),
            receipt_type: receipt.receipt_type.clone(),
            issued_at: receipt.issued_at,
            payer_role: receipt.payer_role.as_str().to_string(),
            payment_channel: receipt.payment_channel.as_str().to_string(),
            total_amount: receipt.total_amount,
            reversed,
            periods: receipt
                .allocation_breakdown
                .iter()
                .map(|item| {
                    let month = crate::domain::billing_period::BillingPeriod::parse(&item.period);
                    (month.ok(), item.period.clone())
                })
                .collect::<std::collections::BTreeSet<_>>()
                .into_iter()
                .map(|(_, period)| period)
                .collect(),
            advance_change: if receipt.receipt_type == crate::models::LEDGER_KIND_COLLECTION {
                change
            } else {
                -change
            },
        }
    }
}

/// An approved exit refund: advance paid back out of the site's cash.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct StatementAdvancePayout {
    pub debtor_type: String,
    pub amount: Decimal,
    pub paid_at: Option<DateTime<Utc>>,
    pub payment_reference: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ResidentStatement {
    pub unit_id: String,
    pub unit_label: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub block: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unit_number: Option<i32>,
    pub as_of: NaiveDate,
    pub debtors: Vec<StatementDebtor>,
    pub receipts: Vec<StatementReceipt>,
    /// Exit refunds paid from this unit's advance.
    #[serde(default)]
    pub advance_payouts: Vec<StatementAdvancePayout>,
    /// Older receipts were left out of `receipts`. Read by the PDF only.
    #[serde(skip)]
    pub receipts_truncated: bool,
    /// Approved accrual corrections (cancel, re-issue, credit note) of this unit.
    #[serde(default)]
    pub corrections: Vec<StatementCorrection>,
    /// Advance credits created by approved corrections (no receipt document).
    #[serde(default)]
    pub advance_credits: Vec<StatementAdvanceCredit>,
    /// Waivers and corrections still waiting for approval.
    #[serde(default)]
    pub pending_changes: Vec<StatementPendingChange>,
    /// The statement total if every pending change is approved.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pending_total_after: Option<Decimal>,
}

/// An advance credit from an approved correction (e.g. cancelling a paid charge).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct StatementAdvanceCredit {
    pub reference: String,
    pub period: String,
    pub debtor_type: String,
    pub amount: Decimal,
    pub credited_at: Option<DateTime<Utc>>,
}

/// One approved correction of a liability, as the statement shows it (STORY-07-11).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct StatementCorrection {
    pub correction_id: i64,
    pub period: String,
    pub kind: String,
    /// What the liability owed before the correction.
    pub original_amount: Decimal,
    /// The principal taken off (cancel: all of it).
    pub credited_amount: Decimal,
    pub reason: String,
    pub decided_at: Option<DateTime<Utc>>,
}

/// A waiver or correction still waiting for approval, shown on the statement
/// so the debtor can see what will change and what the total becomes.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct StatementPendingChange {
    pub id: i64,
    /// `PENALTY_WAIVER`, `PRINCIPAL_WRITE_OFF`, `CANCEL`, `REISSUE`,
    /// `SPLIT_REISSUE`, `CREDIT_NOTE` or `RESPONSIBILITY_TRANSFER`.
    pub kind: String,
    pub period: String,
    pub debtor_type: String,
    pub amount: Decimal,
    pub reason: String,
    /// How much this request lowers the open debt if approved.
    #[serde(default)]
    pub estimated_reduction: Decimal,
}

/// What anyone holding a receipt can confirm (KVKK: no payer name, no unit).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReceiptVerification {
    pub valid: bool,
    pub receipt_number: String,
    pub receipt_type: Option<String>,
    pub issued_at: Option<DateTime<Utc>>,
    pub total_amount: Option<Decimal>,
    pub issuer_name: Option<String>,
    pub reversed: bool,
}
