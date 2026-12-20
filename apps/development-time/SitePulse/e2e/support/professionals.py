"""Arrange accountant and auditor accounts the way a manager does: invite, then activate (STORY-07-20)."""
from __future__ import annotations

import hashlib
import uuid


def manager_session(api, email: str, password: str):
    """A signed-in manager who has just re-entered the password (granting access needs step-up)."""
    session = api.login(email, password)
    api.call("POST", "/api/v1/auth/step-up", session.token, body={"password": password})
    return session


def invite(api, manager, email: str, role: str, *, full_name: str = "Deniz Kaya", agreement: bool = True) -> dict:
    body = {"email": email, "full_name": full_name, "role": role}
    if role == "ACCOUNTANT" and agreement:
        body["agreement"] = {"signed_on": "2025-01-05", "reference": "DPA-E2E"}
    return api.call("POST", "/api/v1/site-admin/professionals", manager.token, body=body)


def activate(api, stack, email: str, password: str) -> None:
    """Follow the activation link. Only the token's digest is stored, so a known one replaces it."""
    token = uuid.uuid4().hex + uuid.uuid4().hex
    digest = hashlib.sha256(token.encode()).hexdigest()
    stack.sql(
        f"UPDATE account_activations SET token_hash = '{digest}' "
        "WHERE used_at IS NULL AND purpose = 'ACTIVATE' AND user_id = "
        f"(SELECT id FROM users WHERE lower(email) = lower('{email}') AND is_active);"
    )
    api.call("POST", "/api/v1/auth/activate", body={"token": token, "new_password": password})


def plant_token(stack, email: str, purpose: str = "ACTIVATE") -> str:
    """Give the open link of `purpose` for `email` a known token (only its digest is stored)."""
    token = uuid.uuid4().hex + uuid.uuid4().hex
    digest = hashlib.sha256(token.encode()).hexdigest()
    stack.sql(
        f"UPDATE account_activations SET token_hash = '{digest}' "
        f"WHERE used_at IS NULL AND purpose = '{purpose}' AND user_id = "
        f"(SELECT id FROM users WHERE lower(email) = lower('{email}') AND is_active);"
    )
    return token
