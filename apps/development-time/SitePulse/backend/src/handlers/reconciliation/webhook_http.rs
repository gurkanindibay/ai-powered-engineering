use super::*;

const MAX_BANK_WEBHOOK_BODY_SIZE: usize = 64 * 1024;

pub async fn handle_bank_incoming_webhook(
    State(state): State<AppState>,
    headers: axum::http::HeaderMap,
    body: axum::body::Bytes,
) -> Result<(StatusCode, Json<BankIncomingWebhookResponse>), (StatusCode, String)> {
    if body.len() > MAX_BANK_WEBHOOK_BODY_SIZE {
        return Err((
            StatusCode::PAYLOAD_TOO_LARGE,
            "Webhook payload exceeds the 64 KiB limit".to_string(),
        ));
    }
    let signature = headers
        .get(BANK_WEBHOOK_SIGNATURE_HEADER)
        .and_then(|v| v.to_str().ok());
    if !crate::auth::verify_webhook_signature_with_secret(
        state.settings.bank_webhook_secret.as_deref(),
        &body,
        signature,
    ) {
        return Err((
            StatusCode::UNAUTHORIZED,
            "Invalid or missing webhook signature".to_string(),
        ));
    }
    let payload: BankIncomingWebhookRequest = serde_json::from_slice(&body).map_err(|e| {
        (
            StatusCode::BAD_REQUEST,
            crate::error::sanitized("Invalid webhook payload", &e),
        )
    })?;
    validate_bank_webhook(&payload)?;

    // Durable idempotency (O-3): the transaction id is claimed in PostgreSQL,
    // scoped by the receiving bank account (or site), before any state changes,
    // so a replay (even after a restart) is never applied twice. A transaction id
    // reused with different content is rejected rather than silently ignored.
    let mut claim_id: Option<i64> = None;
    let mut account_scope: Option<i64> = None;
    if let Some(ref pool) = state.pool {
        let unavailable = |e: Box<dyn std::error::Error + Send + Sync>| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Could not record webhook", &e),
            )
        };
        let destination = payload.virtual_iban.replace(' ', "").to_uppercase();
        let scope =
            crate::services::ReconciliationService::resolve_webhook_scope(pool, &destination)
                .await
                .map_err(unavailable)?;
        account_scope = scope.site_bank_account_id;
        match crate::services::ReconciliationService::claim_bank_webhook_transaction(
            pool,
            &scope,
            &payload.transaction_id,
            &webhook_payload_hash(&payload),
        )
        .await
        .map_err(unavailable)?
        {
            crate::services::reconciliation_service::WebhookClaim::Claimed(id) => {
                claim_id = Some(id)
            }
            crate::services::reconciliation_service::WebhookClaim::Duplicate {
                same_payload: false,
                ..
            } => {
                return Err((
                    StatusCode::CONFLICT,
                    format!(
                        "transaction_id {} was already delivered with different content",
                        payload.transaction_id
                    ),
                ));
            }
            crate::services::reconciliation_service::WebhookClaim::Duplicate {
                receipt_id, ..
            } => {
                let mut resp = duplicate_webhook_response(payload.transaction_id);
                if let Some(rid) = receipt_id {
                    let inner = state.inner.read().await;
                    if let Some(r) = inner.payment_receipts.iter().find(|r| r.id == rid) {
                        resp.receipt_id = r.receipt_number.clone();
                    }
                }
                return Ok((StatusCode::OK, Json(resp)));
            }
        }
    }
    let result = process_bank_incoming_webhook_scoped(state.clone(), payload, account_scope).await;
    if let (Some(pool), Some(id)) = (state.db_pool(), claim_id) {
        match &result {
            Err(_) => {
                if let Err(e) =
                    crate::services::ReconciliationService::release_bank_webhook_transaction(
                        pool, id,
                    )
                    .await
                {
                    tracing::error!("Could not release webhook claim {}: {}", id, e);
                }
            }
            Ok((_, Json(resp))) if resp.status == "CLEARED" => {
                let receipt = {
                    let inner = state.inner.read().await;
                    inner
                        .payment_receipts
                        .iter()
                        .find(|r| {
                            r.receipt_number == resp.receipt_id
                                && r.site_id == resp_site(&inner, resp)
                        })
                        .map(|r| r.id)
                };
                if let Some(rid) = receipt {
                    if let Err(e) =
                        crate::services::ReconciliationService::attach_bank_webhook_receipt(
                            pool, id, rid,
                        )
                        .await
                    {
                        tracing::error!(
                            "Could not link webhook claim {} to receipt {}: {}",
                            id,
                            rid,
                            e
                        );
                    }
                }
            }
            Ok(_) => {}
        }
    }
    result
}

/// Site of the unit a cleared webhook settled.
pub(crate) fn resp_site(
    inner: &crate::state::AppStateInner,
    resp: &BankIncomingWebhookResponse,
) -> String {
    inner
        .units
        .iter()
        .find(|u| u.id == resp.matched_unit_id)
        .map(|u| u.site_id.clone())
        .unwrap_or_default()
}

/// SHA-256 over the fields that define a bank transfer, so a redelivery can be
/// told apart from a transaction id reused for a different transfer. The
/// canonical form is the persisted contract [`crate::domain::fingerprint::transfer_canonical_v1`],
/// which intentionally excludes `value_date` to preserve hash compatibility.
pub fn webhook_payload_hash(payload: &BankIncomingWebhookRequest) -> String {
    crate::domain::fingerprint::transfer_hash_v1(&crate::domain::fingerprint::TransferFields {
        transaction_id: &payload.transaction_id,
        amount: payload.amount,
        currency: payload.currency.as_deref(),
        virtual_iban: &payload.virtual_iban,
        sender_iban: payload.sender_iban.as_deref(),
        description: payload.description.as_deref(),
    })
}

pub(crate) fn duplicate_webhook_response(transaction_id: String) -> BankIncomingWebhookResponse {
    BankIncomingWebhookResponse {
        status: "DUPLICATE_IGNORED".to_string(),
        transaction_id,
        matched_unit_id: String::new(),
        matched_block: String::new(),
        matched_unit_number: 0,
        cleared_due_period: None,
        cleared_amount: Decimal::ZERO,
        remaining_debt: Decimal::ZERO,
        advance_payment: Decimal::ZERO,
        receipt_id: String::new(),
        message: "Duplicate bank transaction notification ignored. Idempotency preserved."
            .to_string(),
    }
}

pub(crate) fn validate_bank_webhook(
    payload: &BankIncomingWebhookRequest,
) -> Result<(), (StatusCode, String)> {
    if payload.transaction_id.trim().is_empty() {
        return Err((
            StatusCode::BAD_REQUEST,
            "transaction_id is required".to_string(),
        ));
    }
    if payload.amount <= Decimal::ZERO || payload.amount.scale() > 2 {
        return Err((
            StatusCode::BAD_REQUEST,
            "amount must be positive with at most 2 decimals".to_string(),
        ));
    }
    match payload.currency.as_deref().map(|c| c.trim().to_uppercase()) {
        None => Ok(()),
        Some(c) if c == "TRY" => Ok(()),
        Some(c) => Err((
            StatusCode::UNPROCESSABLE_ENTITY,
            format!("Unsupported currency '{}'; only TRY is accepted", c),
        )),
    }
}
