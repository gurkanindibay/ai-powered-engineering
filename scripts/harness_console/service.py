"""Unified Control Console service shared by Web UI, CLI, and MCP Adapter."""
from __future__ import annotations

from datetime import datetime, timezone
import json
import logging
import os
from pathlib import Path
import signal
import subprocess
import sys
import threading
import time
from typing import Any, Callable
import uuid

from scripts import handover as handover_tool
from scripts.engineering_harness import leases, routing, t3
from scripts.engineering_harness.contracts import redact
from scripts.engineering_harness.engine import Engine
from scripts.engineering_harness.store import Store as RunsStore
from scripts.token_tracker.ledger import TokenLedger
from scripts.token_tracker.probe import (
    DEFAULT_PROBE_MODELS,
    DEFAULT_PROBE_TIMEOUT_SECONDS,
    DEFAULT_PROBE_TTL_SECONDS,
    ProbeRunner,
    apply_probe_results,
    probe_all_providers,
    probe_provider,
)
from scripts.token_tracker.quotas import QuotaConfig, decimal_str, money

from .overview import CockpitOverviewMixin
from .queries import ConsoleQueryMixin, read_json_safe
from .run_controls import RunControlsMixin
from .pr_merge_service import PrMergeServiceManager
from .review_service import ReviewServiceManager
from .store import (
    ConsoleError,
    ConsoleStore,
    default_console_db_path,
    default_local_root,
    find_main_checkout,
    normalize_budget_provider,
    utc_now_iso,
)

LOGGER = logging.getLogger(__name__)

DEFAULT_QUOTAS_PATH = Path(__file__).resolve().parents[2] / "config" / "provider-quotas.json"
DEFAULT_REGISTRY_PATH = t3.DEFAULT_REGISTRY
DEFAULT_LAUNCHERS_PATH = Path(__file__).resolve().parents[2] / "config" / "engineering-harness" / "launchers.json"
DEFAULT_KILL_WAIT_SECONDS = 5.0


def _resolve_canonical_provider(target_name: str, registry: dict[str, Any] | None = None) -> str:
    """Resolve a provider, T3 instance, CLI twin, or model name to a Track B provider key."""
    raw = str(target_name or "").strip().lower()
    if raw.endswith("-cli"):
        raw = raw[:-4]
    if raw == "copilot-deepseek":
        return "copilot"
    if isinstance(registry, dict):
        for target in registry.get("targets", []):
            if not isinstance(target, dict):
                continue
            if (
                str(target.get("provider", "")).strip().lower() == raw
                or str(target.get("canonical_provider", "")).strip().lower() == raw
                or str(target.get("model", "")).strip().lower() == raw
            ):
                return routing.canonical_provider(target)
    if "claude" in raw or "opus" in raw or "sonnet" in raw or "haiku" in raw:
        return "claude"
    if "codex" in raw or "gpt-" in raw or "astra" in raw or raw == "sol" or raw.endswith("-sol"):
        return "codex"
    if "gemini" in raw or "antigravity" in raw:
        return "gemini"
    if "copilot" in raw or "deepseek" in raw:
        return "copilot"
    return routing.canonical_provider({"provider": raw})


def _pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    try:
        raw = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8", errors="replace")
        rparen = raw.rfind(")")
        if rparen != -1:
            fields = raw[rparen + 2 :].split()
            if fields and fields[0] in ("Z", "X"):
                return False
    except OSError:
        pass
    return True


def _verify_and_kill_lease(lease: dict[str, Any], *, wait_seconds: float = DEFAULT_KILL_WAIT_SECONDS) -> dict[str, Any]:
    """Signal a lease PID only when fresh AND process identity is verified.

    Waits up to ``wait_seconds`` for exit so a subsequent WIP capture never
    races a live worker holding ``index.lock`` or writing files.
    """
    pid = lease["pid"]
    state = lease.get("state")
    if state != "alive":
        return {"attempted": False, "pid": pid, "not_signalled": "lease_expired", "lease_state": state}

    if pid <= 1 or pid == os.getpid():
        return {"attempted": False, "pid": pid, "not_signalled": "unsafe_pid"}

    if not _pid_alive(pid):
        return {"attempted": False, "pid": pid, "not_signalled": "not_running"}

    recorded_ticks = lease.get("pid_start_ticks")
    ticks_matched = False
    if recorded_ticks is not None:
        live_ticks = leases.process_start_ticks(pid)
        if live_ticks is None or live_ticks != recorded_ticks:
            return {"attempted": False, "pid": pid, "not_signalled": "pid_mismatch"}
        ticks_matched = True

    worktree = lease.get("worktree")
    cwd_matched = False
    if worktree:
        live_cwd = leases.process_cwd(pid)
        if live_cwd is not None:
            if not live_cwd.is_relative_to(Path(worktree).resolve()):
                return {"attempted": False, "pid": pid, "not_signalled": "cwd_outside_worktree"}
            cwd_matched = True

    if not ticks_matched and not cwd_matched:
        return {"attempted": False, "pid": pid, "not_signalled": "identity_unverified"}

    try:
        os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
        return {"attempted": False, "pid": pid, "not_signalled": "not_running"}
    except PermissionError:
        return {"attempted": False, "pid": pid, "not_signalled": "permission_denied"}
    except OSError as exc:
        return {"attempted": False, "pid": pid, "error": str(exc)}

    deadline = time.monotonic() + max(0.0, float(wait_seconds))
    exited = not _pid_alive(pid)
    while not exited and time.monotonic() < deadline:
        time.sleep(0.05)
        exited = not _pid_alive(pid)

    return {"attempted": True, "pid": pid, "signal": "SIGTERM", "exited": exited}


