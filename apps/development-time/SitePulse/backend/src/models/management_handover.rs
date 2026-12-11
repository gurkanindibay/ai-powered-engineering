//! Handover of a management term and its acknowledgements (#1010, TM-6, TM-8).

use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

/// Why the management changed.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum HandoverKind {
    /// Recorded with the year-end assembly decision (Y4, Y6). The year closes.
    YearEnd,
    /// A mid-term change (TM-8). The year stays open.
    Interim,
}

impl HandoverKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::YearEnd => "YEAR_END",
            Self::Interim => "INTERIM",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "YEAR_END" => Some(Self::YearEnd),
            "INTERIM" => Some(Self::Interim),
            _ => None,
        }
    }
}

/// Which manager of the change a person acknowledges for.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum HandoverSide {
    Outgoing,
    Incoming,
}

impl HandoverSide {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Outgoing => "OUTGOING",
            Self::Incoming => "INCOMING",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "OUTGOING" => Some(Self::Outgoing),
            "INCOMING" => Some(Self::Incoming),
            _ => None,
        }
    }
}

/// A unit that owes money on the handover date.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, ToSchema)]
pub struct HandoverDebtor {
    pub unit_id: String,
    pub unit_label: String,
    #[schema(value_type = String)]
    pub balance: Decimal,
    #[schema(value_type = Option<String>, format = Date)]
    pub oldest_due_date: Option<NaiveDate>,
    pub days_overdue: i64,
}

/// An advance (avans) a unit holds with the site.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, ToSchema)]
pub struct HandoverAdvance {
    pub unit_id: String,
    pub unit_label: String,
    #[schema(value_type = String)]
    pub amount: Decimal,
}

/// A record the incoming manager takes over unfinished.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, ToSchema)]
pub struct HandoverItem {
    pub id: i64,
    pub unit_id: Option<String>,
    pub unit_label: Option<String>,
    /// What the record is about: an invoice number, a period, a reason. Empty
    /// for a payment plan, which is described by its debts and `installments`.
    pub reference: String,
    /// The number of installments of a payment plan, for the client to word.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub installments: Option<i32>,
    pub status: String,
    #[schema(value_type = Option<String>)]
    pub amount: Option<Decimal>,
}

/// A document the incoming manager receives.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, ToSchema)]
pub struct HandoverDocument {
    /// `DECISION`, `EXPENSE_DOCUMENT` or `AUDIT_REPORT`.
    pub kind: String,
    pub reference: String,
    pub title: String,
    #[schema(value_type = Option<String>, format = Date)]
    pub date: Option<NaiveDate>,
}

/// The books and open work frozen for the handover (TM-6).
///
/// Cash, bank, debts and advances are the ledger on `as_of`, so a handover
/// recorded after its date still shows the figures of that day. The open work
/// lists are what is open when the handover is recorded: the books keep no
/// history of their status.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, ToSchema)]
pub struct HandoverSnapshot {
    #[schema(value_type = String, format = Date)]
    pub as_of: NaiveDate,
    #[schema(value_type = String, format = DateTime)]
    pub captured_at: DateTime<Utc>,
    #[schema(value_type = String)]
    pub cash_balance: Decimal,
    #[schema(value_type = String)]
    pub bank_balance: Decimal,
    #[schema(value_type = String)]
    pub advances_total: Decimal,
    pub open_debts: Vec<HandoverDebtor>,
    pub advances: Vec<HandoverAdvance>,
    pub pending_corrections: Vec<HandoverItem>,
    pub disputes: Vec<HandoverItem>,
    pub collection_cases: Vec<HandoverItem>,
    pub payment_plans: Vec<HandoverItem>,
    pub expenses_awaiting_approval: Vec<HandoverItem>,
    pub documents: Vec<HandoverDocument>,
}

/// A manager who must acknowledge a handover.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, ToSchema)]
pub struct HandoverParty {
    pub user_id: String,
    /// Filled in when the handover is read.
    #[serde(default)]
    pub full_name: String,
    pub side: HandoverSide,
    #[schema(value_type = Option<String>, format = DateTime)]
    pub acknowledged_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, ToSchema)]
pub struct ManagementHandover {
    pub id: i64,
    pub site_id: String,
    pub kind: HandoverKind,
    /// The fiscal year the handover closes (`YEAR_END`) or falls in.
    pub fiscal_year: Option<i32>,
    #[schema(value_type = String, format = Date)]
    pub handover_date: NaiveDate,
    pub decision_number: i32,
    pub snapshot: HandoverSnapshot,
    pub parties: Vec<HandoverParty>,
    pub recorded_by: String,
    #[schema(value_type = String, format = DateTime)]
    pub recorded_at: DateTime<Utc>,
}

impl ManagementHandover {
    /// Everyone named on it has acknowledged. A side with nobody on it, as at
    /// the first election of a site, has nothing to acknowledge.
    pub fn is_acknowledged(&self) -> bool {
        self.parties.iter().all(|p| p.acknowledged_at.is_some())
    }
}

#[derive(Debug, Clone, Serialize, ToSchema)]
pub struct ManagementHandoverView {
    #[serde(flatten)]
    pub handover: ManagementHandover,
    pub acknowledged: bool,
}

#[derive(Debug, Clone, Serialize, ToSchema)]
pub struct ManagementHandoversResponse {
    pub handovers: Vec<ManagementHandoverView>,
}
