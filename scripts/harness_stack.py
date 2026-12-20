#!/usr/bin/env python3
"""Single-command supervisor and lifecycle manager for the Engineering Harness stack.

Starts, inspects, tails logs of, and stops the local Phase 1-5 harness runtime:
  1. Initial telemetry ingest via ``scripts/token_tracker.py ingest --provider all``
  2. Unified Control Console Web UI & SSE server (``scripts/harness_console.py serve``)
  3. 0-Token Auto-Handover Coordinator daemon (``scripts/harness_coordinator.py serve``)
  4. Event-driven PR review dispatcher and dry-run PR merge coordinator

Usage:
    python3 scripts/harness_stack.py up
    python3 scripts/harness_stack.py up --open
    python3 scripts/harness_stack.py status --json
    python3 scripts/harness_stack.py logs --lines 50
    python3 scripts/harness_stack.py down

Exit codes:
    0  success
    1  runtime failure (ingest, startup, or health-check failure)
    2  usage or configuration error (e.g. non-loopback host, port conflict)
"""
from __future__ import annotations

import argparse
import fcntl
from dataclasses import dataclass
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time
from typing import Any, Callable
import urllib.error
import urllib.request
import webbrowser

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from scripts.engineering_harness.contracts import redact  # noqa: E402
from scripts.engineering_harness.leases import process_start_ticks  # noqa: E402
from scripts.engineering_harness.toolpath import ensure_user_tool_path  # noqa: E402
from scripts.harness_console.store import (  # noqa: E402
    default_local_root,
    find_main_checkout,
    utc_now_iso,
)
from scripts.harness_console.web import DEFAULT_UI_HOST, DEFAULT_UI_PORT, LOOPBACK_HOSTNAMES  # noqa: E402

SCHEMA_VERSION = 1
STATE_FILENAME = "harness_stack.json"
DEFAULT_INTERVAL_SECONDS = 60.0
DEFAULT_WAIT_SECONDS = 10.0
DEFAULT_STOP_TIMEOUT_SECONDS = 5.0
COORDINATOR_STARTUP_CHECK_SECONDS = 0.35
MAX_TAIL_BYTES = 256 * 1024
_DIRECT_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


class StackError(ValueError):
    """Usage or configuration error (exit 2)."""


class StackRuntimeError(RuntimeError):
    """Runtime startup/health error (exit 1)."""


@dataclass(frozen=True)
class CommandSpecs:
    """Injectable command builders used by tests to override subprocess targets."""

    ingest_cmd: Callable[[Path, Path, Path | None], list[str]] | None = None
    console_cmd: Callable[[Path, argparse.Namespace], list[str]] | None = None
    coordinator_cmd: Callable[[Path, argparse.Namespace], list[str]] | None = None
    review_cmd: Callable[[Path, argparse.Namespace, Path], list[str]] | None = None
    pr_merge_cmd: Callable[[Path, argparse.Namespace], list[str]] | None = None


def _ensure_private_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(path, 0o700)
    except OSError:
        pass


def _write_private_json(path: Path, payload: dict[str, Any]) -> None:
    _ensure_private_dir(path.parent)
    tmp = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(json.dumps(payload, indent=2, sort_keys=True) + "\n")
    except Exception:
        try:
            tmp.unlink()
        except OSError:
            pass
        raise
    os.replace(tmp, path)


def _read_state(path: Path) -> dict[str, Any] | None:
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else None
    except (OSError, ValueError):
        return None


def _open_log_fd(path: Path) -> int:
    _ensure_private_dir(path.parent)
    return os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)


def _tail_file(path: Path, lines: int) -> list[str]:
    if not path.is_file():
        return []
    try:
        with path.open("rb") as handle:
            handle.seek(0, os.SEEK_END)
            size = handle.tell()
            offset = max(0, size - MAX_TAIL_BYTES)
            handle.seek(offset, os.SEEK_SET)
            chunk = handle.read()
    except OSError:
        return []
    if offset > 0:
        newline_idx = chunk.find(b"\n")
        if newline_idx != -1:
            chunk = chunk[newline_idx + 1 :]
    raw = chunk.decode("utf-8", errors="replace").splitlines()
    return [redact(line) for line in raw[-lines:]]


def _pid_alive(pid: int | None) -> bool:
    if pid is None or pid <= 1:
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return False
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


def _service_alive(entry: dict[str, Any] | None) -> tuple[bool, str]:
    """Return (alive, reason) verifying /proc start ticks when recorded."""
    if not isinstance(entry, dict):
        return False, "not_recorded"
    pid = entry.get("pid")
    if not isinstance(pid, int) or pid <= 1:
        return False, "invalid_pid"
    if not _pid_alive(pid):
        return False, "not_running"
    recorded_ticks = entry.get("pid_start_ticks")
    if recorded_ticks is not None:
        live_ticks = process_start_ticks(pid)
        if live_ticks is None or live_ticks != recorded_ticks:
            return False, "pid_reused"
    return True, "running"


