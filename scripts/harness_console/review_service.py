"""Single-instance process owner for the local review dispatcher."""
from __future__ import annotations

from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time
from typing import Any, Iterator
import uuid

from scripts.engineering_harness.contracts import redact
from .store import utc_now_iso


def _read_json(path: Path) -> dict[str, Any] | None:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def _write_json(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    temporary = path.with_suffix(f".{uuid.uuid4().hex}.tmp")
    temporary.write_text(json.dumps(payload, indent=2, sort_keys=True), encoding="utf-8")
    os.chmod(temporary, 0o600)
    os.replace(temporary, path)


def _process_identity(pid: int) -> tuple[str, int] | None:
    try:
        raw = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8", errors="replace")
        fields = raw[raw.rfind(")") + 2 :].split()
        return fields[0], int(fields[19])
    except (OSError, ValueError, IndexError):
        return None


def _pid_start_ticks(pid: int) -> int | None:
    identity = _process_identity(pid)
    return identity[1] if identity else None


def _recorded_idle_timeout(record: dict[str, Any]) -> int:
    timeout = record.get("idle_timeout_seconds")
    if isinstance(timeout, int) and not isinstance(timeout, bool):
        return timeout
    command = record.get("command")
    if isinstance(command, list):
        try:
            return int(command[command.index("--idle-timeout") + 1])
        except (ValueError, TypeError, IndexError):
            pass
    return 0


def _pid_matches(record: dict[str, Any]) -> bool:
    pid = record.get("pid")
    ticks = record.get("pid_start_ticks")
    if not isinstance(pid, int) or pid <= 1 or not isinstance(ticks, int):
        return False
    try:
        os.kill(pid, 0)
    except (ProcessLookupError, PermissionError):
        return False
    identity = _process_identity(pid)
    return identity is not None and identity[0] not in {"Z", "X"} and identity[1] == ticks


def _log_excerpt(path: Path, limit: int = 1200) -> str:
    try:
        return str(redact(path.read_text(encoding="utf-8", errors="replace")[-limit:]))
    except OSError:
        return ""


@contextmanager
def _exclusive_lock(path: Path) -> Iterator[None]:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with path.open("a", encoding="utf-8") as handle:
        os.chmod(path, 0o600)
        fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)


@contextmanager
def _review_owner_lock(path: Path) -> Iterator[bool]:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with path.open("a", encoding="utf-8") as handle:
        os.chmod(path, 0o600)
        try:
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            yield False
            return
        try:
            yield True
        finally:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)


