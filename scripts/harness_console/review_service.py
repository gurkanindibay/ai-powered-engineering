"""Single-instance process owner for the local review dispatcher."""
from __future__ import annotations

from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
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


def _pid_start_ticks(pid: int) -> int | None:
    try:
        raw = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8", errors="replace")
        fields = raw[raw.rfind(")") + 2 :].split()
        return int(fields[19])
    except (OSError, ValueError, IndexError):
        return None


def _pid_matches(record: dict[str, Any]) -> bool:
    pid = record.get("pid")
    ticks = record.get("pid_start_ticks")
    if not isinstance(pid, int) or pid <= 1 or not isinstance(ticks, int):
        return False
    try:
        os.kill(pid, 0)
    except (ProcessLookupError, PermissionError):
        return False
    return _pid_start_ticks(pid) == ticks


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


class ReviewServiceManager:
    def __init__(self, local_root: Path, repo_root: Path) -> None:
        self.local_root = local_root.resolve()
        self.repo_root = repo_root.resolve()
        self.state_path = self.local_root / "review_service_state.json"
        self.lock_path = self.local_root / "review_service.lock"
        self.log_path = self.local_root / "review_service.log"

    def status(self) -> dict[str, Any]:
        with _exclusive_lock(self.lock_path):
            current = _read_json(self.state_path)
            if current is None:
                return {"status": "stopped", "reason": "Review service has not been started"}
            if current.get("status") in {"starting", "active"} and not _pid_matches(current):
                code = current.get("exit_code")
                if current.get("status") == "starting" or (code is not None and code != 0):
                    reason = f"Review service exited with code {code}" if code is not None else "Review service exited before listener readiness"
                    current.update({"status": "failed", "reason": reason, "log_excerpt": _log_excerpt(self.log_path), "stopped_at": utc_now_iso()})
                else:
                    current.update({"status": "stopped", "reason": "Review service process is no longer running", "stopped_at": utc_now_iso()})
                _write_json(self.state_path, current)
            if current.get("status") == "failed":
                current["log_excerpt"] = _log_excerpt(self.log_path)
            return current

    def activate(self) -> dict[str, Any]:
        with _exclusive_lock(self.lock_path):
            current = _read_json(self.state_path)
            if current and current.get("status") in {"starting", "active"} and _pid_matches(current):
                return {**current, "already_running": True}

            operation_id = uuid.uuid4().hex
            requested_at = utc_now_iso()
            command = [
                sys.executable,
                str(self.repo_root / "scripts" / "harness_coordinator.py"),
                "review-serve",
                "--repo", str(self.repo_root),
                "--state-root", str(self.local_root),
                "--source", "local",
                "--activate",
                "--json",
                "--service-state", str(self.state_path),
            ]
            self.local_root.mkdir(parents=True, exist_ok=True, mode=0o700)
            record = {
                "schema_version": 1,
                "operation_id": operation_id,
                "status": "starting",
                "requested_at": requested_at,
                "command": command,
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
