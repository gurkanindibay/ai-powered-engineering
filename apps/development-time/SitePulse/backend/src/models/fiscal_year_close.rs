//! Year close (Y2): the frozen year snapshot and the year page read models.

use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

use super::DuesPeriodStatus;
use sitepulse_domain::domain::{FiscalYearState, PeriodReviewStatus};

/// One billing month of a fiscal year, with the closing record that froze it.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearMonth {
    pub period_key: String,
    /// Absent when no billing period exists for the month yet.
    pub period_id: Option<String>,
    pub status: Option<DuesPeriodStatus>,
    pub review_status: Option<PeriodReviewStatus>,
    pub snapshot_version: Option<i32>,
    pub closed_by: Option<String>,
    pub closed_at: Option<DateTime<Utc>>,
    /// The month is earlier than the site's first billing period, so the year
    /// close does not ask for it.
    #[serde(default)]
    pub before_start: bool,
}

/// The year's movement on one income or expense account.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearAccountLine {
    pub account_code: String,
    pub account_name: String,
    pub amount: Decimal,
}

/// `opening + accrued + late_fees + adjustments - paid = closing`.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct FiscalYearUnitBalance {
    pub unit_id: String,
    pub unit_label: String,
    pub opening_balance: Decimal,
    pub accrued: Decimal,
    pub late_fees: Decimal,
    /// Waivers, write-offs and corrections; negative when they reduce the debt.
    pub adjustments: Decimal,
    pub paid: Decimal,
    pub closing_balance: Decimal,
    /// Credit brought in with the opening balances (OB-15); an advance, so it is
    /// not part of the debt figures above.
    #[serde(default)]
    pub opening_credit: Decimal,
    #[serde(default)]
    pub carried_forward_debts: Vec<super::CarriedForwardDebt>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearDebtor {
    pub unit_id: String,
    pub unit_label: String,
    pub balance: Decimal,
    pub oldest_due_date: Option<NaiveDate>,
    /// Age of the oldest unpaid debt on the last day of the fiscal year.
    pub days_overdue: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearProjectBalance {
    pub project_id: String,
    pub name: String,
    pub collected: Decimal,
    pub disbursed: Decimal,
    pub remaining: Decimal,
}

/// A warning check the closer accepted, with the written reason.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AcceptedYearWarning {
    pub check_id: String,
    pub reason: String,
}

/// Immutable figures of a closed fiscal year (Y2). Version 1 is the first close;
/// a reopen voids it and the next close stores the following version.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearSnapshot {
    pub site_id: String,
    pub fiscal_year_id: String,
    pub fiscal_year: i32,
    pub snapshot_version: i32,
    pub start_date: NaiveDate,
    pub end_date: NaiveDate,
    pub total_income: Decimal,
    pub total_expense: Decimal,
    pub income: Vec<FiscalYearAccountLine>,
    pub expense: Vec<FiscalYearAccountLine>,
    pub units: Vec<FiscalYearUnitBalance>,
    /// Receivables in the books that no unit carries, such as opening entries.
    pub unassigned_receivables: Decimal,
    /// Set for the year the site's opening balances are dated in (OB-14).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub opening_balances: Option<super::OpeningBlock>,
    pub debtors: Vec<FiscalYearDebtor>,
    pub reserve_balance: Decimal,
    pub projects: Vec<FiscalYearProjectBalance>,
    pub months: Vec<FiscalYearMonth>,
    pub accepted_warnings: Vec<AcceptedYearWarning>,
    pub closed_by: String,
    pub closed_at: DateTime<Utc>,
    #[serde(default)]
    pub snapshot_status: super::FiscalYearSnapshotStatus,
    #[serde(default)]
    pub finalized_by: Option<String>,
    #[serde(default)]
    pub finalized_at: Option<DateTime<Utc>>,
    #[serde(default)]
    pub adjustments_and_reopens: Vec<super::YearGovernanceEventSnapshot>,
    #[serde(default)]
    pub audit_report: Option<super::YearAuditReportSnapshot>,
    #[serde(default)]
    pub next_year_budget: Option<super::YearBudgetDraftSnapshot>,
    /// Each manager's share of the year, when management changed during it (TM-8).
    #[serde(default)]
    pub manager_figures: Vec<YearManagerFigures>,
    /// Each liable person's own year figures (#1813). Snapshots captured before
    /// it existed have none, so residents are shown nothing for those years.
    #[serde(default)]
    pub person_balances: Vec<FiscalYearPersonBalance>,
}

/// What the books show for the days one set of managers was in office (TM-8).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct YearManagerFigures {
    /// Everyone in office together for these dates: managers who serve jointly
    /// share one row.
    pub user_ids: Vec<String>,
    pub full_names: Vec<String>,
    pub from: NaiveDate,
    pub to: NaiveDate,
    pub total_income: Decimal,
    pub total_expense: Decimal,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct CloseFiscalYearRequest {
    #[serde(default)]
    pub accepted_warnings: Vec<AcceptedYearWarning>,
}

/// Outcome of a fiscal-year assembly decision (Y4 approve or Y6 reject).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum AssemblyDecisionOutcome {
    Approved,
    Rejected,
}