def _git_common_dir(repo_root: Path) -> Path | None:
    try:
        done = subprocess.run(
            ["git", "-C", str(repo_root), "rev-parse", "--path-format=absolute", "--git-common-dir"],
            capture_output=True,
            text=True,
            check=False,
            timeout=5,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    if done.returncode != 0 or not done.stdout.strip():
        return None
    return Path(done.stdout.strip()).resolve()


def _harness_process_script(argv: list[str], cwd: Path) -> tuple[str, Path] | None:
    for index, argument in enumerate(argv):
        name = Path(argument).name
        if name == "harness_console.py" and "serve" in argv[index + 1 :]:
            kind = "console"
        elif name == "harness_stack.py" and "watch" in argv[index + 1 :]:
            kind = "watchdog"
        else:
            continue
        script = Path(argument)
        if not script.is_absolute():
            script = cwd / script
        script = script.resolve()
        if script.parent.name != "scripts":
            continue
        return kind, script.parent.parent
    return None


def _find_harness_processes(proc_root: Path = Path("/proc")) -> list[dict[str, Any]]:
    """Find harness console/watchdog processes from their procfs command and cwd."""
    found: list[dict[str, Any]] = []
    try:
        entries = list(proc_root.iterdir())
    except OSError:
        return found
    for entry in entries:
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        ticks_before = process_start_ticks(pid)
        if ticks_before is None:
            continue
        try:
            argv = [part.decode(errors="replace") for part in (entry / "cmdline").read_bytes().split(b"\0") if part]
            cwd = Path(os.readlink(entry / "cwd"))
        except OSError:
            continue
        match = _harness_process_script(argv, cwd)
        if match is None or process_start_ticks(pid) != ticks_before:
            continue
        kind, process_repo = match
        found.append({"pid": pid, "pid_start_ticks": ticks_before, "kind": kind, "repo_root": process_repo})
    return found


def _cleanup_stale_harness_processes(
    repo_root: Path,
    *,
    tracked_pids: set[int],
    timeout: float,
    stop_watchdogs: bool,
) -> list[dict[str, Any]]:
    """Stop untracked consoles and obsolete checkout watchdogs for this repo."""
    target_common_dir = _git_common_dir(repo_root)
    if target_common_dir is None:
        return []
    results: list[dict[str, Any]] = []
    for process in _find_harness_processes():
        pid = int(process["pid"])
        if pid in tracked_pids or _git_common_dir(Path(process["repo_root"])) != target_common_dir:
            continue
        kind = process["kind"]
        process_repo = Path(process["repo_root"]).resolve()
        if kind == "watchdog" and not stop_watchdogs and process_repo == repo_root.resolve():
            continue
        stopped = _terminate_entry(process, timeout=timeout)
        results.append({"pid": pid, "kind": kind, **stopped})
    return results


def _terminate_entry(entry: dict[str, Any] | None, *, timeout: float) -> dict[str, Any]:
    if not isinstance(entry, dict):
        return {"stopped": True, "was_running": False, "reason": "not_recorded"}
    pid = entry.get("pid")
    alive, reason = _service_alive(entry)
    if not alive:
        return {"stopped": True, "was_running": False, "pid": pid, "reason": reason}
    assert isinstance(pid, int)
    try:
        os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
        return {"stopped": True, "was_running": False, "pid": pid, "reason": "already_exited"}
    except OSError as exc:
        return {"stopped": False, "was_running": True, "pid": pid, "reason": f"sigterm_failed:{exc}"}

    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        alive_now, reason_now = _service_alive(entry)
        if not alive_now:
            sig = "SIGTERM" if reason_now == "not_running" else reason_now
            return {"stopped": True, "was_running": True, "pid": pid, "signal": sig}
        time.sleep(0.05)

    alive_now, reason_now = _service_alive(entry)
    if not alive_now:
        sig = "SIGTERM" if reason_now == "not_running" else reason_now
        return {"stopped": True, "was_running": True, "pid": pid, "signal": sig}

    try:
        os.kill(pid, signal.SIGKILL)
    except ProcessLookupError:
        return {"stopped": True, "was_running": True, "pid": pid, "signal": "SIGTERM"}
    except OSError as exc:
        return {"stopped": False, "was_running": True, "pid": pid, "reason": f"sigkill_failed:{exc}"}

    kill_deadline = time.monotonic() + 1.0
    while time.monotonic() < kill_deadline:
        if not _service_alive(entry)[0]:
            break
        time.sleep(0.05)
    still_alive = _service_alive(entry)[0]
    return {"stopped": not still_alive, "was_running": True, "pid": pid, "signal": "SIGKILL"}


def _terminate_proc(proc: subprocess.Popen[Any] | None, timeout: float = 3.0) -> None:
    if proc is None or proc.poll() is not None:
        return
    try:
        proc.terminate()
        proc.wait(timeout=timeout)
    except Exception:
        try:
            proc.kill()
            proc.wait(timeout=1.0)
        except Exception:
            pass


def _base_url(host: str, port: int) -> str:
    formatted_host = f"[{host}]" if ":" in host else host
    return f"http://{formatted_host}:{port}"


def _probe_healthz(url: str, *, timeout: float = 1.0) -> tuple[bool, str]:
    health_url = url.rstrip("/") + "/healthz"
    req = urllib.request.Request(health_url, method="GET")
    try:
        with _DIRECT_OPENER.open(req, timeout=timeout) as resp:
            body = resp.read().decode("utf-8", errors="replace")
            if 200 <= resp.status < 300:
                return True, body.strip()
            return False, f"HTTP {resp.status}"
    except urllib.error.URLError as exc:
        return False, str(exc.reason)
    except Exception as exc:
        return False, str(exc)


def _wait_for_console_health(
    proc: subprocess.Popen[Any],
    url: str,
    log_path: Path,
    *,
    wait_seconds: float,
) -> None:
    deadline = time.monotonic() + wait_seconds
    last_reason = "not_started"
    while time.monotonic() < deadline:
        rc = proc.poll()
        if rc is not None:
            tail = "\n".join(_tail_file(log_path, 20))
            raise StackRuntimeError(
                f"harness_console exited early with status {rc}" + (f":\n{tail}" if tail else "")
            )
        ok, detail = _probe_healthz(url, timeout=0.5)
        if ok:
            return
        last_reason = detail
        time.sleep(0.1)
    tail = "\n".join(_tail_file(log_path, 20))
    raise StackRuntimeError(
        f"Timed out waiting for {url}/healthz ({last_reason})" + (f":\n{tail}" if tail else "")
    )


def _resolve_repo_root(args: argparse.Namespace) -> Path:
    explicit = getattr(args, "repo", None)
    if explicit:
        return Path(explicit).resolve()
    return find_main_checkout()


def _runtime_checkout(source: Path, state_root: Path) -> Path:
    """Fetch master and use a clean, immutable worktree for this revision."""
    root = state_root / "runtime-checkouts"
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    def git(*args: str) -> str:
        try:
            result = subprocess.run(["git", "-C", str(source), *args], capture_output=True, text=True,
                                    check=False, timeout=60, env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
        except (OSError, subprocess.TimeoutExpired) as exc:
            raise StackRuntimeError("Cannot prepare master runtime checkout: git failed or timed out") from exc
        if result.returncode:
            raise StackRuntimeError(f"Cannot prepare master runtime checkout: {redact(result.stderr.strip())}")
        return result.stdout.strip()
    with (root / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        git("fetch", "--no-tags", "--no-write-fetch-head", "origin", "+refs/heads/master:refs/remotes/origin/master")
        revision = git("rev-parse", "refs/remotes/origin/master^{commit}")
        checkout = root / revision
        if not checkout.exists():
            git("worktree", "add", "--detach", str(checkout), revision)
        actual = subprocess.run(["git", "-C", str(checkout), "rev-parse", "HEAD"], capture_output=True, text=True, check=False)
        status = subprocess.run(["git", "-C", str(checkout), "status", "--porcelain", "--untracked-files=all"], capture_output=True, text=True, check=False)
        if actual.returncode or actual.stdout.strip() != revision or status.returncode or status.stdout.strip():
            raise StackRuntimeError(f"Runtime checkout is not clean at {revision}: {checkout}")
        current = root / "current"
        temporary = root / f".current-{os.getpid()}"
        temporary.unlink(missing_ok=True)
        temporary.symlink_to(revision, target_is_directory=True)
        os.replace(temporary, current)
        return checkout


def _resolve_state_root(args: argparse.Namespace) -> Path:
    explicit = getattr(args, "state_root", None)
    if explicit:
        return Path(explicit).resolve()
    return default_local_root()


def _default_ingest_cmd(repo_root: Path, state_root: Path, ledger: Path | None) -> list[str]:
    ledger_path = ledger or (state_root / "token_ledger.sqlite3")
    return [
        sys.executable,
        str(repo_root / "scripts" / "token_tracker.py"),
        "--db",
        str(ledger_path),
        "ingest",
        "--provider",
        "all",
        "--json",
    ]


def _default_console_cmd(repo_root: Path, args: argparse.Namespace, state_root: Path) -> list[str]:
    cmd = [
        sys.executable,
        str(repo_root / "scripts" / "harness_console.py"),
        "serve",
        "--host",
        args.host,
        "--port",
        str(args.port),
        "--state-root",
        str(state_root),
        "--repo",
        str(repo_root),
    ]
    if args.ledger:
        cmd.extend(["--ledger", str(Path(args.ledger).resolve())])
    if args.t3_db:
        cmd.extend(["--runs-db", str(Path(args.t3_db).resolve())])
    if args.t3_catalog:
        cmd.extend(["--t3-catalog", str(Path(args.t3_catalog).resolve())])
    if args.offline:
        cmd.append("--offline")
    return cmd


def _default_coordinator_cmd(repo_root: Path, args: argparse.Namespace, state_root: Path) -> list[str]:
    cmd = [
        sys.executable,
        str(repo_root / "scripts" / "harness_coordinator.py"),
        "serve",
        "--interval",
        str(args.interval),
        "--state-root",
        str(state_root),
        "--repo",
        str(repo_root),
    ]
    if args.ledger:
        cmd.extend(["--ledger", str(Path(args.ledger).resolve())])
    if args.t3_db:
        cmd.extend(["--t3-db", str(Path(args.t3_db).resolve())])
    if args.t3_catalog:
        cmd.extend(["--t3-catalog", str(Path(args.t3_catalog).resolve())])
    if args.no_recover:
        cmd.append("--no-recover")
    if args.offline:
        cmd.append("--offline")
    return cmd


def _default_pr_merge_cmd(repo_root: Path, args: argparse.Namespace) -> list[str]:
    return [sys.executable, str(repo_root / "scripts" / "pr_merge_coordinator.py"),
            "serve", "--interval", str(args.interval)]


def _review_manager(repo_root: Path, state_root: Path) -> Any:
    from scripts.harness_console.review_service import ReviewServiceManager

    return ReviewServiceManager(state_root, repo_root)


def _default_review_cmd(repo_root: Path, args: argparse.Namespace, state_root: Path) -> list[str]:
    return [
        sys.executable, str(repo_root / "scripts" / "harness_coordinator.py"),
        "review-serve", "--state-root", str(state_root), "--source", "local",
        "--activate", "--idle-timeout", "0", "--recheck", "1", "--json",
    ]


def _stop_review_manager(manager: Any, *, timeout: float) -> dict[str, Any]:
    from scripts import review_dispatcher

    review_dispatcher.deactivate_review_flow(manager.local_root, reason="stack_stop")
    # Allow one short poll for the dispatcher to finish its current pass. If
    # it does not drain, ReviewServiceManager signals its isolated process group.
    deadline = time.monotonic() + max(0.0, timeout)
    while time.monotonic() < deadline:
        current = manager.status()
        if current.get("status") in {"stopped", "failed"}:
            return manager.stop(timeout=timeout)
        time.sleep(0.05)
    return manager.stop(timeout=timeout)


def _pr_merge_manager(repo_root: Path, state_root: Path) -> Any:
    from scripts.harness_console.pr_merge_service import PrMergeServiceManager

    return PrMergeServiceManager(state_root, repo_root)


def _spawn_detached(cmd: list[str], *, cwd: Path, log_path: Path) -> subprocess.Popen[Any]:
    fd = _open_log_fd(log_path)
    try:
        return subprocess.Popen(
            cmd,
            cwd=str(cwd),
            stdin=subprocess.DEVNULL,
            stdout=fd,
            stderr=subprocess.STDOUT,
            start_new_session=True,
            close_fds=True,
        )
    finally:
        os.close(fd)


def _validate_up_args(args: argparse.Namespace) -> None:
    if args.host not in LOOPBACK_HOSTNAMES:
        raise StackError(f"Refusing non-loopback host {args.host!r}; allowed: {', '.join(LOOPBACK_HOSTNAMES)}")
    if not (1 <= args.port <= 65535):
        raise StackError(f"Invalid --port {args.port}; must be between 1 and 65535")
    if args.interval <= 0:
        raise StackError(f"Invalid --interval {args.interval}; must be > 0")
    if args.wait_seconds <= 0:
        raise StackError(f"Invalid --wait-seconds {args.wait_seconds}; must be > 0")


def run_up(args: argparse.Namespace, *, specs: CommandSpecs | None = None) -> dict[str, Any]:
    _validate_up_args(args)
    custom_specs = specs is not None
    specs = specs or CommandSpecs()
    repo_root = _resolve_repo_root(args)
    state_root = _resolve_state_root(args)
    if not custom_specs:
        repo_root = _runtime_checkout(repo_root, state_root)
    state_path = state_root / STATE_FILENAME
    logs_dir = state_root / "logs"
    console_log = logs_dir / "harness-console.log"
    coordinator_log = logs_dir / "harness-coordinator.log"
    url = _base_url(args.host, args.port)

    existing = _read_state(state_path) or {}
    existing_services = existing.get("services") if isinstance(existing.get("services"), dict) else {}
    tracked_pids = {
        int(entry["pid"])
        for entry in existing_services.values()
        if isinstance(entry, dict) and isinstance(entry.get("pid"), int) and entry["pid"] > 1
    }
    stale_processes = _cleanup_stale_harness_processes(
        repo_root,
        tracked_pids=tracked_pids,
        timeout=DEFAULT_STOP_TIMEOUT_SECONDS,
        stop_watchdogs=False,
    )
    existing_console = existing_services.get("console")
    existing_coord = existing_services.get("coordinator")
    merge_manager = _pr_merge_manager(repo_root, state_root)
    review_manager = _review_manager(repo_root, state_root)
    merge_service = merge_manager.status()
    merge_alive = merge_service.get("status") == "active" and _service_alive(merge_service)[0]
    if args.service in ("all", "review_dispatcher"):
        from scripts import review_dispatcher

        review_dispatcher.activate_review_flow(state_root, reason="stack_start")
    review_service = review_manager.status()
    review_alive = review_service.get("status") in {"starting", "active"} and _service_alive(review_service)[0]
    console_alive, _ = _service_alive(existing_console)
    coord_alive, _ = _service_alive(existing_coord)

    if console_alive:
        if existing.get("host") != args.host or existing.get("port") != args.port:
            raise StackError(
                f"harness-console is already running at {existing.get('url')}; run `down --service console` before changing host/port"
            )
        healthy, health_detail = _probe_healthz(url, timeout=1.0)
        if not healthy:
            raise StackRuntimeError(
                f"harness-console (pid={existing_console.get('pid')}) is running at {url} "
                f"but /healthz failed ({health_detail}); restart the console service"
            )
        if coord_alive and merge_alive and review_alive and args.service == "all":
            if args.open:
                webbrowser.open(url)
            return {
                "ok": True,
                "already_running": True,
                "url": url,
                "state_path": str(state_path),
                "mcp_command": f"python3 {repo_root / 'scripts' / 'harness_mcp.py'}",
                "stale_process_cleanup": stale_processes,
                "services": {
                    "console": {**existing_console, "alive": True, "healthy": True},
                    "coordinator": {**existing_coord, "alive": True},
                    "review_dispatcher": {**review_service, "alive": True},
                    "pr_merge_coordinator": {**merge_service, "alive": True},
                },
            }

    ingest_result: dict[str, Any] | None = None
    if not args.no_ingest:
        ledger_path = Path(args.ledger).resolve() if args.ledger else None
        ingest_cmd = (
            specs.ingest_cmd(repo_root, state_root, ledger_path)
            if specs.ingest_cmd
            else _default_ingest_cmd(repo_root, state_root, ledger_path)
        )
        done = subprocess.run(ingest_cmd, cwd=str(repo_root), capture_output=True, text=True, check=False)
        if done.returncode != 0:
            detail = redact((done.stderr or done.stdout).strip()[:400])
            raise StackRuntimeError(f"token_tracker ingest failed (exit {done.returncode}): {detail}")
        try:
            ingest_result = json.loads(done.stdout) if done.stdout.strip() else {"status": "ok"}
        except ValueError:
            ingest_result = {"status": "ok", "raw": redact(done.stdout.strip()[:200])}

    started_procs: list[subprocess.Popen[Any]] = []
    started_merge = False
    started_review = False
    try:
        if console_alive:
            console_entry = dict(existing_console)
        elif args.service in ("all", "console"):
            console_cmd = (
                specs.console_cmd(repo_root, args)
                if specs.console_cmd
                else _default_console_cmd(repo_root, args, state_root)
            )
            console_proc = _spawn_detached(console_cmd, cwd=repo_root, log_path=console_log)
            started_procs.append(console_proc)
            _wait_for_console_health(console_proc, url, console_log, wait_seconds=args.wait_seconds)
            console_entry = {
                "pid": console_proc.pid,
                "pid_start_ticks": process_start_ticks(console_proc.pid),
                "log": str(console_log),
                "command": console_cmd,
            }
        else:
            console_entry = dict(existing_console) if existing_console else None

        if coord_alive:
            coord_entry = dict(existing_coord)
        elif args.service in ("all", "coordinator"):
            coord_cmd = (
                specs.coordinator_cmd(repo_root, args)
                if specs.coordinator_cmd
                else _default_coordinator_cmd(repo_root, args, state_root)
            )
            coord_proc = _spawn_detached(coord_cmd, cwd=repo_root, log_path=coordinator_log)
            started_procs.append(coord_proc)
            time.sleep(COORDINATOR_STARTUP_CHECK_SECONDS)
            rc = coord_proc.poll()
            if rc is not None:
                tail = "\n".join(_tail_file(coordinator_log, 20))
                raise StackRuntimeError(
                    f"harness_coordinator exited early with status {rc}" + (f":\n{tail}" if tail else "")
                )
            coord_entry = {
                "pid": coord_proc.pid,
                "pid_start_ticks": process_start_ticks(coord_proc.pid),
                "log": str(coordinator_log),
                "command": coord_cmd,
            }
        else:
            coord_entry = dict(existing_coord) if existing_coord else None

        if review_alive:
            review_entry = {**review_service, "already_running": True}
        elif args.service in ("all", "review_dispatcher"):
            review_cmd = specs.review_cmd(repo_root, args, state_root) if specs.review_cmd else _default_review_cmd(repo_root, args, state_root)
            review_entry = review_manager.activate(command_override=review_cmd)
            started_review = not review_entry.get("already_running", False)
            time.sleep(0.2)
            review_entry = review_manager.status()
            if review_entry.get("status") not in {"starting", "active"} or not _service_alive(review_entry)[0]:
                raise StackRuntimeError("Review dispatcher exited during startup")
        else:
            review_entry = review_service

        if merge_alive:
            merge_entry = merge_service
        elif args.service in ("all", "pr_merge_coordinator"):
            merge_cmd = (
                specs.pr_merge_cmd(repo_root, args)
                if specs.pr_merge_cmd
                else _default_pr_merge_cmd(repo_root, args)
            )
            merge_entry = merge_manager.start(command_override=merge_cmd)
            started_merge = not merge_entry.get("already_running", False)
            time.sleep(0.2)
            if not _service_alive(merge_entry)[0]:
                raise StackRuntimeError("PR merge coordinator exited during startup")
        else:
            merge_entry = merge_manager.status()

        state_payload: dict[str, Any] = {
            "schema_version": SCHEMA_VERSION,
            "started_at": existing.get("started_at") if console_alive and existing.get("started_at") else utc_now_iso(),
            "host": args.host,
            "port": args.port,
            "url": url,
            "repo_root": str(repo_root),
            "state_root": str(state_root),
            "services": {
                **({"console": console_entry} if console_entry else {}),
                **({"coordinator": coord_entry} if coord_entry else {}),
                **({"review_dispatcher": review_entry} if review_entry else {}),
                **({"pr_merge_coordinator": merge_entry} if merge_entry else {}),
            },
            "last_ingest": ingest_result or existing.get("last_ingest"),
        }
        try:
            _write_private_json(state_path, state_payload)
        except OSError as exc:
            raise StackRuntimeError(f"Failed to write stack state {state_path}: {exc}") from exc
    except Exception:
        if started_review:
            _stop_review_manager(review_manager, timeout=DEFAULT_STOP_TIMEOUT_SECONDS)
        if started_merge:
            merge_manager.stop()
        for proc in reversed(started_procs):
            _terminate_proc(proc)
        raise

    if args.open:
        webbrowser.open(url)

    service_summary: dict[str, Any] = {}
    if console_entry:
        console_running, console_reason = _service_alive(console_entry)
        console_healthy, health_reason = _probe_healthz(url, timeout=1.0) if console_running else (False, console_reason)
        service_summary["console"] = {
            **console_entry,
            "alive": console_running,
            "healthy": console_healthy,
            "reason": "ok" if console_healthy else health_reason,
        }
    if coord_entry:
        coordinator_running, coordinator_reason = _service_alive(coord_entry)
        service_summary["coordinator"] = {
            **coord_entry,
            "alive": coordinator_running,
            "reason": coordinator_reason,
        }
    if review_entry:
        review_running = review_entry.get("status") in {"starting", "active"} and _service_alive(review_entry)[0]
        service_summary["review_dispatcher"] = {**review_entry, "alive": review_running}
    if merge_entry:
        merge_running = _service_alive(merge_entry)[0]
        service_summary["pr_merge_coordinator"] = {
            **merge_entry,
            "alive": merge_running,
            "status": "active" if merge_running else "stopped",
            "reason": "running" if merge_running else "process exited",
        }

    return {
        "ok": True,
        "already_running": False,
        "url": url,
        "state_path": str(state_path),
        "mcp_command": f"python3 {repo_root / 'scripts' / 'harness_mcp.py'}",
        "last_ingest": ingest_result,
        "stale_process_cleanup": stale_processes,
        "services": service_summary,
    }


def run_down(args: argparse.Namespace) -> dict[str, Any]:
    if args.timeout <= 0:
        raise StackError(f"Invalid --timeout {args.timeout}; must be > 0")
    state_root = _resolve_state_root(args)
    state_path = state_root / STATE_FILENAME
    state = _read_state(state_path)
    if state is None:
        results: dict[str, Any] = {}
        stale_processes: list[dict[str, Any]] = []
        if args.service in ("all", "review_dispatcher"):
            result = _stop_review_manager(
                _review_manager(_resolve_repo_root(args), state_root), timeout=args.timeout
            )
            results["review_dispatcher"] = {**result, "stopped": result.get("status") == "stopped"}
        if args.service in ("all", "pr_merge_coordinator"):
            result = _pr_merge_manager(_resolve_repo_root(args), state_root).stop()
            results["pr_merge_coordinator"] = {**result, "stopped": result.get("status") == "stopped"}
        if args.service in ("all", "console"):
            stale_processes = _cleanup_stale_harness_processes(
                _resolve_repo_root(args),
                tracked_pids=set(),
                timeout=args.timeout,
                stop_watchdogs=args.service == "all",
            )
        return {
            "ok": all(result.get("stopped", True) for result in results.values()),
            "running": False,
            "state_path": str(state_path),
            "services": results,
            "stale_process_cleanup": stale_processes,
        }

    services = state.get("services") if isinstance(state.get("services"), dict) else {}
    selected = ("coordinator", "review_dispatcher", "pr_merge_coordinator", "console") if args.service == "all" else (args.service,)
    results: dict[str, Any] = {}
    updated_services = dict(services)
    all_stopped = True
    for name in selected:
        if name == "pr_merge_coordinator":
            result = _pr_merge_manager(_resolve_repo_root(args), state_root).stop()
            result = {**result, "stopped": result.get("status") == "stopped"}
        elif name == "review_dispatcher":
            result = _stop_review_manager(
                _review_manager(_resolve_repo_root(args), state_root), timeout=args.timeout
            )
            result = {**result, "stopped": result.get("status") == "stopped"}
        else:
            result = _terminate_entry(services.get(name), timeout=args.timeout)
        results[name] = result
        entry = updated_services.get(name)
        if result.get("stopped"):
            if isinstance(entry, dict):
                updated_services[name] = {**entry, "stopped": True}
        else:
            all_stopped = False

    if args.service == "all" and all_stopped:
        try:
            state_path.unlink()
        except FileNotFoundError:
            pass
    else:
        state["services"] = updated_services
        _write_private_json(state_path, state)

    stale_processes: list[dict[str, Any]] = []
    if args.service in ("all", "console"):
        still_managed = {
            int(entry["pid"])
            for name, entry in updated_services.items()
            if name not in results or not results[name].get("stopped")
            if isinstance(entry, dict) and isinstance(entry.get("pid"), int) and entry["pid"] > 1
        }
        stale_processes = _cleanup_stale_harness_processes(
            _resolve_repo_root(args),
            tracked_pids=still_managed,
            timeout=args.timeout,
            stop_watchdogs=args.service == "all",
        )

    any_running = any(_service_alive(entry)[0] for entry in updated_services.values())
    return {
        "ok": all_stopped,
        "running": any_running,
        "state_path": str(state_path),
        "services": results,
        "stale_process_cleanup": stale_processes,
    }


def run_restart(args: argparse.Namespace, *, specs: CommandSpecs | None = None) -> dict[str, Any]:
    state_root = _resolve_state_root(args)
    existing = _read_state(state_root / STATE_FILENAME) or {}
    if args.service in ("all", "console") and existing.get("host"):
        args.host = existing["host"]
        args.port = existing.get("port", args.port)
    down_args = argparse.Namespace(
        timeout=args.timeout,
        service=args.service,
        state_root=args.state_root,
        repo=args.repo,
    )
    stopped = run_down(down_args)
    if not stopped["ok"]:
        return {"ok": False, "stopped": stopped, "started": None}
    args.no_ingest = True
    args.open = False
    started = run_up(args, specs=specs)
    return {"ok": True, "stopped": stopped, "started": started}


def run_status(args: argparse.Namespace) -> dict[str, Any]:
    state_root = _resolve_state_root(args)
    repo_root = _resolve_repo_root(args)
    state_path = state_root / STATE_FILENAME
    state = _read_state(state_path)
    if state is None:
        merge = _pr_merge_manager(repo_root, state_root).status()
        review = _review_manager(repo_root, state_root).status()
        merge_alive = merge.get("status") == "active" and _service_alive(merge)[0]
        review_alive = review.get("status") in {"starting", "active"} and _service_alive(review)[0]
        return {
            "ok": True,
            "status": "degraded" if merge_alive or review_alive else "stopped",
            "state_path": str(state_path),
            "mcp_command": f"python3 {repo_root / 'scripts' / 'harness_mcp.py'}",
            "services": {
                "console": {"alive": False, "healthy": False, "reason": "not_started"},
                "coordinator": {"alive": False, "reason": "not_started"},
                "review_dispatcher": {**review, "alive": review_alive},
                "pr_merge_coordinator": {**merge, "alive": merge_alive},
            },
        }

    services = state.get("services") if isinstance(state.get("services"), dict) else {}
    console_entry = services.get("console") or {}
    coord_entry = services.get("coordinator") or {}
    console_alive, console_reason = _service_alive(console_entry)
    coord_alive, coord_reason = _service_alive(coord_entry)
    merge = _pr_merge_manager(repo_root, state_root).status()
    review = _review_manager(repo_root, state_root).status()
    merge_alive = merge.get("status") == "active" and _service_alive(merge)[0]
    review_alive = review.get("status") in {"starting", "active"} and _service_alive(review)[0]
    url = str(state.get("url") or _base_url(DEFAULT_UI_HOST, DEFAULT_UI_PORT))
    console_healthy, health_detail = (_probe_healthz(url, timeout=1.0) if console_alive else (False, console_reason))

    if console_alive and console_healthy and coord_alive and review_alive and merge_alive:
        overall = "running"
    elif not console_alive and not coord_alive and not review_alive and not merge_alive:
        overall = "stopped"
    else:
        overall = "degraded"

    return {
        "ok": True,
        "status": overall,
        "started_at": state.get("started_at"),
        "url": url,
        "state_path": str(state_path),
        "mcp_command": f"python3 {repo_root / 'scripts' / 'harness_mcp.py'}",
        "services": {
            "console": {
                "pid": console_entry.get("pid"),
                "alive": console_alive,
                "healthy": console_healthy,
                "reason": "ok" if console_healthy else health_detail,
                "log": console_entry.get("log"),
            },
            "coordinator": {
                "pid": coord_entry.get("pid"),
                "alive": coord_alive,
                "reason": coord_reason,
                "log": coord_entry.get("log"),
            },
            "review_dispatcher": {**review, "alive": review_alive},
            "pr_merge_coordinator": {**merge, "alive": merge_alive,
                                     "status": "active" if merge_alive else "stopped"},
        },
    }


def run_logs(args: argparse.Namespace) -> dict[str, Any]:
    if args.lines <= 0:
        raise StackError(f"Invalid --lines {args.lines}; must be > 0")
    state_root = _resolve_state_root(args)
    logs_dir = state_root / "logs"
    targets = ("console", "coordinator", "review_dispatcher", "pr_merge_coordinator") if args.service == "all" else (args.service,)
    mapping = {
        "console": logs_dir / "harness-console.log",
        "coordinator": logs_dir / "harness-coordinator.log",
        "review_dispatcher": _review_manager(_resolve_repo_root(args), state_root).log_path,
        "pr_merge_coordinator": _pr_merge_manager(_resolve_repo_root(args), state_root).log_path,
    }
    output: dict[str, Any] = {}
    for name in targets:
        log_path = mapping[name]
        output[name] = {
            "path": str(log_path),
            "exists": log_path.is_file(),
            "lines": _tail_file(log_path, args.lines),
        }
    return {"ok": True, "state_root": str(state_root), "logs": output}


DEFAULT_WATCH_INTERVAL_SECONDS = 30.0


def run_watch_cycle(parser: argparse.ArgumentParser, common: list[str], *, specs: CommandSpecs | None = None) -> dict[str, Any]:
    """Run one watchdog pass: if any stack service is down, start it again.

    ``up`` only starts the missing services. When the console process is alive
    but unhealthy, ``up`` refuses, so the console is restarted instead.
    """
    status = run_status(parser.parse_args(["status", *common]))
    if status.get("status") == "running":
        return {"ok": True, "action": "none", "status": "running"}
    try:
        result = run_up(parser.parse_args(["up", "--no-ingest", *common]), specs=specs)
        return {"ok": True, "action": "up", "status": status.get("status"), "result": result}
    except StackRuntimeError:
        run_restart(parser.parse_args(["restart", "--service", "console", *common]), specs=specs)
        result = run_up(parser.parse_args(["up", "--no-ingest", *common]), specs=specs)
        return {"ok": True, "action": "restart_console", "status": status.get("status"), "result": result}


def run_watch(args: argparse.Namespace, *, specs: CommandSpecs | None = None) -> dict[str, Any]:
    """Keep the stack up: poll, and start any service that is down."""
    if args.interval <= 0:
        raise StackError(f"Invalid --interval {args.interval}; must be > 0")
    parser = build_parser()
    common: list[str] = []
    if args.state_root:
        common += ["--state-root", args.state_root]
    if args.repo:
        common += ["--repo", args.repo]
    while True:
        try:
            outcome = run_watch_cycle(parser, common, specs=specs)
        except (StackError, StackRuntimeError) as exc:
            outcome = {"ok": False, "action": "failed", "error": str(exc)}
        if outcome["action"] != "none" or not outcome["ok"]:
            print(json.dumps({"at": time.strftime("%Y-%m-%dT%H:%M:%S%z"), **{k: v for k, v in outcome.items() if k != "result"}}, sort_keys=True), flush=True)
        if args.once:
            return outcome
        time.sleep(args.interval)


def _format_human(command: str, payload: dict[str, Any]) -> str:
    if command == "watch":
        return f"Harness watchdog: {payload.get('action')} (stack was {payload.get('status')})"
    if command == "up":
        prefix = "Harness stack already running" if payload.get("already_running") else "Harness stack started"
        services = payload.get("services", {})
        lines = [f"{prefix}:"]
        c = services.get("console")
        k = services.get("coordinator")
        if c and c.get("alive"):
            lines.append(f"  Control Console : {payload.get('url')} (pid={c.get('pid')}, log={c.get('log')})")
        elif c:
            lines.append("  Control Console : stopped")
        if k and k.get("alive"):
            lines.append(f"  Coordinator     : pid={k.get('pid')} (log={k.get('log')})")
        elif k:
            lines.append("  Coordinator     : stopped")
        review = services.get("review_dispatcher")
        if review:
            lines.append(f"  Review Dispatcher: {review.get('status')} (pid={review.get('pid')})")
        merge = services.get("pr_merge_coordinator")
        if merge:
            lines.append(f"  PR Merge Coordinator: {merge.get('status')}")
        lines.append(f"  MCP (stdio)     : {payload['mcp_command']}")
        ingest = payload.get("last_ingest")
        if isinstance(ingest, dict) and "total_new_events" in ingest:
            lines.append(
                f"  Token Ingest    : {ingest['total_new_events']} new event(s) from {ingest.get('total_files_scanned', 0)} file(s)"
            )
        return "\n".join(lines)
    if command == "down":
        if not payload["services"]:
            return f"Harness stack is not running ({payload['state_path']} absent)."
        lines = ["Harness stack stop:"]
        for name, info in payload["services"].items():
            lines.append(
                f"  {name:<12} stopped={info.get('stopped')} pid={info.get('pid')} ({info.get('signal') or info.get('reason')})"
            )
        return "\n".join(lines)
    if command == "status":
        lines = [f"Harness stack status: {payload['status']}"]
        if payload.get("url"):
            lines.append(f"  Console URL     : {payload['url']}")
        services = payload["services"]
        c = services["console"]
        k = services["coordinator"]
        lines.append(
            f"  console         : alive={c['alive']} healthy={c['healthy']} pid={c.get('pid')} ({c['reason']})"
        )
        lines.append(f"  coordinator     : alive={k['alive']} pid={k.get('pid')} ({k['reason']})")
        review = services.get("review_dispatcher", {})
        merge = services.get("pr_merge_coordinator", {})
        lines.append(f"  review_dispatcher: alive={review.get('alive', False)} pid={review.get('pid')}")
        lines.append(f"  pr_merge_coordinator: alive={merge.get('alive', False)} pid={merge.get('pid')}")
        lines.append(f"  MCP (stdio)     : {payload['mcp_command']}")
        return "\n".join(lines)
    if command == "logs":
        blocks: list[str] = []
        for name, info in payload["logs"].items():
            blocks.append(f"=== {name} ({info['path']}) ===")
            if info["lines"]:
                blocks.extend(info["lines"])
            else:
                blocks.append("(no log lines)")
        return "\n".join(blocks)
    return json.dumps(payload, indent=2, sort_keys=True)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="harness_stack.py",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    sub = parser.add_subparsers(dest="command", required=True)

    def add_common(target: argparse.ArgumentParser) -> None:
        target.add_argument("--state-root", help="local state root (default: main checkout .agents/local)")
        target.add_argument("--repo", help="repository checkout path (default: main checkout)")
        target.add_argument("--json", action="store_true", help="machine-readable JSON output")

    up = sub.add_parser("up", help="ingest token telemetry and start selected stack service(s)")
    add_common(up)
    up.add_argument("--host", default=DEFAULT_UI_HOST, help=f"loopback host (default: {DEFAULT_UI_HOST})")
    up.add_argument("--port", type=int, default=DEFAULT_UI_PORT, help=f"console port (default: {DEFAULT_UI_PORT})")
    up.add_argument("--interval", type=float, default=DEFAULT_INTERVAL_SECONDS, help="coordinator poll interval seconds")
    up.add_argument("--wait-seconds", type=float, default=DEFAULT_WAIT_SECONDS, help="health check timeout seconds")
    up.add_argument("--ledger", help="path to token_ledger.sqlite3")
    up.add_argument("--t3-db", help="path to runs.sqlite3 for coordinator watchdog")
    up.add_argument("--t3-catalog", help="optional saved T3 orchestrator_capabilities JSON")
    up.add_argument("--offline", action="store_true", help="disable GitHub CLI queries in console & coordinator")
    up.add_argument("--no-ingest", action="store_true", help="skip initial token_tracker ingest")
    up.add_argument("--no-recover", action="store_true", help="skip Layer-3 watchdog in coordinator")
    up.add_argument("--open", action="store_true", help="open Control Console URL in default browser once healthy")
    up.add_argument("--service", choices=("all", "console", "coordinator", "review_dispatcher", "pr_merge_coordinator"), default="all", help="service(s) to ensure started")

    dn = sub.add_parser("down", help="stop running harness stack services")
    add_common(dn)
    dn.add_argument("--service", choices=("all", "console", "coordinator", "review_dispatcher", "pr_merge_coordinator"), default="all", help="service(s) to stop")
    dn.add_argument("--timeout", type=float, default=DEFAULT_STOP_TIMEOUT_SECONDS, help="SIGTERM grace period seconds")

    restart = sub.add_parser("restart", help="restart one or both harness stack services")
    add_common(restart)
    restart.add_argument("--service", choices=("all", "console", "coordinator", "review_dispatcher", "pr_merge_coordinator"), default="all", help="service(s) to restart")
    restart.add_argument("--timeout", type=float, default=DEFAULT_STOP_TIMEOUT_SECONDS, help="SIGTERM grace period seconds")
    restart.add_argument("--host", default=DEFAULT_UI_HOST, help=f"loopback host (default: {DEFAULT_UI_HOST})")
    restart.add_argument("--port", type=int, default=DEFAULT_UI_PORT, help=f"console port (default: {DEFAULT_UI_PORT})")
    restart.add_argument("--interval", type=float, default=DEFAULT_INTERVAL_SECONDS, help="coordinator poll interval seconds")
    restart.add_argument("--wait-seconds", type=float, default=DEFAULT_WAIT_SECONDS, help="health check timeout seconds")
    restart.add_argument("--ledger")
    restart.add_argument("--t3-db")
    restart.add_argument("--t3-catalog")
    restart.add_argument("--offline", action="store_true")
    restart.add_argument("--no-recover", action="store_true")

    wt = sub.add_parser("watch", help="watchdog: poll the stack and start any service that is down")
    add_common(wt)
    wt.add_argument("--interval", type=float, default=DEFAULT_WATCH_INTERVAL_SECONDS, help="seconds between checks")
    wt.add_argument("--once", action="store_true", help="run a single check and exit")

    st = sub.add_parser("status", help="inspect running stack processes and console /healthz")
    add_common(st)

    lg = sub.add_parser("logs", help="print redacted tails of console and coordinator logs")
    add_common(lg)
    lg.add_argument("--service", choices=("all", "console", "coordinator", "review_dispatcher", "pr_merge_coordinator"), default="all")
    lg.add_argument("--lines", type=int, default=40, help="number of trailing lines per service")

    return parser


def main(argv: list[str] | None = None, *, specs: CommandSpecs | None = None) -> int:
    ensure_user_tool_path()
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        if args.command == "up":
            payload = run_up(args, specs=specs)
        elif args.command == "down":
            payload = run_down(args)
        elif args.command == "restart":
            payload = run_restart(args, specs=specs)
        elif args.command == "watch":
            payload = run_watch(args)
        elif args.command == "status":
            payload = run_status(args)
        elif args.command == "logs":
            payload = run_logs(args)
        else:
            raise StackError(f"Unknown command {args.command}")
    except StackError as exc:
        if getattr(args, "json", False):
            print(json.dumps({"ok": False, "error": str(exc)}, indent=2, sort_keys=True))
        else:
            print(f"Error: {exc}", file=sys.stderr)
        return 2
    except StackRuntimeError as exc:
        if getattr(args, "json", False):
            print(json.dumps({"ok": False, "error": str(exc)}, indent=2, sort_keys=True))
        else:
            print(f"Error: {exc}", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(payload, indent=2, sort_keys=True))
    else:
        print(_format_human(args.command, payload))
    return 0 if payload.get("ok", True) else 1


if __name__ == "__main__":
    sys.exit(main())
