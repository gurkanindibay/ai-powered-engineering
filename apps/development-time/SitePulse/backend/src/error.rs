//! Standardized API error handling and wire envelopes for SitePulse backend.
use axum::{
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
pub use sitepulse_http::{ErrorBody, ErrorEnvelope};

/// Unified application error taxonomy.
#[derive(Debug, thiserror::Error)]
pub enum AppError {
    #[error("Validation error: {0}")]
    Validation(String, Option<serde_json::Value>),

    #[error("{0}")]
    InvalidInvitation(String),

    /// A validation rejection with a stable machine-readable code.
    #[error("Validation error: {1}")]
    CodedValidation(&'static str, String),

    #[error("Resource not found: {0}")]
    NotFound(String),

    #[error("Conflict: {0}")]
    Conflict(String),

    /// A conflict with a stable machine-readable code and structured details.
    #[error("Conflict: {1}")]
    CodedConflict(&'static str, String, serde_json::Value),

    #[error("Authentication required: {0}")]
    Unauthorized(String),

    #[error("Permission denied: {0}")]
    Forbidden(String),

    #[error("Business rule violation: {0}")]
    BusinessRule(String),

    #[error("Too many requests")]
    RateLimited,

    #[error("Service unavailable: {0}")]
    Unavailable(String),

    #[error("Internal server error: {0}")]
    Internal(String),

    #[error("Database error")]
    Database(#[from] tokio_postgres::Error),
}

pub type AppResult<T> = Result<T, AppError>;

impl AppError {
    pub fn validation(msg: impl Into<String>) -> Self {
        Self::Validation(msg.into(), None)
    }

    pub fn validation_with_details(msg: impl Into<String>, details: serde_json::Value) -> Self {
        Self::Validation(msg.into(), Some(details))
    }

    pub fn not_found(msg: impl Into<String>) -> Self {
        Self::NotFound(msg.into())
    }

    pub fn conflict(msg: impl Into<String>) -> Self {
        Self::Conflict(msg.into())
    }

    pub fn coded_conflict(
        code: &'static str,
        msg: impl Into<String>,
        details: serde_json::Value,
    ) -> Self {
        Self::CodedConflict(code, msg.into(), details)
    }

    pub fn forbidden(msg: impl Into<String>) -> Self {
        Self::Forbidden(msg.into())
    }

    pub fn unauthorized(msg: impl Into<String>) -> Self {
        Self::Unauthorized(msg.into())
    }

    pub fn business_rule(msg: impl Into<String>) -> Self {
        Self::BusinessRule(msg.into())
    }

    pub fn unavailable(msg: impl Into<String>) -> Self {
        Self::Unavailable(msg.into())
    }

    pub fn internal(msg: impl Into<String>) -> Self {
        Self::Internal(msg.into())
    }
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        let trace_id = crate::audit::current_request_id()
            .unwrap_or_else(|| format!("req-{}", uuid::Uuid::new_v4()));
        let timestamp = chrono::Utc::now();

        let (status, code, client_message, details) = match self {
            AppError::InvalidInvitation(msg) => (
                StatusCode::BAD_REQUEST,
                "INVALID_INVITATION".to_string(),
                msg,
                None,
            ),
            AppError::CodedValidation(code, msg) => {
                tracing::warn!(trace_id = %trace_id, code, "Coded validation rejection");
                (StatusCode::BAD_REQUEST, code.to_string(), msg, None)
            }
            AppError::Validation(msg, details) => {
                tracing::warn!(trace_id = %trace_id, error = %msg, "Validation rejection");
                (
                    StatusCode::BAD_REQUEST,
                    "VALIDATION_FAILED".to_string(),
                    msg,
                    details,
                )
            }
            AppError::NotFound(msg) => {
                tracing::warn!(trace_id = %trace_id, error = %msg, "Resource not found");
                (
                    StatusCode::NOT_FOUND,
                    "RESOURCE_NOT_FOUND".to_string(),
                    msg,
                    None,
                )
            }
            AppError::Conflict(msg) => {
                tracing::warn!(trace_id = %trace_id, error = %msg, "Conflict rejection");
                if let Some(refusal) =
                    crate::domain::period_refusal::PeriodRefusal::from_message(&msg)
                {
                    (
                        StatusCode::CONFLICT,
                        refusal.code.code().to_string(),
                        msg,
                        serde_json::to_value(&refusal).ok(),
                    )
                } else {
                    (StatusCode::CONFLICT, "CONFLICT".to_string(), msg, None)
                }
            }
            AppError::CodedConflict(code, msg, details) => {
                tracing::warn!(trace_id = %trace_id, code, "Coded conflict rejection");
                (StatusCode::CONFLICT, code.to_string(), msg, Some(details))
            }
            AppError::Unauthorized(msg) => {
                tracing::warn!(trace_id = %trace_id, error = %msg, "Authentication required");
                (
                    StatusCode::UNAUTHORIZED,
                    "AUTHENTICATION_REQUIRED".to_string(),
                    msg,
                    None,
                )
            }
            AppError::Forbidden(msg) => {
                tracing::warn!(trace_id = %trace_id, error = %msg, "Permission denied");
                (
                    StatusCode::FORBIDDEN,
                    "PERMISSION_DENIED".to_string(),
                    msg,
                    None,
                )
            }
            AppError::BusinessRule(msg) => {
                tracing::warn!(trace_id = %trace_id, error = %msg, "Business rule violation");
                (
                    StatusCode::UNPROCESSABLE_ENTITY,
                    "BUSINESS_RULE_VIOLATION".to_string(),
                    msg,
                    None,
                )
            }
            AppError::RateLimited => {
                tracing::warn!(trace_id = %trace_id, "Rate limit exceeded");
                (
                    StatusCode::TOO_MANY_REQUESTS,
                    "RATE_LIMITED".to_string(),
                    "Too many authentication attempts. Please wait before retrying.".to_string(),
                    None,
                )
            }
            AppError::Unavailable(msg) => {
                tracing::warn!(trace_id = %trace_id, error = %msg, "Service unavailable");
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    "SERVICE_UNAVAILABLE".to_string(),
                    msg,
                    None,
                )
            }
            AppError::Internal(msg) => {
                tracing::error!(trace_id = %trace_id, error = %msg, "Internal server error occurred");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "INTERNAL_SERVER_ERROR".to_string(),
                    "An internal server error occurred.".to_string(),
                    None,
                )
            }
            AppError::Database(err) => {
                tracing::error!(trace_id = %trace_id, error = ?err, "Database persistence error occurred");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "DATABASE_ERROR".to_string(),
                    "A data persistence error occurred.".to_string(),
                    None,
                )
            }
        };

        let body = ErrorEnvelope {
            error: ErrorBody {
                code,
                message: client_message,
                details,
                trace_id: trace_id.clone(),
                timestamp,
            },
        };

        let mut res = (status, Json(body)).into_response();
        if let Ok(value) = axum::http::HeaderValue::from_str(&trace_id) {
            res.headers_mut()
                .insert(axum::http::HeaderName::from_static("x-request-id"), value);
        }
        if status == StatusCode::UNAUTHORIZED {
            res.headers_mut().insert(
                axum::http::header::WWW_AUTHENTICATE,
                axum::http::HeaderValue::from_static("Bearer"),
            );
        }
        if status == StatusCode::TOO_MANY_REQUESTS {
            res.headers_mut().insert(
                axum::http::header::RETRY_AFTER,
                axum::http::HeaderValue::from_static("60"),
            );
        }
        res
    }
}

