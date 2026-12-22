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

/// Where a manual payment would go if it were recorded now. Nothing is written.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManualPaymentPreview {
    pub items: Vec<ManualPaymentPreviewItem>,
    pub advance: Decimal,
}

impl PaymentReceipt {
    /// The role the payer actually has on the unit. `payer_role` names the
    /// debtor whose liabilities were settled; when the receipt was paid on behalf
    /// of that same role, the payer is the unit's other party.
    pub fn payer_relation(&self) -> DebtorType {
        match (self.on_behalf_of_role, self.payer_role) {
            (Some(DebtorType::Tenant), DebtorType::Tenant) => DebtorType::Owner,
            (Some(DebtorType::Owner), DebtorType::Owner) => DebtorType::Tenant,
            (_, role) => role,
        }
    }
}
