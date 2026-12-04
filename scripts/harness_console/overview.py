"""Cockpit overview read model: needs attention, provider quota and review dispatch.

Everything here is built from stored state. Nothing probes a provider or calls
GitHub, and nothing here feeds the live quota gate used for dispatch.
"""
from __future__ import annotations

from copy import deepcopy
from datetime import datetime, timezone
import logging
import sqlite3
from typing import Any

from scripts.engineering_harness import routing
from scripts.token_tracker.ledger import TokenLedger
from scripts.token_tracker.probe import (
    CACHE_FRESHNESS_SECONDS,
    DEFAULT_PROBE_IDLE_TIMEOUT_SECONDS,
    INACTIVE_TIMEOUT_REASON,
)
from scripts.token_tracker.quotas import decimal_str

from . import review_snapshot
from .queries import read_json_safe, ro_sqlite
from .store import utc_now_iso

LOGGER = logging.getLogger(__name__)

RESTRICTED = frozenset({"THROTTLED", "EXHAUSTED"})
AVAILABILITY = frozenset({"HEALTHY", "THROTTLED", "EXHAUSTED", "UNAVAILABLE"})
PAID_PRIORITY = 2


def _parse_stamp(stamp: Any) -> datetime | None:
    if not stamp:
        return None
    try:
        parsed = datetime.fromisoformat(str(stamp).replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def _age_seconds(stamp: Any) -> int | None:
    parsed = _parse_stamp(stamp)
    if parsed is None:
        return None
    return max(0, int((datetime.now(timezone.utc) - parsed).total_seconds()))


def _instant(stamp: Any) -> datetime:
    """Order timestamps by time: writers differ in offset and precision."""
    return _parse_stamp(stamp) or datetime.min.replace(tzinfo=timezone.utc)


def _github_pr_url(repository: Any, number: Any) -> str | None:
    if not repository:
        return None
    return f"https://github.com/{repository}/pull/{number}"


def _is_stale(stamp: Any) -> bool:
    age = _age_seconds(stamp)
    return age is None or age > CACHE_FRESHNESS_SECONDS


def _availability(status: Any) -> str:
    value = str(status or "").upper()
    if value == "ERROR":
        return "UNAVAILABLE"
    return value if value in AVAILABILITY else "UNKNOWN"


def _snapshot_evidence_type(source: Any) -> str:
    text = str(source or "")
    if text.startswith("manual"):
        return "manual_snapshot"
    if text == "live_probe":
        return "live_probe"
    # Recorded from a rate-limit response: the ledger's own estimate of the quota.
    return "ledger_estimate"


def _attention(kind: str, title: str, next_action: str, anchor: str) -> dict[str, Any]:
    return {"kind": kind, "title": title, "next_action": next_action, "url": f"#{anchor}"}


def waiting_on(row: dict[str, Any]) -> str:
    """Name what one review round is waiting for."""
    if row.get("readiness") == "waiting_ci" or row.get("ci") in {"pending", "failed"}:
        return "green_ci"
    if row.get("readiness") == "skipped":
        return "ready_event"
    dispatch = row.get("dispatch") or {}
    status = dispatch.get("status")
    if dispatch.get("stuck"):
        return "automatic_review_recovery"
    if status == "parked_awaiting_quota":
        return "qualified_provider"
    if status == "waiting_green_ci":
        return "green_ci"
    if status == "dispatched":
        return "transport_pickup" if dispatch.get("transport") == "t3_payload" else "posted_review"
    if status == "verification_pending":
        return "review_verification"
    if status == "failed":
        return "dispatch_retry"
    return "review_dispatcher"


def _duration_text(seconds: float) -> str:
    minutes = max(int(seconds // 60), 0)
    days, rest = divmod(minutes, 1440)
    hours, mins = divmod(rest, 60)
    if days:
        return f"{days}d {hours}h"
    return f"{hours}h {mins}m" if hours else f"{mins}m"


def exhaustion_text(info: dict[str, Any], now: Any) -> str:
    """One sentence on when an exhausted pool recovers (mirrors the cockpit page)."""
    reset_at = info.get("reset_at")
    since = f" Exhausted since {info['exhausted_since']}." if info.get("exhausted_since") else ""
    if reset_at:
        remaining = (_instant(reset_at) - _instant(now)).total_seconds()
        label = " (estimated)" if info.get("reset_source") == "estimated" else ""
        when = f"in {_duration_text(remaining)}" if remaining > 0 else "any moment now"
        return f"Exhausted until {reset_at} ({when}){label}.{since}"
    return f"Reset time unknown; last checked {info.get('observed_at') or 'never'}.{since}"


class CockpitOverviewMixin:
    """`/api/overview` sections, mixed into ConsoleService."""

    def cockpit_overview(self) -> dict[str, Any]:
        """Assemble stored read-model data for the overview; never probes providers."""
        observed = utc_now_iso()
        quota = self._section(
            "provider-quota", "token ledger, probe cache and configured quotas",
            lambda: self._quota_section(observed), {"providers": {}},
        )
        review = self._section(
            "review-dispatch", "stored review queue and listener state",
            lambda: self._review_section(observed),
            {"listener": {"state": "unknown"}, "rounds": []},
        )
        attention = self._section(
            "needs-attention", "local harness state",
            lambda: self._attention_section(observed, quota, review), {"items": []},
        )
        sections = {"needs_attention": attention, "provider_quota": quota, "review_dispatch": review}
        return {"schema_version": 1, "checked_at": observed, "sections": sections}

    def _section(self, name: str, source: str, build: Any, empty: dict[str, Any]) -> dict[str, Any]:
        try:
            return build()
        except Exception as exc:  # one broken source must not hide the other sections
            LOGGER.exception("Unable to read cockpit %s section", name)
            return {"source": source, "observed_at": utc_now_iso(), "error": str(exc)[:200], **empty}

    # --- needs attention -------------------------------------------------

    def _attention_section(self, observed: str, quota: dict[str, Any], review: dict[str, Any]) -> dict[str, Any]:
        items: list[dict[str, Any]] = []
        for pool, info in quota.get("providers", {}).items():
            blocked = [t for t in info.get("targets", []) if t.get("blocked_by_quota")]
            if blocked:
                reset = f"wait for the reset at {info['reset_at']}" if info.get("reset_at") else "run an explicit quota check"
                item = _attention(
                    "exhausted_quota", f"{pool} quota is exhausted; {len(blocked)} routing target(s) excluded",
                    f"Route to another pool or {reset}", f"pool-{pool}",
                )
                item["detail"] = exhaustion_text(info, observed)
                item["exhaustion"] = {key: info.get(key) for key in
                                      ("reset_at", "reset_source", "observed_at", "exhausted_since")}
                items.append(item)
        service = review.get("service") or {}
        if service.get("status") == "failed":
            items.append(_attention(
                "startup_error", f"Review service failed: {service.get('reason') or 'no reason recorded'}",
                "Read the log excerpt, then retry the review service", "review-service",
            ))
        for row in review.get("rounds", []):
            status = (row.get("dispatch") or {}).get("status")
            if status == "parked_awaiting_quota":
                retry = f"Retry after {row['retry_at']}" if row.get("retry_at") else "Restore a qualified reviewer's quota"
                items.append(_attention("parked_review", f"PR #{row.get('pr')} review is parked for quota", retry, f"review-pr-{row.get('pr')}"))
            elif status == "failed":
                items.append(_attention("failed_dispatch", f"PR #{row.get('pr')} review dispatch failed",
                                        "Check the failure detail before sending the round again", f"review-pr-{row.get('pr')}"))
        for pickup in self.list_pickups():
            items.append(_attention(
                "pending_handover", f"Handover {pickup['handover_id']} is waiting to be picked up",
                "Copy the brief into the destination session", f"pickup-{pickup['handover_id']}",
            ))
        board = self.active_board(include_github=False)
        for item in board.get("items", []):
            anchor = f"issue-{item.get('issue')}"
            if item.get("lease_state") in {"stale", "expired"}:
                items.append(_attention("stale_lease", f"Issue #{item.get('issue')} has a stale lease",
                                        "Inspect or recover the worker lease", anchor))
            if item.get("paused"):
                items.append(_attention("paused_work", f"Issue #{item.get('issue')} is paused",
                                        "Review the pause and resume when ready", anchor))
        for escalation in board.get("escalations", []):
            number = escalation.get("issue")
            # Without an issue there is no board row to open, so link to the board itself.
            items.append(_attention(
                "escalation", f"Escalation for issue #{number}" if number else "Escalation without an issue",
                "Resolve the escalation", f"issue-{number}" if number else "board-body",
            ))
        for dispatch in review.get("history", []):
            if dispatch.get("stuck"):
                items.append(_attention(
                    "stuck_review",
                    f"Review for PR #{dispatch.get('pr')} is stuck",
                    "The review coordinator is checking for a posted review and will retry safely after the worker exits",
                    "review-dispatch",
                ))
        partial = [f"{label} unavailable: {section['error']}" for label, section in
                   (("quota", quota), ("review dispatch", review)) if section.get("error")]
        return {"source": "local harness state", "observed_at": observed,
                "error": "; ".join(partial) or None, "items": items}

    # --- provider quota --------------------------------------------------

    def _quota_section(self, observed: str) -> dict[str, Any]:
        cfg = self._quota_config()
        health, ledger_error = None, None
        if self.ledger_db.is_file():
            try:
                health = deepcopy(self.provider_health())
            except sqlite3.Error as exc:
                ledger_error = f"token ledger cannot be read: {str(exc)[:160]}"
        else:
            ledger_error = "token ledger is missing"
        ledger_ok = health is not None
        health = health or {}
        raw_registry = read_json_safe(self.registry_path)
        targets = [t for t in (raw_registry or {}).get("targets", []) if isinstance(t, dict)]
        pools = set(cfg.data.get("quotas", {})) | {routing.canonical_provider(t) for t in targets}
        pools |= set(health.get("providers", {}))
        probes = self._cached_probes_by_pool(targets, pools)
        catalog_ids = self._live_t3_ids()
        raw_launchers = read_json_safe(self.launchers_path)
        launchers = set((raw_launchers or {}).get("launchers", {}))

        providers: dict[str, Any] = {}
        for pool in sorted(pools):
            info, gate_exhausted = self._pool_evidence(
                pool, health.get("providers", {}).get(pool) or {}, probes.get(pool), ledger_ok, observed,
            )
            info["quota_type"] = cfg.get_quota(pool).get("type", "unknown")
            pool_targets = [t for t in targets if routing.canonical_provider(t) == pool]
            info["paid_overflow"] = bool(pool_targets) and all(t.get("priority") == PAID_PRIORITY for t in pool_targets)
            info["targets"] = [self._routing_view(t, info, gate_exhausted, catalog_ids, launchers) for t in pool_targets]
            providers[pool] = info
        episodes = self._record_exhaustion_episodes(providers, observed) if ledger_ok else []
        return {
            "source": "token ledger, probe cache and configured quotas",
            "observed_at": observed,
            "error": ledger_error,
            "providers": providers,
            "exhaustion_episodes": episodes,
            "deepseek_overflow": self._overflow_view(health, providers.get("copilot"), ledger_ok),
        }

    def _record_exhaustion_episodes(self, providers: dict[str, Any], observed: str) -> list[dict[str, Any]]:
        """Persist transitions into and out of EXHAUSTED and return the recent episodes.

        Only pools with fresh evidence count: an unknown or stale observation proves nothing.
        """
        ledger = TokenLedger(db_path=self.ledger_db, quota_config=self._quota_config())
        try:
            uncertain_pools = []
            for pool, info in providers.items():
                if info.get("stale") or info.get("status") in {"UNKNOWN", "UNAVAILABLE"}:
                    uncertain_pools.append(pool)
                    continue
                ledger.observe_exhaustion(
                    pool, str(info["status"]), info.get("reset_at"), info.get("reset_source"), observed,
                )
            # Fresh, known status is applied first so active exhaustions remain one episode.
            ledger.close_stale_exhaustion_episodes(observed, providers=uncertain_pools)
            episodes = ledger.list_exhaustion_episodes(limit=20)
        except sqlite3.Error:
            LOGGER.exception("Unable to record exhaustion episodes")
            return []
        finally:
            ledger.close()
        for episode in episodes:
            info = providers.get(episode["provider"])
            if info is not None and episode["ended_at"] is None and info.get("status") == "EXHAUSTED":
                info["exhausted_since"] = episode["started_at"]
        return episodes

    def _cached_probes_by_pool(self, targets: list[dict[str, Any]], pools: set[str]) -> dict[str, dict[str, Any]]:
        """Probe cache entries are keyed by launcher name; map them to their quota pool."""
        cache = read_json_safe(self.local_root / "probe_cache.json")
        entries = cache.get("providers") if isinstance(cache, dict) else None
        newest: dict[str, dict[str, Any]] = {}
        for name, record in (entries or {}).items():
            if not isinstance(record, dict):
                continue
            matches = [t for t in targets if str(t.get("provider", "")).lower() == name]
            exact = [t for t in matches if t.get("model") == record.get("model")]
            if exact or (matches and name not in pools):
                pool = routing.canonical_provider((exact or matches)[0])
            else:
                pool = name
            current = newest.get(pool)
            if current is None or _instant(record.get("observed_at")) > _instant(current.get("observed_at")):
                newest[pool] = record
        return newest

    def _pool_evidence(
        self, pool: str, ledger: dict[str, Any], probe: dict[str, Any] | None, ledger_ok: bool, observed: str,
    ) -> tuple[dict[str, Any], bool]:
        """Pick the evidence behind a pool's availability.

        Returns the row and whether the dispatch gate would treat the pool as
        exhausted: a fresh probe overrides the ledger, except for a spent budget
        (the precedence of `apply_probe_results`).
        """
        snapshot = self._latest_quota_snapshot(pool) if ledger_ok else None
        burn = ledger.get("burn") or {}
        has_usage = ledger_ok and bool(burn.get("event_count"))
        ledger_status = str(ledger.get("status") or "").upper() if ledger_ok else ""
        probe_status = str((probe or {}).get("status") or "").upper()
        fresh_probe = (probe is not None and probe_status in {"HEALTHY", "EXHAUSTED"}
                       and not _is_stale(probe.get("observed_at")))
        budget_spent = pool == "copilot" and ledger_status == "EXHAUSTED"

        status, evidence, seen, source = "UNKNOWN", "none", None, None
        restricted = ledger_status in RESTRICTED
        # A restriction that the ledger no longer honours has reached its reset.
        expired = snapshot is not None and str(snapshot.get("status")).upper() in RESTRICTED and not restricted
        usable_snapshot = None if expired else snapshot
        if fresh_probe and not (budget_spent and probe_status == "HEALTHY"):
            status, evidence, seen, source = probe_status, "cached_probe", probe.get("observed_at"), "probe cache"
        elif restricted:
            status = ledger_status
            if snapshot and str(snapshot.get("status")).upper() == ledger_status:
                evidence = _snapshot_evidence_type(snapshot.get("source"))
                seen, source = snapshot.get("observed_at"), snapshot.get("source")
            else:
                evidence, seen, source = "ledger_estimate", observed, "usage window"
        elif usable_snapshot and (probe is None or _instant(usable_snapshot.get("observed_at")) >= _instant(probe.get("observed_at"))):
            status = _availability(usable_snapshot.get("status"))
            evidence = _snapshot_evidence_type(usable_snapshot.get("source"))
            seen, source = usable_snapshot.get("observed_at"), usable_snapshot.get("source")
        elif probe is not None:
            status, evidence, seen, source = _availability(probe_status), "cached_probe", probe.get("observed_at"), "probe cache"
        elif has_usage:
            status, evidence, seen, source = _availability(ledger_status), "ledger_estimate", observed, "usage window"

        # Ledger estimates are recomputed on every read; observations expire.
        stale = evidence != "none" and source != "usage window" and _is_stale(seen)
        utilization, reset_at = None, ledger.get("reset_at") if restricted else None
        reset_source = ledger.get("reset_source") if reset_at else None
        probe_reset = (probe or {}).get("reset_at") if evidence == "cached_probe" else None
        if status == "EXHAUSTED" and probe_reset and _instant(probe_reset) > _instant(observed):
            reset_at, reset_source = probe_reset, "provider_reported"
        if has_usage:
            utilization = ledger.get("utilization_pct")
        elif usable_snapshot and seen == usable_snapshot.get("observed_at"):
            utilization = usable_snapshot.get("utilization_pct")
        if status not in RESTRICTED:
            reset_at, reset_source = None, None
        row = {
            "status": status, "evidence_type": evidence, "evidence_source": source,
            "observed_at": seen, "age_seconds": _age_seconds(seen), "stale": stale,
            "utilization_pct": utilization, "reset_at": reset_at, "reset_source": reset_source,
            "window_hours": ledger.get("window_hours"), "burn": burn if has_usage else None,
        }
        gate_exhausted = status == "EXHAUSTED" and not (evidence == "cached_probe" and stale)
        return row, gate_exhausted

    def _live_t3_ids(self) -> set[str] | None:
        catalog = read_json_safe(self.t3_catalog_path) if self.t3_catalog_path else None
        if not isinstance(catalog, dict):
            return None
        return {p.get("providerInstanceId") for p in catalog.get("providers", []) if p.get("canRunChildTask")}

    def _routing_view(
        self, target: dict[str, Any], pool: dict[str, Any], gate_exhausted: bool,
        catalog_ids: set[str] | None, launchers: set[str],
    ) -> dict[str, Any]:
        instance = str(target.get("provider", ""))
        transport = target.get("transport")
        eligible, blocked_by_quota, reason = True, False, "eligible; the live gate checks again at dispatch"
        if gate_exhausted:
            eligible, blocked_by_quota = False, True
            label = " (estimated)" if pool.get("reset_source") == "estimated" else ""
            reset = f", resets {pool['reset_at']}{label}" if pool.get("reset_at") else ""
            reason = f"quota pool exhausted ({pool['evidence_type']}){reset}"
        elif transport == "t3" and catalog_ids is not None and instance not in catalog_ids:
            eligible, reason = False, "T3 instance cannot run child tasks in the live catalog"
        elif transport == "cli" and instance not in launchers and routing.canonical_provider(target) not in launchers:
            eligible, reason = False, "no CLI launcher is configured"
        elif pool["status"] == "EXHAUSTED":
            reason = "eligible; the exhaustion evidence has expired"
        elif pool["status"] == "UNKNOWN":
            reason = "eligible; availability is unverified until the live gate checks it"
        return {
            "instance": instance, "model": target.get("model"), "transport": transport,
            "priority": target.get("priority"), "tiers": list(target.get("tiers", [])),
            "roles": list(target.get("roles", [])), "eligible": eligible,
            "blocked_by_quota": blocked_by_quota, "reason": reason,
        }

    def _overflow_view(self, health: dict[str, Any], copilot: dict[str, Any] | None, ledger_ok: bool) -> dict[str, Any]:
        """Paid DeepSeek overflow: decimal strings, and no spend without a ledger."""
        if ledger_ok:
            view = dict(health.get("deepseek_overflow") or {})
        else:
            budget = decimal_str(self._effective_paid_budget(self._quota_config()), places=2)
            view = {"provider": "copilot", "model_family": "deepseek", "budget_usd": budget,
                    "spent_usd": None, "remaining_usd": None, "utilization_pct": None}
        view["status"] = (copilot or {}).get("status", "UNKNOWN") if ledger_ok else "UNKNOWN"
        view["evidence_type"] = "ledger_estimate" if ledger_ok else "none"
        return view

    # --- review dispatch -------------------------------------------------

    def _review_section(self, observed: str) -> dict[str, Any]:
        service = self.review_service_status()
        activity = read_json_safe(self.local_root / "probe_activity.json")
        error, note, snapshot = None, None, None
        try:
            snapshot = review_snapshot.read_snapshot(self.local_root)
        except (OSError, ValueError) as exc:
            error = f"stored review queue cannot be read: {str(exc)[:160]}"
        if snapshot is None and error is None:
            note = "No review queue is stored yet; the review listener has not completed a pass."
        snapshot = snapshot or {}
        rounds = []
        for row in snapshot.get("rows", []):
            dispatch = row.get("dispatch") or {}
            repo = snapshot.get("repo") or row.get("repo")
            rounds.append({
                **row,
                "queue_age_seconds": _age_seconds(row.get("queued_since")),
                "waiting_on": waiting_on(row),
                "retry_at": dispatch.get("resume_after"),
                "github_url": _github_pr_url(repo, row.get("pr")),
            })
        rounds.sort(key=lambda r: r.get("queue_age_seconds") or 0, reverse=True)
        dispatch_state = read_json_safe(self.local_root / "review_dispatch_state.json")
        stored = dispatch_state.get("dispatches", {}) if isinstance(dispatch_state, dict) else {}
        history = [
            {**row, "round_id": key,
             "pr_url": _github_pr_url(snapshot.get("repo") or row.get("repo"), row.get("pr"))}
            for key, row in stored.items() if isinstance(row, dict)
        ] if isinstance(stored, dict) else []
        history.sort(key=lambda row: str(row.get("last_verified_at") or row.get("dispatched_at") or ""), reverse=True)
        return {
            "source": "stored review queue and listener state",
            "observed_at": snapshot.get("observed_at"),
            "age_seconds": _age_seconds(snapshot.get("observed_at")),
            "error": snapshot.get("error") or error,
            "note": note,
            "error_at": snapshot.get("error_at"),
            "listener": self._listener_view(service, activity, snapshot.get("idle_timeout_seconds")),
            "service": service,
            "rounds": rounds,
            "history": history,
        }

    def _listener_view(self, service: dict[str, Any], activity: Any, configured: int | None) -> dict[str, Any]:
        """ready, dormant, stopped or unknown. Ready needs a live managed process."""
        timeout = DEFAULT_PROBE_IDLE_TIMEOUT_SECONDS if configured is None else configured
        activity = activity if isinstance(activity, dict) else {}
        stamp = activity.get("last_activity_at")
        age = _age_seconds(stamp)
        idle_expired = timeout > 0 and age is not None and age >= timeout
        cause = activity.get("reason") if activity.get("active") is False else INACTIVE_TIMEOUT_REASON
        persistent_probe_expiry = timeout <= 0 and cause == INACTIVE_TIMEOUT_REASON
        dormant = (activity.get("active") is False and not persistent_probe_expiry) or idle_expired
        expired = "the idle timeout passed without review activity" if cause == INACTIVE_TIMEOUT_REASON else "review detection was deactivated"
        dormant_view = ("dormant", cause or "deactivated",
                        f"The listener is dormant because {expired} (idle timeout {timeout}s). Activate it to resume.")
        status = service.get("status")
        if status == "failed":
            why = service.get("reason") or "The review service failed"
            state, reason, explanation = "stopped", why, why
        elif status == "active":
            state, reason, explanation = dormant_view if dormant else ("ready", "managed_listener_running", "The managed listener is running.")
        elif status == "starting":
            state, reason, explanation = "unknown", "starting", "The review service has not confirmed readiness yet."
        elif dormant:
            state, reason, explanation = dormant_view
        elif service.get("operation_id"):
            why = service.get("reason") or "The managed review service is not running"
            state, reason, explanation = "stopped", why, why
        else:
            state, reason = "unknown", "no_process_evidence"
            explanation = "No listener process evidence. A listener started outside the console is not tracked."
        return {
            "state": state, "reason": reason, "explanation": explanation, "observed_at": stamp, "age_seconds": age,
            "idle_timeout_seconds": timeout,
            "idle_timeout_source": "default" if configured is None else "listener",
        }