impl From<crate::authorization::SecurityError> for AppError {
    fn from(err: crate::authorization::SecurityError) -> Self {
        use crate::authorization::SecurityError;
        match err {
            SecurityError::Misconfigured => AppError::Internal(err.to_string()),
            SecurityError::Unauthenticated => AppError::Unauthorized(err.to_string()),
            SecurityError::Forbidden | SecurityError::PasswordChange | SecurityError::StepUp => {
                AppError::Forbidden(err.to_string())
            }
            SecurityError::NotFound => AppError::NotFound(err.to_string()),
            SecurityError::BadRequest | SecurityError::RegistrationBeforeVacancy(_) => {
                AppError::Validation(err.to_string(), None)
            }
            SecurityError::Unavailable => AppError::Unavailable(err.to_string()),
            SecurityError::Conflict => AppError::Conflict(err.to_string()),
            SecurityError::RegistrationPersonNameMismatch => AppError::coded_conflict(
                "REGISTRATION_PERSON_NAME_MISMATCH",
                err.to_string(),
                serde_json::Value::Null,
            ),
            SecurityError::RegistrationOwnerRequired => AppError::coded_conflict(
                "REGISTRATION_OWNER_REQUIRED",
                err.to_string(),
                serde_json::Value::Null,
            ),
            SecurityError::RegistrationInvalidUnit => AppError::coded_conflict(
                "REGISTRATION_INVALID_UNIT",
                err.to_string(),
                serde_json::Value::Null,
            ),
            SecurityError::RateLimited => AppError::RateLimited,
        }
    }
}

