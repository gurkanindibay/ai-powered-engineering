"""Single-instance local owner for the PR merge coordinator."""
from __future__ import annotations

import os
from pathlib import Path
import signal
import subprocess
import sys
import time
from typing import Any
import uuid

from .review_service import _pid_matches, _pid_start_ticks, _read_json, _write_json
from .store import utc_now_iso


class PrMergeServiceManager:
    def __init__(self, local_root: Path, repo_root: Path) -> None:
        self.local_root = local_root.resolve()
        self.repo_root = repo_root.resolve()
        self.state_path = self.local_root / "pr_merge_service_state.json"
        self.log_path = self.local_root / "pr_merge_service.log"

    def status(self) -> dict[str, Any]:
        state = _read_json(self.state_path)
        if not state:
            return {"status": "stopped", "reason": "PR merge coordinator has not been started", "managed": True}
        if state.get("status") in {"starting", "active", "stopping"} and not _pid_matches(state):
            state.update({"status": "stopped", "reason": "process exited", "stopped_at": utc_now_iso()})
            _write_json(self.state_path, state)
        state["managed"] = True
        return state

    def start(self, command_override: list[str] | None = None) -> dict[str, Any]:
        current = self.status()
        if current.get("status") in {"starting", "active"} and _pid_matches(current):
            return {**current, "already_running": True}
        self.local_root.mkdir(parents=True, exist_ok=True, mode=0o700)
        command = command_override or [
            sys.executable, str(self.repo_root / "scripts" / "pr_merge_coordinator.py"),
            "serve", "--interval", "60",
        ]
        with self.log_path.open("ab") as log:
            os.chmod(self.log_path, 0o600)
            proc = subprocess.Popen(command, cwd=self.repo_root, stdin=subprocess.DEVNULL,
                                    stdout=log, stderr=subprocess.STDOUT, start_new_session=True,
                                    close_fds=True)
        state = {"schema_version": 1, "operation_id": uuid.uuid4().hex, "status": "active",
                 "pid": proc.pid, "pid_start_ticks": _pid_start_ticks(proc.pid), "command": command,
                 "log_path": str(self.log_path), "requested_at": utc_now_iso(), "managed": True}
        _write_json(self.state_path, state)
        return state

    def stop(self) -> dict[str, Any]:
        state = self.status()
        if state.get("status") not in {"starting", "active"} or not _pid_matches(state):
            state.update({"status": "stopped", "reason": "stopped by operator", "stopped_at": utc_now_iso()})
            _write_json(self.state_path, state)
            return state
        os.kill(int(state["pid"]), signal.SIGTERM)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and _pid_matches(state):
            time.sleep(0.05)
        if _pid_matches(state):
            state.update({"status": "active", "reason": "process did not stop before timeout"})
            _write_json(self.state_path, state)
            return state
        state.update({"status": "stopped", "reason": "stopped by operator", "stopped_at": utc_now_iso()})
        _write_json(self.state_path, state)
        return state

    def restart(self) -> dict[str, Any]:
        self.stop()
        return self.start()
