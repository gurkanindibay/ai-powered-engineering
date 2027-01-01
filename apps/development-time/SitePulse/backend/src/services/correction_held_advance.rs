//! The advance a correction holds for a payer who has left the role (#2254).

use rust_decimal::Decimal;

use crate::models::{DebtorType, InterLedgerTransferRequest};
use crate::services::PaymentTrackingService;
use crate::state::AppState;

/// An advance credit held for a payer who has left the role.
pub(crate) struct HeldCredit {
    pub person_id: i64,
    pub debtor_type: DebtorType,
    pub amount: Decimal,
}

/// Settles the departed payer's own open liabilities from the money just held for
/// them. The correction stands even if this fails: the money stays held.
pub(crate) async fn offset_held_advance(
    state: &AppState,
    site_id: &str,
    unit_id: &str,
    held: HeldCredit,
) {
    let has_open_due = state.inner.read().await.dues.iter().any(|due| {
        crate::auth::same_id(&due.unit_id, unit_id)
            && due.status.is_collectable()
            && due.debtor_type == held.debtor_type
            && due.liable_person_id == Some(held.person_id)
    });
    if !has_open_due {
        return;
    }
    let role = held.debtor_type.as_str().to_string();
    let request = InterLedgerTransferRequest {
        site_id: Some(site_id.to_string()),
        unit_id: unit_id.to_string(),
        amount: held.amount,
        note: Some(
            "Avans mahsubu (otomatik): ayrılan kişinin avansı kendi borcuna mahsup edildi"
                .to_string(),
        ),
        operator_user_id: None,
        source_debtor: Some(role.clone()),
        target_debtor: Some(role),
    };
    if let Err(error) = PaymentTrackingService::new(state.clone())
        .transfer_from_hold(request, held.person_id)
        .await
    {
        // Nothing retries this: the departed payer's statement keeps showing both the
        // held advance and the open share until someone settles it.
        tracing::error!(
            site_id,
            unit_id,
            person_id = held.person_id,
            amount = %held.amount,
            %error,
            "held advance offset after a correction failed; the payer's share stays open"
        );
    }
}