impl From<crate::services::finance_common::FinanceError> for AppError {
    fn from(err: crate::services::finance_common::FinanceError) -> Self {
        use crate::services::finance_common::FinanceError;
        match err {
            FinanceError::NotFound(msg) => AppError::NotFound(msg),
            FinanceError::Invalid(msg) => AppError::Validation(msg, None),
            FinanceError::Conflict(msg) => AppError::Conflict(msg),
            FinanceError::Forbidden(msg) | FinanceError::StepUp(msg) => AppError::Forbidden(msg),
            FinanceError::Unavailable(msg) => AppError::Unavailable(msg),
        }
    }
}

impl From<crate::services::receipt_document::DocumentError> for AppError {
    fn from(err: crate::services::receipt_document::DocumentError) -> Self {
        AppError::Internal(err.to_string())
    }
}

impl From<crate::services::kuveyt_turk_service::KuveytTurkError> for AppError {
    fn from(err: crate::services::kuveyt_turk_service::KuveytTurkError) -> Self {
        use crate::services::kuveyt_turk_service::KuveytTurkError;
        match err {
            KuveytTurkError::ClientBuild(msg) => AppError::Internal(msg),
            KuveytTurkError::NetworkProbe { .. } => AppError::Unavailable(sanitized(
                "Kuveyt Turk sandbox is temporarily unavailable",
                &err,
            )),
        }
    }
}

impl From<crate::services::site_bank_account_service::BankAccountError> for AppError {
    fn from(err: crate::services::site_bank_account_service::BankAccountError) -> Self {
        use crate::services::site_bank_account_service::BankAccountError;
        match err {
            BankAccountError::Invalid(msg) => AppError::Validation(msg, None),
            BankAccountError::Refused(code, msg) => AppError::CodedValidation(code, msg),
            BankAccountError::Unavailable(msg) => AppError::Unavailable(sanitized(
                "Bank account storage is temporarily unavailable",
                &msg,
            )),
        }
    }
}

impl From<crate::services::registration_approval_service::RegistrationError> for AppError {
    fn from(err: crate::services::registration_approval_service::RegistrationError) -> Self {
        use crate::services::registration_approval_service::RegistrationError;
        match err {
            RegistrationError::InvalidInvitation(msg) => AppError::InvalidInvitation(msg),
            RegistrationError::Invalid(msg) => AppError::Validation(msg, None),
            RegistrationError::Conflict(msg) => {
                AppError::coded_conflict("ACCOUNT_EXISTS", msg, serde_json::Value::Null)
            }
            RegistrationError::PendingDuplicate(msg) => {
                AppError::coded_conflict("REGISTRATION_PENDING", msg, serde_json::Value::Null)
            }
            RegistrationError::Unavailable(msg) => AppError::Unavailable(sanitized(
                "Registration storage is temporarily unavailable",
                &msg,
            )),
        }
    }
}

impl From<crate::services::home_resident_invitation_service::InvitationError> for AppError {
    fn from(err: crate::services::home_resident_invitation_service::InvitationError) -> Self {
        use crate::services::home_resident_invitation_service::InvitationError;
        match err {
            InvitationError::NotFound(msg) => AppError::NotFound(msg),
            InvitationError::InvalidInvitation(msg) => AppError::InvalidInvitation(msg),
            InvitationError::Invalid(msg) => AppError::Validation(msg, None),
            InvitationError::Conflict(msg) => AppError::Conflict(msg),
            InvitationError::AccountExists => {
                AppError::coded_conflict("ACCOUNT_EXISTS", err.to_string(), serde_json::Value::Null)
            }
            InvitationError::NoActiveHousehold => AppError::coded_conflict(
                "NO_ACTIVE_HOUSEHOLD",
                err.to_string(),
                serde_json::Value::Null,
            ),
            InvitationError::Unavailable(msg) => AppError::Unavailable(sanitized(
                "Invitation storage is temporarily unavailable",
                &msg,
            )),
        }
    }
}

