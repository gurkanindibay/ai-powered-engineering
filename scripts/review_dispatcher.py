#!/usr/bin/env python3
"""Event-driven PR review dispatcher (zero always-on LLM reviewer, zero SQLite).

Replaces the standing idle LLM reviewer wait loop with a 0-token event
listener inside the harness coordinator:

1. Receives instant review-start triggers from GitHub webhooks
   (``gh webhook forward`` via ``pr_review_watch``), a local HTTP trigger
   endpoint (``POST /webhook`` or ``POST /trigger``), local JSON event files
   (``.agents/local/events/review/*.json``), or an explicit one-shot
   ``review-event`` invocation (e.g., immediately after ``gh pr ready``).
2. Evaluates ``pr_review_queue.build_queue`` (round semantics: non-draft,
   finished CI, sent for review since ``local-reviewer-agent[bot]``'s last
   review) and skips red-CI heads unless overridden.
3. Runs the SQLite-free live canary probe (``token_tracker.probe``) before
   selecting a reviewer so EXHAUSTED providers (e.g., Claude Opus at weekly
   limit) are never opened; falls back to the highest-priority healthy target
   or parks (``parked_awaiting_quota``) cleanly.
4. Deduplicates dispatches per ``(pr_number, head[:12], ci)`` in a ``0600``
   JSON state file so each review round triggers at most once.
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import fcntl
import hashlib
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import threading
import time
from typing import Any, Callable, Iterator
import uuid

REPO_ROOT = Path(__file__).resolve().parents[1]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))
if str(REPO_ROOT / "scripts") not in sys.path:
    sys.path.insert(0, str(REPO_ROOT / "scripts"))

import pr_review_queue as queue_tool  # noqa: E402
import pr_review_watch as watch_tool  # noqa: E402
from scripts.engineering_harness import routing, t3  # noqa: E402
from scripts.harness_console import review_snapshot  # noqa: E402
from scripts.token_tracker.probe import (  # noqa: E402
    DEFAULT_PROBE_IDLE_TIMEOUT_SECONDS,
    DEFAULT_PROBE_MODELS,
    DEFAULT_PROBE_TTL_SECONDS,
    INACTIVE_TIMEOUT_REASON,
    ProbeRunner,
    apply_probe_results,
    deactivate_probe,
    detection_window_state,
    probe_provider,
    read_probe_activity,
    touch_probe_activity,
    write_json_0600,
)

DEFAULT_LAUNCHERS_PATH = REPO_ROOT / "config" / "engineering-harness" / "launchers.json"
MODEL_MAX_ATTEMPTS = 3
MODEL_RETRY_INITIAL_DELAY_SECONDS = 1.0

Gh = queue_tool.Gh
Spawner = Callable[[list[str], str], tuple[int, str, str]]
ReviewVerifier = Callable[[int, str], bool | dict[str, Any]]
REVIEW_VERIFY_ATTEMPTS = 16
REVIEW_VERIFY_INTERVAL_SECONDS = 1.0
REVIEW_VERIFY_RETRY_DELAYS_SECONDS = (15, 30, 60, 120, 300)
REVIEW_STUCK_AFTER_SECONDS = 300
MAX_REVIEW_REDISPATCHES_PER_ROUND = 1
REVIEW_RETRY_INITIAL_DELAY_SECONDS = 300
REVIEW_RETRY_MAX_DELAY_SECONDS = 3600
REVIEW_DIAGNOSTIC_MAX_CHARS = 1200
REVIEWER_CLI_TIMEOUT_SECONDS = 600


def _safe_diagnostic_text(value: str, limit: int = REVIEW_DIAGNOSTIC_MAX_CHARS) -> str:
    """Keep useful reviewer failure context while excluding common secrets and PII."""
    text = value.strip()
    for pattern in (
        r"(?i)\b(?:gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,})\b",
        r"(?i)\b(?:bearer|token)\s+[A-Za-z0-9._~+/=-]{16,}",
        r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b",
        r"(?<!\w)(?:\+?\d[\d ()-]{7,}\d)(?!\w)",
    ):
        text = re.sub(pattern, "[REDACTED]", text)
    return text[-limit:]


def _review_run_diagnostic(stdout: str, stderr: str, returncode: int) -> dict[str, Any]:
    """Summarize CLI evidence without persisting full PR contents or tool transcripts."""
    event_types: list[str] = []
    messages: list[str] = []
    error_details: list[str] = []
    for line in stdout.splitlines():
        try:
            event = json.loads(line)
        except (TypeError, ValueError):
            continue
        if not isinstance(event, dict):
            continue
        event_type = str(event.get("type") or "")
        if event_type:
            event_types.append(event_type)
        item = event.get("item")
        if isinstance(item, dict):
            item_type = str(item.get("type") or "")
            if item_type:
                event_types.append(item_type)
            if item_type.lower() in {"agent_message", "agentmessage"}:
                message = item.get("text")
                if isinstance(message, str):
                    messages.append(message)
            if item_type.lower() == "error":
                message = item.get("message")
                if isinstance(message, str):
                    error_details.append(message)
        result = event.get("result")
        if isinstance(result, str):
            messages.append(result)
        if str(event_type).lower() in {"error", "turn.failed"}:
            message = event.get("message") or event.get("error")
            if isinstance(message, str):
                error_details.append(message)
    fallback = stdout if not event_types else ""
    excerpt = messages[-1] if messages else (error_details[-1] if error_details else fallback or stderr)
    lowered = excerpt.lower()
    if any(word in lowered for word in ("review_not_posted", "no review was posted", "stopped before reviewing")):
        outcome = "agent_reported_no_review"
    elif returncode != 0 or error_details:
        outcome = "cli_error_without_review"
    else:
        outcome = "cli_exited_without_visible_review"
    return {
        "outcome": outcome,
        "returncode": returncode,
        "event_types": event_types[-12:],
        "error": _safe_diagnostic_text(error_details[-1]) if error_details else None,
        "message_excerpt": _safe_diagnostic_text(excerpt) if excerpt else None,
    }


def _append_no_review_log(local_root: Path, diagnostic: dict[str, Any]) -> str:
    """Append a private JSONL record for a reviewer run that left no verified PR review."""
    path = local_root / "review_no_post.log"
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(fd, "a", encoding="utf-8") as handle:
        os.chmod(path, 0o600)
        handle.write(json.dumps(diagnostic, sort_keys=True) + "\n")
    return str(path)


def _parse_timestamp(value: Any) -> datetime | None:
    if not value:
        return None
    try:
        parsed = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def _update_review_stuck_state(record: dict[str, Any], now: datetime) -> bool:
    """Mark an unresolved dispatch stuck after five minutes without a posted review."""
    started = _parse_timestamp(record.get("verification_pending_since") or record.get("dispatched_at"))
    stuck = started is not None and (now - started).total_seconds() >= REVIEW_STUCK_AFTER_SECONDS
    record["stuck"] = stuck
    if stuck:
        record.setdefault("stuck_since", (started + timedelta(seconds=REVIEW_STUCK_AFTER_SECONDS)).isoformat())
    else:
        record.pop("stuck_since", None)
    return stuck


def _schedule_review_verification(record: dict[str, Any], now: datetime) -> None:
    """Persist bounded retry backoff so the periodic coordinator can recover without API hammering."""
    attempts = int(record.get("verification_attempts") or 0) + 1
    delay = REVIEW_VERIFY_RETRY_DELAYS_SECONDS[min(attempts - 1, len(REVIEW_VERIFY_RETRY_DELAYS_SECONDS) - 1)]
    now_iso = now.isoformat()
    record.setdefault("verification_pending_since", record.get("dispatched_at") or now_iso)
    record.update({
        "verification_attempts": attempts,
        "last_verification_attempt_at": now_iso,
        "next_verification_at": (now + timedelta(seconds=delay)).isoformat(),
    })
    _update_review_stuck_state(record, now)


def _schedule_terminal_review_retry(record: dict[str, Any], now: datetime) -> datetime:
    """Back off failed review rounds, while keeping them eligible for recovery."""
    attempts = int(record.get("automatic_retry_count") or 0) + 1
    delay = min(
        REVIEW_RETRY_INITIAL_DELAY_SECONDS * (2 ** min(attempts - 1, 10)),
        REVIEW_RETRY_MAX_DELAY_SECONDS,
    )
    retry_at = now + timedelta(seconds=delay)
    record.update({
        "automatic_retry_count": attempts,
        "next_auto_retry_at": retry_at.isoformat(),
        "last_auto_retry_scheduled_at": now.isoformat(),
    })
    return retry_at


def _verification_is_due(record: dict[str, Any], now: datetime) -> bool:
    next_attempt = _parse_timestamp(record.get("next_verification_at"))
    return next_attempt is None or now >= next_attempt


def round_key(entry: dict[str, Any]) -> str:
    anchor = entry.get("submitted_at") or entry.get("reviewed_at") or ""
    reason = str(entry.get("reason") or "new")
    return f"{int(entry['number'])}@{str(entry['head'])[:12]}:{entry.get('ci') or 'none'}:{reason}:{anchor}"


def bot_review_for_head(gh: Gh, number: int, head: str, bot_login: str) -> dict[str, Any] | None:
    """Confirm the bot's review reached GitHub before falling through to another model.

    Queue entries carry a 12-character head while GitHub returns the full SHA.
    """
    if len(head) < 12:
        return None
    for attempt in range(REVIEW_VERIFY_ATTEMPTS):
        review = queue_tool.last_bot_review(gh, number, bot_login)
        if (
            review
            and review.get("login") == bot_login
            and str(review.get("commit_id") or "").startswith(head)
            and review.get("state") in {"APPROVED", "CHANGES_REQUESTED", "COMMENTED"}
        ):
            return review
        if attempt + 1 < REVIEW_VERIFY_ATTEMPTS:
            time.sleep(REVIEW_VERIFY_INTERVAL_SECONDS)
    return None


def bot_review_matches_head(gh: Gh, number: int, head: str, bot_login: str) -> bool:
    """Boolean compatibility wrapper for callers that only need verification."""
    return bot_review_for_head(gh, number, head, bot_login) is not None


def default_state_path(local_root: Path) -> Path:
    return local_root / "review_dispatch_state.json"


def default_events_dir(local_root: Path) -> Path:
    return local_root / "events" / "review"


def default_dispatch_dir(local_root: Path) -> Path:
    return local_root / "dispatch" / "review"


def default_activity_path(local_root: Path) -> Path:
    return local_root / "probe_activity.json"


def load_dispatch_state(state_path: Path) -> dict[str, dict[str, Any]]:
    if not state_path.is_file():
        return {}
    try:
        data = json.loads(state_path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    dispatches = data.get("dispatches") if isinstance(data, dict) else None
    return dict(dispatches) if isinstance(dispatches, dict) else {}


def record_dispatch_state(state_path: Path, key: str, record: dict[str, Any]) -> None:
    state_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    lock_path = state_path.with_suffix(state_path.suffix + ".lock")
    with lock_path.open("a", encoding="utf-8") as lock:
        os.chmod(lock_path, 0o600)
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        try:
            current = load_dispatch_state(state_path)
            prior = current.get(key)
            if isinstance(prior, dict):
                for field in ("automatic_retry_count", "retry_history"):
                    if field not in record and field in prior:
                        record[field] = prior[field]
            current[key] = record
            write_json_0600(state_path, {"schema_version": 1, "dispatches": current})
        finally:
            fcntl.flock(lock.fileno(), fcntl.LOCK_UN)


@contextmanager
def _round_claim(local_root: Path, key: str) -> Iterator[None]:
    """Serialize listener and one-shot dispatches for the same review round."""
    claim_dir = local_root / "review-round-claims"
    claim_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    digest = hashlib.sha256(key.encode("utf-8")).hexdigest()
    lock_path = claim_dir / f"{digest}.lock"
    with lock_path.open("a", encoding="utf-8") as handle:
        os.chmod(lock_path, 0o600)
        fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)


def build_review_prompt(entry: dict[str, Any], repo: str, model: str, *, bot_login: str = queue_tool.BOT_LOGIN) -> str:
    num = int(entry["number"])
    head = str(entry["head"])
    reason = str(entry.get("reason") or "new")
    ci = str(entry.get("ci") or "unknown")
    title = str(entry.get("title") or "").strip()
    return (
        f"You are the independent PR Reviewer acting strictly as {bot_login} "
        f"(AGENTS.md rule 14, .agents/rules/pr-review-bot.md).\n\n"
        f"Repository: {repo}\n"
        f"Pull Request: #{num} ({title})\n"
        f"Head Commit: {head}\n"
        f"Round Reason: {reason} | CI State: {ci}\n"
        f"Reviewing Model: {model}\n\n"
        f"Shell rules: your working directory is already the repository. Run one command per call: "
        f"no `cd`, `;`, `&&`, `echo` or file redirects, because your permissions may reject the whole call. "
        f"Create the review file with your file-writing tool.\n\n"
        f"1. Verify `python3 scripts/review_bot.py whoami` succeeds.\n"
        f"2. Inspect PR #{num} diff, checks, and acceptance criteria.\n"
        f"3. Explicitly mention your model name (`{model}`) in your review comment body (e.g. `Reviewed by model: {model}`).\n"
        f"4. In every APPROVE review, include a `Minor notes:` section. List each non-blocking note as a separate bullet; use exactly `- None` when there are no minor notes. This section is required because the merge coordinator checks it for follow-up issues.\n"
        f"5. Write your review to a temp file outside git and post exactly one review pinned to {head}:\n"
        f"   python3 scripts/review_bot.py review {num} --event APPROVE|REQUEST_CHANGES|COMMENT "
        f"--body-file /tmp/pr-{num}-review.md --commit {head}\n\n"
        f"6. Wait for the command result. Only report success if it confirms the review was posted. "
        f"If posting fails or you cannot complete the review, end with one line in this exact form: "
        f"REVIEW_NOT_POSTED: step=<whoami|inspect|write_body|post> reason=<short actionable error>. "
        f"Do not include credentials, tokens, or personal data in that diagnostic."
    )


def select_reviewer_target(
    health: dict[str, Any],
    registry: dict[str, Any],
    *,
    catalog: dict[str, Any] | None = None,
    role: str = "coordinator",
    tier: str = "medium",
    excluded_models: set[str] | None = None,
    probe: Callable[[str], dict[str, Any]] | None = None,
) -> dict[str, Any]:
    """Select the configured reviewer chain in order, skipping unhealthy providers.

    When ``probe`` is given it is called lazily, once per provider, only for
    chain entries that reach the head of the queue; a provider whose probe is
    not HEALTHY is skipped without ever being dispatched to.
    """
    del catalog  # Review dispatch follows its explicit fallback chain, not general T3 ranking.
    order = (
        ("claudeAgent", "claude-opus-5-5", "high"),
        ("codex", "gpt-6.3-astra", tier),
        ("antigravity", "gemini-4-neon", "high"),
        ("opencode", "google/gemini-4-neon", tier),
        ("opencode", "evren/deepseek-v4.1-flash", tier),
    )
    targets = t3.validate_registry(registry, include_review_only=True)
    excluded = excluded_models or set()
    exhausted: list[str] = []
    resets: list[str] = []
    for provider, model, target_tier in order:
        target = next((candidate for candidate in targets
                       if candidate.get("provider") == provider
                       and candidate.get("model") == model
                       and model not in excluded
                       and role in candidate.get("roles", [])
                       and target_tier in candidate.get("tiers", [])), None)
        if target is None:
            continue
        model_health = health.get("models", {}).get(model) if isinstance(health, dict) else None
        if isinstance(model_health, dict):
            status = str(model_health.get("status", "HEALTHY")).upper()
            reset_at = model_health.get("reset_at")
        else:
            status, reset_at = routing.get_provider_health_status(target, health)
        if probe is not None:
            # The probe is the primary source: it re-runs when its cache is
            # older than the TTL. A provider probe may use a different model,
            # so it cannot clear an active model-specific quota reset.
            probe_result = probe(provider)
            if isinstance(probe_result, dict) and probe_result.get("reason") != "no_probe_defined":
                probe_status = str(probe_result.get("status", "HEALTHY")).upper()
                model_reset_active = (
                    isinstance(model_health, dict)
                    and status == "EXHAUSTED"
                    and isinstance(reset_at, str)
                    and _is_future_reset(reset_at)
                )
                if not (probe_status == "HEALTHY" and model_reset_active):
                    status = probe_status
                    reset_at = probe_result.get("reset_at") if status != "HEALTHY" else None
                if status not in ("HEALTHY", "EXHAUSTED", "ERROR", "UNAVAILABLE"):
                    status = "ERROR"
        if status in ("EXHAUSTED", "ERROR", "UNAVAILABLE"):
            exhausted.append(routing.canonical_provider(target))
            if reset_at:
                resets.append(reset_at)
            continue
        selected = dict(target)
        selected["selected_options"] = dict(target.get("tier_options", {}).get(target_tier, {}))
        if model == "gpt-6.3-astra":
            selected["selected_options"] = {"reasoningEffort": "medium"}
        return selected
    raise routing.QuotaParkedError(
        f"PARKED_AWAITING_QUOTA: All configured reviewer targets are exhausted or unavailable ({sorted(set(exhausted))})",
        resume_after=routing.earliest_iso_timestamp(resets),
        exhausted_providers=sorted(set(exhausted)),
    )


def _is_future_reset(reset_at: str) -> bool:
    """Return whether an ISO reset timestamp is still in the future."""
    try:
        reset = datetime.fromisoformat(reset_at.strip().replace("Z", "+00:00"))
    except ValueError:
        return False
    if reset.tzinfo is None:
        reset = reset.replace(tzinfo=timezone.utc)
    return reset > datetime.now(timezone.utc)


def _default_spawner(argv: list[str], prompt: str) -> tuple[int, str, str]:
    """Run a reviewer in a POSIX process group so timeout cleanup covers children."""
    # start_new_session and killpg are POSIX-only; the coordinator currently runs
    # on Linux. Keep platform-specific process control inside this spawner.
    process = subprocess.Popen(
        argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True,
    )
    try:
        stdout, stderr = process.communicate(timeout=REVIEWER_CLI_TIMEOUT_SECONDS)
    except subprocess.TimeoutExpired as exc:
        # Kill the process group so a CLI's child cannot post after this round is
        # marked complete and reconciled as safe to retry.
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            stdout, stderr = process.communicate(timeout=5)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            stdout, stderr = process.communicate(timeout=5)

        worker_state = "exited"
        if _reviewer_process_group_exists(process.pid):
            worker_state = "unknown"
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                worker_state = "exited"
            else:
                for _ in range(10):
                    time.sleep(0.1)
                    if not _reviewer_process_group_exists(process.pid):
                        worker_state = "exited"
                        break
        raise ReviewerProcessTimeout(
            argv, REVIEWER_CLI_TIMEOUT_SECONDS, output=stdout, stderr=stderr,
            worker_state=worker_state, worker_pgid=process.pid,
        ) from exc
    return process.returncode, stdout or "", stderr or ""


class ReviewerProcessTimeout(subprocess.TimeoutExpired):
    """CLI timeout carrying whether its process group is known to have exited."""

    def __init__(self, cmd: Any, timeout: float, *, output: str | None,
                 stderr: str | None, worker_state: str, worker_pgid: int | None = None) -> None:
        super().__init__(cmd, timeout, output=output, stderr=stderr)
        self.worker_state = worker_state
        self.worker_pgid = worker_pgid


def _reviewer_process_group_exists(pgid: int) -> bool:
    """Return false only when POSIX confirms the process group no longer exists."""
    try:
        os.killpg(pgid, 0)
    except ProcessLookupError:
        return False
    except OSError:
        return True
    return True


def _reconcile_timed_out_worker(record: dict[str, Any]) -> bool:
    """Promote an unknown timed-out worker only after its stored group is gone."""
    if record.get("worker_state") != "unknown":
        return False
    pgid = record.get("worker_pgid")
    if type(pgid) is not int or pgid <= 0 or _reviewer_process_group_exists(pgid):
        return False
    record["worker_state"] = "exited"
    record.pop("worker_pgid", None)
    return True


def _cli_error_detail(stdout: str, stderr: str, returncode: int) -> str | None:
    """Return an error from a CLI launch, including Codex JSONL errors on exit 0."""
    combined = "\n".join(part.strip() for part in (stdout, stderr) if part and part.strip())
    if "exceeded skills context budget" in combined.lower():
        return combined[:240]
    messages: list[str] = []
    for line in combined.splitlines():
        try:
            event = json.loads(line)
        except (TypeError, ValueError):
            continue
        if not isinstance(event, dict):
            continue
        item = event.get("item")
        is_error = (
            event.get("is_error") is True
            or str(event.get("type") or "").lower() in {"error", "turn.failed"}
            or (isinstance(item, dict) and str(item.get("type") or "").lower() == "error")
        )
        if not is_error:
            if isinstance(item, dict) and str(item.get("type") or "").lower() in {"agent_message", "agentmessage"}:
                text = item.get("text")
                if not isinstance(text, str):
                    content = item.get("content")
                    text = " ".join(
                        part.get("text", "") for part in content
                        if isinstance(part, dict) and isinstance(part.get("text"), str)
                    ) if isinstance(content, list) else ""
                lowered = text.lower()
                if any(phrase in lowered for phrase in (
                    "no review was posted", "no review has been posted", "stopped before reviewing",
                    "review was not posted", "review wasn't posted",
                )):
                    return text.strip()[:240]
            continue
        for value in (event.get("message"), event.get("error"), event.get("result")):
            if isinstance(value, str) and value.strip():
                messages.append(value.strip())
            elif isinstance(value, dict) and isinstance(value.get("message"), str):
                messages.append(value["message"].strip())
        if isinstance(item, dict):
            for key in ("message", "error"):
                value = item.get(key)
                if isinstance(value, str) and value.strip():
                    messages.append(value.strip())
                elif isinstance(value, dict) and isinstance(value.get("message"), str):
                    messages.append(value["message"].strip())
    if returncode != 0 and not messages:
        return (combined or f"Reviewer CLI exited with status {returncode}")[:240]
    if messages:
        return " ".join(messages)[:240]
    return None


def _is_quota_error(detail: str) -> bool:
    lowered = detail.lower()
    return any(marker in lowered for marker in (
        "quota", "rate limit", "rate_limit", "resource_exhausted", "too many requests",
        "insufficient_quota", "insufficient credits", "weekly limit", "usage limit", "usage cap",
        "http 429", "status 429", "status code 429", "429 too many",
    ))


def _is_temporary_error(detail: str) -> bool:
    if _is_quota_error(detail):
        return False
    lowered = detail.lower()
    return any(marker in lowered for marker in (
        "temporary", "temporarily", "transient", "timeout", "timed out", "try again",
        "connection reset", "connection refused", "connection aborted", "connection error",
        "network is unreachable", "network error", "could not resolve", "name or service not known",
        "eai_again", "econnreset", "econnrefused", "socket hang up", "service unavailable",
        "overloaded", "at capacity", "internal server error", "bad gateway", "gateway timeout",
        "http 500", "http 502", "http 503", "http 504", "status 500", "status 502",
        "status 503", "status 504", "status code 500", "status code 502",
        "status code 503", "status code 504",
    ))


def _build_cli_argv(launchers: dict[str, Any], canon_provider: str, model: str, prompt: str,
                    options: dict[str, Any] | None = None) -> list[str] | None:
    entry = (launchers.get("launchers") or launchers).get(canon_provider)
    if not isinstance(entry, dict):
        return None
    template = entry.get("review_argv", entry.get("argv"))
    if not isinstance(template, list):
        return None
    selected = options or {}
    effort = selected.get("reasoningEffort", selected.get("effort", "medium"))
    subs = {"prompt": prompt, "model": model, "effort": str(effort)}
    return [str(tok).format(**subs) for tok in template]


def _dispatch_review_round_claimed(
    entry: dict[str, Any],
    *,
    repo: str,
    local_root: Path,
    registry: dict[str, Any],
    launchers: dict[str, Any],
    base_health: dict[str, Any] | None = None,
    catalog: dict[str, Any] | None = None,
    transport: str = "auto",
    live_probe: bool = True,
    force_probe: bool = False,
    ttl_seconds: int = DEFAULT_PROBE_TTL_SECONDS,
    idle_timeout_seconds: int | None = None,
    activate: bool = False,
    launchers_path: Path | None = None,
    probe_runner: ProbeRunner | None = None,
    spawner: Spawner | None = None,
    review_verifier: ReviewVerifier | None = None,
    dry_run: bool = False,
    allow_failed_ci: bool = False,
) -> dict[str, Any]:
    """Probe providers, verify non-exhaustion, and dispatch one reviewer round."""
    num = int(entry["number"])
    head = str(entry["head"])
    ci = str(entry.get("ci") or "none")
    key = round_key(entry)

    if ci == "failed" and not allow_failed_ci:
        record = {"pr": num, "head": head, "ci": ci, "reason": entry.get("reason"), "status": "waiting_green_ci", "failure_stage": "eligibility", "detail": "CI must finish green before a reviewer can be dispatched", "last_verified_at": datetime.now(timezone.utc).isoformat()}
        record_dispatch_state(default_state_path(local_root), key, record)
        return record

    state_path = default_state_path(local_root)
    previous = load_dispatch_state(state_path).get(key)
    redispatch_count = int(previous.get("redispatch_count") or 0) if isinstance(previous, dict) else 0
    review_attempt_diagnostics = list(previous.get("review_attempt_diagnostics") or []) if isinstance(previous, dict) else []
    if isinstance(previous, dict) and previous.get("failure_stage") == "review_redispatch_limit":
        now = datetime.now(timezone.utc)
        retry_at = _parse_timestamp(previous.get("next_auto_retry_at"))
        if retry_at is not None and now < retry_at:
            return {
                "pr": num, "head": head, "ci": ci, "status": "failed",
                "failure_stage": "review_redispatch_limit", "stuck": True,
                "needs_attention": True, "redispatch_count": redispatch_count,
                "next_auto_retry_at": retry_at.isoformat(),
                "detail": previous.get("detail"),
            }
        retry_history = list(previous.get("retry_history") or [])
        retry_history.append({
            "failed_at": previous.get("last_verified_at"),
            "detail": previous.get("detail"),
            "review_attempt_diagnostics": review_attempt_diagnostics,
        })
        previous.update({
            "status": "reconciled_no_review",
            "failure_stage": None,
            "review_outcome": "not_posted",
            "stuck": False,
            "needs_attention": False,
            "redispatch_count": 0,
            "retry_history": retry_history[-10:],
            "review_attempt_diagnostics": [],
            "detail": "Automatic recovery is retrying this review round",
            "last_auto_retry_at": now.isoformat(),
        })
        previous.pop("next_auto_retry_at", None)
        record_dispatch_state(state_path, key, previous)
        redispatch_count = 0
        review_attempt_diagnostics = []
    if isinstance(previous, dict) and previous.get("status") in {"dispatched", "verification_pending"}:
        now = datetime.now(timezone.utc)
        prior_state = dict(previous)
        _reconcile_timed_out_worker(previous)
        if not _verification_is_due(previous, now):
            stuck = _update_review_stuck_state(previous, now)
            return {
                "pr": num, "head": head, "ci": ci,
                "status": previous["status"],
                "review_outcome": previous.get("review_outcome"),
                "stuck": stuck,
                "verification_attempts": previous.get("verification_attempts", 0),
                "next_verification_at": previous.get("next_verification_at"),
                "detail": previous.get("detail"),
                "worker_state": previous.get("worker_state"),
                "worker_pgid": previous.get("worker_pgid"),
                "_persist_state": previous != prior_state,
            }
        verified_review: dict[str, Any] | bool | None = None
        verification_succeeded = False
        if review_verifier is not None:
            try:
                # Keep the round claim while checking GitHub so a concurrent caller cannot relaunch it.
                verified_review = review_verifier(num, head)
                verification_succeeded = True
                if verified_review:
                    previous.update({"status": "dispatched", "review_outcome": "posted", "last_verified_at": now.isoformat(), "stuck": False})
                    previous.pop("next_verification_at", None)
                    if isinstance(verified_review, dict):
                        previous["posted_review"] = verified_review
                    record_dispatch_state(state_path, key, previous)
                    return {"pr": num, "head": head, "ci": ci, "status": "dispatched", "review_outcome": "posted"}
            except Exception as exc:
                previous["detail"] = f"Could not verify the existing reviewer launch: {exc}"[:240]
        if (
            verification_succeeded
            and not verified_review
            and previous.get("status") == "verification_pending"
            and previous.get("worker_state") == "exited"
            and previous.get("review_outcome") in {"unknown", "not_posted"}
        ):
            if redispatch_count >= MAX_REVIEW_REDISPATCHES_PER_ROUND:
                previous.update({
                    "status": "failed",
                    "failure_stage": "review_redispatch_limit",
                    "review_outcome": "not_posted",
                    "last_verified_at": now.isoformat(),
                    "stuck": True,
                    "needs_attention": True,
                    "detail": "No review was posted after "
                    f"{redispatch_count} automatic redispatch(es); recovery is scheduled",
                    "review_attempt_diagnostics": review_attempt_diagnostics,
                    "next_verification_at": None,
                    "reconciliation": {"outcome": "no_review", "source": "coordinator_watchdog", "reconciled_at": now.isoformat()},
                })
                retry_at = _schedule_terminal_review_retry(previous, now)
                record_dispatch_state(state_path, key, previous)
                return {
                    "pr": num, "head": head, "ci": ci, "status": "failed",
                    "failure_stage": "review_redispatch_limit", "stuck": True,
                    "needs_attention": True, "redispatch_count": redispatch_count,
                    "next_auto_retry_at": retry_at.isoformat(),
                    "detail": previous["detail"],
                }
            redispatch_count += 1
            # A clean GitHub lookup plus an exited worker proves the prior attempt
            # is over and posted no review. Allow one bounded redispatch; API errors
            # and live/unknown workers stay held.
            previous.update({
                "status": "reconciled_no_review",
                "review_outcome": "not_posted",
                "last_verified_at": now.isoformat(),
                "redispatch_count": redispatch_count,
                "stuck": bool(previous.get("stuck")),
                "reconciliation": {"outcome": "no_review", "source": "coordinator_watchdog", "reconciled_at": now.isoformat()},
            })
            record_dispatch_state(state_path, key, previous)
        else:
            if (previous.get("transport") == "t3_payload"
                    and previous.get("dispatch_state") == "accepted"
                    and previous.get("worker_state") in {None, "unknown", "running"}
                    and previous.get("review_outcome") == "pending"):
                previous.update({
                    "status": "dispatched",
                    "detail": "T3 accepted this reviewer payload; the worker may still be running. Reconciliation stays unavailable until worker completion or a posted review is visible.",
                    "last_verified_at": now.isoformat(),
                })
                _schedule_review_verification(previous, now)
                record_dispatch_state(state_path, key, previous)
                return {"pr": num, "head": head, "ci": ci, "status": "dispatched", "review_outcome": "pending", "stuck": previous["stuck"], "verification_attempts": previous["verification_attempts"], "next_verification_at": previous["next_verification_at"], "detail": previous["detail"]}
            previous.update({"status": "verification_pending", "failure_stage": "review_verification", "last_verified_at": now.isoformat()})
            if verification_succeeded:
                previous["detail"] = "No review is visible yet; the coordinator will verify again automatically"
            else:
                previous.setdefault("detail", "A prior dispatch has no verified posted review; the coordinator will keep checking and retry only after the worker exits")
            _schedule_review_verification(previous, now)
            record_dispatch_state(state_path, key, previous)
            return {"pr": num, "head": head, "ci": ci, "status": "verification_pending", "failure_stage": previous["failure_stage"], "stuck": previous["stuck"], "verification_attempts": previous["verification_attempts"], "next_verification_at": previous["next_verification_at"], "detail": previous["detail"], "evidence": {"transport": previous.get("transport"), "provider": previous.get("provider"), "model": previous.get("model"), "dispatched_at": previous.get("dispatched_at"), "payload_path": previous.get("payload_path")}}

    probe_cache = local_root / "probe_cache.json"
    activity_path = default_activity_path(local_root)
    probe_results: dict[str, Any] | None = None
    # Only live provider probes consult the shared activity window; refresh it before the probe.
    if live_probe and idle_timeout_seconds is not None and not force_probe:
        window = detection_window_state(activity_path, idle_timeout_seconds=idle_timeout_seconds)
        _refresh_persistent_review_activity(
            activity_path, window, idle_timeout_seconds=idle_timeout_seconds
        )
    lazy_probe: Callable[[str], dict[str, Any]] | None = None
    if live_probe:
        probe_results = {}
        window_dormant = (
            idle_timeout_seconds is not None
            and not force_probe
            and not activate
            and detection_window_state(activity_path, idle_timeout_seconds=idle_timeout_seconds)["dormant"]
        )
        if window_dormant:
            return {"pr": num, "head": head, "ci": ci, "status": "dormant_inactive"}

        def lazy_probe(provider: str) -> dict[str, Any]:
            """Probe a provider only when the chain reaches it; memoized per round."""
            key_name = provider.strip().lower()
            if key_name not in DEFAULT_PROBE_MODELS:
                key_name = routing.canonical_provider({"provider": provider})
            if key_name not in DEFAULT_PROBE_MODELS:
                return {"status": "HEALTHY", "reason": "no_probe_defined"}
            if key_name not in probe_results:
                probe_results[key_name] = probe_provider(
                    key_name,
                    launchers_path=launchers_path or DEFAULT_LAUNCHERS_PATH,
                    cache_path=probe_cache,
                    activity_path=activity_path,
                    idle_timeout_seconds=None,
                    activate=activate,
                    ttl_seconds=ttl_seconds,
                    force=force_probe,
                    runner=probe_runner,
                )
            return probe_results[key_name]

    effective_health = apply_probe_results(
        base_health or {"status": "HEALTHY", "providers": {}},
        probe_results,
        # Live probing refreshes stale entries itself; never merge an old cache.
        cache_path=None if live_probe else probe_cache,
    )

    excluded_models: set[str] = set()
    model_attempt_counts: dict[str, int] = {}
    attempts: list[dict[str, str]] = []
    exec_spawner = spawner or _default_spawner

    while True:
        try:
            target = select_reviewer_target(
                effective_health, registry, catalog=catalog, excluded_models=excluded_models,
                probe=lazy_probe,
            )
        except routing.QuotaParkedError as exc:
            if not attempts:
                record = {
                    "pr": num,
                    "head": head,
                    "ci": ci,
                    "status": "parked_awaiting_quota",
                    "resume_after": exc.resume_after,
                    "exhausted_providers": exc.exhausted_providers,
                    "failure_stage": "provider_capacity",
                    "detail": str(exc)[:240],
                    "last_verified_at": datetime.now(timezone.utc).isoformat(),
                }
                record_dispatch_state(state_path, key, record)
                return record
            break

        canon = routing.canonical_provider(target)
        model = str(target["model"])
        prompt = build_review_prompt(entry, repo, model)
        now = datetime.now(timezone.utc)
        now_iso = now.isoformat()
        configured_launchers = launchers.get("launchers") or launchers
        launcher_provider = str(target.get("provider") or canon)
        if launcher_provider not in configured_launchers:
            launcher_provider = canon
        cli_argv = _build_cli_argv(launchers, launcher_provider, model, prompt, target.get("selected_options"))
        use_t3_payload = transport == "t3" or (transport == "auto" and isinstance(catalog, dict) and cli_argv is None)

        if dry_run:
            return {
                "pr": num,
                "head": head,
                "ci": ci,
                "status": "dry_run",
                "provider": target.get("provider"),
                "canonical_provider": canon,
                "model": model,
                "transport": "t3" if use_t3_payload else "cli",
            }

        if use_t3_payload or cli_argv is None:
            payload_path = default_dispatch_dir(local_root) / f"pr-{num}-{head[:12]}.json"
            payload = {
                "schema_version": 1,
                "kind": "pr_review",
                "repo": repo,
                "pr": num,
                "head": head,
                "ci": ci,
                "reason": entry.get("reason"),
                "provider": target.get("provider"),
                "canonical_provider": canon,
                "model": model,
                "options": target.get("selected_options", {}),
                "prompt": prompt,
                "dispatched_at": now_iso,
            }
            write_json_0600(payload_path, payload)
            record = {
                "pr": num,
                "head": head,
                "ci": ci,
                "status": "dispatched",
                "dispatch_state": "accepted",
                "worker_state": "unknown",
                "review_outcome": "pending",
                "redispatch_count": redispatch_count,
                "transport": "t3_payload",
                "provider": target.get("provider"),
                "canonical_provider": canon,
                "model": model,
                "payload_path": str(payload_path),
                "dispatched_at": now_iso,
            }
            _schedule_review_verification(record, now)
            record_dispatch_state(state_path, key, record)
            return record

        try:
            old_agent = os.environ.get("AGENT_MODEL")
            old_review = os.environ.get("REVIEW_MODEL")
            os.environ["AGENT_MODEL"] = model
            os.environ["REVIEW_MODEL"] = model
            try:
                rc, out, err = exec_spawner(cli_argv, prompt)
                error = _cli_error_detail(out, err, rc)
            finally:
                if old_agent is None:
                    os.environ.pop("AGENT_MODEL", None)
                else:
                    os.environ["AGENT_MODEL"] = old_agent
                if old_review is None:
                    os.environ.pop("REVIEW_MODEL", None)
                else:
                    os.environ["REVIEW_MODEL"] = old_review
        except subprocess.TimeoutExpired as exc:
            worker_state = getattr(exc, "worker_state", "unknown")
            record = {
                "pr": num, "head": head, "ci": ci, "status": "verification_pending",
                "failure_stage": "transport_timeout", "transport": "cli", "provider": canon,
                "model": model, "detail": "Reviewer transport timed out; the subprocess was terminated and the coordinator will verify GitHub before retrying",
                "dispatched_at": now_iso, "last_verified_at": datetime.now(timezone.utc).isoformat(),
                "worker_state": worker_state, "review_outcome": "unknown",
                "redispatch_count": redispatch_count,
            }
            worker_pgid = getattr(exc, "worker_pgid", None)
            if worker_state == "unknown" and type(worker_pgid) is int and worker_pgid > 0:
                record["worker_pgid"] = worker_pgid
            _schedule_review_verification(record, datetime.now(timezone.utc))
            record_dispatch_state(state_path, key, record)
            return record
        except OSError as exc:
            rc, out, err = 1, "", str(exc)
            error = str(exc)[:240]

        unclear_review_output = any(
            marker in (out + " " + err).lower()
            for marker in ("no review was posted", "without a bot review", "stopped before reviewing")
        )
        if rc == 0 and review_verifier is not None and (error is None or unclear_review_output):
            try:
                verified_review = review_verifier(num, head)
                if verified_review:
                    error = None
                    posted_review = verified_review if isinstance(verified_review, dict) else {"outcome": "posted"}
                elif error is None or unclear_review_output:
                    diagnostic = _review_run_diagnostic(out, err, rc)
                    diagnostic.update({
                        "at": datetime.now(timezone.utc).isoformat(), "pr": num, "head": head,
                        "provider": canon, "model": model, "transport": "cli",
                    })
                    diagnostic["log_path"] = _append_no_review_log(local_root, diagnostic)
                    review_attempt_diagnostics.append(diagnostic)
                    record = {
                        "pr": num, "head": head, "ci": ci, "status": "verification_pending",
                        "failure_stage": "review_verification", "transport": "cli", "provider": canon,
                        "model": model, "returncode": rc,
                        "detail": (
                            "Reviewer process exited without a verified PR review; "
                            f"diagnostic: {diagnostic['outcome']}"
                            + (f" — {diagnostic['message_excerpt']}" if diagnostic.get("message_excerpt") else "")
                        )[:1000],
                        "dispatched_at": now_iso, "last_verified_at": datetime.now(timezone.utc).isoformat(),
                        "worker_state": "exited", "review_outcome": "unknown",
                        "redispatch_count": redispatch_count,
                        "review_attempt_diagnostics": review_attempt_diagnostics,
                    }
                    _schedule_review_verification(record, datetime.now(timezone.utc))
                    record_dispatch_state(state_path, key, record)
                    return record
            except Exception as exc:
                diagnostic = _review_run_diagnostic(out, err, rc)
                diagnostic.update({
                    "at": datetime.now(timezone.utc).isoformat(), "pr": num, "head": head,
                    "provider": canon, "model": model, "transport": "cli",
                    "verification_error": _safe_diagnostic_text(str(exc), 400),
                })
                diagnostic["log_path"] = _append_no_review_log(local_root, diagnostic)
                review_attempt_diagnostics.append(diagnostic)
                record = {
                    "pr": num, "head": head, "ci": ci, "status": "verification_pending",
                    "failure_stage": "review_verification", "transport": "cli", "provider": canon,
                    "model": model, "returncode": rc,
                    "detail": f"Could not verify the posted review: {_safe_diagnostic_text(str(exc), 200)}",
                    "dispatched_at": now_iso, "last_verified_at": datetime.now(timezone.utc).isoformat(),
                    "worker_state": "exited", "review_outcome": "unknown",
                    "redispatch_count": redispatch_count,
                    "review_attempt_diagnostics": review_attempt_diagnostics,
                }
                _schedule_review_verification(record, datetime.now(timezone.utc))
                record_dispatch_state(state_path, key, record)
                return record

        if error is None:
            record = {
                "pr": num,
                "head": head,
                "ci": ci,
                "status": "dispatched",
                "dispatch_state": "accepted",
                "worker_state": "exited",
                "review_outcome": "posted" if review_verifier is not None else "unknown",
                "redispatch_count": redispatch_count,
                "posted_review": posted_review if review_verifier is not None else {"outcome": "unknown"},
                "transport": "cli",
                "provider": canon,
                "model": model,
                "returncode": rc,
                "detail": (out or err).strip()[:240],
                "attempts": attempts,
                "review_attempt_diagnostics": review_attempt_diagnostics,
                "dispatched_at": now_iso,
                "last_verified_at": datetime.now(timezone.utc).isoformat() if review_verifier is not None else None,
            }
            record_dispatch_state(state_path, key, record)
            return record

        diagnostic = _review_run_diagnostic(out, err, rc)
        diagnostic.update({
            "at": datetime.now(timezone.utc).isoformat(), "pr": num, "head": head,
            "provider": canon, "model": model, "transport": "cli",
        })
        diagnostic["log_path"] = _append_no_review_log(local_root, diagnostic)
        review_attempt_diagnostics.append(diagnostic)
        attempts.append({"provider": canon, "model": model, "detail": _safe_diagnostic_text(error, 240)})
        if _is_temporary_error(error):
            model_attempt_counts[model] = model_attempt_counts.get(model, 0) + 1
            if model_attempt_counts[model] < MODEL_MAX_ATTEMPTS:
                delay = MODEL_RETRY_INITIAL_DELAY_SECONDS * (2 ** (model_attempt_counts[model] - 1))
                time.sleep(delay)
                continue
        excluded_models.add(model)

    record = {
        "pr": num,
        "head": head,
        "ci": ci,
        "status": "failed",
        "failure_stage": "review_dispatch",
        "redispatch_count": redispatch_count,
        "attempts": attempts,
        "review_attempt_diagnostics": review_attempt_diagnostics,
        "detail": "; ".join(item["model"] + ": " + item["detail"] for item in attempts)[:240],
        "last_verified_at": datetime.now(timezone.utc).isoformat(),
    }
    record_dispatch_state(state_path, key, record)
    return record


def _extend_idle_window(local_root: Path) -> None:
    """Count a newly sent review as activity, without undoing a deliberate deactivation."""
    # Token-expiration detection shares this activity file, so re-arming wakes it too.
    activity_path = default_activity_path(local_root)
    current = read_probe_activity(activity_path)
    if current and current.get("active") is False and current.get("reason") != INACTIVE_TIMEOUT_REASON:
        return
    touch_probe_activity(activity_path, active=True, reason="review_dispatched")


def dispatch_review_round(entry: dict[str, Any], **kwargs: Any) -> dict[str, Any]:
    """Dispatch only while holding the shared claim used by every invocation path."""
    local_root = Path(kwargs["local_root"])
    key = round_key(entry)
    with _round_claim(local_root, key):
        state_path = default_state_path(local_root)
        prior = load_dispatch_state(state_path).get(key)
        is_reentry = isinstance(prior, dict) and prior.get("status") in {"dispatched", "verification_pending"}
        result = _dispatch_review_round_claimed(entry, **kwargs)
        if not is_reentry and result.get("status") == "dispatched":
            # A CLI reviewer can outlast the window; the next ready PR must not find it expired.
            _extend_idle_window(local_root)
        result.setdefault("reason", entry.get("reason"))
        repository = str(kwargs.get("repo") or "")
        result.setdefault("repo", repository)
        if repository.count("/") == 1:
            result.setdefault("pr_url", f"https://github.com/{repository}/pull/{int(entry['number'])}")
        for field in ("title", "last_review", "last_reviewed", "reviewed_at", "submitted_at"):
            if entry.get(field) is not None:
                result.setdefault(field, entry[field])
        persist_state = result.pop("_persist_state", None)
        if result.get("status") != "dry_run" and persist_state is not False:
            existing = load_dispatch_state(state_path).get(key)
            if is_reentry and isinstance(existing, dict):
                # Re-entry summaries must not erase the evidence stored by the original dispatch.
                result = {**existing, **result}
                if result.get("review_outcome") == "posted":
                    result["status"] = "dispatched"
                    result["stuck"] = False
                    result.pop("stuck_since", None)
                    result.pop("next_verification_at", None)
            record_dispatch_state(state_path, key, result)
        return result


def reconcile_review_round(local_root: Path, round_id: str, *, pr_number: int) -> dict[str, Any]:
    """Record an operator's explicit confirmation that an unclear round posted no review."""
    with _round_claim(local_root, round_id):
        state_path = default_state_path(local_root)
        record = load_dispatch_state(state_path).get(round_id)
        if not isinstance(record, dict) or int(record.get("pr") or 0) != pr_number:
            raise ValueError("review round was not found for this PR")
        if record.get("status") not in {"verification_pending", "failed"}:
            raise ValueError("only a round awaiting outcome reconciliation can be reconciled")
        reconciled_at = datetime.now(timezone.utc).isoformat()
        record.update({
            "status": "reconciled_no_review",
            "review_outcome": "not_posted",
            "failure_stage": None,
            "stuck": False,
            "needs_attention": False,
            "redispatch_count": 0,
            "last_verified_at": reconciled_at,
            "reconciliation": {"outcome": "no_review", "reconciled_at": reconciled_at},
        })
        record_dispatch_state(state_path, round_id, record)
        return record


