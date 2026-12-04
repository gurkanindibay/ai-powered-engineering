"""Stored copy of the review queue, written by the dispatcher and read by the cockpit.

The cockpit never queries GitHub when it renders. Each dispatcher pass saves the
rows it saw here; when GitHub cannot be reached, the last rows stay in place with
the error beside them.
"""
from __future__ import annotations

from datetime import datetime, timezone
import json
import logging
from pathlib import Path
from typing import Any

from scripts.engineering_harness.contracts import redact
from scripts.token_tracker.probe import write_json_0600

LOGGER = logging.getLogger(__name__)

# Skipped queue entries that still wait for something the author has to do.
WAITING_SKIP_REASONS = frozenset({"draft", "not_submitted"})
_DISPATCH_FIELDS = (
    "status", "transport", "provider", "canonical_provider", "model", "resume_after",
    "exhausted_providers", "detail", "failure_stage", "dispatch_state", "worker_state",
    "review_outcome", "posted_review", "last_verified_at", "payload_path", "reconciliation",
    "dispatched_at", "stuck", "stuck_since", "verification_attempts",
    "redispatch_count", "needs_attention",
    "verification_pending_since", "last_verification_attempt_at", "next_verification_at",
)


def snapshot_path(local_root: Path) -> Path:
    return local_root / "review_queue_snapshot.json"


def read_snapshot(local_root: Path) -> dict[str, Any] | None:
    """Return the stored snapshot, None when never written; raise when unreadable."""
    try:
        text = snapshot_path(local_root).read_text(encoding="utf-8")
    except FileNotFoundError:
        return None
    data = json.loads(text)
    if not isinstance(data, dict) or not isinstance(data.get("rows"), list):
        raise ValueError("review queue snapshot has an unexpected shape")
    return data


def _previous(local_root: Path) -> dict[str, Any]:
    try:
        return read_snapshot(local_root) or {}
    except (OSError, ValueError):
        return {}


def _dispatch_summary(result: dict[str, Any]) -> dict[str, Any]:
    summary = {field: result[field] for field in _DISPATCH_FIELDS if result.get(field) is not None}
    if "detail" in summary:
        summary["detail"] = str(redact(str(summary["detail"])))[:240]
    return summary


def _write(local_root: Path, payload: dict[str, Any]) -> None:
    try:
        write_json_0600(snapshot_path(local_root), payload)
    except OSError:
        # The snapshot only feeds the cockpit; dispatch must carry on without it.
        LOGGER.warning("Unable to store the review queue snapshot", exc_info=True)


def record_queue(
    local_root: Path,
    *,
    repo: str,
    queue: dict[str, list[dict[str, Any]]],
    results: list[dict[str, Any]] | None = None,
    stored_dispatches: dict[str, dict[str, Any]] | None = None,
    idle_timeout_seconds: int | None = None,
) -> None:
    """Replace the stored rows with what a successful GitHub query returned."""
    now = datetime.now(timezone.utc).isoformat()
    earlier = {(row.get("pr"), row.get("head")): row for row in _previous(local_root).get("rows", [])}
    outcomes = {(res.get("pr"), str(res.get("head"))): res for res in results or []}
    launched = {
        (record.get("pr"), str(record.get("head"))): record
        for record in sorted((stored_dispatches or {}).values(), key=lambda r: str(r.get("dispatched_at") or ""))
    }
    rows: list[dict[str, Any]] = []
    for bucket in ("ready", "waiting_ci", "skipped"):
        for entry in queue.get(bucket, []):
            if bucket == "skipped" and entry.get("reason") not in WAITING_SKIP_REASONS:
                continue
            key = (entry.get("number"), str(entry.get("head")))
            before = earlier.get(key, {})
            outcome = outcomes.get(key)
            dispatch = before.get("dispatch")
            if outcome and outcome.get("status") != "already_dispatched":
                dispatch = _dispatch_summary(outcome)
            elif dispatch is None and key in launched:
                dispatch = _dispatch_summary(launched[key])
            rows.append({
                "pr": entry.get("number"),
                "head": entry.get("head"),
                "title": entry.get("title"),
                "ci": entry.get("ci"),
                "readiness": bucket,
                "reason": entry.get("reason"),
                "queued_since": entry.get("submitted_at") or before.get("queued_since") or now,
                # A dispatch belongs to the ready round it was made for.
                "dispatch": dispatch if bucket == "ready" else None,
            })
    _write(local_root, {
        "schema_version": 1, "repo": repo, "observed_at": now, "error": None, "error_at": None,
        "idle_timeout_seconds": idle_timeout_seconds, "rows": rows,
    })


def record_failure(local_root: Path, *, repo: str, error: str, idle_timeout_seconds: int | None = None) -> None:
    """Keep the last known rows and their observation time, and note why they are old."""
    previous = _previous(local_root)
    _write(local_root, {
        "schema_version": 1,
        "repo": repo,
        "observed_at": previous.get("observed_at"),
        "error": str(redact(error))[:240],
        "error_at": datetime.now(timezone.utc).isoformat(),
        "idle_timeout_seconds": idle_timeout_seconds,
        "rows": previous.get("rows", []),
    })