impl From<crate::services::mt940_engine::StatementParseError> for AppError {
    fn from(err: crate::services::mt940_engine::StatementParseError) -> Self {
        use crate::services::mt940_engine::StatementParseError;
        match err {
            StatementParseError::Invalid(msg) => AppError::Validation(msg, None),
            StatementParseError::Internal(msg) => AppError::Internal(msg),
        }
    }
}

impl From<crate::services::operating_budget_service::BudgetError> for AppError {
    fn from(err: crate::services::operating_budget_service::BudgetError) -> Self {
        use crate::services::operating_budget_service::BudgetError;
        match err {
            BudgetError::NotFound(msg) => AppError::NotFound(msg),
            BudgetError::Invalid(msg) => AppError::Validation(msg, None),
            BudgetError::Conflict(msg) => AppError::Conflict(msg),
            BudgetError::Storage(msg) => AppError::Unavailable(sanitized(
                "Operating budget storage is temporarily unavailable",
                &msg,
            )),
        }
    }
}

impl From<crate::services::card_payment_service::CardPaymentError> for AppError {
    fn from(err: crate::services::card_payment_service::CardPaymentError) -> Self {
        use crate::services::card_payment_service::CardPaymentError;
        match err {
            CardPaymentError::NotFound(msg) => AppError::NotFound(msg),
            CardPaymentError::Invalid(msg) => AppError::Validation(msg, None),
            CardPaymentError::Conflict(msg) => AppError::Conflict(msg),
            CardPaymentError::Unavailable(msg) => AppError::Unavailable(sanitized(
                "Card payment storage is temporarily unavailable",
                &msg,
            )),
        }
    }
}

impl From<crate::services::saas_tenant_service::SaasTenantError> for AppError {
    fn from(err: crate::services::saas_tenant_service::SaasTenantError) -> Self {
        use crate::services::saas_tenant_service::SaasTenantError;
        match err {
            SaasTenantError::Invalid(msg) => AppError::Validation(msg, None),
            SaasTenantError::NotFound(msg) => AppError::NotFound(msg),
            SaasTenantError::Conflict(msg) => AppError::Conflict(msg),
            SaasTenantError::Unavailable(msg) => {
                AppError::Unavailable(sanitized("Tenant storage is temporarily unavailable", &msg))
            }
        }
    }
}

impl From<crate::services::capital_project_service::CapitalProjectError> for AppError {
    fn from(err: crate::services::capital_project_service::CapitalProjectError) -> Self {
        use crate::services::capital_project_service::CapitalProjectError;
        match err {
            CapitalProjectError::Invalid(msg) => AppError::Validation(msg, None),
            CapitalProjectError::NotFound(msg) => AppError::NotFound(msg),
            CapitalProjectError::Conflict(msg) => AppError::Conflict(msg),
            CapitalProjectError::Unavailable(msg) => AppError::Unavailable(sanitized(
                "Capital project storage is temporarily unavailable",
                &msg,
            )),
        }
    }
}

impl From<crate::services::auth_service::IdentityError> for AppError {
    fn from(err: crate::services::auth_service::IdentityError) -> Self {
        use crate::services::auth_service::IdentityError;
        match err {
            IdentityError::Unauthorized(msg) => AppError::Unauthorized(msg),
            IdentityError::InvalidInvitation(msg) => AppError::InvalidInvitation(msg),
            IdentityError::Invalid(msg) => AppError::Validation(msg, None),
            IdentityError::NotFound(msg) => AppError::NotFound(msg),
            IdentityError::Conflict(msg) => AppError::Conflict(msg),
            IdentityError::AccountExists => {
                AppError::coded_conflict("ACCOUNT_EXISTS", err.to_string(), serde_json::Value::Null)
            }
            IdentityError::NoActiveHousehold => AppError::coded_conflict(
                "NO_ACTIVE_HOUSEHOLD",
                err.to_string(),
                serde_json::Value::Null,
            ),
            IdentityError::Forbidden(msg) => AppError::Forbidden(msg),
            IdentityError::Unavailable(msg) => AppError::Unavailable(sanitized(
                "Identity storage is temporarily unavailable",
                &msg,
            )),
            IdentityError::Internal(msg) => {
                AppError::Internal(sanitized("Authentication worker failed", &msg))
            }
        }
    }
}

