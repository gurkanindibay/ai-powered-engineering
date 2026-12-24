//! One unit's row in the site overview.

use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteFlatStatusDto {
    pub id: String,
    pub block: String,
    pub unit_no: i32,
    pub resident_name: String,
    /// The flat already has an owner on record, so an owner application for it
    /// is refused; `owner_name` is empty when that owner has no login.
    #[serde(default)]
    pub has_owner: bool,
    #[serde(default)]
    pub owner_name: String,
    pub amount_due: Decimal,
    pub billed_amount: Decimal,
    pub collected_amount: Decimal,
    pub days_overdue: i32,
    pub is_paid: bool,
    pub paid_date_str: Option<String>,
    pub virtual_iban: Option<String>,
    pub advance_balance: Decimal,
    /// Unpaid debt from periods before the selected one.
    #[serde(default)]
    pub older_debt: Decimal,
    /// Debtor roles (`OWNER`, `TENANT`) with overdue debt in any period.
    #[serde(default)]
    pub overdue_debtor_types: Vec<String>,
    #[serde(default)]
    pub registered_payer_names: Vec<String>,
    #[serde(default)]
    pub house_type: Option<String>,
    #[serde(default)]
    pub collectable_due_ids: std::collections::BTreeMap<String, Vec<String>>,
}