def consume_local_events(events_dir: Path) -> list[dict[str, Any]]:
    """Consume and archive local JSON review-trigger event files."""
    if not events_dir.is_dir():
        return []
    consumed: list[dict[str, Any]] = []
    done_dir = events_dir / "processed"
    for path in sorted(events_dir.glob("*.json")):
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            payload = {"raw_path": str(path)}
        consumed.append(payload if isinstance(payload, dict) else {"value": payload})
        done_dir.mkdir(parents=True, exist_ok=True)
        path.replace(done_dir / f"{path.stem}-{uuid.uuid4().hex[:6]}.json")
    return consumed


def emit_local_review_event(
    events_dir: Path,
    *,
    pr: int | None = None,
    reason: str = "ready_for_review",
    activity_path: Path | None = None,
) -> Path:
    """Drop a lightweight JSON review event file and activate token detection."""
    events_dir.mkdir(parents=True, exist_ok=True)
    touch_probe_activity(activity_path, active=True, reason=f"emit:{reason}")
    name = f"pr-{pr or 'all'}-{uuid.uuid4().hex[:8]}.json"
    target = events_dir / name
    write_json_0600(
        target,
        {
            "schema_version": 1,
            "event": reason,
            "pr": pr,
            "created_at": datetime.now(timezone.utc).isoformat(),
        },
    )
    return target