impl From<crate::services::payment_tracking_service::PaymentError> for AppError {
    fn from(err: crate::services::payment_tracking_service::PaymentError) -> Self {
        use crate::services::payment_tracking_service::PaymentError;
        match err {
            PaymentError::Invalid(msg) => AppError::Validation(msg, None),
            PaymentError::NotFound(msg) => AppError::NotFound(msg),
            PaymentError::Conflict(msg) => AppError::Conflict(msg),
            PaymentError::Forbidden(msg) | PaymentError::StepUp(msg) => AppError::Forbidden(msg),
            PaymentError::Unavailable(msg) => AppError::Unavailable(sanitized(
                "Payment storage is temporarily unavailable",
                &msg,
            )),
        }
    }
}

impl From<crate::services::site_admin_service::SiteAdminError> for AppError {
    fn from(err: crate::services::site_admin_service::SiteAdminError) -> Self {
        use crate::services::site_admin_service::SiteAdminError;
        match err {
            SiteAdminError::Invalid(msg) => AppError::Validation(msg, None),
            SiteAdminError::NotFound(msg) => AppError::NotFound(msg),
            SiteAdminError::Conflict(msg) => AppError::Conflict(msg),
            SiteAdminError::LoginChangeNotAllowed(msg) => AppError::Forbidden(msg),
            SiteAdminError::Unavailable(msg) => AppError::Unavailable(sanitized(
                "Site administration storage is temporarily unavailable",
                &msg,
            )),
            SiteAdminError::Internal(msg) => AppError::Internal(msg),
        }
    }
}

impl From<(StatusCode, String)> for AppError {
    fn from((status, msg): (StatusCode, String)) -> Self {
        match status {
            StatusCode::BAD_REQUEST => AppError::Validation(msg, None),
            StatusCode::NOT_FOUND => AppError::NotFound(msg),
            StatusCode::CONFLICT => AppError::Conflict(msg),
            StatusCode::UNAUTHORIZED => AppError::Unauthorized(msg),
            StatusCode::FORBIDDEN => AppError::Forbidden(msg),
            StatusCode::UNPROCESSABLE_ENTITY => AppError::BusinessRule(msg),
            StatusCode::TOO_MANY_REQUESTS => AppError::RateLimited,
            StatusCode::SERVICE_UNAVAILABLE => AppError::Unavailable(msg),
            _ => AppError::Internal(msg),
        }
    }
}

impl From<(StatusCode, &'static str)> for AppError {
    fn from((status, msg): (StatusCode, &'static str)) -> Self {
        AppError::from((status, msg.to_string()))
    }
}

/// Logs the underlying failure and returns a fixed client-safe message.
///
/// Database and service errors can name tables, columns and constraints, so
/// handlers return this text instead of the raw error.
pub fn sanitized(public: &str, err: &dyn std::fmt::Display) -> String {
    tracing::error!(error = %err, public_message = public, "Request failed with an internal error");
    public.to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn error_envelope_serializes_cleanly() {
        let err = ErrorEnvelope {
            error: ErrorBody {
                code: "RESOURCE_NOT_FOUND".into(),
                message: "Unit not found".into(),
                details: None,
                trace_id: "req-123".into(),
                timestamp: chrono::Utc::now(),
            },
        };
        let serialized = serde_json::to_string(&err).expect("serialization failed");
        assert!(serialized.contains("RESOURCE_NOT_FOUND"));
        assert!(serialized.contains("Unit not found"));
    }

    #[test]
    fn empty_household_identity_error_has_a_stable_conflict_code() {
        let error: AppError =
            crate::services::auth_service::IdentityError::NoActiveHousehold.into();
        assert!(matches!(
            error,
            AppError::CodedConflict("NO_ACTIVE_HOUSEHOLD", _, _)
        ));
    }

    #[test]
    fn app_error_from_finance_error() {
        let f_err = crate::services::finance_common::FinanceError::NotFound("Missing unit".into());
        let app_err: AppError = f_err.into();
        match app_err {
            AppError::NotFound(msg) => assert_eq!(msg, "Missing unit"),
            _ => panic!("Expected NotFound variant"),
        }
    }
}
