use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

use super::{DebtorType, ExpenseType, PaymentReceipt};

/// One open liability of the unit in a manual-payment preview.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManualPaymentPreviewItem {
    pub due_id: String,
    pub period: String,
    pub expense_type: ExpenseType,
    pub debtor_type: DebtorType,
    pub applied_principal: Decimal,
    pub applied_penalty: Decimal,
    pub remaining: Decimal,
}

/// What one debtor of a unit owes on a given date.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DebtQuoteItem {
    pub unit_id: String,
    pub debtor_type: DebtorType,
    pub principal: Decimal,
    pub delay_fee: Decimal,
    pub total: Decimal,
}

/// Open debt per unit and debtor as of the date a bank transfer would be booked.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DebtQuote {
    pub as_of: chrono::NaiveDate,
    pub items: Vec<DebtQuoteItem>,
}

/// Where a manual payment would go if it were recorded now. Nothing is written.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManualPaymentPreview {
    pub items: Vec<ManualPaymentPreviewItem>,
    pub advance: Decimal,
    /// Part of the amount above what the selected debts owe on the payment
    /// date. Recording such an amount is refused.
    #[serde(default)]
    pub excess: Decimal,
}

/// Read-only estimate of the replacement payment. Allocation may change before approval.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PaymentReassignmentPreview {
    #[serde(flatten)]
    pub allocation: ManualPaymentPreview,
    pub may_change: bool,
}

impl PaymentReceipt {
    /// The role the payer actually has on the unit. `payer_role` names the
    /// debtor whose liabilities were settled; when the receipt was paid on behalf
    /// of that same role, the payer is the unit's other party. A debtor named
    /// without a role means the payer is neither party (`None`).
    pub fn payer_relation(&self) -> Option<DebtorType> {
        if self.on_behalf_of_name.is_some() && self.on_behalf_of_role.is_none() {
            return None;
        }
        Some(match (self.on_behalf_of_role, self.payer_role) {
            (Some(DebtorType::Tenant), DebtorType::Tenant) => DebtorType::Owner,
            (Some(DebtorType::Owner), DebtorType::Owner) => DebtorType::Tenant,
            (_, role) => role,
        })
    }
}
