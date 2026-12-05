//! HTTP adapter contracts shared by the compatibility backend.
//!
//! This crate maps application results onto stable wire types. It depends on
//! application/domain APIs and must not depend on the database adapter.

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use sitepulse_app::VirtualIbanService;
use sitepulse_domain::domain::iban::IbanError;

/// Standardized JSON wire envelope for API errors.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ErrorEnvelope {
    pub error: ErrorBody,
}

/// Structured diagnostic payload conforming to the API error standard.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ErrorBody {
    pub code: String,
    pub message: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub details: Option<serde_json::Value>,
    pub trace_id: String,
    pub timestamp: DateTime<Utc>,
}

/// Generate an IBAN result for an HTTP operation through the application API.
pub fn virtual_iban_for_route(
    site_id: &str,
    block_id: &str,
    unit_number: i32,
) -> Result<String, IbanError> {
    VirtualIbanService::generate_virtual_iban(
        VirtualIbanService::KUVEYT_TURK_BANK_CODE,
        site_id,
        block_id,
        unit_number,
    )
}

#[cfg(test)]
mod tests {
    use super::{virtual_iban_for_route, ErrorBody, ErrorEnvelope};
    use chrono::Utc;

    #[test]
    fn route_adapter_returns_the_application_iban_contract() {
        let iban = virtual_iban_for_route("site-1", "A", 14)
            .expect("valid route values produce a virtual IBAN");

        assert_eq!(iban.len(), 26);
        assert!(iban.starts_with("TR"));
    }

    #[test]
    fn error_envelope_keeps_trace_id_and_details_on_the_wire() {
        let envelope = ErrorEnvelope {
            error: ErrorBody {
                code: "VALIDATION_FAILED".to_owned(),
                message: "Invalid input".to_owned(),
                details: Some(serde_json::json!({"field": "iban"})),
                trace_id: "trace-1".to_owned(),
                timestamp: Utc::now(),
            },
        };

        let json = serde_json::to_value(envelope).expect("wire error serializes");
        assert_eq!(json["error"]["trace_id"], "trace-1");
        assert_eq!(json["error"]["details"]["field"], "iban");
    }
}
