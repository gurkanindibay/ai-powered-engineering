//! Notification delivery with a KVKK-enforcing log, SPEC-009 R4.
//!
//! Every message (sent, blocked or failed) is a row in `notifications`,
//! deduplicated per site by `dedupe_key`, so a retried job never sends twice.
//! A debt message only reaches the debtor's personal channel
//! (`domain::kvkk::check_delivery`); a refused delivery is logged as `BLOCKED`.
//!
//! The sender is a port: `LOG` records the message without contacting anyone
//! (development and tests). `WEBHOOK` hands each message to a delivery gateway
//! (an SMS, push or e-mail provider's HTTP endpoint) and is selected with
//! `SITEPULSE_NOTIFICATION_SENDER`; its URL and bearer token come from
//! `SITEPULSE_NOTIFICATION_WEBHOOK_URL` and `SITEPULSE_NOTIFICATION_WEBHOOK_TOKEN`.
//! `GMAIL` delivers email over authenticated SMTP (`smtp.gmail.com`) using
//! `SITEPULSE_GMAIL_ADDRESS` and `SITEPULSE_GMAIL_APP_PASSWORD`, falling back to
//! `WEBHOOK` for non-email channels when configured. Credentials are never
//! logged or echoed in a failure.

use chrono::Utc;

use crate::domain::kvkk::{check_delivery, DeliveryChannel};
use crate::finance_book::col;
use crate::models::{
    IndependentUnit, Notification, Role, NOTIFY_BLOCKED, NOTIFY_FAILED, NOTIFY_SENT,
};
use crate::services::finance_common::{debtor_user, invalid, Caller, FinanceResult};
use crate::services::finance_store::FinanceStore;
use crate::services::management_term_service;
use crate::state::AppState;

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("{0}")]
pub struct SendError(pub String);

/// Where a message goes.
#[derive(Debug, Clone)]
pub struct Recipient {
    pub reference: String,
    pub name: String,
    pub email: Option<String>,
    pub phone: Option<String>,
    /// A signed-in app user can receive push messages.
    pub has_app: bool,
}

pub trait NotificationSender: Send + Sync {
    fn name(&self) -> &'static str;
    /// Delivers the message synchronously and returns the provider's reference.
    ///
    /// Note: [`GmailSender`] only supports delivery through [`Self::send_async`]
    /// and returns an error if called synchronously. Prefer [`deliver_with_settings`]
    /// or [`Self::send_async`] in async contexts.
    fn send(
        &self,
        channel: DeliveryChannel,
        to: &Recipient,
        subject: &str,
        body: &str,
    ) -> Result<String, SendError>;

    /// Delivers the message asynchronously without blocking Tokio worker threads.
    fn send_async<'a>(
        &'a self,
        channel: DeliveryChannel,
        to: &'a Recipient,
        subject: &'a str,
        body: &'a str,
    ) -> std::pin::Pin<Box<dyn std::future::Future<Output = Result<String, SendError>> + Send + 'a>>
    {
        let to = to.clone();
        let subject = subject.to_string();
        let body = body.to_string();
        Box::pin(async move { self.send(channel, &to, &subject, &body) })
    }
}

/// Records messages without delivering them.
pub struct LogSender;

impl NotificationSender for LogSender {
    fn name(&self) -> &'static str {
        "LOG"
    }
    fn send(
        &self,
        channel: DeliveryChannel,
        to: &Recipient,
        subject: &str,
        _body: &str,
    ) -> Result<String, SendError> {
        tracing::info!(
            channel = channel.as_str(),
            recipient = %to.reference,
            "[notification] {}",
            subject
        );
        Ok(format!("LOG-{}", uuid::Uuid::new_v4().simple()))
    }
}

/// Hands each message to a delivery gateway over HTTPS: one JSON `POST` with an
/// optional bearer token. A 2xx answer is a delivery; anything else is a failure.
#[derive(Clone)]
pub struct WebhookSender {
    url: String,
    token: Option<String>,
}

impl std::fmt::Debug for WebhookSender {
    // The URL and token are credentials: never printed.
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("WebhookSender { .. }")
    }
}

