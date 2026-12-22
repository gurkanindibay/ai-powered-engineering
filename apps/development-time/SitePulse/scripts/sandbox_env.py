"""Keeps locally launched test backends from sending real notifications.

``backend/.env`` may select the Gmail or webhook sender for a developer's own
server. A sandbox or a test run started from the same file must not use them.
"""
from __future__ import annotations

from typing import MutableMapping

REAL_SENDER_CREDENTIALS = ("SITEPULSE_GMAIL_ADDRESS", "SITEPULSE_GMAIL_APP_PASSWORD")


def force_log_sender(env: MutableMapping[str, str]) -> None:
    """Select the LOG sender and drop the Gmail credentials from ``env``."""
    env["SITEPULSE_NOTIFICATION_SENDER"] = "LOG"
    for name in REAL_SENDER_CREDENTIALS:
        env.pop(name, None)
