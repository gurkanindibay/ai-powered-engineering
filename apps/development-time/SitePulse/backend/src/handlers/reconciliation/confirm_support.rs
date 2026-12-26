//! Helpers of the statement confirmation: its error and the approved queue row.

use super::*;

/// What a batch had already done when a later line failed.
#[derive(Debug)]
pub struct PartialSettlement {
    pub settled_count: usize,
    pub notification_summary: Option<String>,
}

/// A refused confirmation: HTTP status, reason and, when some lines had already
/// settled, what happened to them.
#[derive(Debug)]
pub struct ConfirmError(pub StatusCode, pub String, pub Option<PartialSettlement>);

impl From<(StatusCode, String)> for ConfirmError {
    fn from((status, message): (StatusCode, String)) -> Self {
        Self(status, message, None)
    }
}

impl From<crate::tenancy::TenantDenied> for ConfirmError {
    fn from(denied: crate::tenancy::TenantDenied) -> Self {
        Self::from(<(StatusCode, String)>::from(denied))
    }
}

impl axum::response::IntoResponse for ConfirmError {
    fn into_response(self) -> axum::response::Response {
        let Self(status, message, partial) = self;
        let Some(partial) = partial else {
            return (status, message).into_response();
        };
        let envelope = crate::error::ErrorEnvelope {
            error: crate::error::ErrorBody {
                code: "BATCH_PARTLY_SETTLED".to_string(),
                message,
                details: Some(serde_json::json!({
                    "settled_count": partial.settled_count,
                    "notification_summary": partial.notification_summary,
                })),
                trace_id: crate::audit::current_request_id()
                    .unwrap_or_else(|| format!("req-{}", uuid::Uuid::new_v4())),
                timestamp: chrono::Utc::now(),
            },
        };
        (status, Json(envelope)).into_response()
    }
}

/// Show the selected flat on the card while retaining the automatic match.
pub(super) fn show_assigned_flat(
    m: &mut ReconciliationMatch,
    unit: &crate::models::IndependentUnit,
    block_name: Option<&str>,
    payer_name: &str,
) {
    if m.assigned_unit_id.is_none() && m.matched_unit_id.is_some() {
        return;
    }
    m.assigned_unit_id.get_or_insert_with(|| unit.id.clone());
    m.matched_block = Some(block_name.unwrap_or(&unit.block_id).to_string());
    m.matched_unit_number = Some(unit.unit_number);
    m.matched_resident_name = Some(payer_name.to_string());
}

/// Marks a queue row approved with what its receipt settled.
pub(super) fn mark_approved(m: &mut ReconciliationMatch, receipt: &crate::models::PaymentReceipt) {
    m.matched_due_id = receipt
        .allocation_breakdown
        .first()
        .and_then(|line| line.due_id.clone());
    m.status = ReconciliationStatus::Approved;
    m.status_code = ReconciliationStatus::Approved.as_str().to_string();
    m.notes = Some(format!(
        "Makbuz {}: {} borca, {} avansa işlendi",
        receipt.receipt_number,
        crate::services::receipt_document::try_amount(
            receipt.allocated_principal + receipt.allocated_penalty
        ),
        crate::services::receipt_document::try_amount(receipt.allocated_advance)
    ));
}
