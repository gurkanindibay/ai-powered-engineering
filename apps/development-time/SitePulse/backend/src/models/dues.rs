use super::*;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DuesLiability {
    pub id: String,
    pub unit_id: String,
    pub period: String,
    /// Principal owed. Never reduced by payments (see `paid_principal`).
    pub principal_amount: Decimal,
    /// Delay penalty accrued. Never reduced by payments (see `paid_penalty`).
    pub delay_penalty: Decimal,
    /// Outstanding balance: principal + penalty - paid_principal - paid_penalty.
    pub total_amount: Decimal,
    pub due_date: NaiveDate,
    pub status: DebtStatus,
    #[serde(default)]
    pub paid_principal: Decimal,
    #[serde(default)]
    pub paid_penalty: Decimal,
    /// `OWNER` or `TENANT`: who is liable.
    #[serde(default)]
    pub debtor_type: DebtorType,
    #[serde(default)]
    pub expense_type: ExpenseType,
    /// Date up to which `delay_penalty` has been accrued (KMK 20 segmented accrual).
    /// `None` for liabilities that never accrued a segment (legacy rule applies).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub penalty_accrued_through: Option<NaiveDate>,
    /// Days after `due_date` before a late fee applies, fixed when the liability was accrued
    /// (STORY-07-10): a later change of the site's setting never touches it.
    #[serde(default)]
    pub grace_days: u32,
    /// The date the late fee, grace period and aging count from: the later of the period
    /// `due_date` and the date the charge was created (an approved correction counts as created
    /// on its approval date). `None` means the same as `due_date`. FIFO allocation keeps using
    /// `due_date`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub effective_due_date: Option<NaiveDate>,
    /// The person liable for this charge (persons.id in PostgreSQL).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub liable_person_id: Option<i64>,
}

impl DuesLiability {
    /// The date late fees, grace and aging are counted from.
    pub fn fee_due_date(&self) -> NaiveDate {
        self.effective_due_date
            .map_or(self.due_date, |e| e.max(self.due_date))
    }