class ConsoleService(CockpitOverviewMixin, RunControlsMixin, ConsoleQueryMixin):
    """Unified observability and operator control facade for Phase 5."""

    def __init__(
        self,
        *,
        local_root: Path | str | None = None,
        repo_root: Path | str | None = None,
        console_db: Path | str | None = None,
        ledger_db: Path | str | None = None,
        runs_db: Path | str | None = None,
        sessions_dir: Path | str | None = None,
        handovers_dir: Path | str | None = None,
        agent_names_path: Path | str | None = None,
        quotas_path: Path | str | None = None,
        registry_path: Path | str | None = None,
        launchers_path: Path | str | None = None,
        t3_catalog_path: Path | str | None = None,
        offline: bool = False,
        gh_runner: Callable[[list[str]], str] | None = None,
        kill_wait_seconds: float = DEFAULT_KILL_WAIT_SECONDS,
    ) -> None:
        self.local_root = Path(local_root).resolve() if local_root else default_local_root()
        self.repo_root = Path(repo_root).resolve() if repo_root else find_main_checkout()
        self.console_db = (
            Path(console_db).resolve()
            if console_db
            else (self.local_root / "harness_console.sqlite3" if local_root else default_console_db_path())
        )
        self.ledger_db = Path(ledger_db).resolve() if ledger_db else (self.local_root / "token_ledger.sqlite3")
        if runs_db is not None:
            self.runs_db = Path(runs_db).resolve()
        else:
            repo_runs = self.repo_root / ".engineering-harness" / "runs.sqlite3"
            local_runs = self.local_root / "runs.sqlite3"
            self.runs_db = local_runs if (not repo_runs.is_file() and local_runs.is_file()) else repo_runs
        self.sessions_dir = Path(sessions_dir).resolve() if sessions_dir else (self.local_root / "sessions")
        self.handovers_dir = Path(handovers_dir).resolve() if handovers_dir else (self.local_root / "handovers")
        self.agent_names_path = (
            Path(agent_names_path).resolve() if agent_names_path else (self.local_root / "agent-names.json")
        )
        self.quotas_path = Path(quotas_path).resolve() if quotas_path else DEFAULT_QUOTAS_PATH
        self.registry_path = Path(registry_path).resolve() if registry_path else DEFAULT_REGISTRY_PATH
        self.launchers_path = Path(launchers_path).resolve() if launchers_path else DEFAULT_LAUNCHERS_PATH
        self.t3_catalog_path = Path(t3_catalog_path).resolve() if t3_catalog_path else None
        self.offline = offline
        self._gh_runner = gh_runner
        self.kill_wait_seconds = float(kill_wait_seconds)
        self.store = ConsoleStore(self.console_db)
        self.review_service = ReviewServiceManager(self.local_root, self.repo_root)
        self.pr_merge_service = PrMergeServiceManager(self.local_root, self.repo_root)

    def close(self) -> None:
        self.store.close()

    def _quota_config(self) -> QuotaConfig:
        return QuotaConfig(self.quotas_path)

    def _assert_provider_not_exhausted(
        self,
        target_name: str,
        *,
        health: dict[str, Any] | None = None,
        registry: dict[str, Any] | None = None,
        allow_exhausted: bool = False,
    ) -> str:
        """Return canonical provider or raise QuotaParkedError if its quota is EXHAUSTED."""
        if registry is None:
            reg_raw = read_json_safe(self.registry_path)
            registry = reg_raw if isinstance(reg_raw, dict) else None
        canon = _resolve_canonical_provider(target_name, registry)
        if allow_exhausted:
            return canon
        health_data = health if health is not None else self._effective_health()
        info = (health_data.get("providers") or {}).get(canon)
        if isinstance(info, dict) and str(info.get("status", "HEALTHY")).upper() == "EXHAUSTED":
            reset_at = info.get("reset_at")
            raise routing.QuotaParkedError(
                f"PARKED_AWAITING_QUOTA: Provider '{canon}' quota is EXHAUSTED (resets: {reset_at or 'unknown'})",
                resume_after=reset_at,
                exhausted_providers=[canon],
            )
        return canon

    def _probe_cache_path(self, use_cache: bool = True) -> Path | None:
        return (self.local_root / "probe_cache.json") if use_cache else None

    def probe_providers(
        self,
        *,
        provider: str | None = None,
        model: str | None = None,
        force: bool = False,
        use_cache: bool = True,
        ttl_seconds: int = DEFAULT_PROBE_TTL_SECONDS,
        timeout_seconds: float = DEFAULT_PROBE_TIMEOUT_SECONDS,
        runner: ProbeRunner | None = None,
    ) -> dict[str, Any]:
        """Run a live canary message probe via configured CLI launchers (no SQLite)."""
        reg_raw = read_json_safe(self.registry_path)
        registry = reg_raw if isinstance(reg_raw, dict) else None
        cache_path = self._probe_cache_path(use_cache)
        if provider or model:
            canon = _resolve_canonical_provider(provider or model or "", registry)
            single = probe_provider(
                canon,
                model=model,
                launchers_path=self.launchers_path,
                cache_path=cache_path,
                ttl_seconds=ttl_seconds,
                force=force,
                timeout_seconds=timeout_seconds,
                runner=runner,
            )
            return {"providers": {canon: single}, "healthy": [canon] if single.get("healthy") else []}
        results = probe_all_providers(
            launchers_path=self.launchers_path,
            cache_path=cache_path,
            ttl_seconds=ttl_seconds,
            force=force,
            timeout_seconds=timeout_seconds,
            runner=runner,
        )
        return {
            "providers": results,
            "healthy": [p for p, info in results.items() if info.get("healthy")],
        }

    def check_provider_quota(
        self,
        *,
        provider: str | None = None,
        force: bool = False,
        actor: str = "operator",
        transport: str = "web",
        runner: ProbeRunner | None = None,
    ) -> dict[str, Any]:
        """Explicitly check one configured quota pool or every configured pool."""
        registry_raw = read_json_safe(self.registry_path)
        registry = registry_raw if isinstance(registry_raw, dict) else {"targets": []}
        launchers_raw = read_json_safe(self.launchers_path)
        configured = set((launchers_raw or {}).get("launchers", {})) if isinstance(launchers_raw, dict) else set()
        quota_pools = set(self._quota_config().data.get("quotas", {}))
        configured_pools = {
            pool for pool in quota_pools
            if pool in configured or any(
                isinstance(target, dict)
                and routing.canonical_provider(target) == pool
                and str(target.get("provider", "")).lower() in configured
                for target in registry.get("targets", [])
            )
        }
        chosen = _resolve_canonical_provider(provider, registry) if provider else None
        if chosen and chosen not in configured_pools:
            raise ConsoleError(f"provider pool is not configured: {provider}")

        correlation_id = uuid.uuid4().hex
        requested_at = utc_now_iso()
        outcome = "failed"
        error = None
        try:
            pools = [chosen] if chosen else sorted(configured_pools)
            results = {pool: self._probe_quota_pool(pool, registry, force=force, runner=runner) for pool in pools}
            outcome = "completed"
            return_value = {
                "ok": True,
                "scope": chosen or "all",
                "correlation_id": correlation_id,
                "requested_at": requested_at,
                "force": force,
                "warning": "A live check may consume provider usage." if any(info.get("probed") for info in results.values()) else None,
                "providers": results,
                "healthy": [pool for pool, info in results.items() if info.get("healthy")],
            }
        except Exception as exc:
            error = str(exc)[:240]
            return_value = {"ok": False, "scope": chosen or "all", "correlation_id": correlation_id, "requested_at": requested_at, "force": force, "error": error}
        self.store.enqueue(
            command="provider_check",
            target_type="provider" if chosen else "all",
            target_id=chosen,
            payload={**return_value, "outcome": outcome},
            actor=actor,
            transport=transport,
        )
        if error:
            raise ConsoleError(error)
        return return_value

    def _probe_quota_pool(
        self,
        pool: str,
        registry: dict[str, Any],
        *,
        force: bool,
        runner: ProbeRunner | None,
    ) -> dict[str, Any]:
        """Probe one quota pool through its configured launcher and model."""
        launchers_raw = read_json_safe(self.launchers_path)
        launchers = (launchers_raw or {}).get("launchers", {}) if isinstance(launchers_raw, dict) else {}
        probe_name = pool if pool in launchers else None
        model = DEFAULT_PROBE_MODELS.get(pool)
        if probe_name is None or model is None:
            for target in registry.get("targets", []):
                if not isinstance(target, dict) or routing.canonical_provider(target) != pool:
                    continue
                candidate = str(target.get("provider", "")).lower()
                if candidate in launchers:
                    probe_name = probe_name or candidate
                    model = model or str(target.get("model") or "") or None
                    break
        if probe_name is None:
            return {"provider": pool, "status": "UNAVAILABLE", "healthy": False, "cached": False, "probed": False, "reason": "missing_launcher"}
        info = probe_provider(
            probe_name,
            model=model,
            launchers_path=self.launchers_path,
            cache_path=self._probe_cache_path(True),
            force=force,
            runner=runner,
        )
        if info.get("detail"):
            info["detail"] = redact(str(info["detail"]))[:240]
        return {**info, "quota_pool": pool}

    def review_service_status(self) -> dict[str, Any]:
        return self.review_service.status()

    @staticmethod
    def _last_log_suffix(log: Any) -> str:
        """Describe the last write time of a service log, or an empty string."""
        try:
            stamp = datetime.fromtimestamp(Path(str(log)).stat().st_mtime, tz=timezone.utc)
        except (OSError, ValueError, TypeError):
            return ""
        return f" (last log {stamp.strftime('%Y-%m-%dT%H:%M:%SZ')})"

    def services_status(self) -> dict[str, Any]:
        """Return lifecycle state for the console, coordinator, review, and PR merge services."""
        import argparse
        from scripts import harness_stack, review_dispatcher
        from scripts.token_tracker.probe import detection_window_state

        stack = harness_stack.run_status(argparse.Namespace(state_root=str(self.local_root), repo=str(self.repo_root)))
        stack_services = stack.get("services", {})
        console = dict(stack_services.get("console", {}))
        coordinator = dict(stack_services.get("coordinator", {}))
        # A successful request proves the console is serving even when launched manually.
        console["managed"] = bool(console.get("alive") and console.get("pid") == os.getpid())
        if not console.get("alive"):
            console.update({"alive": True, "healthy": True, "reason": "serving (not tracked by harness_stack)"})
        console["status"] = "running" if console.get("alive") and console.get("healthy") else "unhealthy"
        if not console["managed"]:
            console["hint"] = (
                "Started outside harness_stack; restart it with `python3 scripts/harness_stack.py up`. "
                "Stop and Restart stay disabled because this page cannot safely manage itself."
            )
        # A dead or never-started coordinator is simply stopped: Start runs harness_stack for it.
        coordinator["managed"] = True
        if coordinator.get("alive"):
            coordinator["status"] = "running"
        else:
            coordinator["status"] = "stopped"
            if coordinator.get("pid"):
                coordinator["reason"] = "exited without a clean shutdown" + self._last_log_suffix(coordinator.get("log"))
            else:
                coordinator["reason"] = "not started"
            coordinator["pid"] = None

        review = self.review_service.status()
        pr_merge = self.pr_merge_service.status()
        detection = detection_window_state(review_dispatcher.default_activity_path(self.local_root))
        review["managed"] = True
        review["detection_active"] = bool(detection.get("active"))
        if detection.get("dormant") and review.get("status") in {"starting", "active"}:
            review["status"] = "stopping"
            review["reason"] = "Review detection is deactivated; listener is shutting down"
        return {
            "checked_at": utc_now_iso(),
            "overall": stack.get("status", "unknown"),
            "services": {
                "console": console,
                "coordinator": coordinator,
                "review_dispatcher": review,
                "pr_merge_coordinator": pr_merge,
            },
        }

    def service_lifecycle_action(self, *, name: str, action: str) -> dict[str, Any]:
        """Schedule a validated lifecycle action for one harness service."""
        allowed_names = {"console", "coordinator", "review_dispatcher", "pr_merge_coordinator"}
        if name not in allowed_names or action not in {"start", "stop", "restart"}:
            raise ConsoleError("service action requires a known service and start, stop, or restart")
        if name == "review_dispatcher":
            return self._review_lifecycle_action(action)
        if name == "pr_merge_coordinator":
            result = (
                self.pr_merge_service.start() if action == "start"
                else self.pr_merge_service.stop() if action == "stop"
                else self.pr_merge_service.restart()
            )
            return {"ok": True, "service": name, "action": action, **result}
        status = self.services_status()["services"][name]
        if not status.get("managed"):
            raise ConsoleError(f"{name} is not tracked by harness_stack and cannot be controlled from this cockpit")

        command = {"start": "up", "stop": "down", "restart": "restart"}[action]
        argv = [
            sys.executable,
            str(self.repo_root / "scripts" / "harness_stack.py"),
            command,
            "--service", name,
            "--state-root", str(self.local_root),
            "--repo", str(self.repo_root),
            "--json",
        ]
        if action == "start":
            argv.append("--no-ingest")
        log_path = self.local_root / "logs" / f"service-{name}-{action}.log"

        def launch() -> None:
            try:
                log_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
                with log_path.open("ab") as log:
                    os.chmod(log_path, 0o600)
                    subprocess.Popen(
                        argv,
                        cwd=self.repo_root,
                        stdin=subprocess.DEVNULL,
                        stdout=log,
                        stderr=subprocess.STDOUT,
                        start_new_session=True,
                        close_fds=True,
                    )
            except OSError:
                LOGGER.exception("Could not schedule %s service %s", name, action)

        # Give the HTTP response time to reach the browser before stopping or restarting Console.
        delay = 3.0 if name == "console" and action in {"stop", "restart"} else 0.75
        timer = threading.Timer(delay, launch)
        timer.daemon = True
        timer.start()
        return {"ok": True, "service": name, "action": action, "status": "scheduled", "log": str(log_path)}

    def _review_lifecycle_action(self, action: str) -> dict[str, Any]:
        from scripts import review_dispatcher

        if action == "stop":
            state = review_dispatcher.deactivate_review_flow(self.local_root, reason="cockpit_stop")
            return {"ok": True, "service": "review_dispatcher", "action": action, "status": "stopping", "detection": state}

        if action == "start":
            return self.activate_review_service(actor="web-operator", transport="web")

        def restart_after_graceful_stop() -> None:
            review_dispatcher.deactivate_review_flow(self.local_root, reason="cockpit_restart")
            deadline = time.monotonic() + 70
            while time.monotonic() < deadline:
                state = self.review_service.status()
                if state.get("status") in {"stopped", "failed"}:
                    break
                time.sleep(0.25)
            if state.get("status") in {"stopped", "failed"}:
                self.activate_review_service(actor="web-operator", transport="web")

        thread = threading.Thread(target=restart_after_graceful_stop, name="review-service-restart", daemon=True)
        thread.start()
        return {"ok": True, "service": "review_dispatcher", "action": action, "status": "restarting"}

    def activate_review_service(self, *, actor: str = "operator", transport: str = "web") -> dict[str, Any]:
        """Start or join the managed local review dispatcher, recording the action."""
        correlation_id = uuid.uuid4().hex
        requested_at = utc_now_iso()
        outcome = "failed"
        error = None
        try:
            from scripts import review_dispatcher

            review_dispatcher.activate_review_flow(self.local_root, reason="cockpit_activate")
            state = self.review_service.activate()
            outcome = "already_running" if state.get("already_running") else "starting"
            result = {"ok": True, **state, "correlation_id": correlation_id}
        except Exception as exc:
            error = str(exc)[:240]
            result = {"ok": False, "status": "failed", "reason": error, "correlation_id": correlation_id}
        self.store.enqueue(
            command="review_service_activate",
            target_type="task",
            target_id="reviewer-service",
            payload={"scope": "reviewer-service", "requested_at": requested_at, "correlation_id": correlation_id, "outcome": outcome, **result},
            actor=actor,
            transport=transport,
        )
        if error:
            raise ConsoleError(error)
        return result

    def recheck_review_round(
        self, *, pr: int, actor: str = "operator", transport: str = "web"
    ) -> dict[str, Any]:
        """Queue an authoritative eligibility recheck through the shared dispatcher."""
        if isinstance(pr, bool) or not isinstance(pr, int) or pr < 1:
            raise ConsoleError("pr must be a positive pull request number")
        from scripts import review_dispatcher

        correlation_id = uuid.uuid4().hex
        requested_at = utc_now_iso()
        try:
            event_path = review_dispatcher.emit_local_review_event(
                review_dispatcher.default_events_dir(self.local_root),
                pr=pr,
                reason="cockpit_recheck",
                activity_path=review_dispatcher.default_activity_path(self.local_root),
            )
            service_state = self.review_service.activate()
            result = {
                "ok": True,
                "status": "queued",
                "pr": pr,
                "event_path": str(event_path),
                "service": service_state,
                "correlation_id": correlation_id,
            }
            outcome = "queued"
            error = None
        except Exception as exc:
            error = str(exc)[:240]
            result = {"ok": False, "status": "failed", "pr": pr, "reason": error, "correlation_id": correlation_id}
            outcome = "failed"
        self.store.enqueue(
            command="review_round_recheck",
            target_type="pull_request",
            target_id=str(pr),
            payload={"pr": pr, "requested_at": requested_at, "correlation_id": correlation_id, "outcome": outcome, **result},
            actor=actor,
            transport=transport,
        )
        if error:
            raise ConsoleError(error)
        return result

    def reconcile_review_round(
        self, *, pr: int, round_id: str, outcome: str, actor: str = "operator", transport: str = "web"
    ) -> dict[str, Any]:
        """Require an explicit operator finding before releasing an unclear round for retry."""
        if isinstance(pr, bool) or not isinstance(pr, int) or pr < 1:
            raise ConsoleError("pr must be a positive pull request number")
        if outcome != "no_review":
            raise ConsoleError("outcome must be no_review")
        if not isinstance(round_id, str) or not round_id or len(round_id) > 240:
            raise ConsoleError("round_id is invalid")
        from scripts import review_dispatcher

        try:
            record = review_dispatcher.reconcile_review_round(self.local_root, round_id, pr_number=pr)
        except ValueError as exc:
            raise ConsoleError(str(exc)) from exc
        correlation_id = uuid.uuid4().hex
        self.store.enqueue(
            command="review_round_reconcile",
            target_type="pull_request",
            target_id=str(pr),
            payload={"pr": pr, "round_id": round_id, "outcome": outcome, "reconciled_at": record["last_verified_at"], "correlation_id": correlation_id, "status": record["status"]},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "status": record["status"], "pr": pr, "round_id": round_id, "correlation_id": correlation_id}

    def _effective_health(
        self,
        *,
        probe_results: dict[str, Any] | None = None,
        use_probe_cache: bool = True,
    ) -> dict[str, Any]:
        health = self.provider_health()
        cache_path = self._probe_cache_path(use_probe_cache)
        return apply_probe_results(health, probe_results, cache_path=cache_path)

    def preflight_dispatch(
        self,
        *,
        provider: str | None = None,
        model: str | None = None,
        role: str = "coordinator",
        tier: str = "medium",
        live: bool = False,
        force_probe: bool = False,
        ttl_seconds: int = DEFAULT_PROBE_TTL_SECONDS,
        probe_runner: ProbeRunner | None = None,
    ) -> dict[str, Any]:
        """Check whether a requested provider/model has remaining quota and suggest a healthy fallback."""
        norm_role = str(role or "coordinator").strip().lower()
        norm_tier = str(tier or "medium").strip().lower()
        if norm_role not in routing.ROLES or norm_tier not in routing.TIERS:
            raise ConsoleError(f"preflight requires a valid role and tier (got role={role!r}, tier={tier!r})")
        probe_results: dict[str, Any] | None = None
        if live:
            probe_results = self.probe_providers(
                force=force_probe,
                ttl_seconds=ttl_seconds,
                runner=probe_runner,
            )["providers"]
        health = self._effective_health(probe_results=probe_results)
        reg_raw = read_json_safe(self.registry_path)
        registry = reg_raw if isinstance(reg_raw, dict) else {"schema_version": 1, "targets": []}
        catalog = read_json_safe(self.t3_catalog_path) if self.t3_catalog_path else None
        if isinstance(catalog, dict):
            caps = t3.capabilities_from_catalog(registry, catalog, health=health)
        else:
            caps = {"schema_version": 1, "targets": t3.validate_registry(registry)}

        fallback: dict[str, Any] | None = None
        fallback_status = "HEALTHY"
        resume_after = caps.get("resume_after") if isinstance(caps, dict) else None
        exhausted = list(caps.get("exhausted_providers") or []) if isinstance(caps, dict) else []
        try:
            chosen = routing.route(caps, norm_role, norm_tier, health=health)
            fallback = {
                "provider": chosen.get("provider"),
                "canonical_provider": routing.canonical_provider(chosen),
                "model": chosen.get("model"),
                "priority": chosen.get("priority", 1),
            }
        except routing.QuotaParkedError as exc:
            fallback_status = "PARKED_AWAITING_QUOTA"
            resume_after = exc.resume_after or resume_after
            exhausted = sorted(set(exhausted) | set(exc.exhausted_providers))
        except routing.HarnessError:
            if isinstance(caps, dict) and caps.get("handover_required"):
                fallback_status = "PARKED_AWAITING_QUOTA"

        requested_canon = None
        if provider or model:
            requested_canon = _resolve_canonical_provider(provider or model or "", registry)
            info = (health.get("providers") or {}).get(requested_canon) or {}
            req_status = str(info.get("status", "HEALTHY")).upper()
            if req_status == "EXHAUSTED":
                res = {
                    "schema_version": 1,
                    "allowed": False,
                    "status": "EXHAUSTED",
                    "parked": fallback is None,
                    "requested": {"provider": provider, "model": model, "canonical_provider": requested_canon},
                    "utilization_pct": info.get("utilization_pct"),
                    "reset_at": info.get("reset_at") or resume_after,
                    "reason": f"Provider '{requested_canon}' quota is EXHAUSTED",
                    "fallback": fallback,
                    "exhausted_providers": sorted(set(exhausted) | {requested_canon}),
                }
                if probe_results is not None:
                    res["probe_results"] = probe_results
                return res
            res = {
                "schema_version": 1,
                "allowed": True,
                "status": req_status,
                "parked": False,
                "requested": {"provider": provider, "model": model, "canonical_provider": requested_canon},
                "utilization_pct": info.get("utilization_pct"),
                "reset_at": info.get("reset_at"),
                "fallback": fallback,
                "exhausted_providers": exhausted,
            }
            if probe_results is not None:
                res["probe_results"] = probe_results
            return res

        res = {
            "schema_version": 1,
            "allowed": fallback is not None,
            "status": fallback_status if fallback is None else "HEALTHY",
            "parked": fallback is None,
            "requested": None,
            "reset_at": resume_after,
            "fallback": fallback,
            "exhausted_providers": exhausted,
        }
        if probe_results is not None:
            res["probe_results"] = probe_results
        return res

    # ---------------------------------------------------------- interventions

    def dispatch_task(
        self,
        *,
        task: str,
        complexity: str | None = None,
        files: int | None = None,
        financial: bool = False,
        schema: bool = False,
        auth: bool = False,
        scope: str = "fullstack",
        policy_path: Path | str | None = None,
        revision: str = "HEAD",
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        task_text = str(task or "").strip()
        if not task_text:
            raise ConsoleError("dispatch_task requires a non-empty task description")
        registry = read_json_safe(self.registry_path)
        catalog = read_json_safe(self.t3_catalog_path) if self.t3_catalog_path else None
        health = self._effective_health()
        capabilities = None
        if isinstance(registry, dict):
            if isinstance(catalog, dict):
                capabilities = t3.capabilities_from_catalog(registry, catalog, health=health)
            else:
                capabilities = {"schema_version": 1, "targets": t3.validate_registry(registry)}
        if isinstance(capabilities, dict) and capabilities.get("handover_required") and not capabilities.get("targets"):
            exhausted = capabilities.get("exhausted_providers") or []
            raise routing.QuotaParkedError(
                f"PARKED_AWAITING_QUOTA: All qualified targets are exhausted ({exhausted})",
                resume_after=capabilities.get("resume_after"),
                exhausted_providers=exhausted,
            )
        plan = routing.plan(
            task_text,
            files_count=files,
            financial=financial,
            schema=schema,
            auth=auth,
            requested=complexity,
            scope=scope,
            capabilities=capabilities,
            health=health,
        )
        if plan.get("status") == "PARKED_AWAITING_QUOTA":
            exhausted = plan.get("exhausted_providers") or []
            raise routing.QuotaParkedError(
                f"PARKED_AWAITING_QUOTA: All qualified targets are exhausted ({exhausted})",
                resume_after=plan.get("resume_after"),
                exhausted_providers=exhausted,
            )
        run_id = None
        if policy_path is not None:
            from scripts.engineering_harness.contracts import validate_policy

            policy = validate_policy(json.loads(Path(policy_path).read_text(encoding="utf-8")))
            store = RunsStore(self.runs_db.parent)
            try:
                run_id = Engine(store).create(
                    self.repo_root,
                    task_text,
                    policy,
                    revision=revision,
                    files_count=files,
                    financial=financial,
                    schema=schema,
                    auth=auth,
                    requested=complexity,
                    scope=scope,
                    capabilities=capabilities,
                    health=health,
                )
            finally:
                store.close()
        cmd = self.store.enqueue(
            command="dispatch",
            target_type="run" if run_id else "task",
            target_id=run_id or f"plan-{plan['complexity']}",
            payload={
                "task": task_text,
                "complexity": plan["complexity"],
                "scope": scope,
                "run_id": run_id,
                "requires_approval": self.store.gate_requires_approval(plan["complexity"]),
            },
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "run_id": run_id, "plan": plan}

    def pause(
        self,
        *,
        all_scopes: bool = False,
        issue: int | None = None,
        run_id: str | None = None,
        provider: str | None = None,
        reason: str = "operator_pause",
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        target_type, target_id = self._resolve_scope(all_scopes=all_scopes, issue=issue, run_id=run_id, provider=provider)
        cmd = self.store.enqueue(
            command="pause",
            target_type=target_type,
            target_id=target_id,
            payload={"reason": reason},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "paused": self.store.state_snapshot()["pauses"]}

    def resume(
        self,
        *,
        all_scopes: bool = False,
        issue: int | None = None,
        run_id: str | None = None,
        provider: str | None = None,
        reason: str = "operator_resume",
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        target_type, target_id = self._resolve_scope(all_scopes=all_scopes, issue=issue, run_id=run_id, provider=provider)
        cmd = self.store.enqueue(
            command="resume",
            target_type=target_type,
            target_id=target_id,
            payload={"reason": reason},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "paused": self.store.state_snapshot()["pauses"]}

    def kill(
        self,
        *,
        issue: int | None = None,
        run_id: str | None = None,
        reason: str = "operator_kill",
        actor: str = "operator",
        transport: str = "cli",
        wait_seconds: float | None = None,
    ) -> dict[str, Any]:
        if issue is None and not run_id:
            raise ConsoleError("kill requires --issue or --run")

        target_type = "run" if run_id and issue is None else "issue"
        target_id = run_id if target_type == "run" else str(issue)
        cmd = self.store.enqueue(
            command="kill",
            target_type=target_type,
            target_id=target_id,
            payload={"phase": "attempted", "reason": reason, "issue": issue, "run_id": run_id},
            actor=actor,
            transport=transport,
        )

        actions: dict[str, Any] = {
            "run_cancel": None,
            "process_kills": [],
            "wip_captures": [],
            "t3_task_cancel_required": [],
        }
        timeout = self.kill_wait_seconds if wait_seconds is None else float(wait_seconds)

        try:
            if run_id:
                if not self.runs_db.is_file():
                    raise ConsoleError(f"Run database not found at {self.runs_db}")
                rstore = RunsStore(self.runs_db.parent)
                try:
                    active = rstore.active(run_id)
                    for att in active:
                        if att["envelope"].get("transport") == "t3":
                            actions["t3_task_cancel_required"].append(
                                {"run_id": run_id, "attempt_id": att["id"], "task_id": att["task_id"]}
                            )
                    status = Engine(rstore).cancel(run_id)
                    actions["run_cancel"] = {"run_id": run_id, "status": status}
                finally:
                    rstore.close()

            if issue is not None:
                board = self.active_board(issue=issue)
                deferred_worktrees: set[str] = set()
                for lease in board["leases"]:
                    if isinstance(lease.get("pid"), int):
                        sig_res = _verify_and_kill_lease(lease, wait_seconds=timeout)
                        actions["process_kills"].append(sig_res)
                        if sig_res.get("attempted") and not sig_res.get("exited") and lease.get("worktree"):
                            deferred_worktrees.add(str(Path(lease["worktree"]).resolve()))
                    if lease.get("transport") == "t3":
                        actions["t3_task_cancel_required"].append(
                            {"issue": issue, "harness": lease.get("harness"), "session": lease.get("session")}
                        )

                captured_worktrees: set[str] = set()
                for lease in board["leases"]:
                    wt = lease.get("worktree")
                    if not wt or not Path(wt).is_dir():
                        continue
                    wt_resolved = str(Path(wt).resolve())
                    if wt_resolved in captured_worktrees:
                        continue
                    captured_worktrees.add(wt_resolved)
                    if wt_resolved in deferred_worktrees:
                        actions["wip_captures"].append(
                            {"worktree": wt, "capture_deferred": True, "reason": "process_still_running"}
                        )
                        continue
                    try:
                        changed = handover_tool.changed_paths(Path(wt))
                        if changed:
                            captured = handover_tool.capture(
                                Path(wt),
                                handover_tool.CaptureOptions(
                                    issue=issue,
                                    reason="manual",
                                    pr=lease.get("pr"),
                                    provider=lease.get("transport") or "unknown",
                                    harness=lease.get("harness") or "unknown",
                                    model=lease.get("model") or "unknown",
                                    agent_name=lease.get("agent_name"),
                                    session_id=lease.get("session"),
                                    push=False,
                                    root=self.handovers_dir,
                                ),
                            )
                            actions["wip_captures"].append(
                                {
                                    "worktree": wt,
                                    "handover_id": captured["envelope"]["handover_id"],
                                    "wip_committed": captured["wip"].committed,
                                    "sha": captured["wip"].sha,
                                    "patch": captured["wip"].patch,
                                }
                            )
                    except Exception as exc:
                        actions["wip_captures"].append({"worktree": wt, "error": str(exc)})
        except Exception as exc:
            self.store.acknowledge(
                cmd["command_id"],
                status="failed",
                result={"error": str(exc), **actions},
                executor=f"console:{transport}",
            )
            raise

        self.store.acknowledge(
            cmd["command_id"],
            status="applied",
            result=actions,
            executor=f"console:{transport}",
        )
        return {"ok": True, "command": cmd, "actions": actions}

    def steer(
        self,
        *,
        note: str,
        issue: int | None = None,
        run_id: str | None = None,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        if issue is None and not run_id:
            raise ConsoleError("steer requires --issue or --run")
        clean_note = redact(str(note or "").strip())
        if not clean_note:
            raise ConsoleError("steer requires a non-empty --note")
        target_type = "issue" if issue is not None else "run"
        target_id = str(issue) if issue is not None else str(run_id)
        cmd = self.store.enqueue(
            command="steer",
            target_type=target_type,
            target_id=target_id,
            payload={"note": clean_note, "issue": issue, "run_id": run_id},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "note": clean_note}

    def handover(
        self,
        *,
        to: str,
        issue: int | None = None,
        run_id: str | None = None,
        reason: str = "manual",
        pin: bool = True,
        allow_exhausted: bool = False,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        if issue is None and not run_id:
            raise ConsoleError("handover requires --issue or --run")
        to_val = str(to or "").strip()
        if not to_val:
            raise ConsoleError("handover requires --to <provider|t3-instance>")
        self._assert_provider_not_exhausted(to_val, allow_exhausted=allow_exhausted)
        target_type = "issue" if issue is not None else "run"
        target_id = str(issue) if issue is not None else str(run_id)
        cmd = self.store.enqueue(
            command="handover",
            target_type=target_type,
            target_id=target_id,
            payload={"to": to_val, "reason": reason, "pin": pin, "issue": issue, "run_id": run_id},
            actor=actor,
            transport=transport,
        )
        if not pin:
            self.store.enqueue(
                command="unpin",
                target_type=target_type,
                target_id=target_id,
                payload={"reason": "handover_without_pin"},
                actor=actor,
                transport=transport,
            )
        return {"ok": True, "command": cmd, "pinned_to": to_val if pin else None}

    def pin(
        self,
        *,
        to: str,
        issue: int | None = None,
        run_id: str | None = None,
        allow_exhausted: bool = False,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        if issue is None and not run_id:
            raise ConsoleError("pin requires --issue or --run")
        to_val = str(to or "").strip()
        if not to_val:
            raise ConsoleError("pin requires --to <provider|t3-instance>")
        self._assert_provider_not_exhausted(to_val, allow_exhausted=allow_exhausted)
        target_type = "issue" if issue is not None else "run"
        target_id = str(issue) if issue is not None else str(run_id)
        cmd = self.store.enqueue(
            command="pin",
            target_type=target_type,
            target_id=target_id,
            payload={"to": to_val},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "pin": self.store.get_pin(issue=issue, run_id=run_id)}

    def unpin(
        self,
        *,
        issue: int | None = None,
        run_id: str | None = None,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        if issue is None and not run_id:
            raise ConsoleError("unpin requires --issue or --run")
        target_type = "issue" if issue is not None else "run"
        target_id = str(issue) if issue is not None else str(run_id)
        cmd = self.store.enqueue(
            command="unpin",
            target_type=target_type,
            target_id=target_id,
            payload={},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd}

    def takeover(
        self,
        *,
        issue: int | None = None,
        run_id: str | None = None,
        release_claim: bool = False,
        harness: str | None = None,
        session: str | None = None,
        pr: int | None = None,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        if issue is None and not run_id:
            raise ConsoleError("takeover requires --issue or --run")
        board = self.active_board(issue=issue, run_id=run_id)
        worktree = None
        branch = None
        detected_harness = harness
        detected_session = session
        detected_pr = pr

        if issue is not None:
            for item in board["items"]:
                if item["issue"] == issue:
                    worktree = item.get("worktree")
                    branch = item.get("branch")
                    detected_harness = detected_harness or item.get("harness")
                    detected_pr = detected_pr or item.get("pr")
                    break
            for lease in board["leases"]:
                if lease.get("issue") == issue:
                    detected_harness = detected_harness or lease.get("harness")
                    detected_session = detected_session or lease.get("session")
                    worktree = worktree or lease.get("worktree")
                    branch = branch or lease.get("branch")
                    detected_pr = detected_pr or lease.get("pr")
                    break

        claim_release = None
        if release_claim and issue is not None and not self.offline:
            if detected_harness and detected_session:
                argv = [
                    "python3",
                    str(Path(__file__).resolve().parents[1] / "issue_claim.py"),
                    "release",
                    str(issue),
                    "--harness",
                    detected_harness,
                    "--session",
                    detected_session,
                    "--json",
                ]
                if detected_pr:
                    argv += ["--pr", str(detected_pr)]
                done = subprocess.run(argv, cwd=str(self.repo_root), capture_output=True, text=True, check=False)
                claim_release = {"returncode": done.returncode, "output": (done.stdout or done.stderr).strip()}
            else:
                claim_release = {"skipped": True, "reason": "missing_harness_or_session"}

        target_type = "issue" if issue is not None else "run"
        target_id = str(issue) if issue is not None else str(run_id)
        cmd = self.store.enqueue(
            command="takeover",
            target_type=target_type,
            target_id=target_id,
            payload={
                "reason": "operator_takeover",
                "worktree": worktree,
                "branch": branch,
                "release_claim": release_claim,
            },
            actor=actor,
            transport=transport,
        )
        return {
            "ok": True,
            "command": cmd,
            "issue": issue,
            "run_id": run_id,
            "worktree": worktree,
            "branch": branch,
            "claim_release": claim_release,
        }

    def set_budget(
        self,
        *,
        provider: str,
        usd: str,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        norm = normalize_budget_provider(provider)
        amount = decimal_str(money(usd), places=2)
        cmd = self.store.enqueue(
            command="set_budget",
            target_type="provider",
            target_id=norm,
            payload={"provider": norm, "usd": amount},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "provider": norm, "budget_usd": amount}

    def mark_status(
        self,
        *,
        provider: str,
        status: str,
        model_family: str = "all",
        reset_at: str | None = None,
        utilization_pct: str | None = None,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        norm_provider = str(provider or "").strip().lower()
        norm_status = str(status or "").strip().upper()
        if norm_status not in ("HEALTHY", "THROTTLED", "EXHAUSTED"):
            raise ConsoleError("status must be HEALTHY, THROTTLED, or EXHAUSTED")
        if not norm_provider:
            raise ConsoleError("provider must not be empty")
        ledger = TokenLedger(db_path=self.ledger_db, quota_config=self._quota_config())
        try:
            snap_id = ledger.record_quota_snapshot(
                provider=norm_provider,
                model_family=model_family,
                status=norm_status,
                reset_at=reset_at,
                utilization_pct=utilization_pct,
                source="manual_status",
            )
        finally:
            ledger.close()
        cmd = self.store.enqueue(
            command="mark_status",
            target_type="provider",
            target_id=norm_provider,
            payload={
                "provider": norm_provider,
                "status": norm_status,
                "model_family": model_family,
                "reset_at": reset_at,
                "quota_snapshot_id": snap_id,
            },
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "provider": norm_provider, "status": norm_status, "snapshot_id": snap_id}

    def set_gate(
        self,
        *,
        tier: str,
        require_approval: bool = True,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        norm_tier = str(tier or "").strip().lower()
        if norm_tier not in routing.TIERS:
            raise ConsoleError(f"tier must be one of {', '.join(routing.TIERS)}")
        cmd = self.store.enqueue(
            command="set_gate",
            target_type="tier",
            target_id=norm_tier,
            payload={"tier": norm_tier, "require_approval": bool(require_approval)},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "tier": norm_tier, "require_approval": bool(require_approval)}

    def approve(
        self,
        *,
        issue: int | None = None,
        run_id: str | None = None,
        handover_id: str | None = None,
        actor: str = "operator",
        transport: str = "cli",
    ) -> dict[str, Any]:
        if issue is not None:
            target_type, target_id = "issue", str(issue)
        elif run_id:
            target_type, target_id = "run", run_id
        elif handover_id:
            target_type, target_id = "task", handover_id
        else:
            raise ConsoleError("approve requires --issue, --run, or --handover-id")
        cmd = self.store.enqueue(
            command="approve",
            target_type=target_type,
            target_id=target_id,
            payload={},
            actor=actor,
            transport=transport,
        )
        return {"ok": True, "command": cmd, "approved": {"target_type": target_type, "target_id": target_id}}

    @staticmethod
    def _resolve_scope(
        *,
        all_scopes: bool,
        issue: int | None,
        run_id: str | None,
        provider: str | None,
    ) -> tuple[str, str | None]:
        chosen = [
            ("all", None) if all_scopes else None,
            ("issue", str(issue)) if issue is not None else None,
            ("run", run_id) if run_id else None,
            ("provider", provider.strip().lower()) if provider else None,
        ]
        active = [c for c in chosen if c is not None]
        if len(active) != 1:
            raise ConsoleError("specify exactly one of --all, --issue, --run, or --provider")
        return active[0]