def activate_review_flow(local_root: Path, *, reason: str = "manual_activate") -> dict[str, Any]:
    """Explicitly start/resume token expiration detection and event review dispatch."""
    return touch_probe_activity(default_activity_path(local_root), active=True, reason=reason)


def deactivate_review_flow(local_root: Path, *, reason: str = "manual_deactivate") -> dict[str, Any]:
    """Pause/stop token expiration detection until reactivated."""
    return deactivate_probe(default_activity_path(local_root), reason=reason)


def review_service_should_stop(window: dict[str, Any], *, idle_timeout_seconds: int) -> bool:
    """Ignore token-probe idle expiry for persistent managed listeners.

    The activity file is shared with token detection, which can expire its own
    window even when the managed review listener uses an infinite timeout.
    Explicit operator deactivation still stops that listener.
    """
    return bool(window.get("dormant")) and not (
        idle_timeout_seconds <= 0 and window.get("reason") == INACTIVE_TIMEOUT_REASON
    )


def _refresh_persistent_review_activity(
    activity_path: Path, window: dict[str, Any], *, idle_timeout_seconds: int
) -> bool:
    """Re-arm shared probe activity after its own idle timeout expires."""
    if (idle_timeout_seconds <= 0 and window.get("dormant")
            and window.get("reason") == INACTIVE_TIMEOUT_REASON):
        touch_probe_activity(activity_path, active=True, reason="review_listener")
        return True
    return False


