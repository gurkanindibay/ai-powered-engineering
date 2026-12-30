//! Card payments through a licensed payment provider, SPEC-007 R4.
//!
//! 6493 sayılı Kanun: accepting card payments is a licensed payment service, so
//! SitePulse never touches card data or funds. The resident pays on the provider's
//! hosted page (with 3-D Secure); the money settles into the site's own account;
//! SitePulse keeps a `payment_intent` with the provider's reference and state. The
//! provider's signed notification moves the intent, and a capture is recorded
//! through the single ingestion path (`record_and_allocate_payment`) with the
//! idempotency key `PSP:<provider>:<reference>`, so a repeated notification never
//! records the payment twice.
//!
//! The only provider implemented here is `SANDBOX`: a simulated hosted page served
//! by the backend outside production. A real provider (bank sanal POS or a
//! TCMB-licensed payment institution) is a new `PaymentProvider` implementation
//! selected with `SITEPULSE_PAYMENT_PROVIDER`.

use std::sync::OnceLock;

use chrono::Utc;
use rust_decimal::Decimal;

use crate::models::{
    CreatePaymentIntentRequest, DebtStatus, PaymentDesignation, PaymentIntent,
    ProviderWebhookEvent, RecordManualPaymentRequest, INTENT_AUTHORIZED, INTENT_CAPTURED,
    INTENT_CREATED, INTENT_FAILED, INTENT_REFUNDED,
};
use crate::services::payment_tracking_service::PaymentError;
use crate::state::AppState;

pub const SANDBOX_PROVIDER: &str = "SANDBOX";
pub const SIGNATURE_HEADER: &str = "x-provider-signature";

/// A licensed provider's hosted checkout.
pub trait PaymentProvider: Send + Sync {
    fn name(&self) -> &'static str;
    /// The provider's reference and hosted payment page for a new intent.
    fn create_checkout(&self, intent: &PaymentIntent)
        -> Result<(String, String), CardPaymentError>;
    /// Asks the provider to refund a captured payment.
    fn refund(&self, intent: &PaymentIntent) -> Result<(), CardPaymentError>;
    /// Releases the payer's money for a payment that cannot be recorded: the
    /// authorization is voided, or an amount already captured is returned.
    ///
    /// Must be idempotent: the intent is saved after this call, so if that save
    /// fails the next notification voids the same payment again.
    fn void(&self, intent: &PaymentIntent) -> Result<(), CardPaymentError>;
}

/// Failure reason of an intent whose debts were settled before the capture.
pub const REFUSED_CAPTURE_REASON: &str =
    "Seçilen borç artık ödenebilir değil; ödeme kaydedilmedi ve kart provizyonu iptal edildi.";

/// The simulated provider: its hosted page is served by this backend
/// (`/api/v1/payment-provider/sandbox/checkout/:ref`) and has no card fields.
pub struct SandboxProvider;

impl PaymentProvider for SandboxProvider {
    fn name(&self) -> &'static str {
        SANDBOX_PROVIDER
    }

    fn create_checkout(
        &self,
        _intent: &PaymentIntent,
    ) -> Result<(String, String), CardPaymentError> {
        let reference = format!("SBX-{}", uuid::Uuid::new_v4().simple());
        let url = format!(
            "{}/api/v1/payment-provider/sandbox/checkout/{}",
            public_base_url(),
            reference
        );
        Ok((reference, url))
    }

    fn refund(&self, _intent: &PaymentIntent) -> Result<(), CardPaymentError> {
        Ok(())
    }

    fn void(&self, _intent: &PaymentIntent) -> Result<(), CardPaymentError> {
        Ok(())
    }
}

