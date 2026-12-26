//! The message a payer gets when a manager approves their bank transfer.

use crate::domain::kvkk::DeliveryChannel;
use crate::models::{DebtorType, NOTIFY_SENT};
use crate::services::notification_service::{Message, NotificationService, Recipient};
use crate::state::AppState;

/// Puts the manager's confirmation message into the payer's app notifications.
/// Returns whether it was really delivered.
pub async fn send_payment_confirmation(
    state: &AppState,
    unit: &crate::models::IndependentUnit,
    payer_role: DebtorType,
    payer_person_id: Option<i64>,
    body: &str,
    receipt_number: &str,
) -> bool {
    let service = NotificationService::new(state);
    let person_account = match payer_person_id {
        Some(person_id) => {
            let inner = state.inner.read().await;
            Some(
                inner
                    .users
                    .iter()
                    .find(|u| !u.id.starts_with("person-") && u.person_id == Some(person_id))
                    .map(|u| (u.id.clone(), u.full_name.clone()))
                    .ok_or(person_id),
            )
        }
        None => None,
    };
    let recipient = match person_account {
        Some(Ok((reference, name))) => Recipient {
            reference,
            name,
            email: None,
            phone: None,
            has_app: true,
        },
        // A payer without a login has no app to receive the message.
        Some(Err(person_id)) => Recipient {
            reference: format!("person-{person_id}"),
            name: "Ödeyen".to_string(),
            email: None,
            phone: None,
            has_app: false,
        },
        None => {
            let mut recipient = service.debtor_recipient(unit, payer_role.as_str()).await;
            recipient.has_app &= !recipient.reference.starts_with("person-");
            recipient
        }
    };
    let message = Message {
        site_id: unit.site_id.clone(),
        unit_id: Some(unit.id.clone()),
        channel: DeliveryChannel::Push,
        category: "PAYMENT_CONFIRMATION",
        subject: "Ödemeniz onaylandı".to_string(),
        body: body.to_string(),
        dedupe_key: format!("payment-confirmation:{receipt_number}"),
        mandatory: false,
    };
    match service.deliver(message, &recipient).await {
        Ok(row) => row.status == NOTIFY_SENT,
        Err(error) => {
            tracing::warn!(receipt_number, %error, "payment confirmation was not sent");
            false
        }
    }
}

/// What the manager is told about the messages of the settled lines.
pub fn notification_summary(notified: usize, not_notified: usize) -> String {
    let mut parts = Vec::new();
    if notified > 0 {
        parts.push(format!("{notified} kişiye uygulama bildirimi gönderildi."));
    }
    if not_notified > 0 {
        parts.push(format!("{not_notified} kişiye bildirim ulaştırılamadı."));
    }
    parts.join(" ")
}