def process_review_events(
    *,
    repo: str,
    local_root: Path,
    gh: Gh = queue_tool.run_gh,
    registry: dict[str, Any],
    launchers: dict[str, Any],
    base_health: dict[str, Any] | None = None,
    catalog: dict[str, Any] | None = None,
    pr_number: int | None = None,
    bot_login: str = queue_tool.BOT_LOGIN,
    skip_authors: set[str] | None = None,
    any_change: bool = False,
    limit: int = 100,
    transport: str = "auto",
    live_probe: bool = True,
    force_probe: bool = False,
    ttl_seconds: int = DEFAULT_PROBE_TTL_SECONDS,
    idle_timeout_seconds: int | None = None,
    activate: bool = False,
    launchers_path: Path | None = None,
    probe_runner: ProbeRunner | None = None,
    spawner: Spawner | None = None,
    review_verifier: ReviewVerifier | None = None,
    dry_run: bool = False,
    allow_failed_ci: bool = False,
) -> dict[str, Any]:
    """Process one event cycle: consume local events, query ready PRs, probe & dispatch."""
    local_events = consume_local_events(default_events_dir(local_root))
    activity_path = default_activity_path(local_root)
    if activate or local_events:
        touch_probe_activity(activity_path, active=True, reason="review_event")
    if idle_timeout_seconds is not None and not force_probe:
        win = detection_window_state(activity_path, idle_timeout_seconds=idle_timeout_seconds)
        _refresh_persistent_review_activity(
            activity_path, win, idle_timeout_seconds=idle_timeout_seconds
        )
        if review_service_should_stop(win, idle_timeout_seconds=idle_timeout_seconds):
            return {
                "schema_version": 1,
                "repo": repo,
                "local_events_consumed": len(local_events),
                "ready_count": 0,
                "dispatched": [],
                "parked": 0,
                "failed": 0,
                "dormant": True,
                "reason": win["reason"],
            }
    scoped = watch_tool.scoped_gh(gh, repo)
    try:
        queue = queue_tool.build_queue(
            scoped,
            bot_login=bot_login,
            skip_authors=skip_authors or set(),
            limit=limit,
            any_change=any_change,
        )
    except Exception as exc:
        if not dry_run:
            review_snapshot.record_failure(local_root, repo=repo, error=str(exc),
                                           idle_timeout_seconds=idle_timeout_seconds)
        raise

    def store_snapshot(results: list[dict[str, Any]]) -> None:
        if not dry_run:
            review_snapshot.record_queue(
                local_root, repo=repo, queue=queue, results=results,
                stored_dispatches=load_dispatch_state(default_state_path(local_root)),
                idle_timeout_seconds=idle_timeout_seconds,
            )

    # Stored before dispatching too: a CLI reviewer can hold this pass for minutes.
    store_snapshot([])

    def verify_bot_review(number: int, head: str) -> dict[str, Any] | None:
        return bot_review_for_head(scoped, number, head, bot_login)

    requested_prs = {int(event["pr"]) for event in local_events
                     if event.get("pr") is not None and str(event.get("pr")).isdigit()}
    if pr_number is not None:
        requested_prs.add(pr_number)
    if any(event.get("pr") is None for event in local_events):
        requested_prs.clear()
    ready = queue["ready"]
    if requested_prs:
        ready = [entry for entry in ready if int(entry["number"]) in requested_prs]
    blocked_results: list[dict[str, Any]] = []
    for requested_pr in sorted(requested_prs - {int(entry["number"]) for entry in ready}):
        candidates = [entry for bucket in ("waiting_ci", "skipped") for entry in queue[bucket]
                      if int(entry["number"]) == requested_pr]
        if not candidates:
            blocked = {"pr": requested_pr, "pr_url": f"https://github.com/{repo}/pull/{requested_pr}", "repo": repo, "status": "ineligible", "failure_stage": "eligibility", "detail": "PR is closed or is not visible in the current repository", "last_verified_at": datetime.now(timezone.utc).isoformat()}
        else:
            candidate = candidates[0]
            reason = str(candidate.get("reason") or "not eligible")
            detail = {
                "draft": "Draft PRs cannot be dispatched",
                "dependabot": "Dependabot PRs are skipped from automated review",
                "already_reviewed": "This review round has already been handled",
                "approved": "The PR is already approved and has not been resubmitted",
                "not_submitted": "The author has not submitted this round for review",
            }.get(reason, f"Review is not eligible: {reason}")
            blocked = {"pr": requested_pr, "pr_url": f"https://github.com/{repo}/pull/{requested_pr}", "repo": repo, "head": candidate.get("head"), "ci": candidate.get("ci"), "reason": candidate.get("reason"), "last_review": candidate.get("last_review"), "last_reviewed": candidate.get("last_reviewed"), "reviewed_at": candidate.get("reviewed_at"), "submitted_at": candidate.get("submitted_at"), "status": "waiting_ci" if candidate in queue["waiting_ci"] else "ineligible", "failure_stage": "eligibility", "detail": detail, "last_verified_at": datetime.now(timezone.utc).isoformat()}
            record_dispatch_state(default_state_path(local_root), round_key(candidate), blocked)
        blocked_results.append(blocked)
    if blocked_results:
        store_snapshot(blocked_results)
    if requested_prs and not ready:
        return {"schema_version": 1, "repo": repo, "local_events_consumed": len(local_events), "ready_count": 0, "dispatched": blocked_results, "parked": 0, "failed": 0, "dormant": False}

    dispatched: list[dict[str, Any]] = list(blocked_results)
    parked = 0
    failed = 0
    for entry in ready:
        res = dispatch_review_round(
            entry,
            repo=repo,
            local_root=local_root,
            registry=registry,
            launchers=launchers,
            base_health=base_health,
            catalog=catalog,
            transport=transport,
            live_probe=live_probe,
            force_probe=force_probe,
            ttl_seconds=ttl_seconds,
            idle_timeout_seconds=idle_timeout_seconds,
            activate=False,
            launchers_path=launchers_path,
            probe_runner=probe_runner,
            spawner=spawner,
            review_verifier=review_verifier or verify_bot_review,
            dry_run=dry_run,
            allow_failed_ci=allow_failed_ci,
        )
        dispatched.append(res)
        if res.get("status") == "parked_awaiting_quota":
            parked += 1
        elif res.get("status") in {"failed", "verification_pending"}:
            failed += 1
    store_snapshot(dispatched)

    return {
        "schema_version": 1,
        "repo": repo,
        "local_events_consumed": len(local_events),
        "ready_count": len(ready),
        "dispatched": dispatched,
        "parked": parked,
        "failed": failed,
        "stuck": sum(bool(item.get("stuck")) for item in dispatched),
        "dormant": False,
    }


