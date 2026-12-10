//! Period and fiscal-year refusal catalogue (RC-1 through RC-10, UX-2, FB-3).
//!
//! Single source of truth for backend refusal codes so every period refusal in
//! the API carries an `RC-N` code with a matching Turkish UI string and
//! offered alternative in Flutter.

use serde::{Deserialize, Serialize};
use std::fmt;

/// Refusal codes from `docs/payments/PERIOD_AND_YEAR_CLOSE_ANALYSIS.md`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum PeriodRefusalCode {
    #[serde(rename = "RC-1")]
    Rc1,
    #[serde(rename = "RC-2")]
    Rc2,
    #[serde(rename = "RC-3")]
    Rc3,
    #[serde(rename = "RC-4")]
    Rc4,
    #[serde(rename = "RC-5")]
    Rc5,
    #[serde(rename = "RC-6")]
    Rc6,
    #[serde(rename = "RC-7")]
    Rc7,
    #[serde(rename = "RC-8")]
    Rc8,
    #[serde(rename = "RC-9")]
    Rc9,
    #[serde(rename = "RC-10")]
    Rc10,
}

impl PeriodRefusalCode {
    pub const ALL: [Self; 10] = [
        Self::Rc1,
        Self::Rc2,
        Self::Rc3,
        Self::Rc4,
        Self::Rc5,
        Self::Rc6,
        Self::Rc7,
        Self::Rc8,
        Self::Rc9,
        Self::Rc10,
    ];

    pub const fn code(self) -> &'static str {
        match self {
            Self::Rc1 => "RC-1",
            Self::Rc2 => "RC-2",
            Self::Rc3 => "RC-3",
            Self::Rc4 => "RC-4",
            Self::Rc5 => "RC-5",
            Self::Rc6 => "RC-6",
            Self::Rc7 => "RC-7",
            Self::Rc8 => "RC-8",
            Self::Rc9 => "RC-9",
            Self::Rc10 => "RC-10",
        }
    }

    /// Returns the governing rule ID (or check range `"C1-C10"` for `RC-10`).
    pub const fn rule_id(self) -> &'static str {
        match self {
            Self::Rc1 | Self::Rc2 | Self::Rc3 | Self::Rc4 => "CL-1",
            Self::Rc5 => "CL-1, RT-1",
            Self::Rc6 => "CL-1, PY-2",
            Self::Rc7 => "RO-1",
            Self::Rc8 => "FY-5",
            Self::Rc9 => "C2",
            Self::Rc10 => "C1-C10",
        }
    }

    /// Formats a backend error message prefixed with the canonical `RC-N:` code.
    pub fn format_conflict(self, detail: impl fmt::Display) -> String {
        format!("{}: {}", self.code(), detail)
    }

    pub fn from_code(raw: &str) -> Option<Self> {
        match raw.trim() {
            "RC-1" => Some(Self::Rc1),
            "RC-2" => Some(Self::Rc2),
            "RC-3" => Some(Self::Rc3),
            "RC-4" => Some(Self::Rc4),
            "RC-5" => Some(Self::Rc5),
            "RC-6" => Some(Self::Rc6),
            "RC-7" => Some(Self::Rc7),
            "RC-8" => Some(Self::Rc8),
            "RC-9" => Some(Self::Rc9),
            "RC-10" => Some(Self::Rc10),
            _ => None,
        }
    }

    /// Extracts an `RC-N` code from an API error string when present.
    pub fn extract_from_message(message: &str) -> Option<Self> {
        let trimmed = message.trim();
        for code in Self::ALL.iter().rev() {
            let prefix = code.code();
            if let Some(rest) = trimmed.strip_prefix(prefix) {
                if rest.is_empty() || rest.starts_with(':') || rest.starts_with(char::is_whitespace)
                {
                    return Some(*code);
                }
            }
        }
        None
    }
}

impl fmt::Display for PeriodRefusalCode {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.code())
    }
}

/// Structured period refusal payload carrying the RC code, rule ID, message,
/// and prefilled alternative action (FB-3).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PeriodRefusal {
    pub code: PeriodRefusalCode,
    pub rule_id: String,
    pub message: String,
    pub alternative_action: String,
}

impl PeriodRefusal {
    pub fn new(
        code: PeriodRefusalCode,
        message: impl Into<String>,
        alternative_action: impl Into<String>,
    ) -> Self {
        Self {
            code,
            rule_id: code.rule_id().to_string(),
            message: message.into(),
            alternative_action: alternative_action.into(),
        }
    }

    pub fn to_conflict_message(&self) -> String {
        format!(
            "{} ({}): {} Alternative: {}.",
            self.code.code(),
            self.rule_id,
            self.message,
            self.alternative_action
        )
    }

    /// Parses a backend conflict message carrying an `RC-1`..`RC-10` code into
    /// a structured [`PeriodRefusal`] for API error envelopes (FB-3).
    pub fn from_message(raw: &str) -> Option<Self> {
        let code = PeriodRefusalCode::extract_from_message(raw)?;
        let (message_part, alternative_action) = match raw.split_once("Alternative:") {
            Some((msg, alt)) => (msg.trim(), alt.trim().trim_end_matches('.')),
            None => (raw.trim(), ""),
        };
        Some(Self {
            code,
            rule_id: code.rule_id().to_string(),
            message: message_part.to_string(),
            alternative_action: alternative_action.to_string(),
        })
    }
}

/// Formats the EC-16 refusal for unit deletion or merge while open debts exist
/// in any non-LOCKED billing period.
pub fn ec_16_unit_delete_or_merge(unit_id: &str, due_id: &str, period: &str) -> String {
    format!(
        "EC-16: Unit {} cannot be deleted or merged while open debt {} exists in non-LOCKED period {}",
        unit_id, due_id, period
    )
}

#[cfg(test)]
mod tests {
    use super::PeriodRefusalCode;

    #[test]
    fn all_ten_refusal_codes_round_trip_and_format_conflicts() {
        assert_eq!(PeriodRefusalCode::ALL.len(), 10);
        for code in PeriodRefusalCode::ALL {
            assert_eq!(PeriodRefusalCode::from_code(code.code()), Some(code));
            let formatted = code.format_conflict("Test detail");
            assert!(formatted.starts_with(code.code()));
            assert_eq!(
                PeriodRefusalCode::extract_from_message(&formatted),
                Some(code)
            );
        }
    }

    #[test]
    fn rc10_is_not_confused_with_rc1() {
        let msg = PeriodRefusalCode::Rc10.format_conflict("2 engel var: C2, C5.");
        assert_eq!(
            PeriodRefusalCode::extract_from_message(&msg),
            Some(PeriodRefusalCode::Rc10)
        );
    }
}
