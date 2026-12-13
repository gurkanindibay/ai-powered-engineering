//! Real notification sender: the WEBHOOK gateway behind `NotificationSender`.
//! This binary owns the process environment, so the delivery checks live in a
//! single sequential test.

use sitepulse_backend::domain::kvkk::DeliveryChannel;
use sitepulse_backend::models::{NOTIFY_FAILED, NOTIFY_SENT};
use sitepulse_backend::services::notification_service::{
    configured_sender_for, GmailSender, Message, NotificationSender, NotificationService,
    Recipient, WebhookSender,
};
use sitepulse_backend::state::{AppState, GmailCredentials};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;

const TOKEN: &str = "test-gateway-token-not-real";

/// Serves one canned response and returns the raw request it received.
async fn gateway(
    status_line: &'static str,
    body: &'static str,
) -> (String, tokio::task::JoinHandle<String>) {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}/send", listener.local_addr().unwrap());
    let handle = tokio::spawn(async move {
        let (mut socket, _) = listener.accept().await.unwrap();
        let mut buf = vec![0u8; 8192];
        let mut raw = Vec::new();
        loop {
            let n = socket.read(&mut buf).await.unwrap();
            raw.extend_from_slice(&buf[..n]);
            let text = String::from_utf8_lossy(&raw).to_string();
            if let Some(idx) = text.find("\r\n\r\n") {
                let len = text
                    .lines()
                    .find_map(|l| {
                        l.to_ascii_lowercase()
                            .strip_prefix("content-length:")
                            .and_then(|v| v.trim().parse::<usize>().ok())
                    })
                    .unwrap_or(0);
                if raw.len() >= idx + 4 + len {
                    break;
                }
            }
            if n == 0 {
                break;
            }
        }
        let reply = format!(
            "HTTP/1.1 {}\r\ncontent-type: application/json\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{}",
            status_line,
            body.len(),
            body
        );
        socket.write_all(reply.as_bytes()).await.unwrap();
        String::from_utf8_lossy(&raw).to_string()
    });
    (url, handle)
}

fn message(key: &str) -> Message {
    Message {
        site_id: "1".into(),
        unit_id: Some("d-14".into()),
        channel: DeliveryChannel::Sms,
        category: "DEBT_REMINDER",
        subject: "Aidat hatirlatma".into(),
        body: "Odenmemis aidatiniz var".into(),
        dedupe_key: key.into(),
        mandatory: false,
    }
}

fn resident() -> Recipient {
    Recipient {
        reference: "usr-owner-14".into(),
        name: "Ahmet".into(),
        email: Some("ahmet@example.test".into()),
        phone: Some("+90 555 000 00 00".into()),
        has_app: true,
    }
}