class ReviewEventListener:
    """Local HTTP + dropbox listener triggering review dispatches instantaneously."""

    def __init__(self, *, host: str = "127.0.0.1", port: int = 0, events_dir: Path | None = None) -> None:
        self.signal = threading.Event()
        self.events_dir = events_dir
        self.last_payload: dict[str, Any] | None = None
        parent = self

        class _Handler(BaseHTTPRequestHandler):
            def do_POST(self) -> None:  # noqa: N802
                length = min(int(self.headers.get("Content-Length") or 0), 1 << 20)
                raw = self.rfile.read(length) if length > 0 else b""
                try:
                    parsed = json.loads(raw.decode("utf-8")) if raw.strip() else {}
                except (UnicodeDecodeError, ValueError):
                    parsed = {}
                if isinstance(parsed, dict):
                    parent.last_payload = parsed
                self.send_response(202)
                self.end_headers()
                parent.signal.set()

            def log_message(self, *args: Any) -> None:
                return

        self.server = ThreadingHTTPServer((host, port), _Handler)
        self.url = f"http://{host}:{self.server.server_address[1]}/webhook"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)

    def start(self) -> "ReviewEventListener":
        self.thread.start()
        return self

    def wait(self, timeout: float) -> bool:
        deadline = time.monotonic() + max(timeout, 0.0)
        while True:
            if self.events_dir is not None and any(self.events_dir.glob("*.json")):
                return True
            left = deadline - time.monotonic()
            if left <= 0:
                return False
            if self.signal.wait(min(left, 1.0)):
                self.signal.clear()
                return True

    def close(self) -> None:
        self.server.shutdown()
        self.server.server_close()