/// The provider configured for this deployment. The sandbox is never used in production.
pub fn configured_provider() -> Result<Box<dyn PaymentProvider>, CardPaymentError> {
    let name = std::env::var("SITEPULSE_PAYMENT_PROVIDER")
        .unwrap_or_else(|_| SANDBOX_PROVIDER.to_string());
    match name.trim().to_uppercase().as_str() {
        SANDBOX_PROVIDER if !crate::config::is_production() => Ok(Box::new(SandboxProvider)),
        SANDBOX_PROVIDER => Err(CardPaymentError::Unavailable(
            "Card payments are not available: no licensed payment provider is configured"
                .to_string(),
        )),
        other => Err(CardPaymentError::Unavailable(format!(
            "Card payment provider '{}' is not integrated in this build",
            other
        ))),
    }
}

pub fn sandbox_enabled() -> bool {
    !crate::config::is_production()
}

/// Base URL the provider's hosted page and callbacks are reached on.
/// `SITEPULSE_PUBLIC_BASE_URL`, else the local bind address (development).
pub fn public_base_url() -> String {
    std::env::var("SITEPULSE_PUBLIC_BASE_URL")
        .ok()
        .filter(|u| !u.trim().is_empty())
        .unwrap_or_else(|| {
            let port = std::env::var("SITEPULSE_BIND_ADDR")
                .ok()
                .and_then(|a| a.rsplit(':').next().map(str::to_string))
                .unwrap_or_else(|| "8080".to_string());
            format!("http://localhost:{}", port)
        })
        .trim_end_matches('/')
        .to_string()
}

fn webhook_secret() -> &'static [u8] {
    static SECRET: OnceLock<Vec<u8>> = OnceLock::new();
    SECRET.get_or_init(|| match std::env::var("SITEPULSE_PAYMENT_WEBHOOK_SECRET") {
        Ok(s) if s.len() >= 16 => s.into_bytes(),
        _ => {
            // Without a configured secret only the in-process sandbox can sign.
            use rand::RngExt;
            let mut buf = vec![0u8; 32];
            rand::rng().fill(&mut buf[..]);
            buf
        }
    })
}

pub fn sign_provider_body(body: &[u8]) -> String {
    crate::domain::fingerprint::hmac_sha256_hex(webhook_secret(), body)
}

pub fn verify_provider_signature(body: &[u8], signature: Option<&str>) -> bool {
    let Some(sig) = signature else { return false };
    crate::domain::fingerprint::verify_hmac_sha256_hex(webhook_secret(), body, sig)
}

#[derive(Debug, Clone, PartialEq, thiserror::Error)]
pub enum CardPaymentError {
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    Unavailable(String),
}

#[derive(Debug, Clone, Default)]
pub struct PaymentCallerContext<'a> {
    pub debtor_role: Option<&'a str>,
    pub person_id: Option<i64>,
    pub full_name: Option<String>,
    pub is_historical: bool,
}

pub struct CardPaymentService {
    state: AppState,
}