class ReviewServiceManager:
    def __init__(self, local_root: Path, repo_root: Path) -> None:
        self.local_root = local_root.resolve()
        self.repo_root = repo_root.resolve()
        self.state_path = self.local_root / "review_service_state.json"
        self.lock_path = self.local_root / "review_service.lock"
        self.log_path = self.local_root / "review_service.log"
        self._process: subprocess.Popen[bytes] | None = None
        self._process_operation_id: str | None = None

    def _refresh(self, current: dict[str, Any]) -> dict[str, Any]:
        if "idle_timeout_seconds" not in current:
            current["idle_timeout_seconds"] = _recorded_idle_timeout(current)
            _write_json(self.state_path, current)
        operation_id = current.get("operation_id")
        code = None
        if self._process is not None and self._process_operation_id == operation_id:
            poll = getattr(self._process, "poll", None)
            code = poll() if callable(poll) else None
            if code is not None:
                current["exit_code"] = code
                self._process = None
                self._process_operation_id = None
        if current.get("status") in {"starting", "active"} and not _pid_matches(current):
            code = current.get("exit_code", code)
            if code is not None and code == 0 and current.get("status") == "active":
                current.update({"status": "stopped", "reason": "Review service exited cleanly", "stopped_at": utc_now_iso()})
            else:
                if current.get("status") == "starting":
                    reason = f"Review service exited before listener readiness (code {code})" if code is not None else "Review service exited before listener readiness"
                elif code is not None:
                    reason = f"Review service exited with code {code}"
                else:
                    reason = "Review service process exited unexpectedly"
                current.update({"status": "failed", "reason": reason, "log_excerpt": _log_excerpt(self.log_path), "stopped_at": utc_now_iso()})
            _write_json(self.state_path, current)
        if current.get("status") == "failed":
            current["log_excerpt"] = _log_excerpt(self.log_path)
        return current

    def _build_command(self) -> list[str]:
        return [
            sys.executable,
            str(self.repo_root / "scripts" / "harness_coordinator.py"),
            "review-serve",
            "--state-root", str(self.local_root),
            "--source", "local",
            "--activate",
            # An exited process cannot hear a later "Ready for review"; idle polling uses no model tokens.
            "--idle-timeout", "0", "--recheck", "1",
            "--json",
            "--service-state", str(self.state_path),
            "--service-lock", str(self.lock_path),
        ]

    def status(self) -> dict[str, Any]:
        with _exclusive_lock(self.lock_path):
            current = _read_json(self.state_path)
            if current is None:
                return {"status": "stopped", "reason": "Review service has not been started"}
            return self._refresh(current)

    def activate(self, command_override: list[str] | None = None) -> dict[str, Any]:
        with _exclusive_lock(self.lock_path):
            current = _read_json(self.state_path)
            if current:
                current = self._refresh(current)
            if current and current.get("status") in {"starting", "active"} and _pid_matches(current):
                return {**current, "already_running": True}

            operation_id = uuid.uuid4().hex
            requested_at = utc_now_iso()
            command = command_override or self._build_command()
            self.local_root.mkdir(parents=True, exist_ok=True, mode=0o700)
            record = {
                "schema_version": 1,
                "operation_id": operation_id,
                "status": "starting",
                "requested_at": requested_at,
                "command": command,
                "idle_timeout_seconds": _recorded_idle_timeout({"command": command}),
                "log_path": str(self.log_path),
            }
            _write_json(self.state_path, record)
            try:
                with self.log_path.open("a", encoding="utf-8") as log:
                    os.chmod(self.log_path, 0o600)
                    proc = subprocess.Popen(
                        command,
                        cwd=self.repo_root,
                        stdin=subprocess.DEVNULL,
                        stdout=log,
                        stderr=subprocess.STDOUT,
                        start_new_session=True,
                        close_fds=True,
                    )
            except OSError as exc:
                record.update({"status": "failed", "reason": str(exc)[:240], "stopped_at": utc_now_iso(), "log_excerpt": _log_excerpt(self.log_path)})
                _write_json(self.state_path, record)
                raise
            latest = _read_json(self.state_path) or record
            self._process = proc
            self._process_operation_id = operation_id
            if latest.get("status") in {"failed", "stopped"}:
                return latest
            record = {
                **latest,
                "operation_id": operation_id,
                "pid": proc.pid,
                "pid_start_ticks": _pid_start_ticks(proc.pid),
                "command": command,
                "log_path": str(self.log_path),
            }
            _write_json(self.state_path, record)
            return record

    def stop(self, *, timeout: float = 5.0) -> dict[str, Any]:
        """Stop the owned dispatcher and persist the operator-visible state."""
        with _exclusive_lock(self.lock_path):
            current = _read_json(self.state_path) or {"schema_version": 1}
            if not _pid_matches(current):
                current.update({"status": "stopped", "reason": "stopped by operator", "stopped_at": utc_now_iso()})
                _write_json(self.state_path, current)
                return current
            pid = int(current["pid"])
            try:
                os.killpg(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            deadline = time.monotonic() + max(0.0, timeout)
            while time.monotonic() < deadline and _pid_matches(current):
                time.sleep(0.05)
            if _pid_matches(current):
                try:
                    os.killpg(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                kill_deadline = time.monotonic() + 1.0
                while time.monotonic() < kill_deadline and _pid_matches(current):
                    time.sleep(0.05)
            if _pid_matches(current):
                current.update({"status": "active", "reason": "process did not stop before timeout"})
                _write_json(self.state_path, current)
                return current
            current.update({"status": "stopped", "reason": "stopped by operator", "stopped_at": utc_now_iso()})
            _write_json(self.state_path, current)
            return current
