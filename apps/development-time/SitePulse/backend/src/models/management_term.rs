//! Elected management terms and the requests that record them (#1007).

use chrono::NaiveDate;
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

use super::Role;

/// `decision_ref` of the term assumed for whoever held a role before the first
/// recorded election.
pub const BEFORE_RECORDED_TERMS: &str = "Before the first recorded election";

/// One person's term in office; `ends_before` is the next election date.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct ManagementTermRecord {
    pub site_id: String,
    pub user_id: String,
    #[schema(value_type = String)]
    pub role: Role,
    #[schema(value_type = String, format = Date)]
    pub starts_on: NaiveDate,
    #[schema(value_type = Option<String>, format = Date)]
    pub ends_before: Option<NaiveDate>,
    pub decision_ref: String,
}

/// The election recorded in an assembly decision (TM-2, TM-7).
#[derive(Debug, Clone, Deserialize, ToSchema)]
pub struct RecordElectionRequest {
    /// The decisions-book entry; the terms start on its date.
    pub decision_id: i64,
    #[serde(default)]
    pub manager_user_ids: Vec<String>,
    #[serde(default)]
    pub auditor_user_ids: Vec<String>,
    /// Optional co-management handover window in days for the outgoing manager.
    #[serde(default)]
    pub handover_days: Option<u16>,
}

/// Request by an active incoming manager to end the handover overlap early.
#[derive(Debug, Clone, Default, Deserialize, ToSchema)]
pub struct CompleteHandoverRequest {
    #[serde(default)]
    pub target_user_id: Option<String>,
}

#[derive(Debug, Clone, Copy, Deserialize, Serialize, ToSchema)]
pub struct ManagementTermSettings {
    /// 1 year (KMK 34), or 2 where the management plan says so (TM-12).
    pub term_years: u8,
}

/// A management-plan override; both fields are absent to use the legal default.
#[derive(Debug, Clone, Default, PartialEq, Eq, Deserialize, Serialize, ToSchema)]
pub struct AssemblyScheduleSettings {
    pub plan_month: Option<u8>,
    pub plan_article: Option<String>,
}

#[derive(Debug, Clone, Serialize, ToSchema)]
pub struct ManagementTermsResponse {
    pub term_years: u8,
    pub terms: Vec<ManagementTermRecord>,
    /// Full name per `user_id` in `terms`.
    pub names: std::collections::BTreeMap<String, String>,
    /// The management stays in office, but no assembly was held in time (TM-10).
    pub assembly_overdue: bool,
    #[schema(value_type = Option<String>, format = Date)]
    pub assembly_deadline: Option<NaiveDate>,
    pub assembly_schedule: AssemblyScheduleSettings,
    pub warning: Option<String>,
    /// Escalation codes that apply today (TM-10, TM-11, TM-13).
    pub warnings: Vec<String>,
    /// The day the provisional budget in force must reach the assembly (KMK 37).
    #[schema(value_type = Option<String>, format = Date)]
    pub provisional_budget_deadline: Option<NaiveDate>,
    /// Today's local date in the site's timezone.
    #[serde(default)]
    #[schema(value_type = Option<String>, format = Date)]
    pub site_today: Option<NaiveDate>,
}

/// One person accountable for a fiscal year, with the dates inside it (TM-1).
#[derive(Debug, Clone, Serialize, ToSchema)]
pub struct AccountableTerm {
    pub user_id: String,
    pub full_name: String,
    #[schema(value_type = String)]
    pub role: Role,
    #[schema(value_type = String, format = Date)]
    pub from: NaiveDate,
    #[schema(value_type = String, format = Date)]
    pub to: NaiveDate,
}

/// A decisions-book entry an election can be recorded from.
#[derive(Debug, Clone, Serialize, ToSchema)]
pub struct ElectionDecision {
    pub decision_id: i64,
    pub decision_number: i32,
    #[schema(value_type = String, format = Date)]
    pub decided_on: NaiveDate,
    pub title: String,
}

/// A person of the site who has an account and can be elected.
#[derive(Debug, Clone, Serialize, ToSchema)]
pub struct ElectionCandidate {
    pub user_id: String,
    pub full_name: String,
}

#[derive(Debug, Clone, Serialize, ToSchema)]
pub struct ElectionOptionsResponse {
    /// Decisions eligible to record an election, newest first.
    pub decisions: Vec<ElectionDecision>,
    pub candidates: Vec<ElectionCandidate>,
}