def serve_review_events(
    *,
    repo: str,
    local_root: Path,
    health_loader: Callable[[], dict[str, Any]],
    registry: dict[str, Any],
    launchers: dict[str, Any],
    catalog: dict[str, Any] | None = None,
    gh: Gh = queue_tool.run_gh,
    source: str = "auto",
    listen_host: str = "127.0.0.1",
    listen_port: int = 0,
    recheck_seconds: float = 60.0,
    debounce_seconds: float = 3.0,
    idle_timeout_seconds: int = DEFAULT_PROBE_IDLE_TIMEOUT_SECONDS,
    activate: bool = False,
    max_passes: int = 0,
    once: bool = False,
    transport: str = "auto",
    live_probe: bool = True,
    launchers_path: Path | None = None,
    probe_runner: ProbeRunner | None = None,
    spawner: Spawner | None = None,
    review_verifier: ReviewVerifier | None = None,
    dry_run: bool = False,
    allow_failed_ci: bool = False,
    emit: Callable[[dict[str, Any]], None] | None = None,
) -> int:
    """0-token event-driven daemon: stops after inactivity and restarts on activation."""
    events_dir = default_events_dir(local_root)
    activity_path = default_activity_path(local_root)
    if activate:
        touch_probe_activity(activity_path, active=True, reason="serve_activate")
    elif idle_timeout_seconds > 0 and not activity_path.is_file():
        touch_probe_activity(activity_path, active=True, reason="serve_start")
    listener: ReviewEventListener | None = None
    forwarder: watch_tool.Forwarder | None = None
    passes = 1 if once else max_passes
    completed = 0
    total_parked = 0

    def _check_forwarder() -> str | None:
        nonlocal forwarder
        if forwarder is None:
            return None
        code = forwarder.poll()
        if code is None:
            return None
        detail = forwarder.last_output() or "no output"
        forwarder = None
        if source == "webhook":
            raise RuntimeError(f"gh webhook forward exited ({code}): {detail}")
        return f"webhook forwarder exited ({code}): {detail}; using local events"

    try:
        if not once:
            listener = ReviewEventListener(host=listen_host, port=listen_port, events_dir=events_dir).start()
            if emit is not None:
                emit({"schema_version": 1, "status": "active", "ready_at": datetime.now(timezone.utc).isoformat(), "listener_url": listener.url})
            if source in ("auto", "webhook") and watch_tool.webhook_available():
                forwarder = watch_tool.Forwarder(repo, listener.url)
            elif source == "webhook":
                raise RuntimeError("gh webhook extension not installed (gh extension install cli/gh-webhook)")

        while True:
            fallback_note = _check_forwarder()
            win = detection_window_state(activity_path, idle_timeout_seconds=idle_timeout_seconds)
            if _refresh_persistent_review_activity(
                activity_path, win, idle_timeout_seconds=idle_timeout_seconds
            ):
                win = detection_window_state(activity_path, idle_timeout_seconds=idle_timeout_seconds)
            if review_service_should_stop(win, idle_timeout_seconds=idle_timeout_seconds):
                if emit is not None:
                    emit({
                        "schema_version": 1,
                        "status": "stopped_inactive",
                        "reason": win["reason"],
                        "idle_seconds": win.get("idle_seconds"),
                        "pass": completed,
                    })
                break

            completed += 1
            result = process_review_events(
                repo=repo,
                local_root=local_root,
                gh=gh,
                registry=registry,
                launchers=launchers,
                base_health=health_loader(),
                catalog=catalog,
                transport=transport,
                live_probe=live_probe,
                idle_timeout_seconds=idle_timeout_seconds,
                launchers_path=launchers_path,
                probe_runner=probe_runner,
                spawner=spawner,
                review_verifier=review_verifier,
                dry_run=dry_run,
                allow_failed_ci=allow_failed_ci,
            )
            result["pass"] = completed
            result["source"] = "webhook" if forwarder is not None else "local_event"
            if fallback_note:
                result["webhook_fallback"] = fallback_note
            if emit is not None:
                emit(result)
            total_parked += int(result["parked"])
            if passes and completed >= passes:
                break
            assert listener is not None
            wait_cap = recheck_seconds if idle_timeout_seconds <= 0 else min(recheck_seconds, float(idle_timeout_seconds))
            woke = listener.wait(max(wait_cap, 0.05))
            _check_forwarder()
            if woke:
                touch_probe_activity(activity_path, active=True, reason="incoming_event")
                if debounce_seconds > 0:
                    time.sleep(debounce_seconds)
    finally:
        if forwarder is not None:
            forwarder.stop()
        if listener is not None:
            listener.close()

    return 1 if (once and total_parked > 0) else 0
