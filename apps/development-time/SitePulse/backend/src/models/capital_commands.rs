//! Commands that edit or cancel a capital project (#1736).

use chrono::NaiveDate;
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

use super::{AllocationBasis, CapitalProject, CapitalProjectCategory, CreateInstallmentItem};

/// Edit of a capital project; an omitted field keeps its value. After the first
/// accrual the allocation basis is fixed, only due dates of the open
/// installments may be changed and a budget change needs a decision reference.
/// `target_completion_date` can be moved but not cleared, because an omitted or
/// null value keeps the stored date. `decision_reference` is limited to 100
/// characters.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct UpdateCapitalProjectRequest {
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub category: Option<CapitalProjectCategory>,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub total_budget: Option<Decimal>,
    #[serde(default)]
    pub allocation_basis: Option<AllocationBasis>,
    #[serde(default)]
    pub target_start_date: Option<NaiveDate>,
    #[serde(default)]
    pub target_completion_date: Option<NaiveDate>,
    #[serde(default)]
    pub contractor_name: Option<String>,
    #[serde(default)]
    pub contractor_tax_no: Option<String>,
    #[serde(default)]
    pub contractor_iban: Option<String>,
    #[serde(default)]
    pub installments: Option<Vec<CreateInstallmentItem>>,
    #[serde(default)]
    pub decision_reference: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CancelCapitalProjectRequest {
    /// At most 500 characters.
    pub reason: String,
}

impl CapitalProject {
    /// The project without the contractor's tax number and IBAN, which residents
    /// must not receive (#2152). Name, amounts and the collected total stay.
    #[must_use]
    pub fn without_contractor_identifiers(mut self) -> Self {
        self.contractor_tax_no = None;
        self.contractor_iban = None;
        self
    }
}
