# Password recovery email delivery

Password accounts and invited accounts awaiting their first password can request recovery from the sign-in screen. An earlier activation link cannot replace a password set through recovery. Google-only accounts should use Google sign-in. Recovery links expire after one hour and can be used once; a successful reset revokes existing sessions. Requests return the same response whether or not the account exists. A new request is limited to one per account per minute.

Configure `SITEPULSE_PUBLIC_APP_URL` as the externally reachable HTTPS address of the Flutter application. Two delivery providers are supported:

- **Gmail SMTP**: set `SITEPULSE_NOTIFICATION_SENDER=GMAIL`, `SITEPULSE_GMAIL_ADDRESS` to the sender Gmail address, and `SITEPULSE_GMAIL_APP_PASSWORD` to a Google App Password. Non-email channels (such as SMS or push) require `SITEPULSE_NOTIFICATION_WEBHOOK_URL` to also be configured as a fallback gateway.
- **Webhook gateway**: set `SITEPULSE_NOTIFICATION_SENDER=WEBHOOK`, `SITEPULSE_NOTIFICATION_WEBHOOK_URL` to the HTTPS endpoint of a delivery gateway, and optionally `SITEPULSE_NOTIFICATION_WEBHOOK_TOKEN` to its bearer token. SitePulse posts JSON with `channel`, `recipient` (including `email`), `subject`, and `body`. In production the gateway URL must use HTTPS.

Treat the message body, Gmail app password, and gateway credentials as secrets. The default `LOG` sender does not deliver messages and does not log recovery links. Configure and test a mail provider before enabling recovery for users.