#[test]
fn production_refuses_a_plain_http_gateway_and_never_prints_credentials() {
    let http_err = WebhookSender::new("http://gw.example.test", None, true).unwrap_err();
    assert!(http_err.to_string().contains("https URL"));
    let empty_err = WebhookSender::new("", None, false).unwrap_err();
    assert!(empty_err.to_string().contains("https URL"));
    let sender = WebhookSender::new(
        "https://gw.example.test/k?key=SECRET",
        Some(TOKEN.into()),
        true,
    )
    .unwrap();
    let printed = format!("{:?}", sender);
    assert!(!printed.contains("SECRET") && !printed.contains(TOKEN));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
// covers: SC-02-04-02
async fn when_a_reminder_is_delivered_then_the_gateway_receives_it_once_and_failures_are_recorded()
{
    let mut state = AppState::new_with_test_fixtures();
    state.settings.notification_sender = "WEBHOOK".into();
    state.settings.notification_webhook_token = Some(TOKEN.into());

    // Delivered: bearer token and payload reach the gateway, provider id is kept.
    let (url, handle) = gateway("200 OK", r#"{"id":"sms-123"}"#).await;
    state.settings.notification_webhook_url = Some(url.clone());
    let sent = NotificationService::new(&state)
        .deliver(message("k-1"), &resident())
        .await
        .unwrap();
    assert_eq!(sent.status, NOTIFY_SENT);
    assert_eq!(sent.provider_ref.as_deref(), Some("sms-123"));
    let request = handle.await.unwrap();
    assert!(request.contains(&format!("Bearer {}", TOKEN)));
    assert!(request.contains("\"channel\":\"SMS\"") && request.contains("+90 555 000 00 00"));

    // Dedupe: the same key never reaches the gateway again (no listener is up).
    let again = NotificationService::new(&state)
        .deliver(message("k-1"), &resident())
        .await
        .unwrap();
    assert_eq!(again.id, sent.id);

    // A gateway error is a FAILED row that leaks neither URL nor token.
    let (url, handle) = gateway("503 Service Unavailable", "{}").await;
    state.settings.notification_webhook_url = Some(url.clone());
    let failed = NotificationService::new(&state)
        .deliver(message("k-2"), &resident())
        .await
        .unwrap();
    handle.await.unwrap();
    assert_eq!(failed.status, NOTIFY_FAILED);
    let reason = failed.block_reason.unwrap();
    assert!(reason.contains("503") && !reason.contains(&url) && !reason.contains(TOKEN));

    // An unreachable gateway is also recorded as FAILED.
    state.settings.notification_webhook_url = Some("http://127.0.0.1:1/send".into());
    let down = NotificationService::new(&state)
        .deliver(message("k-3"), &resident())
        .await
        .unwrap();
    assert_eq!(down.status, NOTIFY_FAILED);
    assert!(!down.block_reason.unwrap().contains("127.0.0.1"));
}

#[test]
fn gmail_sender_requires_credentials_and_never_prints_app_password() {
    let mut state = AppState::new_with_test_fixtures();
    state.settings.notification_sender = "GMAIL".into();
    state.settings.gmail_credentials = None;
    let missing = configured_sender_for(&state.settings).err().unwrap();
    assert!(missing.to_string().contains("SITEPULSE_GMAIL_ADDRESS"));

    state.settings.gmail_credentials = Some(GmailCredentials {
        address: "not-an-email".into(),
        app_password: "abcd efgh ijkl mnop".into(),
    });
    let invalid_addr = GmailSender::from_settings(&state.settings).unwrap_err();
    assert!(invalid_addr.to_string().contains("address is invalid"));

    state.settings.gmail_credentials = Some(GmailCredentials {
        address: "sitepulse@example.com".into(),
        app_password: "   ".into(),
    });
    let empty_pw = GmailSender::from_settings(&state.settings).unwrap_err();
    assert!(empty_pw.to_string().contains("app password is required"));

    let creds = GmailCredentials {
        address: "sitepulse@example.com".into(),
        app_password: "abcd efgh ijkl mnop".into(),
    };
    assert!(!format!("{:?}", creds).contains("abcd"));
    state.settings.gmail_credentials = Some(creds);

    let sender = GmailSender::from_settings(&state.settings).unwrap();
    assert_eq!(sender.name(), "GMAIL");
    assert!(!format!("{:?}", sender).contains("abcd"));

    let configured = configured_sender_for(&state.settings).unwrap();
    assert_eq!(configured.name(), "GMAIL");
}

#[tokio::test]
async fn gmail_sender_rejects_missing_or_invalid_recipient_email() {
    let mut state = AppState::new_with_test_fixtures();
    state.settings.notification_sender = "GMAIL".into();
    state.settings.gmail_credentials = Some(GmailCredentials {
        address: "sitepulse@example.com".into(),
        app_password: "abcd efgh ijkl mnop".into(),
    });
    let sender = GmailSender::from_settings(&state.settings).unwrap();

    let mut no_email = resident();
    no_email.email = None;
    let err = sender
        .send_async(DeliveryChannel::Email, &no_email, "Reset", "Link")
        .await
        .unwrap_err();
    assert!(err.to_string().contains("recipient is required"));

    let mut bad_email = resident();
    bad_email.email = Some("invalid-address".into());
    let err = sender
        .send_async(DeliveryChannel::Email, &bad_email, "Reset", "Link")
        .await
        .unwrap_err();
    assert!(err.to_string().contains("recipient is invalid"));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn gmail_sender_routes_non_email_to_webhook_and_rejects_without_gateway() {
    let mut state = AppState::new_with_test_fixtures();
    state.settings.notification_sender = "GMAIL".into();
    state.settings.gmail_credentials = Some(GmailCredentials {
        address: "sitepulse@example.com".into(),
        app_password: "abcd efgh ijkl mnop".into(),
    });

    // Without a fallback webhook URL, SMS delivery fails cleanly.
    let failed = NotificationService::new(&state)
        .deliver(message("gmail-sms-1"), &resident())
        .await
        .unwrap();
    assert_eq!(failed.status, NOTIFY_FAILED);
    assert!(failed
        .block_reason
        .unwrap()
        .contains("notification gateway is required"));

    // With a fallback webhook URL, non-email channels route through the gateway.
    let (url, handle) = gateway("200 OK", r#"{"id":"sms-456"}"#).await;
    state.settings.notification_webhook_url = Some(url);
    state.settings.notification_webhook_token = Some(TOKEN.into());
    let sent = NotificationService::new(&state)
        .deliver(message("gmail-sms-2"), &resident())
        .await
        .unwrap();
    assert_eq!(sent.status, NOTIFY_SENT);
    assert_eq!(sent.provider_ref.as_deref(), Some("sms-456"));
    let request = handle.await.unwrap();
    assert!(request.contains("\"channel\":\"SMS\""));
}

#[tokio::test]
async fn gmail_sender_delivers_email_envelope_and_cancels_in_flight_work_on_timeout() {
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex};
    use std::time::Duration;

    let mut state = AppState::new_with_test_fixtures();
    state.settings.notification_sender = "GMAIL".into();
    state.settings.gmail_credentials = Some(GmailCredentials {
        address: "sitepulse@example.com".into(),
        app_password: "secret-app-password".into(),
    });

    type CapturedEmail = (String, Vec<String>, String);
    let captured: Arc<Mutex<Option<CapturedEmail>>> = Arc::new(Mutex::new(None));
    let captured_ref = Arc::clone(&captured);
    let ok_sender = GmailSender::with_transport_for_test(
        &state.settings,
        Duration::from_secs(2),
        Arc::new(move |msg| {
            let captured_ref = Arc::clone(&captured_ref);
            Box::pin(async move {
                let from = msg
                    .envelope()
                    .from()
                    .map(|a| a.to_string())
                    .unwrap_or_default();
                let to = msg.envelope().to().iter().map(|a| a.to_string()).collect();
                let raw = String::from_utf8_lossy(&msg.formatted()).to_string();
                *captured_ref.lock().unwrap() = Some((from, to, raw));
                Ok(())
            })
        }),
    )
    .unwrap();

    let reference = ok_sender
        .send_async(
            DeliveryChannel::Email,
            &resident(),
            "Password reset",
            "Reset link body",
        )
        .await
        .unwrap();
    assert!(reference.starts_with("GMAIL-"));
    let (from, to, raw) = captured.lock().unwrap().clone().unwrap();
    assert_eq!(from, "sitepulse@example.com");
    assert_eq!(to, vec!["ahmet@example.test".to_string()]);
    assert!(raw.contains("Subject: Password reset"));
    assert!(raw.contains("Reset link body"));

    let failing_sender = GmailSender::with_transport_for_test(
        &state.settings,
        Duration::from_secs(2),
        Arc::new(|_| {
            Box::pin(async move {
                Err(
                    sitepulse_backend::services::notification_service::SendError(
                        "Gmail delivery failed".into(),
                    ),
                )
            })
        }),
    )
    .unwrap();
    let err = failing_sender
        .send_async(DeliveryChannel::Email, &resident(), "Reset", "Secret body")
        .await
        .unwrap_err();
    let msg = err.to_string();
    assert!(msg.contains("Gmail delivery failed"));
    assert!(!msg.contains("secret-app-password") && !msg.contains("Secret body"));

    struct CancelGuard(Arc<AtomicBool>);
    impl Drop for CancelGuard {
        fn drop(&mut self) {
            self.0.store(true, Ordering::SeqCst);
        }
    }
    let cancelled = Arc::new(AtomicBool::new(false));
    let cancelled_ref = Arc::clone(&cancelled);
    let completed_after_deadline = Arc::new(AtomicBool::new(false));
    let completed_ref = Arc::clone(&completed_after_deadline);
    let slow_sender = GmailSender::with_transport_for_test(
        &state.settings,
        Duration::from_millis(20),
        Arc::new(move |_| {
            let cancelled_ref = Arc::clone(&cancelled_ref);
            let completed_ref = Arc::clone(&completed_ref);
            Box::pin(async move {
                let _guard = CancelGuard(cancelled_ref);
                std::future::pending::<()>().await;
                completed_ref.store(true, Ordering::SeqCst);
                Ok(())
            })
        }),
    )
    .unwrap();
    let timeout_err = slow_sender
        .send_async(DeliveryChannel::Email, &resident(), "Reset", "Link")
        .await
        .unwrap_err();
    assert!(timeout_err.to_string().contains("timed out"));
    assert!(cancelled.load(Ordering::SeqCst));
    assert!(!completed_after_deadline.load(Ordering::SeqCst));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn webhook_sender_cancels_in_flight_request_on_timeout() {
    use std::time::Duration;

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}/send", listener.local_addr().unwrap());
    let server = tokio::spawn(async move {
        let (mut socket, _) = listener.accept().await.unwrap();
        let mut buf = [0u8; 1024];
        loop {
            match socket.read(&mut buf).await {
                Ok(0) => return true,
                Ok(_) => continue,
                Err(_) => return false,
            }
        }
    });

    let sender = WebhookSender::new(&url, Some(TOKEN.into()), false).unwrap();
    let err = sender
        .send_with_deadline(
            DeliveryChannel::Email,
            &resident(),
            "Reset",
            "Link",
            Duration::from_millis(50),
        )
        .await
        .unwrap_err();
    assert!(err.to_string().contains("timed out"));

    let closed_cleanly = tokio::time::timeout(Duration::from_secs(2), server)
        .await
        .unwrap()
        .unwrap();
    assert!(closed_cleanly);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn gmail_sender_credential_sms_routes_through_webhook_without_storing_secret() {
    let mut state = AppState::new_with_test_fixtures();
    let initial_notifications = state.inner.read().await.finance.notifications.len();
    state.settings.notification_sender = "GMAIL".into();
    state.settings.gmail_credentials = Some(GmailCredentials {
        address: "sitepulse@example.com".into(),
        app_password: "abcd efgh ijkl mnop".into(),
    });
    let (url, handle) = gateway("200 OK", r#"{"id":"cred-sms-1"}"#).await;
    state.settings.notification_webhook_url = Some(url);
    state.settings.notification_webhook_token = Some(TOKEN.into());

    sitepulse_backend::services::notification_service::send_credential_sms(
        &state.settings,
        &resident(),
        "SitePulse temporary password",
        "TempPass!99",
    )
    .await
    .unwrap();

    let request = handle.await.unwrap();
    assert!(request.contains(&format!("Bearer {}", TOKEN)));
    assert!(request.contains("\"channel\":\"SMS\"") && request.contains("TempPass!99"));
    assert_eq!(
        state.inner.read().await.finance.notifications.len(),
        initial_notifications
    );
}