impl CardPaymentService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    /// Opens a payment intent for a unit and returns it with the provider's hosted page.
    /// `caller_role` is the caller's own debtor role on the unit (OWNER/TENANT), or
    /// `None` for site staff, who may pick either.
    pub async fn create_intent(
        &self,
        unit_id: &str,
        req: CreatePaymentIntentRequest,
        caller_role: Option<&str>,
        actor: &str,
    ) -> Result<PaymentIntent, CardPaymentError> {
        self.create_intent_with_context(
            unit_id,
            req,
            PaymentCallerContext {
                debtor_role: caller_role,
                ..Default::default()
            },
            actor,
        )
        .await
    }

    /// Opens a payment intent using full caller context, supporting former
    /// occupants paying their own open liabilities on a past unit (#2173).
    pub async fn create_intent_with_context(
        &self,
        unit_id: &str,
        req: CreatePaymentIntentRequest,
        caller: PaymentCallerContext<'_>,
        actor: &str,
    ) -> Result<PaymentIntent, CardPaymentError> {
        let caller_role = caller.debtor_role;
        let provider = configured_provider()?;
        if req.amount <= Decimal::ZERO || req.amount.scale() > 2 {
            return Err(CardPaymentError::Invalid(
                "amount must be positive with at most 2 decimals".into(),
            ));
        }
        if req.amount > Decimal::from(1_000_000) {
            return Err(CardPaymentError::Invalid(
                "amount exceeds the single card payment limit (₺1.000.000)".into(),
            ));
        }
        let requested = req.debtor_type.as_deref().map(|d| d.trim().to_uppercase());
        let pays_tenant_liability = req.pays_tenant_liability;
        if caller.is_historical && pays_tenant_liability {
            return Err(CardPaymentError::Invalid(
                "Only the current titled owner can pay a jointly liable tenant balance".into(),
            ));
        }
        if pays_tenant_liability && caller_role != Some("OWNER") {
            return Err(CardPaymentError::Invalid(
                "Only the titled owner can pay a jointly liable tenant balance".into(),
            ));
        }
        if pays_tenant_liability && requested.as_deref().is_some_and(|role| role != "TENANT") {
            return Err(CardPaymentError::Invalid(
                "A jointly liable owner payment must target tenant liabilities".into(),
            ));
        }
        let debtor = if pays_tenant_liability {
            "TENANT".to_string()
        } else {
            match (caller_role, requested.as_deref()) {
                (Some(own), Some(asked)) if asked != own => {
                    return Err(CardPaymentError::Invalid(format!(
                        "You can only pay your own ({}) debts",
                        own
                    )));
                }
                (Some(own), _) => own.to_string(),
                (None, Some(asked)) if asked == "OWNER" || asked == "TENANT" => asked.to_string(),
                (None, Some(asked)) => {
                    return Err(CardPaymentError::Invalid(format!(
                        "debtor_type must be OWNER or TENANT, got '{}'",
                        asked
                    )))
                }
                (None, None) => "OWNER".to_string(),
            }
        };
        let (unit, payer_name) = {
            let inner = self.state.inner.read().await;
            let unit = inner
                .units
                .iter()
                .find(|u| crate::auth::same_id(&u.id, unit_id))
                .cloned()
                .ok_or_else(|| CardPaymentError::NotFound(format!("Unit {} not found", unit_id)))?;
            let holder = if pays_tenant_liability || debtor == "OWNER" {
                unit.owner_user_id.clone()
            } else {
                unit.tenant_user_id.clone()
            };
            if !caller.is_historical
                && !pays_tenant_liability
                && debtor == "TENANT"
                && holder.is_none()
            {
                return Err(CardPaymentError::Invalid("The unit has no tenant".into()));
            }
            let owner_person_id = crate::services::payment_tracking_service::unit_holder_person_id(
                &inner,
                holder.as_deref(),
            );
            if pays_tenant_liability {
                let eligible_due_ids = owner_person_id
                    .map(|person_id| {
                        inner
                            .joint_liability_owners
                            .iter()
                            .filter(|(_, owners)| {
                                owners.iter().any(|owner| owner.person_id == person_id)
                            })
                            .filter_map(|(due_id, _)| {
                                inner
                                    .dues
                                    .iter()
                                    .any(|due| {
                                        due.id == *due_id
                                            && crate::auth::same_id(&due.unit_id, &unit.id)
                                            && due.debtor_type == crate::models::DebtorType::Tenant
                                            && due.status.is_collectable()
                                    })
                                    .then_some(due_id.clone())
                            })
                            .collect::<std::collections::HashSet<_>>()
                    })
                    .unwrap_or_default();
                if eligible_due_ids.is_empty() {
                    return Err(CardPaymentError::Invalid(
                        "No jointly liable tenant balance is available for this owner".into(),
                    ));
                }
                if req.designation.as_ref().is_some_and(|designation| {
                    designation
                        .due_ids
                        .iter()
                        .any(|id| !eligible_due_ids.contains(id))
                }) {
                    return Err(CardPaymentError::Invalid(
                        "A selected liability is not jointly linked to this owner".into(),
                    ));
                }
            }
            // The database guard checks liability ownership, not the intent amount.
            // Amount limits are checked above and exact allocation enforces the
            // selected balance when the provider captures the payment.
            if caller.is_historical {
                let caller_pid = caller.person_id.ok_or_else(|| {
                    CardPaymentError::Invalid("Historical payer identity is missing".into())
                })?;
                let designation = req
                    .designation
                    .as_ref()
                    .filter(|d| d.exact && !d.due_ids.is_empty())
                    .ok_or_else(|| CardPaymentError::Invalid("Select the debts to pay".into()))?;
                for due_id in &designation.due_ids {
                    let owns_due = inner.dues.iter().any(|due| {
                        crate::auth::same_id(&due.id, due_id)
                            && crate::auth::same_id(&due.unit_id, &unit.id)
                            && due.status.is_collectable()
                            && due.debtor_type.as_str() == debtor
                            && due.liable_person_id == Some(caller_pid)
                    });
                    if !owns_due {
                        return Err(CardPaymentError::Invalid(
                            "You can only pay your own open liabilities on this unit".into(),
                        ));
                    }
                }
            }
            let name = if caller.is_historical {
                caller
                    .full_name
                    .as_deref()
                    .map(str::trim)
                    .filter(|n| !n.is_empty())
                    .map(str::to_string)
                    .unwrap_or_else(|| {
                        if debtor == "TENANT" {
                            "Kiracı".to_string()
                        } else {
                            "Kat Maliki".to_string()
                        }
                    })
            } else {
                crate::services::payment_tracking_service::unit_holder_user(
                    &inner,
                    holder.as_deref(),
                )
                .map(|user| user.full_name.clone())
                .unwrap_or_else(|| {
                    if debtor == "TENANT" && !pays_tenant_liability {
                        "Kiracı"
                    } else {
                        "Kat Maliki"
                    }
                    .to_string()
                })
            };
            ensure_designated_payable(&inner, &unit.id, req.designation.as_ref())?;
            (unit, name)
        };
        let now = Utc::now();
        let mut intent = PaymentIntent {
            id: String::new(),
            site_id: unit.site_id.clone(),
            unit_id: unit.id.clone(),
            debtor_type: debtor,
            pays_tenant_liability,
            payer_name: if caller.is_historical {
                payer_name
            } else {
                req.payer_name
                    .clone()
                    .filter(|n| !n.trim().is_empty())
                    .unwrap_or(payer_name)
            },
            amount: req.amount,
            currency: "TRY".to_string(),
            provider: provider.name().to_string(),
            provider_ref: String::new(),
            status: INTENT_CREATED.to_string(),
            checkout_url: None,
            three_ds_status: None,
            fee_amount: None,
            failure_reason: None,
            refusal_detail: None,
            receipt_number: None,
            designation: req.designation.clone().filter(|d| !d.is_empty()),
            created_by: actor.to_string(),
            created_at: now,
            updated_at: now,
            captured_at: None,
        };
        let (reference, url) = provider.create_checkout(&intent)?;
        intent.provider_ref = reference;
        intent.checkout_url = Some(url);
        if let Some(ref pool) = self.state.pool {
            intent.id = crate::db::insert_payment_intent(pool, &intent)
                .await
                .map_err(|e| {
                    CardPaymentError::Unavailable(format!("Payment intent was not saved: {}", e))
                })?
                .to_string();
        } else {
            let inner = self.state.inner.read().await;
            intent.id = (inner
                .payment_intents
                .iter()
                .filter_map(|i| i.id.parse::<i64>().ok())
                .max()
                .unwrap_or(0)
                + 1)
            .to_string();
        }
        self.state
            .inner
            .write()
            .await
            .payment_intents
            .push(intent.clone());
        Ok(intent)
    }

    pub async fn get_intent(
        &self,
        unit_id: &str,
        intent_id: &str,
    ) -> Result<PaymentIntent, CardPaymentError> {
        let inner = self.state.inner.read().await;
        inner
            .payment_intents
            .iter()
            .find(|i| i.id == intent_id && crate::auth::same_id(&i.unit_id, unit_id))
            .cloned()
            .ok_or_else(|| {
                CardPaymentError::NotFound(format!("Payment intent {} not found", intent_id))
            })
    }

    pub async fn intent_by_ref(&self, provider: &str, reference: &str) -> Option<PaymentIntent> {
        let inner = self.state.inner.read().await;
        inner
            .payment_intents
            .iter()
            .find(|i| i.provider == provider && i.provider_ref == reference)
            .cloned()
    }

    /// Applies a verified provider notification. A capture records the payment
    /// (once) and stores its receipt number on the intent.
    pub async fn apply_provider_event(
        &self,
        event: ProviderWebhookEvent,
    ) -> Result<PaymentIntent, CardPaymentError> {
        // One notification at a time: a repeat that overtakes the first capture
        // would see the debt as paid and void a payment that was recorded.
        // This assumes a single backend instance: the lock is per process, so
        // running several needs a compare-and-set on the intent status in the store.
        static NOTIFICATIONS: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
        let _one_at_a_time = NOTIFICATIONS.lock().await;
        let mut intent = self
            .intent_by_ref(&event.provider, &event.provider_ref)
            .await
            .ok_or_else(|| {
                CardPaymentError::NotFound(format!(
                    "Unknown payment reference {}",
                    event.provider_ref
                ))
            })?;
        let status = event.status.trim().to_uppercase();
        if event.amount != intent.amount {
            return Err(CardPaymentError::Conflict(format!(
                "Provider amount ₺{:.2} differs from the intent's ₺{:.2}",
                event.amount, intent.amount
            )));
        }
        match (intent.status.as_str(), status.as_str()) {
            // Repeated notifications are answered with the current state.
            (current, next) if current == next => return Ok(intent),
            (INTENT_CAPTURED | INTENT_REFUNDED, INTENT_AUTHORIZED | INTENT_FAILED) => {
                return Ok(intent)
            }
            (INTENT_FAILED, INTENT_AUTHORIZED | INTENT_CAPTURED)
                if intent.failure_reason.as_deref() == Some(REFUSED_CAPTURE_REASON) =>
            {
                return Ok(intent)
            }
            (INTENT_CREATED, INTENT_AUTHORIZED) => {}
            (INTENT_CREATED | INTENT_AUTHORIZED, INTENT_CAPTURED | INTENT_FAILED) => {}
            (INTENT_CAPTURED, INTENT_REFUNDED) => {}
            (current, next) => {
                return Err(CardPaymentError::Conflict(format!(
                    "Payment intent {} cannot move from {} to {}",
                    intent.id, current, next
                )));
            }
        }
        intent.three_ds_status = event
            .three_ds_status
            .clone()
            .or(intent.three_ds_status.take());
        intent.fee_amount = event.fee_amount.or(intent.fee_amount);
        intent.updated_at = Utc::now();
        match status.as_str() {
            INTENT_CAPTURED => {
                let payer_person_id = if intent.pays_tenant_liability {
                    None
                } else {
                    let inner = self.state.inner.read().await;
                    intent
                        .created_by
                        .strip_prefix("user:")
                        .and_then(|rest| rest.split_whitespace().next())
                        .and_then(|uid| crate::auth::find_account(&inner.users, uid))
                        .filter(|u| {
                            crate::domain::fold_turkish(u.full_name.trim())
                                == crate::domain::fold_turkish(intent.payer_name.trim())
                        })
                        .and_then(|u| u.person_id)
                };
                let recorded = crate::services::PaymentTrackingService::new(self.state.clone())
                    .record_and_allocate_payment(RecordManualPaymentRequest {
                        site_id: Some(intent.site_id.clone()),
                        unit_id: intent.unit_id.clone(),
                        amount: intent.amount,
                        payer_name: intent.payer_name.clone(),
                        payer_role: if intent.pays_tenant_liability {
                            crate::models::DebtorType::Owner
                        } else {
                            crate::models::DebtorType::from_str_loose(&intent.debtor_type)
                        },
                        payer_person_id,
                        payment_channel: crate::models::PaymentChannel::CreditCard,
                        description: Some(format!("Kredi kartı ile ödeme ({})", intent.provider)),
                        payment_date: None,
                        value_date: None,
                        idempotency_key: Some(format!(
                            "PSP:{}:{}",
                            intent.provider, intent.provider_ref
                        )),
                        designation: intent.designation.clone(),
                        settles_owner_capital_dues: false,
                        settles_tenant_joint_liability: intent.pays_tenant_liability,
                        external_reference: Some(intent.provider_ref.clone()),
                        designate_from_description: false,
                        settles_unmatched_entry_id: None,
                    })
                    .await;
                match recorded {
                    Ok(receipt) => {
                        intent.receipt_number = Some(receipt.receipt_number);
                        intent.captured_at = Some(Utc::now());
                    }
                    // A retry cannot succeed, so the payer's money is released.
                    Err(PaymentError::Conflict(reason)) => {
                        return self.refuse_capture(intent, &reason).await;
                    }
                    Err(e) => {
                        return Err(CardPaymentError::Conflict(format!(
                            "The captured payment could not be recorded: {}",
                            e
                        )))
                    }
                }
            }
            INTENT_FAILED => {
                intent.failure_reason = event
                    .failure_reason
                    .clone()
                    .or_else(|| Some("Declined by the provider".to_string()));
            }
            _ => {}
        }
        intent.status = status;
        self.save(&intent).await?;
        // SPEC-009 R6: a hosted payment that asked to save the card keeps the
        // provider's token (the sandbox issues one). A failure here never undoes
        // the recorded payment; it is reported and the card is simply not saved.
        if intent.status == INTENT_CAPTURED {
            if let Err(e) = crate::services::autopay_service::AutopayService::new(&self.state)
                .after_capture(&intent, None)
                .await
            {
                tracing::error!("Saved card for intent {} was not stored: {}", intent.id, e);
            }
        }
        Ok(intent)
    }

    /// Voids the authorization of a payment the ledger refuses and records why.
    async fn refuse_capture(
        &self,
        mut intent: PaymentIntent,
        reason: &str,
    ) -> Result<PaymentIntent, CardPaymentError> {
        let provider = configured_provider()?;
        if provider.name() != intent.provider {
            return Err(CardPaymentError::Unavailable(format!(
                "Provider {} is not configured; void the payment there",
                intent.provider
            )));
        }
        provider.void(&intent)?;
        tracing::warn!("Card payment intent {} voided: {}", intent.id, reason);
        intent.refusal_detail = Some(reason.to_string());
        intent.status = INTENT_FAILED.to_string();
        intent.failure_reason = Some(REFUSED_CAPTURE_REASON.to_string());
        self.save(&intent).await?;
        Ok(intent)
    }

    /// After a card payment's receipt is reversed: refund it at the provider and mark it REFUNDED.
    pub async fn refund_for_receipt(
        &self,
        site_id: &str,
        receipt_number: &str,
    ) -> Result<Option<PaymentIntent>, CardPaymentError> {
        let found = {
            let inner = self.state.inner.read().await;
            inner
                .payment_intents
                .iter()
                .find(|i| {
                    crate::auth::same_id(&i.site_id, site_id)
                        && i.receipt_number.as_deref() == Some(receipt_number)
                })
                .cloned()
        };
        let Some(mut intent) = found else {
            return Ok(None);
        };
        if intent.status == INTENT_REFUNDED {
            return Ok(Some(intent));
        }
        let provider = configured_provider()?;
        if provider.name() != intent.provider {
            return Err(CardPaymentError::Unavailable(format!(
                "Provider {} is not configured; refund it there",
                intent.provider
            )));
        }
        provider.refund(&intent)?;
        intent.status = INTENT_REFUNDED.to_string();
        intent.updated_at = Utc::now();
        self.save(&intent).await?;
        Ok(Some(intent))
    }

    async fn save(&self, intent: &PaymentIntent) -> Result<(), CardPaymentError> {
        if let Some(ref pool) = self.state.pool {
            crate::db::update_payment_intent(pool, intent)
                .await
                .map_err(|e| {
                    CardPaymentError::Unavailable(format!("Payment intent was not saved: {}", e))
                })?;
        }
        let mut inner = self.state.inner.write().await;
        if let Some(slot) = inner.payment_intents.iter_mut().find(|i| i.id == intent.id) {
            *slot = intent.clone();
        }
        Ok(())
    }
}