impl AssemblyDecisionOutcome {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Approved => "APPROVED",
            Self::Rejected => "REJECTED",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "APPROVED" => Some(Self::Approved),
            "REJECTED" => Some(Self::Rejected),
            _ => None,
        }
    }
}

/// The assembly's separate release vote for one accountable manager (TM-5).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ManagerReleaseDecision {
    pub manager_user_id: String,
    pub released: bool,
}

/// Officers elected by the assembly, effective on the decision date.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AssemblyElection {
    #[serde(default)]
    pub manager_user_ids: Vec<String>,
    #[serde(default)]
    pub auditor_user_ids: Vec<String>,
    /// Optional co-management handover window in days for the outgoing manager.
    #[serde(default)]
    pub handover_days: Option<u16>,
}

/// The new year's budget the assembly adopts (TM-5, TM-11).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AssemblyBudgetAdoption {
    /// A draft or provisional (interim) operating budget.
    pub budget_id: String,
    /// `YYYY-MM`: the month the decision names; the budget applies from it.
    pub effective_month: String,
    /// Whether the decision orders months before `effective_month` corrected.
    #[serde(default)]
    pub correct_earlier_months: bool,
}

/// The budget and dues the assembly adopted, as the record keeps them (TM-5).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct AdoptedBudget {
    pub budget_id: String,
    pub total_annual_amount: Decimal,
    pub effective_month: String,
    pub correct_earlier_months: bool,
    /// Adjustments posted for months accrued under another basis.
    pub adjustment_count: u32,
    /// Sum of the additional charges posted in the open month.
    pub charged_total: Decimal,
    /// Sum of the principal credited back.
    pub credited_total: Decimal,
}

/// Fiscal-year assembly decision linked to the decisions book (Y4, Y6).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct FiscalYearAssemblyDecision {
    pub id: String,
    pub site_id: String,
    pub fiscal_year_id: String,
    pub fiscal_year: i32,
    pub decision_id: i64,
    pub decision_number: i32,
    pub outcome: AssemblyDecisionOutcome,
    pub decided_on: NaiveDate,
    pub call_number: i32,
    pub notes: Option<String>,
    #[serde(default)]
    pub manager_releases: Vec<ManagerReleaseDecision>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub adopted_budget: Option<AdoptedBudget>,
    pub recorded_by: String,
    pub recorded_at: DateTime<Utc>,
}

/// Request to record a Y4 approval or Y6 rejection for an `AUDITED` fiscal year.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RecordFiscalYearAssemblyDecisionRequest {
    pub outcome: AssemblyDecisionOutcome,
    #[serde(default)]
    pub decision_id: Option<i64>,
    #[serde(default)]
    pub decided_on: Option<NaiveDate>,
    #[serde(default)]
    pub call_number: Option<i32>,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub text: Option<String>,
    #[serde(default)]
    pub notes: Option<String>,
    #[serde(default)]
    pub manager_releases: Vec<ManagerReleaseDecision>,
    #[serde(default)]
    pub election: Option<AssemblyElection>,
    #[serde(default)]
    pub budget: Option<AssemblyBudgetAdoption>,
}

/// A fiscal year as the year page and the dashboard card show it.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearOverview {
    pub fiscal_year: i32,
    pub start_date: NaiveDate,
    pub end_date: NaiveDate,
    pub state: FiscalYearState,
    pub closed_month_count: u32,
    pub month_count: u32,
    pub months: Vec<FiscalYearMonth>,
    /// The valid year snapshot version; absent before Y2 and after a reopen.
    pub snapshot_version: Option<i32>,
    #[serde(default)]
    pub rejection_flag: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub assembly_decision: Option<FiscalYearAssemblyDecision>,
    #[serde(default)]
    pub release_names: std::collections::BTreeMap<String, String>,
}

/// What one person owed on one unit, in one debtor role, over a fiscal year.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FiscalYearPersonBalance {
    pub unit_id: String,
    pub unit_label: String,
    pub person_id: i64,
    pub debtor_type: String,
    pub opening_balance: Decimal,
    pub charges: Decimal,
    pub late_fees: Decimal,
    /// Waivers, write-offs and corrections; negative when they reduce the debt.
    #[serde(default)]
    pub adjustments: Decimal,
    pub paid: Decimal,
    pub closing_balance: Decimal,
    #[serde(default)]
    pub advance_balance: Decimal,
}

/// A resident's own line of a year snapshot.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ResidentYearStatement {
    pub fiscal_year: i32,
    pub period_start: NaiveDate,
    pub period_end: NaiveDate,
    pub snapshot_version: i32,
    pub is_final: bool,
    pub debtor_type: String,
    pub unit_label: String,
    pub opening_balance: Decimal,
    pub charges: Decimal,
    pub late_fees: Decimal,
    pub adjustments: Decimal,
    pub paid: Decimal,
    pub closing_balance: Decimal,
    #[serde(default)]
    pub advance_balance: Decimal,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearDetail {
    #[serde(flatten)]
    pub overview: FiscalYearOverview,
    pub snapshot: Option<FiscalYearSnapshot>,
}