impl WebhookSender {
    /// Plain `http` is accepted only outside production.
    pub fn new(url: &str, token: Option<String>, production: bool) -> Result<Self, SendError> {
        let url = url.trim();
        let secure = url.starts_with("https://");
        if url.is_empty() || !(secure || (!production && url.starts_with("http://"))) {
            return Err(SendError(
                "SITEPULSE_NOTIFICATION_WEBHOOK_URL must be an https URL".into(),
            ));
        }
        Ok(Self {
            url: url.to_string(),
            token: token
                .map(|t| t.trim().to_string())
                .filter(|t| !t.is_empty()),
        })
    }

    fn from_settings(settings: &crate::state::AppSettings) -> Result<Self, SendError> {
        let url = settings
            .notification_webhook_url
            .as_deref()
            .unwrap_or_default();
        Self::new(
            url,
            settings.notification_webhook_token.clone(),
            settings.production,
        )
    }

    fn build_payload(
        channel: DeliveryChannel,
        to: &Recipient,
        subject: &str,
        body: &str,
    ) -> serde_json::Value {
        serde_json::json!({
            "channel": channel.as_str(),
            "recipient": {
                "reference": to.reference,
                "name": to.name,
                "email": to.email,
                "phone": to.phone,
            },
            "subject": subject,
            "body": body,
        })
    }

    pub async fn send_with_deadline(
        &self,
        channel: DeliveryChannel,
        to: &Recipient,
        subject: &str,
        body: &str,
        deadline: std::time::Duration,
    ) -> Result<String, SendError> {
        let payload = Self::build_payload(channel, to, subject, body);
        match tokio::time::timeout(deadline, self.post(payload)).await {
            Ok(result) => result,
            Err(_) => Err(SendError("Notification delivery timed out".into())),
        }
    }

    async fn post(&self, payload: serde_json::Value) -> Result<String, SendError> {
        let client = reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(10))
            .build()
            .map_err(|_| SendError("Notification gateway client could not start".into()))?;
        let mut request = client.post(&self.url).json(&payload);
        if let Some(token) = &self.token {
            request = request.bearer_auth(token);
        }
        // `without_url` keeps the configured endpoint out of the failure text.
        let response = request.send().await.map_err(|e| {
            SendError(format!(
                "Notification gateway unreachable: {}",
                e.without_url()
            ))
        })?;
        let status = response.status();
        if !status.is_success() {
            return Err(SendError(format!(
                "Notification gateway answered HTTP {}",
                status.as_u16()
            )));
        }
        let reference = response
            .json::<serde_json::Value>()
            .await
            .ok()
            .and_then(|v| v.get("id").and_then(|id| id.as_str().map(str::to_string)))
            .unwrap_or_else(|| format!("WEBHOOK-{}", uuid::Uuid::new_v4().simple()));
        Ok(reference)
    }
}

impl NotificationSender for WebhookSender {
    fn name(&self) -> &'static str {
        "WEBHOOK"
    }
    fn send(
        &self,
        channel: DeliveryChannel,
        to: &Recipient,
        subject: &str,
        body: &str,
    ) -> Result<String, SendError> {
        let payload = Self::build_payload(channel, to, subject, body);
        // The port is synchronous and callers may be on any runtime flavour, so
        // the request runs on its own short-lived thread and runtime.
        std::thread::scope(|scope| {
            scope
                .spawn(|| {
                    tokio::runtime::Builder::new_current_thread()
                        .enable_all()
                        .build()
                        .map_err(|_| SendError("Notification runtime could not start".into()))?
                        .block_on(self.post(payload))
                })
                .join()
                .unwrap_or_else(|_| Err(SendError("Notification delivery aborted".into())))
        })
    }

    fn send_async<'a>(
        &'a self,
        channel: DeliveryChannel,
        to: &'a Recipient,
        subject: &'a str,
        body: &'a str,
    ) -> std::pin::Pin<Box<dyn std::future::Future<Output = Result<String, SendError>> + Send + 'a>>
    {
        Box::pin(self.send_with_deadline(channel, to, subject, body, DELIVERY_DEADLINE))
    }
}

const DELIVERY_DEADLINE: std::time::Duration = std::time::Duration::from_secs(15);

