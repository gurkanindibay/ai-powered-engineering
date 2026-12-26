//! Opening balances of a site that joins mid-year (SPEC-010, #1739).

use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

use super::DebtorType;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum OpeningStatus {
    Draft,
    Confirmed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum OpeningLineKind {
    /// An earlier debt of a flat.
    Debt,
    /// Money the flat paid ahead; it becomes an advance.
    Credit,
}

/// One flat's earlier debt or credit.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct OpeningLine {
    pub unit_id: String,
    pub debtor_type: DebtorType,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub liable_person_id: Option<i64>,
    pub kind: OpeningLineKind,
    /// Original month (`YYYY-MM`); required for a debt.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub period_key: Option<String>,
    /// Original due date; required for a debt.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub due_date: Option<NaiveDate>,
    /// Remaining principal of a debt, or the amount of a credit.
    pub principal: Decimal,
    /// Late fee earned before the opening date.
    #[serde(default)]
    pub late_fee: Decimal,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
    /// The liability a confirmed debt line created.
    #[serde(default, skip_serializing_if = "Option::is_none", skip_deserializing)]
    pub due_id: Option<String>,
    /// Database row of a loaded line; never part of the API.
    #[serde(skip)]
    pub line_id: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SiteOpening {
    pub site_id: String,
    pub opening_date: NaiveDate,
    pub status: OpeningStatus,
    pub cash: Decimal,
    pub bank: Decimal,
    pub reserve: Decimal,
    pub vendor_payables: Decimal,
    pub lines: Vec<OpeningLine>,
    pub confirmed_by: Option<String>,
    pub confirmed_at: Option<DateTime<Utc>>,
}

/// The draft a manager saves; it replaces the previous draft.
#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct SaveOpeningRequest {
    pub opening_date: NaiveDate,
    #[serde(default)]
    pub cash: Decimal,
    #[serde(default)]
    pub bank: Decimal,
    #[serde(default)]
    pub reserve: Decimal,
    #[serde(default)]
    pub vendor_payables: Decimal,
    #[serde(default)]
    pub lines: Vec<OpeningLine>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpeningFiscalYear {
    pub year: i32,
    pub start_date: NaiveDate,
    pub end_date: NaiveDate,
}

/// A flat opening balances can be entered for. Carries no personal data, so every
/// finance reader may see it.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpeningUnit {
    pub unit_id: String,
    pub block: String,
    pub unit_number: i32,
    /// A tenant is on record, so a debt or credit may belong to the tenant.
    pub has_tenant: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpeningBalanceView {
    /// The site's fiscal year start month, to preview the first year.
    pub fiscal_year_start_month: u32,
    /// The site's flats.
    pub units: Vec<OpeningUnit>,
    /// `None` until a draft is saved.
    pub opening: Option<SiteOpening>,
    /// The first fiscal year the opening date gives.
    pub first_year: Option<OpeningFiscalYear>,
    /// Debts including earlier late fees.
    pub total_debts: Decimal,
    pub total_credits: Decimal,
}
