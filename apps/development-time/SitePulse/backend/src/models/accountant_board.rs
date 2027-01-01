//! Accountant board across assigned sites (UX-7).

use std::collections::BTreeMap;

use chrono::NaiveDate;
use rust_decimal::Decimal;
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
    /// Closed months with an auditor finding that is still open, oldest first.
    #[serde(default)]
    pub open_findings: Vec<String>,
    /// Oldest fiscal year that has ended and is not closed yet.
    pub year_end_due: Option<i32>,
    /// The site's open debt across all months, late fees included.
    pub outstanding: Decimal,
    /// Flats that still owe something.
    pub units_in_debt: u32,
    /// Figures of the oldest open month, the same as the close wizard shows.
    pub month_accrued: Option<Decimal>,
    pub month_collected: Option<Decimal>,
    pub month_outstanding: Option<Decimal>,
    /// Advance (avans) money held across the site's units.
    #[serde(default)]
    pub advance_balance: Decimal,
    /// Open months that have already ended.
    pub months_awaiting_close: u32,
    /// The names of those months, oldest first.
    #[serde(default)]
    pub waiting_periods: Vec<String>,
    /// The day the oldest open month should have been closed by.
    pub close_due_date: Option<NaiveDate>,
    /// The month can be closed and the site screen offers it as a task.
    pub close_available: bool,
    /// Pending exit-advance requests this accountant may approve, or unknown without storage.
    #[serde(default)]
    pub pending_exit_settlements: Option<u32>,
    /// Pending accrual corrections another person asked to approve.
    #[serde(default)]
    pub pending_corrections: u32,
    /// Pending payment reassignment requests another person asked to approve.
    #[serde(default)]
    pub pending_payment_reassignments: u32,
    /// Open debt grouped by billing period name (sums to `outstanding`).
    #[serde(default)]
    pub open_by_month: BTreeMap<String, Decimal>,
}