    /// The effective due date of a charge with period due date `due_date` created on `created_on`.
    pub fn effective_due_date_for(due_date: NaiveDate, created_on: NaiveDate) -> NaiveDate {
        due_date.max(created_on)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AccrueDuesPeriodRequest {
    #[serde(default)]
    pub site_id: String,
    pub period: String,
    /// A typed amount for every unit. Omitted or null: each unit is charged
    /// its share of the operating budget in force, else its house-type tariff.
    /// If provided, it must be positive (> 0); non-positive amounts are rejected.
    #[serde(default)]
    pub amount: Option<Decimal>,
    pub due_date: NaiveDate,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AccrueDuesPeriodResponse {
    pub site_id: String,
    /// The Turkish label derived from the period key, for display.
    pub period: String,
    /// The canonical period key `YYYY-MM`.
    #[serde(default)]
    pub period_key: String,
    pub total_units_accrued: usize,
    pub newly_accrued_units_count: usize,
    pub auto_settled_units_count: usize,
    pub total_amount_accrued: Decimal,
    pub total_amount_offset_from_advance: Decimal,
    pub already_accrued: bool,
    pub message: String,
    /// The operating budget the amounts came from (their legal basis), if any.
    #[serde(default)]
    pub operating_budget_id: Option<String>,
    /// Set when dues were accrued without an operating budget in force (KMK 37).
    #[serde(default)]
    pub legal_basis_warning: Option<String>,
    /// Units that were not accrued, with the reason.
    #[serde(default)]
    pub skipped_units: Vec<String>,
    /// Units that were not accrued because no owner is on record.
    /// Each entry is a display label such as `A Blok D:7`, not a stable
    /// identifier; do not parse it. The format may change.
    #[serde(default)]
    pub units_without_owner: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DuesPeriod {
    pub id: String,
    pub site_id: String,
    pub period_name: String,
    pub due_date: NaiveDate,
    pub status: DuesPeriodStatus,
    #[serde(default)]
    pub review_status: sitepulse_domain::domain::PeriodReviewStatus,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub created_at: Option<chrono::DateTime<chrono::Utc>>,
}

/// Billing period data enriched with the number of units already charged.
/// Period fields remain at the top level of JSON for API compatibility.
#[derive(Debug, Clone, Serialize)]
pub struct DuesPeriodListItem {
    #[serde(flatten)]
    pub period: DuesPeriod,
    pub accrued_units_count: usize,
    pub total_units_count: usize,
    #[serde(default)]
    pub skipped_units_count: usize,
    /// Units without an occupant that month and without an accrual.
    #[serde(default)]
    pub vacant_unaccrued_units_count: usize,
    /// CL-3: an accountant is assigned, so the site manager cannot close.
    #[serde(default)]
    pub accountant_closes: bool,
}

impl std::ops::Deref for DuesPeriodListItem {
    type Target = DuesPeriod;

    fn deref(&self) -> &Self::Target {
        &self.period
    }
}

/// Headline figures for one immutable closing record.
#[derive(Debug, Clone, Serialize)]
pub struct PeriodSnapshotHistory {
    pub snapshot_version: i32,
    pub closed_by: String,
    pub closed_at: chrono::DateTime<chrono::Utc>,
    /// `closed_at` on the site's wall clock, for display (#1810).
    pub closed_at_local: chrono::NaiveDateTime,
    pub accrued: Decimal,
    pub collected: Decimal,
    pub outstanding: Decimal,
    pub corrections: Decimal,
    /// T6: the "what changed" note written when the month was closed again.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub change_note: Option<String>,
}

/// Immutable financial figures captured when a billing period is closed.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DuesPeriodSnapshot {
    pub site_id: String,
    pub period_id: String,
    pub period_key: String,
    pub accrued: Decimal,
    pub collected: Decimal,
    pub outstanding: Decimal,
    pub corrections: Decimal,
    pub per_unit: Vec<DuesPeriodUnitSnapshot>,
    pub trial_balance: TrialBalance,
    pub account_report: DuesPeriodSummary,
    pub journal_entries: Vec<JournalEntryView>,
    pub snapshot_version: i32,
    pub closed_by: String,
    pub closed_at: chrono::DateTime<chrono::Utc>,
    /// Warning checks the closer accepted, with the written reasons captured at close.
    #[serde(default)]
    pub accepted_warnings: Vec<AcceptedCloseWarning>,
    /// T6: the "what changed" note a re-close must carry; absent on first closes.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub change_note: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum CloseCheckSeverity {
    Blocking,
    Warning,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum CloseCheckStatus {
    Passed,
    Warning,
    Blocked,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct CloseCheckResult {
    pub check_id: String,
    pub severity: CloseCheckSeverity,
    pub status: CloseCheckStatus,
    pub message: String,
    pub reason_required: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub accepted_reason: Option<String>,
    /// What a failed check is about: the bank accounts of YC3, as "bank name (IBAN)",
    /// or the ledger differences of YC4.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub accounts: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AcceptedCloseWarning {
    #[serde(default)]
    pub period_id: String,
    pub check_id: String,
    pub reason: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ClosePeriodRequest {
    #[serde(default)]
    pub accepted_warnings: Vec<AcceptedCloseWarning>,
    /// Required when the month is closed again after a reopen.
    #[serde(default)]
    pub change_note: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CloseEvaluation {
    pub period_id: String,
    pub period_key: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub fiscal_year: Option<i32>,
    pub can_close: bool,
    pub checks: Vec<CloseCheckResult>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DuesPeriodUnitSnapshot {
    pub unit_id: String,
    pub accrued: Decimal,
    /// Late fees inside `accrued`; zero for records written before the split.
    #[serde(default)]
    pub late_fees: Decimal,
    pub collected: Decimal,
    pub outstanding: Decimal,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DuesPeriodSummary {
    pub period_id: String,
    pub period_key: String,
    pub status: DuesPeriodStatus,
    #[serde(default)]
    pub review_status: sitepulse_domain::domain::PeriodReviewStatus,
    pub accrued: Decimal,
    pub collected: Decimal,
    pub outstanding: Decimal,
    pub corrections: Decimal,
    pub per_unit: Vec<DuesPeriodUnitSnapshot>,
    /// Flats without a charge when the month was closed; set only in closing
    /// records, and absent in records written before it was captured.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub uncharged_units: Option<Vec<String>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReviewDuesPeriodRequest {
    pub status: sitepulse_domain::domain::PeriodReviewStatus,
    #[serde(default)]
    pub comment: Option<String>,
}

/// A review event, retained across reopens and loaded from the audit trail.
#[derive(Debug, Clone)]
pub struct DuesPeriodReviewRecord {
    pub site_id: String,
    pub period_id: String,
    pub status: String,
    pub reviewer_id: String,
    pub comment: Option<String>,
    pub reviewed_at: chrono::DateTime<chrono::Utc>,
}

/// One audit board member's vote in the current monthly review round (RL-5),
/// stored on the period row so a restart keeps the round. A later vote of the
/// same member replaces it.
#[derive(Debug, Clone)]
pub struct DuesPeriodReviewVote {
    pub site_id: String,
    pub period_id: String,
    pub user_id: String,
    pub target_status: sitepulse_domain::domain::PeriodReviewStatus,
    pub note: Option<String>,
}

/// Live collection figures of one billing period. Unlike the close snapshot, these move when a
/// late payment, a payment reversal or a correction is booked after the period closed.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DuesPeriodCollection {
    pub period_id: String,
    pub period_key: String,
    pub status: DuesPeriodStatus,
    /// Accrued at close (the snapshot) for a closed period, live for an open one.
    pub accrued: Decimal,
    /// Collected up to the close (the snapshot) for a closed period, live for an open one.
    pub collected_by_close: Decimal,
    /// Net payments (receipts minus reversals) issued after the period closed.
    pub collected_after_close: Decimal,
    /// Late fees included in `collected_after_close`.
    pub late_fees_after_close: Decimal,
    /// Net change in booked late fees since the closing snapshot. Cancellations
    /// after close reduce this figure and can also appear in corrections; the
    /// two figures must not be added as independent components. Live, unbooked
    /// estimates are excluded, as in this report's `current_outstanding`.
    #[serde(default)]
    pub charged_late_fees_after_close: Decimal,
    /// Flats of the site that have no accrual in this month.
    #[serde(default)]
    pub uncharged_units: Vec<String>,
    /// Principal of corrections approved after the period closed.
    pub corrections_after_close: Decimal,
    /// What is still owed today, from the liabilities.
    pub current_outstanding: Decimal,
    /// Units that still owe something on this period today.
    pub units_owing: u32,
    /// Share of the accrued amount collected so far, in percent (0 when nothing accrued).
    pub collected_percent: Decimal,
    /// Late fees inside `accrued`; zero when `accrued` comes from a closing snapshot.
    #[serde(default)]
    pub accrued_late_fees: Decimal,
    /// The latest finding an auditor raised on this period.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub finding: Option<PeriodFinding>,
    pub latest_review: Option<PeriodReviewEntry>,
    /// Today's billed, paid and open amounts of each unit.
    #[serde(default)]
    pub per_unit: Vec<PeriodUnitCollection>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PeriodUnitCollection {
    pub unit_label: String,
    pub accrued: Decimal,
    pub collected: Decimal,
    pub outstanding: Decimal,
    /// Late fees inside `accrued` for this unit.
    #[serde(default)]
    pub late_fees: Decimal,
}

/// The latest recorded review of a closed period: who did what, when and why.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PeriodReviewEntry {
    pub status: String,
    pub comment: Option<String>,
    pub author_name: String,
    pub recorded_at: chrono::DateTime<chrono::Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PeriodFinding {
    pub comment: String,
    pub author_name: String,
    pub recorded_at: chrono::DateTime<chrono::Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RequestPeriodReopen {
    pub reason: String,
}

/// Default number of affected units above which a reopen request warns (RO-7, D-5).
pub const DEFAULT_REOPEN_IMPACT_THRESHOLD: u32 = 10;

/// One unit whose already-sent statement a reopen could change.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ReopenImpactUnit {
    pub unit_id: String,
    pub unit_number: i32,
}

/// A month a reopen request would reopen.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ReopenImpactPeriod {
    pub period_id: String,
    pub period_key: String,
}

/// Impact preview shown before a reopen is requested (RO-7, RO-1, RC-7).
/// It never blocks the request: above the threshold it only warns, asks for a
/// written reason and suggests a prior-period adjustment.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ReopenImpactPreview {
    pub period_id: String,
    pub period_key: String,
    /// Later months that are still closed; a reopen of `period_id` alone is refused (RC-7).
    pub later_closed_periods: Vec<ReopenImpactPeriod>,
    /// Months this preview covers (the month, plus the later closed months when asked).
    pub covered_periods: Vec<ReopenImpactPeriod>,
    pub affected_units: Vec<ReopenImpactUnit>,
    pub affected_unit_count: u32,
    pub threshold: u32,
    pub exceeds_threshold: bool,
    /// True above the threshold: the request must carry a written reason.
    pub reason_required: bool,
    /// True above the threshold: a prior-period adjustment is the lighter alternative.
    pub suggest_adjustment: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DecidePeriodReopen {
    pub approve: bool,
    #[serde(default)]
    pub decision_note: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DuesPeriodReopenRequest {
    pub id: String,
    pub site_id: String,
    pub period_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub period_name: Option<String>,
    pub reason: String,
    /// Later closed months reopened by the same approval (RO-1, RC-7).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub additional_period_ids: Vec<String>,
    pub requested_by: String,
    #[serde(default, skip_serializing)]
    pub requested_by_user_id: Option<String>,
    pub requested_at: chrono::DateTime<chrono::Utc>,
    pub status: String,
    /// Set on list responses: the caller filed this request.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub requested_by_caller: Option<bool>,
    /// Set on list responses: the caller may approve or reject this request.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub caller_can_decide: Option<bool>,
    /// Set on list responses: the requester's name, when the account is known.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub requested_by_name: Option<String>,
    /// Set on list responses: the requester's role code.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub requested_by_role: Option<String>,
    #[serde(default)]
    pub decided_by: Option<String>,
    #[serde(default)]
    pub decided_at: Option<chrono::DateTime<chrono::Utc>>,
    #[serde(default)]
    pub decision_note: Option<String>,
    #[serde(default)]
    pub self_approved: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateDuesPeriodRequest {
    #[serde(default)]
    pub site_id: String,
    pub period_name: String,
    pub due_date: NaiveDate,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IndependentUnit {
    pub id: String,
    pub site_id: String,
    pub block_id: String,
    pub unit_number: i32,
    pub floor: i32,
    pub land_share: i32,
    pub owner_user_id: Option<String>,
    pub tenant_user_id: Option<String>,
    #[serde(default)]
    pub virtual_iban: Option<String>,
    #[serde(default)]
    pub house_type: Option<String>,
    /// Monthly dues the manager typed for this unit. It wins over the
    /// house-type tariff; `None` means the house-type tariff applies.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub monthly_tariff_override: Option<Decimal>,
    /// Calendar date the unit was created, used to exclude pre-existing periods.
    #[serde(default)]
    pub created_on: Option<NaiveDate>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Person {
    pub id: i64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub national_id: Option<String>,
    pub full_name: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub phone: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub email: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub person_type: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct User {
    pub id: String,
    pub site_id: String,
    pub full_name: String,
    pub email: String,
    pub phone: String,
    pub password_hash: Option<String>,
    pub role: Role,
    pub must_change_password: bool,
    pub auth_provider: AuthProvider,
    pub google_sub: Option<String>,
    pub avatar_url: Option<String>,
    pub created_at: DateTime<Utc>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub person_id: Option<i64>,
}

impl User {
    /// A person card (`person-<id>`) keeps a role name but cannot sign in or act.
    pub fn is_person_card(&self) -> bool {
        self.id.starts_with("person-")
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Site {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub city: String,
    pub address: String,
    pub slug: String,
    pub status: SiteStatus,
    pub plan_type: PlanType,
    pub license_end_date: NaiveDate,
    /// IANA time zone used for accrual dates (e.g. `Europe/Istanbul`).
    #[serde(default = "default_site_timezone")]
    pub timezone: String,
    /// Whether monthly operational dues are split by occupancy days. Defaults
    /// off to preserve existing full-month accrual until a manager opts in.
    #[serde(default)]
    pub proration_enabled: bool,
    /// Optional automatic period close. Existing and new sites default to off.
    #[serde(default)]
    pub auto_close_enabled: bool,
    #[serde(default = "default_auto_close_day")]
    pub auto_close_day: u8,
    #[serde(default = "default_max_open_periods")]
    pub max_open_periods: u8,
    /// First calendar month of the fiscal year (1 = January, the default).
    #[serde(default = "default_fiscal_year_start_month")]
    pub fiscal_year_start_month: u8,
    /// Start date of the one short fiscal year after a start-month change.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub fiscal_year_start_effective_on: Option<NaiveDate>,
    /// Vergi Kimlik No (10 digits) or the manager's T.C. Kimlik No (11), printed on receipts.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tax_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tax_office: Option<String>,
}

impl Site {
    /// Returns the explicit city, falling back to the last comma segment of `address`.
    pub fn display_city(&self) -> String {
        crate::domain::site_city_or_fallback(&self.city, &self.address)
    }
}

pub fn default_auto_close_day() -> u8 {
    10
}
pub fn default_max_open_periods() -> u8 {
    2
}
pub fn default_fiscal_year_start_month() -> u8 {
    1
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct FiscalYearSettings {
    pub start_month: u8,
    #[serde(default, skip_deserializing, skip_serializing_if = "Option::is_none")]
    pub effective_on: Option<NaiveDate>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FiscalYearRecord {
    pub id: String,
    pub site_id: String,
    pub year: i32,
    pub start_month: u8,
    pub start_date: NaiveDate,
    pub end_date: NaiveDate,
    pub state: sitepulse_domain::domain::FiscalYearState,
    #[serde(default)]
    pub snapshot_voided: bool,
    #[serde(default)]
    pub audit_signature_voided: bool,
    #[serde(default)]
    pub rejection_flag: bool,
}

impl FiscalYearSettings {
    pub fn validate(&self) -> Result<(), &'static str> {
        if !(1..=12).contains(&self.start_month) {
            return Err("Fiscal year start month must be between 1 and 12");
        }
        Ok(())
    }
}

/// Default auditor review interval in months (RL-6: quarterly per KMK 41).
pub const DEFAULT_AUDITOR_REVIEW_INTERVAL_MONTHS: u8 = 3;

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct BillingPeriodClosePolicy {
    pub auto_close_enabled: bool,
    pub auto_close_day: u8,
    pub max_open_periods: u8,
    /// Omitted updates preserve the site's existing interval.
    #[serde(default)]
    pub auditor_review_interval_months: Option<u8>,
}

impl Default for BillingPeriodClosePolicy {
    fn default() -> Self {
        Self {
            auto_close_enabled: false,
            auto_close_day: 10,
            max_open_periods: 2,
            auditor_review_interval_months: None,
        }
    }
}

impl BillingPeriodClosePolicy {
    pub fn validate(&self) -> Result<(), &'static str> {
        if !(4..=28).contains(&self.auto_close_day) {
            return Err("Auto-close day must be between 4 and 28");
        }
        if !(1..=24).contains(&self.max_open_periods) {
            return Err("Maximum open periods must be between 1 and 24");
        }
        if self
            .auditor_review_interval_months
            .is_some_and(|value| !(1..=12).contains(&value))
        {
            return Err("Auditor review interval must be between 1 and 12 months");
        }
        Ok(())
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProrationPolicyRequest {
    pub proration_enabled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProrationPolicyResponse {
    pub site_id: String,
    pub proration_enabled: bool,
}

pub fn default_site_timezone() -> String {
    "Europe/Istanbul".to_string()
}

// DTOs
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AccountTransactionDto {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub amount: Decimal,
    pub date: String,
    pub is_credit: bool,
    /// The row moves the payer's advance onto a debt: no new money came in.
    #[serde(default)]
    pub is_advance_offset: bool,
    /// The receipt issued for this payment (TAH-...), when one exists.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub receipt_number: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ResidentDashboardDto {
    /// The current occupancy state, or null when it could not be checked.
    #[serde(default)]
    pub has_active_household: Option<bool>,
    pub unit_id: String,
    pub site_title: String,
    pub total_debt: Decimal,
    pub is_overdue: bool,
    pub dues: Vec<DuesSummaryDto>,
    /// Latest site announcement; `None` when the site has published none.
    #[serde(default)]
    pub announcement_title: Option<String>,
    #[serde(default)]
    pub announcement_content: Option<String>,
    /// Real number of site announcements (drives the resident badge).
    #[serde(default)]
    pub announcement_count: usize,
    #[serde(default)]
    pub virtual_iban: Option<String>,
    #[serde(default)]
    pub advance_payment: Decimal,
    /// Tenant charges this resident is jointly liable for (KMK 22), kept out of
    /// `total_debt`; zero for site staff.
    #[serde(default)]
    pub jointly_liable_total: Decimal,
    #[serde(default)]
    pub transactions: Vec<AccountTransactionDto>,
    #[serde(default)]
    pub capital_dues: Vec<CapitalDuesSummaryDto>,
    /// Every flat of the site the signed-in resident is tied to, with what they
    /// owe on each; empty when there is only one, and for site staff (#1711).
    #[serde(default)]
    pub my_units: Vec<MyUnitDto>,
}

/// A flat the resident has left but still has their own payment history on.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PastUnitDto {
    pub unit_id: String,
    pub unit_label: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MyUnitDto {
    pub unit_id: String,
    pub block: String,
    pub unit_number: i32,
    pub outstanding: Decimal,
    /// Open tenant charges the resident is jointly liable for on this flat
    /// (KMK 22); never part of `outstanding`.
    #[serde(default)]
    pub jointly_liable: Decimal,
    /// Due date of the resident's oldest own open debt on this flat.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub oldest_due_date: Option<chrono::NaiveDate>,
    pub virtual_iban: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CapitalDuesSummaryDto {
    pub project_id: String,
    pub project_title: String,
    pub outstanding_balance: Decimal,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DuesSummaryDto {
    pub id: String,
    #[serde(default)]
    pub debtor_type: String,
    pub period: String,
    /// State of the month `period` names; absent when the month has no record.
    #[serde(default)]
    pub period_status: Option<super::DuesPeriodStatus>,
    pub principal_amount: Decimal,
    pub delay_penalty: Decimal,
    /// Delay fee already collected on this month.
    #[serde(default)]
    pub paid_penalty: Decimal,
    pub total_amount: Decimal,
    pub due_date: String,
    /// Uses the same calculation date as the returned delay penalty.
    #[serde(default)]
    pub days_overdue: i32,
    pub status: String,
}

// Auth DTOs
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PasswordLoginRequest {
    pub email: String,
    pub password: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GoogleLoginRequest {
    pub id_token: String,
    pub unit_invite_token: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RegisterUserRequest {
    pub full_name: String,
    pub email: String,
    pub password: String,
    pub phone: Option<String>,
    pub unit_invite_token: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChangePasswordRequest {
    pub email: String,
    pub current_password: String,
    pub new_password: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AuthResponse {
    pub refresh_token: String,
    pub access_token: String,
    pub token_type: String,
    pub expires_in: i64,
    pub user: UserSummary,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UserSummary {
    pub id: String,
    pub full_name: String,
    pub email: String,
    pub phone: String,
    pub role: Role,
    pub site_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub site_name: Option<String>,
    pub unit_id: String,
    #[serde(default)]
    pub unit_is_historical: bool,
    pub avatar_url: Option<String>,
    pub auth_provider: AuthProvider,
    pub must_change_password: bool,
    pub permissions: Vec<Permission>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UserProfileResponse {
    pub id: String,
    pub full_name: String,
    pub email: String,
    pub phone: String,
    pub role: Role,
    pub site_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub site_name: Option<String>,
    pub unit_id: String,
    #[serde(default)]
    pub unit_is_historical: bool,
    pub avatar_url: Option<String>,
    pub auth_provider: AuthProvider,
    pub must_change_password: bool,
    pub permissions: Vec<Permission>,
    pub permission_descriptions: Vec<String>,
}

// SaaS DTOs
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RegisterSiteRequest {
    pub site_name: String,
    #[serde(default)]
    pub city: Option<String>,
    pub address: String,
    pub site_admin_full_name: String,
    pub site_admin_email: String,
    pub site_admin_phone: String,
    pub plan_type: Option<String>,
    #[serde(default)]
    pub blocks: Option<Vec<String>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct UpdateSiteRequest {
    pub site_name: Option<String>,
    #[serde(default)]
    pub city: Option<String>,
    pub address: Option<String>,
    pub status: Option<String>,
    pub plan_type: Option<String>,
    pub site_admin_full_name: Option<String>,
    pub site_admin_email: Option<String>,
    pub site_admin_phone: Option<String>,
    #[serde(default)]
    pub blocks: Option<Vec<String>>,
    /// Issuer tax id printed on receipts (10 or 11 digits); an empty string clears it.
    #[serde(default)]
    pub tax_id: Option<String>,
    #[serde(default)]
    pub tax_office: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteRegistrationResponse {
    pub site_id: String,
    pub site_name: String,
    #[serde(default)]
    pub city: String,
    pub slug: String,
    pub status: SiteStatus,
    pub plan_type: PlanType,
    pub admin_user_id: String,
    pub admin_full_name: String,
    pub admin_email: String,
    pub temporary_password: String,
    /// When the one-time password stops working.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub temporary_password_expires_at: Option<DateTime<Utc>>,
    pub must_change_password: bool,
    pub created_at: DateTime<Utc>,
    #[serde(default)]
    pub blocks: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteAdminPasswordResetResponse {
    pub site_id: String,
    pub site_name: String,
    pub admin_user_id: String,
    pub admin_full_name: String,
    pub admin_email: String,
    pub temporary_password: String,
    /// When the one-time password stops working.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub temporary_password_expires_at: Option<DateTime<Utc>>,
    pub must_change_password: bool,
    pub renewed_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SaasSiteSummaryDto {
    pub site_id: String,
    pub site_name: String,
    pub slug: String,
    #[serde(default)]
    pub city: String,
    pub address: String,
    pub status: SiteStatus,
    pub plan_type: PlanType,
    pub license_end_date: NaiveDate,
    pub total_units: i32,
    /// All-time accrued principal, cancelled accruals excluded.
    pub monthly_dues_volume: Decimal,
    /// Principal collected against `monthly_dues_volume`.
    pub collected_amount: Decimal,
    /// Unpaid principal whose due date has passed.
    pub overdue_amount: Decimal,
    pub primary_manager_name: String,
    pub primary_manager_email: String,
    pub primary_manager_phone: String,
    /// True until the manager replaces the temporary password; None without a manager.
    pub primary_manager_must_change_password: Option<bool>,
    /// Expiry of the manager's temporary password while it is still pending.
    pub primary_manager_temporary_password_expires_at: Option<DateTime<Utc>>,
    /// Whether that temporary password has expired; None without an expiry.
    pub primary_manager_temporary_password_expired: Option<bool>,
    /// When the site was created; shown to tell similarly named sites apart.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub created_at: Option<DateTime<Utc>>,
    #[serde(default)]
    pub blocks: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BlockDto {
    pub id: String,
    pub site_id: String,
    pub block_name: String,
    pub total_floors: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateBlockRequest {
    pub block_name: String,
    #[serde(default)]
    pub total_floors: Option<i32>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateUnitsRequest {
    pub block_name: String,
    #[serde(default)]
    pub unit_number: Option<i32>,
    #[serde(default)]
    pub start_unit: Option<i32>,
    #[serde(default)]
    pub end_unit: Option<i32>,
    #[serde(default)]
    pub unit_numbers: Option<Vec<i32>>,
    #[serde(default)]
    pub floor: Option<i32>,
    #[serde(default)]
    pub land_share: Option<i32>,
    #[serde(default)]
    pub house_type: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitDto {
    pub id: String,
    pub site_id: String,
    pub block_id: String,
    pub block_name: String,
    pub unit_number: i32,
    pub floor: i32,
    pub label: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub owner_person_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tenant_person_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub virtual_iban: Option<String>,
    pub occupancy_status: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SaasGlobalStatsDto {
    pub total_sites: usize,
    pub active_sites: usize,
    pub total_units: usize,
    /// All-time accrued principal, cancelled accruals excluded.
    pub monthly_collection_volume: Decimal,
    pub collected_amount: Decimal,
    pub overdue_amount: Decimal,
}

// Site Admin DTOs
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HouseTypeTariff {
    pub id: String,
    pub site_id: String,
    pub type_name: String,
    pub dues_amount: Decimal,
    #[serde(default)]
    pub description: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateHouseTypeRequest {
    pub type_name: String,
    pub dues_amount: Decimal,
    #[serde(default)]
    pub description: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RegisterHomeOwnerRequest {
    pub block: String,
    pub unit_no: i32,
    pub floor: i32,
    /// Preferred: the owner as an existing card or a new one. Needs an email and
    /// phone on the card; replaces the `owner_full_name`, `email` and `phone` fields.
    #[serde(default)]
    pub owner: Option<PersonRef>,
    /// Preferred: the tenant as an existing card or a new one.
    #[serde(default)]
    pub tenant: Option<PersonRef>,
    /// Household members joining the registered unit's occupancy.
    #[serde(default)]
    pub members: Vec<RegisterMemberRef>,
    #[serde(default)]
    pub owner_full_name: String,
    #[serde(default)]
    pub email: String,
    #[serde(default)]
    pub phone: String,
    #[serde(default)]
    pub tenant_full_name: Option<String>,
    #[serde(default)]
    pub tenant_email: Option<String>,
    #[serde(default)]
    pub tenant_phone: Option<String>,
    pub land_share: Option<String>,
    pub monthly_dues: Option<Decimal>,
    #[serde(default)]
    pub house_type: Option<String>,
    pub is_resident: bool,
    #[serde(default)]
    pub role: Option<String>,
}

/// A household member given by person reference when a unit is registered.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RegisterMemberRef {
    pub person: PersonRef,
    #[serde(default)]
    pub relationship: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UpdateHomeOwnerRequest {
    pub owner_full_name: Option<String>,
    pub email: Option<String>,
    pub phone: Option<String>,
    pub tenant_full_name: Option<String>,
    pub tenant_email: Option<String>,
    pub tenant_phone: Option<String>,
    pub remove_tenant: Option<bool>,
    pub house_type: Option<String>,
    pub monthly_dues: Option<Decimal>,
    pub land_share: Option<String>,
    pub is_resident: Option<bool>,
}