pub type GmailTransportFuture =
    std::pin::Pin<Box<dyn std::future::Future<Output = Result<(), SendError>> + Send>>;

pub type GmailTransportFn =
    std::sync::Arc<dyn Fn(lettre::Message) -> GmailTransportFuture + Send + Sync>;

/// Gmail delivers email over authenticated implicit TLS using Tokio's async
/// transport so timeouts cancel the in-flight SMTP work. Non-email messages
/// use the configured webhook gateway, if one is available.
pub struct GmailSender {
    address: lettre::message::Mailbox,
    fallback: Option<WebhookSender>,
    transport: GmailTransportFn,
    send_timeout: std::time::Duration,
}

impl std::fmt::Debug for GmailSender {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("GmailSender { .. }")
    }
}

impl GmailSender {
    pub fn from_settings(settings: &crate::state::AppSettings) -> Result<Self, SendError> {
        let (address, credentials, fallback) = Self::parse_settings(settings)?;
        let transport: GmailTransportFn = std::sync::Arc::new(move |message| {
            let credentials = credentials.clone();
            Box::pin(async move {
                use lettre::AsyncTransport;
                let smtp =
                    lettre::AsyncSmtpTransport::<lettre::Tokio1Executor>::relay("smtp.gmail.com")
                        .map_err(|_| SendError("Gmail TLS configuration failed".into()))?
                        .credentials(credentials)
                        .timeout(Some(std::time::Duration::from_secs(10)))
                        .build();
                smtp.send(message)
                    .await
                    .map_err(|_| SendError("Gmail delivery failed".into()))?;
                Ok(())
            })
        });
        Ok(Self {
            address,
            fallback,
            transport,
            send_timeout: DELIVERY_DEADLINE,
        })
    }

    pub fn with_transport_for_test(
        settings: &crate::state::AppSettings,
        send_timeout: std::time::Duration,
        transport: GmailTransportFn,
    ) -> Result<Self, SendError> {
        let (address, _credentials, fallback) = Self::parse_settings(settings)?;
        Ok(Self {
            address,
            fallback,
            transport,
            send_timeout,
        })
    }

    fn parse_settings(
        settings: &crate::state::AppSettings,
    ) -> Result<
        (
            lettre::message::Mailbox,
            lettre::transport::smtp::authentication::Credentials,
            Option<WebhookSender>,
        ),
        SendError,
    > {
        let config = settings.gmail_credentials.as_ref().ok_or_else(|| {
            SendError(
                "Gmail sender requires SITEPULSE_GMAIL_ADDRESS and SITEPULSE_GMAIL_APP_PASSWORD"
                    .into(),
            )
        })?;
        let address: lettre::message::Mailbox = config
            .address
            .trim()
            .parse()
            .map_err(|_| SendError("Gmail sender address is invalid".into()))?;
        let password: String = config
            .app_password
            .chars()
            .filter(|c| !c.is_whitespace())
            .collect();
        if password.is_empty() {
            return Err(SendError("Gmail app password is required".into()));
        }
        let fallback = if settings.notification_webhook_url.is_some() {
            Some(WebhookSender::from_settings(settings)?)
        } else {
            None
        };
        let credentials = lettre::transport::smtp::authentication::Credentials::new(
            address.email.to_string(),
            password,
        );
        Ok((address, credentials, fallback))
    }

    fn build_email(
        &self,
        to: &Recipient,
        subject: &str,
        body: &str,
    ) -> Result<lettre::Message, SendError> {
        let address = to
            .email
            .as_deref()
            .ok_or_else(|| SendError("Email recipient is required".into()))?
            .parse()
            .map_err(|_| SendError("Email recipient is invalid".into()))?;
        lettre::Message::builder()
            .from(self.address.clone())
            .to(address)
            .subject(subject)
            .header(lettre::message::header::ContentType::TEXT_PLAIN)
            .body(body.to_string())
            .map_err(|_| SendError("Email message is invalid".into()))
    }
}