/// Refuses a checkout for debts that can no longer be collected, before the
/// payer is asked for their card.
fn ensure_designated_payable(
    inner: &crate::state::AppStateInner,
    unit_id: &str,
    designation: Option<&PaymentDesignation>,
) -> Result<(), CardPaymentError> {
    let Some(designation) = designation else {
        return Ok(());
    };
    for due_id in &designation.due_ids {
        let status = inner
            .dues
            .iter()
            .find(|due| {
                crate::auth::same_id(&due.id, due_id) && crate::auth::same_id(&due.unit_id, unit_id)
            })
            .map(|due| due.status);
        match status {
            Some(status) if status.is_collectable() => {}
            Some(DebtStatus::Cancelled) => {
                return Err(CardPaymentError::Conflict(
                    "The designated liability is CANCELLED".into(),
                ))
            }
            Some(_) => {
                return Err(CardPaymentError::Conflict(
                    "The designated liability is already PAID".into(),
                ))
            }
            None => {
                return Err(CardPaymentError::Invalid(
                    "A selected liability was not found on this unit".into(),
                ))
            }
        }
    }
    Ok(())
}

/// The sandbox provider's hosted page: a simulated 3-D Secure step, no card fields.
pub fn sandbox_checkout_page(intent: &PaymentIntent) -> String {
    let esc = |s: &str| {
        s.replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
            .replace('"', "&quot;")
    };
    let done = intent.status != INTENT_CREATED && intent.status != INTENT_AUTHORIZED;
    let actions = if intent.status == INTENT_FAILED {
        format!(
            "<p class=\"state\">Ödeme tamamlanmadı: <b>{}</b> Bu pencereyi kapatabilirsiniz.</p>",
            esc(intent
                .failure_reason
                .as_deref()
                .unwrap_or("Sağlayıcı reddetti."))
        )
    } else if done {
        format!(
            "<p class=\"state\">Bu ödeme tamamlandı: <b>{}</b>. Bu pencereyi kapatabilirsiniz.</p>",
            esc(&intent.status)
        )
    } else {
        format!(
            r#"<form method="post" action="{base}/api/v1/payment-provider/sandbox/checkout/{r}/complete">
<button name="outcome" value="APPROVE" id="sandbox_approve">3-D Secure onayla ve öde</button>
<button name="outcome" value="DECLINE" id="sandbox_decline" class="secondary">Reddet</button>
</form>"#,
            base = public_base_url(),
            r = esc(&intent.provider_ref)
        )
    };
    format!(
        r#"<!doctype html><html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Sandbox ödeme sayfası</title>
<style>body{{font-family:system-ui,sans-serif;max-width:420px;margin:40px auto;padding:0 16px;color:#1f2933;background:#f7f7f5}}
.card{{background:#fff;border:1px solid #d9d9d4;border-radius:10px;padding:20px}}h1{{font-size:18px}}
.amount{{font-size:28px;font-weight:600;margin:12px 0}}.note{{font-size:13px;color:#5f6b76}}
button{{display:block;width:100%;padding:12px;margin-top:10px;border-radius:8px;border:0;background:#1f6f5c;color:#fff;font-size:15px;cursor:pointer}}
button.secondary{{background:#e4e4df;color:#1f2933}}.state{{font-size:15px}}</style></head>
<body><div class="card"><h1>Sandbox ödeme sağlayıcısı</h1>
<p class="note">Bu sayfa lisanslı ödeme kuruluşunun barındırdığı ödeme sayfasını taklit eder. Gerçek kart bilgisi istenmez; SitePulse kart verisi görmez.</p>
<div class="amount">₺{amount}</div><p>{payer} · Referans {r}</p>{actions}</div></body></html>"#,
        amount = crate::services::receipt_document::format_try(intent.amount),
        payer = esc(&intent.payer_name),
        r = esc(&intent.provider_ref),
        actions = actions
    )
}
