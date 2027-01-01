//! Auxiliary models for the Y2/Y4 8-part year-end pack (FY-3) and final
//! per-unit year statements (FY-4).

use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

use super::FiscalYearUnitBalance;

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum FiscalYearSnapshotStatus {
    #[default]
    Draft,
    Final,
    Voided,
}

impl FiscalYearSnapshotStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Draft => "DRAFT",
            Self::Final => "FINAL",
            Self::Voided => "VOIDED",
        }
    }

    pub fn from_str_loose(value: &str) -> Self {
        match value.trim().to_ascii_uppercase().as_str() {
            "FINAL" => Self::Final,
            "VOIDED" => Self::Voided,
            _ => Self::Draft,
        }
    }
}

/// A prior-year unpaid debt still unpaid at year close, carried into the year's
/// opening balance without moving or re-creating the liability (FY-4).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct CarriedForwardDebt {
    pub due_id: String,
    pub period_key: String,
    pub due_date: NaiveDate,
    pub original_amount: Decimal,
    pub remaining_amount: Decimal,
}

/// View returned by unit year statement endpoints, enriched with snapshot metadata.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearUnitStatementView {
    pub site_id: String,
    pub site_name: String,
    pub fiscal_year: i32,
    pub period_start: NaiveDate,
    pub period_end: NaiveDate,
    pub snapshot_version: i32,
    pub snapshot_status: FiscalYearSnapshotStatus,
    pub is_final: bool,
    pub statement: FiscalYearUnitBalance,
    /// Advance held for the flat's owner and tenant on the last day of the year.
    #[serde(default)]
    pub advance_balance: Decimal,
    /// The flat's owner and tenant today, so a row says whose statement it is.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub owner_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tenant_name: Option<String>,
    /// Decision that made this statement final, when the assembly recorded one.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub decision_number: Option<i32>,
}

/// Part 5: prior-period adjustment, responsibility transfer, or reopen event (SM-5, EC-12).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct YearGovernanceEventSnapshot {
    pub event_kind: String,
    pub reference_id: String,
    pub period_key: Option<String>,
    pub unit_id: Option<String>,
    pub amount: Option<Decimal>,
    pub reason: String,
    pub requested_by: String,
    pub decided_by: Option<String>,
    pub decided_at: Option<DateTime<Utc>>,
    pub self_approved: bool,
}

/// Part 6: auditor finding or missing-review finding.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct YearAuditFindingSnapshot {
    pub check_id: String,
    pub period_key: Option<String>,
    pub severity: String,
    pub message: String,
    pub reason: Option<String>,
}

/// Part 6: auditor's report and findings, or the "no independent review" flag.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct YearAuditReportSnapshot {
    pub no_independent_review: bool,
    pub auditor_name: Option<String>,
    pub signed_at: Option<DateTime<Utc>>,
    pub summary: Option<String>,
    #[serde(default)]
    pub findings: Vec<YearAuditFindingSnapshot>,
    #[serde(default)]
    pub signatures: Vec<super::AuditBoardMemberSignature>,
}

/// Part 7: next year's operating budget draft line.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct YearBudgetLineSnapshot {
    pub category: String,
    pub label: String,
    pub annual_amount: Decimal,
}

/// Part 7: next year's operating budget draft.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct YearBudgetDraftSnapshot {
    pub budget_id: String,
    pub fiscal_year: i32,
    pub status: String,
    pub total_annual_amount: Decimal,
    #[serde(default)]
    pub lines: Vec<YearBudgetLineSnapshot>,
}
