//! Y3 audit report signature, findings, RL-5 three-person audit board votes,
//! and RL-3 "no independent review" models.

use std::collections::BTreeMap;

use chrono::{DateTime, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum AuditBoardVote {
    Approve,
    Dissent,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AuditBoardMemberSignature {
    pub user_id: String,
    pub email: String,
    pub vote: AuditBoardVote,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dissent_note: Option<String>,
    pub signed_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AuditReportFinding {
    pub id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub period_key: Option<String>,
    pub severity: String,
    pub message: String,
    #[serde(default)]
    pub blocking: bool,
    #[serde(default)]
    pub resolved: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct FiscalYearAuditReport {
    pub id: String,
    pub site_id: String,
    pub fiscal_year_id: String,
    pub fiscal_year: i32,
    pub snapshot_version: i32,
    #[serde(default)]
    pub no_independent_review: bool,
    pub status: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub summary: Option<String>,
    #[serde(default)]
    pub findings: Vec<AuditReportFinding>,
    #[serde(default)]
    pub signatures: Vec<AuditBoardMemberSignature>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub signed_by: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub signed_at: Option<DateTime<Utc>>,
}

/// Year-end figures of the snapshot an audit report is signed against.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AuditReportFigures {
    pub total_income: Decimal,
    pub total_expense: Decimal,
    pub net_result: Decimal,
    pub reserve_balance: Decimal,
    pub receivables: Decimal,
    pub debtor_count: usize,
}

/// What the auditor reads before signing: the report, its figures, open close
/// findings, and the signers' names.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearAuditReportView {
    #[serde(flatten)]
    pub report: FiscalYearAuditReport,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub figures: Option<AuditReportFigures>,
    #[serde(default)]
    pub open_findings: Vec<String>,
    #[serde(default)]
    pub signer_names: BTreeMap<String, String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SignAuditReportRequest {
    #[serde(default)]
    pub summary: Option<String>,
    #[serde(default)]
    pub vote: Option<AuditBoardVote>,
    #[serde(default)]
    pub dissent_note: Option<String>,
    #[serde(default)]
    pub no_independent_review: bool,
    #[serde(default)]
    pub findings: Vec<AuditReportFinding>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct AuditBoardSettings {
    pub unanimity_required: bool,
}
