use super::*;

/// Payer's designation of the liabilities a payment settles (TBK 101).
#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct PaymentDesignation {
    #[serde(default)]
    pub due_ids: Vec<String>,
    #[serde(default)]
    pub periods: Vec<String>,
    #[serde(default)]
    pub expense_type: Option<String>,
    /// Allocate the entire payment only to the selected open debts.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub exact: bool,
}

impl PaymentDesignation {
    pub fn is_empty(&self) -> bool {
        !self.exact
            && self.due_ids.is_empty()
            && self.periods.is_empty()
            && self.expense_type.is_none()
    }

    /// Turkish wording recorded on the ledger entry; debt ids are left out.
    pub fn describe(&self) -> String {
        let mut parts = Vec::new();
        if !self.periods.is_empty() {
            parts.push(self.periods.join(", "));
        }
        if !self.due_ids.is_empty() {
            parts.push(format!("{} borç kalemi", self.due_ids.len()));
        }
        if let Some(e) = &self.expense_type {
            parts.push(
                match e.as_str() {
                    "CAPITAL_DUES" => "Demirbaş aidatı",
                    "OPERATIONAL_DUES" => "İşletme aidatı",
                    _ => "Aidat",
                }
                .to_string(),
            );
        }
        parts.join("; ")
    }
}

#[cfg(test)]
mod designation_wording_tests {
    use super::PaymentDesignation;

    #[test]
    fn designation_is_described_in_turkish_without_debt_ids() {
        let designation = PaymentDesignation {
            due_ids: vec!["42".into()],
            periods: vec!["Eylül 2026".into()],
            expense_type: Some("OPERATIONAL_DUES".into()),
            exact: false,
        };
        assert_eq!(
            designation.describe(),
            "Eylül 2026; 1 borç kalemi; İşletme aidatı"
        );
    }
}
