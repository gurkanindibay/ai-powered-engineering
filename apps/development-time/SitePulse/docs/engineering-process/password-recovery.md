# Password recovery email delivery

All password accounts can request recovery from the sign-in screen. Google-only accounts should use Google sign-in. Recovery links expire after one hour and can be used once; a successful reset revokes existing sessions. Requests return the same response whether or not the account exists. A new request is limited to one per account per minute.

Configure `SITEPULSE_PUBLIC_APP_URL` as the externally reachable HTTPS address of the Flutter application. To deliver messages, set `SITEPULSE_NOTIFICATION_SENDER=WEBHOOK`, `SITEPULSE_NOTIFICATION_WEBHOOK_URL` to the HTTPS endpoint of a delivery gateway, and optionally `SITEPULSE_NOTIFICATION_WEBHOOK_TOKEN` to its bearer token. The gateway must send email; SitePulse posts JSON with `channel`, `recipient` (including `email`), `subject`, and `body`. Treat the message body and gateway credentials as secrets. In production the gateway URL must use HTTPS.

The default `LOG` sender does not deliver messages and does not log recovery links. SitePulse does not provide a built-in SMTP transport. Configure and test an email gateway before enabling recovery for users.