impl NotificationSender for GmailSender {
    fn name(&self) -> &'static str {
        "GMAIL"
    }

    fn send(
        &self,
        _channel: DeliveryChannel,
        _to: &Recipient,
        _subject: &str,
        _body: &str,
    ) -> Result<String, SendError> {
        Err(SendError(
            "Gmail delivery requires an async delivery context".into(),
        ))
    }

    fn send_async<'a>(
        &'a self,
        channel: DeliveryChannel,
        to: &'a Recipient,
        subject: &'a str,
        body: &'a str,
    ) -> std::pin::Pin<Box<dyn std::future::Future<Output = Result<String, SendError>> + Send + 'a>>
    {
        if channel != DeliveryChannel::Email {
            let fallback = self.fallback.clone();
            let to = to.clone();
            let subject = subject.to_string();
            let body = body.to_string();
            let deadline = self.send_timeout;
            return Box::pin(async move {
                let Some(fallback) = fallback else {
                    return Err(SendError(
                        "A notification gateway is required for non-email messages".into(),
                    ));
                };
                fallback
                    .send_with_deadline(channel, &to, &subject, &body, deadline)
                    .await
            });
        }
        let message = self.build_email(to, subject, body);
        let transport = std::sync::Arc::clone(&self.transport);
        let deadline = self.send_timeout;
        Box::pin(async move {
            let message = message?;
            match tokio::time::timeout(deadline, transport(message)).await {
                Ok(Ok(())) => Ok(format!("GMAIL-{}", uuid::Uuid::new_v4().simple())),
                Ok(Err(err)) => Err(err),
                Err(_) => Err(SendError("Gmail delivery timed out".into())),
            }
        })
    }
}

/// The deployment's sender for the given `settings`. Without a real vendor,
/// production records the message as FAILED instead of pretending it was delivered.
pub fn configured_sender_for(
    settings: &crate::state::AppSettings,
) -> Result<Box<dyn NotificationSender>, SendError> {
    match settings
        .notification_sender
        .trim()
        .to_ascii_uppercase()
        .as_str()
    {
        "LOG" if !settings.production => Ok(Box::new(LogSender)),
        "LOG" => Err(SendError(
            "No notification vendor is configured for production".into(),
        )),
        "WEBHOOK" => Ok(Box::new(WebhookSender::from_settings(settings)?)),
        "GMAIL" => Ok(Box::new(GmailSender::from_settings(settings)?)),
        other => Err(SendError(format!(
            "Notification sender '{}' is not integrated in this build",
            other
        ))),
    }
}

/// Runs notification delivery off Tokio worker threads with an overall deadline.
pub async fn deliver_with_settings(
    settings: crate::state::AppSettings,
    channel: DeliveryChannel,
    to: Recipient,
    subject: String,
    body: String,
) -> Result<String, SendError> {
    let sender = configured_sender_for(&settings)?;
    sender.send_async(channel, &to, &subject, &body).await
}

/// The deployment's sender. Without a real vendor, production records the
/// message as FAILED instead of pretending it was delivered.
pub fn configured_sender() -> Result<Box<dyn NotificationSender>, SendError> {
    configured_sender_for(&crate::state::AppSettings::from_env())
}

/// A one-off credential alert to a manager's own mobile number.
///
/// The body carries a temporary password, so it does not go through the
/// notification log: that table is a delivery history, not a secret store. A
/// missing number is reported, never invented, and the caller decides whether
/// the issuing operation still succeeds.
pub async fn send_credential_sms(
    settings: &crate::state::AppSettings,
    to: &Recipient,
    subject: &str,
    body: &str,
) -> Result<(), SendError> {
    if to
        .phone
        .as_deref()
        .map(str::trim)
        .unwrap_or_default()
        .is_empty()
    {
        return Err(SendError(
            "The manager has no mobile number for the credential alert".into(),
        ));
    }
    deliver_with_settings(
        settings.clone(),
        DeliveryChannel::Sms,
        to.clone(),
        subject.to_string(),
        body.to_string(),
    )
    .await
    .map(|_| ())
}

/// What to send.
#[derive(Debug, Clone)]
pub struct Message {
    pub site_id: String,
    pub unit_id: Option<String>,
    pub channel: DeliveryChannel,
    pub category: &'static str,
    pub subject: String,
    pub body: String,
    pub dedupe_key: String,
    /// A legal notice that does not depend on consent.
    pub mandatory: bool,
}

