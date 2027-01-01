//! Site mode (#1001): simple or standard presentation and defaults.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum SiteMode {
    Simple,
    Standard,
}

impl SiteMode {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Simple => "SIMPLE",
            Self::Standard => "STANDARD",
        }
    }

    pub const fn following_accountant(has_accountant: bool) -> Self {
        if has_accountant {
            Self::Standard
        } else {
            Self::Simple
        }
    }
}

/// What is recorded about one site's mode.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SiteModeState {
    pub mode: SiteMode,
    /// The accountant presence the mode last followed.
    pub accountant_present: bool,
    /// Somebody saved the close policy, so the mode no longer decides auto-close.
    pub auto_close_chosen: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteModeResponse {
    pub mode: SiteMode,
    pub has_accountant: bool,
    /// The auto-close setting in effect, including the simple-mode default.
    pub auto_close_enabled: bool,
    /// False only while a simple-mode site waits for its automatic close.
    pub period_task_due: bool,
    /// Why an enabled automatic close still needs attention, if overdue.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub auto_close_attention: Option<AutoCloseAttention>,
    /// Local date (YYYY-MM-DD) of the next automatic close retry while a
    /// close reminder waits out its three-day notice window.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub auto_close_retry_date: Option<String>,
    /// The caller may switch the mode (PM-1).
    pub can_switch: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum AutoCloseAttention {
    ReminderPending,
    ReopenedPeriod,
    EarlierPeriodStillOpen,
    ReviewChecks,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct UpdateSiteModeRequest {
    pub mode: SiteMode,
}

/// Who caused a switch, for the audit event.
#[derive(Debug, Clone)]
pub struct ModeActor {
    /// `USER` or `SERVICE`.
    pub kind: &'static str,
    pub id: String,
    pub role: Option<String>,
    pub request_id: String,
}

impl ModeActor {
    /// The system applying a change somebody else's request only noticed.
    pub fn service(request_id: &str) -> Self {
        Self {
            kind: "SERVICE",
            id: "site-mode".to_string(),
            role: None,
            request_id: request_id.to_string(),
        }
    }

    pub fn user(id: &str, role: &str, request_id: &str) -> Self {
        Self {
            kind: "USER",
            id: id.to_string(),
            role: Some(role.to_string()),
            request_id: request_id.to_string(),
        }
    }
}
