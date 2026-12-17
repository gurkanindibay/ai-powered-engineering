//! Typed error values shared by finance repositories, domain rules, and services.

#[derive(Debug, thiserror::Error)]
pub enum AccrualConflict {
    #[error("cannot accrue into a closed billing period")]
    ClosedPeriod,
    #[error("cannot accrue into an earlier billing period after a later period is closed")]
    EarlierPeriodAfterClosed,
}

/// Why a SPEC-009 operation was refused; handlers map it to an HTTP status.
#[derive(Debug, Clone, PartialEq, thiserror::Error)]
pub enum FinanceError {
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Invalid(String),
    /// The request conflicts with the record's state or a legal rule (409).
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    Forbidden(String),
    #[error("{0}")]
    StepUp(String),
    #[error("{0}")]
    Unavailable(String),
}

impl From<super::reopen_approval::ReopenApprovalError> for FinanceError {
    fn from(error: super::reopen_approval::ReopenApprovalError) -> Self {
        use super::reopen_approval::ReopenApprovalError;
        match error {
            ReopenApprovalError::StepUpRequired => Self::StepUp(error.to_string()),
            ReopenApprovalError::AuditorRequired
            | ReopenApprovalError::FourEyesRequired
            | ReopenApprovalError::ManagerRequired => Self::Forbidden(error.to_string()),
        }
    }
}

pub type FinanceResult<T> = Result<T, FinanceError>;

impl From<Box<dyn std::error::Error + Send + Sync>> for FinanceError {
    fn from(e: Box<dyn std::error::Error + Send + Sync>) -> Self {
        FinanceError::Unavailable(format!("The change was not saved: {}", e))
    }
}

pub fn invalid(message: impl Into<String>) -> FinanceError {
    FinanceError::Invalid(message.into())
}

pub fn conflict(message: impl Into<String>) -> FinanceError {
    FinanceError::Conflict(message.into())
}

pub fn not_found(message: impl Into<String>) -> FinanceError {
    FinanceError::NotFound(message.into())
}