impl Message {
    fn carries_debt(&self) -> bool {
        matches!(
            self.category,
            "DEBT_REMINDER"
                | "DEBT_NOTICE"
                | "COLLECTION"
                | "AUTOPAY"
                | "PLAN"
                | "PERIOD_CLOSED_STATEMENT"
                | "PERIOD_RECLOSED_REVISED_STATEMENT"
                | "KMK22_TENANT_OVERDUE_NOTICE"
        )
    }
}

pub struct NotificationService {
    state: AppState,
    store: FinanceStore,
    settings: crate::state::AppSettings,
}

impl NotificationService {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
            store: FinanceStore::new(state),
            settings: state.settings.clone(),
        }
    }

    /// The recipient for a unit's debtor (`OWNER` / `TENANT`).
    pub async fn debtor_recipient(&self, unit: &IndependentUnit, debtor: &str) -> Recipient {
        let found = self
            .store
            .read(|inner| debtor_user(inner, unit, debtor).cloned())
            .await;
        match found {
            Some(u) => Recipient {
                reference: u.id.clone(),
                name: u.full_name.clone(),
                email: Some(u.email.clone()).filter(|e| !e.trim().is_empty()),
                phone: Some(u.phone.clone()).filter(|p| !p.trim().is_empty()),
                has_app: true,
            },
            None => Recipient {
                reference: format!("unit:{}:{}", unit.id, debtor),
                name: if debtor == "TENANT" {
                    "Kiracı".into()
                } else {
                    "Kat Maliki".into()
                },
                email: None,
                phone: None,
                has_app: false,
            },
        }
    }

    /// Sends (or blocks) one message and returns its log row. A message with
    /// the same `dedupe_key` is returned as it was, without sending again.
    pub async fn deliver(&self, message: Message, to: &Recipient) -> FinanceResult<Notification> {
        self.deliver_once(message, to).await.map(|(row, _)| row)
    }

    /// Like [`Self::deliver`], and also says whether the returned row is new
    /// (`false`: the `dedupe_key` was already logged, so nothing was attempted).
    pub async fn deliver_once(
        &self,
        message: Message,
        to: &Recipient,
    ) -> FinanceResult<(Notification, bool)> {
        if message.dedupe_key.trim().is_empty() {
            return Err(invalid("A notification needs a dedupe key"));
        }
        let existing = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .notifications
                    .iter()
                    .find(|n| {
                        crate::auth::same_id(&n.site_id, &message.site_id)
                            && n.dedupe_key == message.dedupe_key
                    })
                    .cloned()
            })
            .await;
        if let Some(n) = existing {
            return Ok((n, false));
        }
        let opted_out = self
            .store
            .read(|inner| {
                inner.finance.consents.iter().any(|c| {
                    c.user_ref == to.reference
                        && c.channel == message.channel.as_str()
                        && !c.granted
                })
            })
            .await;
        let has_contact = match message.channel {
            DeliveryChannel::Email => to.email.is_some(),
            DeliveryChannel::Sms | DeliveryChannel::WhatsApp => to.phone.is_some(),
            DeliveryChannel::Push => to.has_app,
            _ => true,
        };
        let now = Utc::now();
        let mut row = Notification {
            id: 0,
            site_id: message.site_id.clone(),
            unit_id: message.unit_id.clone(),
            recipient_ref: to.reference.clone(),
            recipient_name: to.name.clone(),
            channel: message.channel.as_str().to_string(),
            category: message.category.to_string(),
            subject: message.subject.clone(),
            body: message.body.clone(),
            status: NOTIFY_SENT.to_string(),
            block_reason: None,
            provider_ref: None,
            dedupe_key: message.dedupe_key.clone(),
            created_at: now,
            sent_at: None,
            withdrawn_at: None,
            withdrawn_by: None,
            edited_at: None,
        };
        match check_delivery(
            message.channel,
            message.carries_debt(),
            message.mandatory,
            opted_out,
            has_contact,
        ) {
            Err(refusal) => {
                row.status = NOTIFY_BLOCKED.to_string();
                row.block_reason = Some(refusal.to_string());
            }
            Ok(()) => match deliver_with_settings(
                self.settings.clone(),
                message.channel,
                to.clone(),
                message.subject.clone(),
                message.body.clone(),
            )
            .await
            {
                Ok(reference) => {
                    row.provider_ref = Some(reference);
                    row.sent_at = Some(now);
                }
                Err(e) => {
                    row.status = NOTIFY_FAILED.to_string();
                    row.block_reason = Some(e.to_string());
                }
            },
        }
        Ok((self.store.insert(row, col::notifications).await?, true))
    }

    /// E-mails every site manager (not personal data about a debtor).
    pub async fn notify_staff(
        &self,
        site_id: &str,
        category: &'static str,
        subject: &str,
        body: &str,
        dedupe_key: &str,
    ) -> FinanceResult<Vec<Notification>> {
        let today = management_term_service::today(&self.state, site_id).await;
        let managers: Vec<Recipient> = self
            .store
            .read(|inner| {
                management_term_service::role_holders(inner, site_id, Role::SiteManager, today)
                    .into_iter()
                    .map(|u| Recipient {
                        reference: u.id.clone(),
                        name: u.full_name.clone(),
                        email: Some(u.email.clone()),
                        phone: Some(u.phone.clone()).filter(|p| !p.is_empty()),
                        has_app: true,
                    })
                    .collect()
            })
            .await;
        let mut out = Vec::new();
        for m in managers {
            let message = Message {
                site_id: site_id.to_string(),
                unit_id: None,
                channel: DeliveryChannel::Email,
                category,
                subject: subject.to_string(),
                body: body.to_string(),
                dedupe_key: format!("{}:{}", dedupe_key, m.reference),
                mandatory: true,
            };
            out.push(self.deliver(message, &m).await?);
        }
        Ok(out)
    }

    /// A site-wide announcement. A debt category on a group channel is refused
    /// and logged (KVKK 2026/348).
    pub async fn broadcast(
        &self,
        caller: &Caller,
        channel: &str,
        category: &str,
        subject: &str,
        body: &str,
    ) -> FinanceResult<Notification> {
        let channel = DeliveryChannel::parse(channel).map_err(|e| invalid(e.to_string()))?;
        let category = crate::models::NOTIFICATION_CATEGORIES
            .into_iter()
            .find(|c| c.eq_ignore_ascii_case(category.trim()))
            .ok_or_else(|| invalid(format!("Unknown notification category '{}'", category)))?;
        let to = Recipient {
            reference: format!("site:{}:all", caller.site_id),
            name: "Tüm sakinler".into(),
            email: None,
            phone: None,
            has_app: true,
        };
        let message = Message {
            site_id: caller.site_id.clone(),
            unit_id: None,
            channel,
            category,
            subject: subject.trim().to_string(),
            body: body.trim().to_string(),
            dedupe_key: format!("broadcast:{}", uuid::Uuid::new_v4().simple()),
            mandatory: false,
        };
        self.deliver(message, &to).await
    }

    /// Staff see the site's log; a resident sees the messages addressed to them.
    pub async fn list(&self, caller: &Caller, limit: usize) -> Vec<Notification> {
        self.store
            .read(|inner| {
                // A resident without a login is addressed as `person-<id>`; that is this
                // account only when it is linked to the same person, not the same number.
                let own_person = crate::auth::find_account(&inner.users, &caller.user_id)
                    .and_then(|u| u.person_id)
                    .map(|person| format!("person-{person}"));
                let mine = |recipient: &str| {
                    if recipient.starts_with("person-") {
                        own_person.as_deref() == Some(recipient) || caller.user_id == recipient
                    } else {
                        crate::auth::same_id(recipient, &caller.user_id)
                    }
                };
                let mut rows: Vec<Notification> = inner
                    .finance
                    .notifications
                    .iter()
                    .filter(|n| crate::auth::same_id(&n.site_id, &caller.site_id))
                    .filter(|n| {
                        caller.is_staff()
                            || caller.is_auditor() && n.category == "SYSTEM"
                            || mine(&n.recipient_ref)
                            || crate::services::announcement_service::is_live(n, &caller.site_id)
                    })
                    .cloned()
                    .collect();
                rows.sort_by_key(|a| std::cmp::Reverse(a.created_at));

                rows.truncate(limit.clamp(1, 500));
                rows
            })
            .await
    }
}
