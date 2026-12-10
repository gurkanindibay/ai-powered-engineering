//! Accountant board across assigned sites (UX-7).

use chrono::NaiveDate;
use serde::{Deserialize, Serialize};

/// Where the oldest open month of a site stands.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum AccountantChecklistStatus {
    /// A close check fails.
    Blocked,
    /// The month has ended and can be closed; warnings still need reasons.
    Ready,
    /// The month has not ended yet.
    InProgress,
    /// The site has no open month.
    UpToDate,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AccountantBoardRow {
    pub site_id: String,
    pub site_name: String,
    /// Oldest open month: the one to close next.
    pub period_id: Option<String>,
    pub period_name: Option<String>,
    pub checklist_status: AccountantChecklistStatus,
    pub blocked_checks: Vec<String>,
    pub warning_count: u32,
    /// Set while the site's automatic close will still act on the month.
    pub auto_close_date: Option<NaiveDate>,
    /// Days past the site's close day of the following month.
    pub days_overdue: i64,
    pub waiting_for_auditor: bool,
    /// Oldest fiscal year that has ended and is not closed yet.
    pub year_end_due: Option<i32>,
}
