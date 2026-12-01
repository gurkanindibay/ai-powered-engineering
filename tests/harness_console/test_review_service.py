"""Tests for the managed local reviewer process owner."""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import signal
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

from scripts.harness_console.review_service import ReviewServiceManager, _pid_start_ticks


class ReviewServiceManagerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "repo").mkdir()
        self.manager = ReviewServiceManager(self.root / "local", self.root / "repo")

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_concurrent_activation_starts_only_one_process_and_shares_operation(self) -> None:
        process = type("Process", (), {"pid": os.getpid()})()
        with patch("scripts.harness_console.review_service.subprocess.Popen", return_value=process) as popen:
            with ThreadPoolExecutor(max_workers=8) as executor:
                results = list(executor.map(lambda _: self.manager.activate(), range(8)))
        popen.assert_called_once()
        self.assertEqual(len({result["operation_id"] for result in results}), 1)
        self.assertEqual(sum(bool(result.get("already_running")) for result in results), 7)

    def test_command_does_not_pass_filesystem_path_as_repo_and_runs_in_repo_root(self) -> None:
        command = self.manager._build_command()
        self.assertNotIn("--repo", command)
        self.assertNotIn(str(self.manager.repo_root), command[2:])
        process = type("Process", (), {"pid": os.getpid()})()
        with patch("scripts.harness_console.review_service.subprocess.Popen", return_value=process) as popen:
            self.manager.activate()
        self.assertEqual(Path(popen.call_args.kwargs["cwd"]), self.manager.repo_root)

    def test_managed_service_does_not_stop_when_idle(self) -> None:
        command = self.manager._build_command()
        self.assertEqual(command[command.index("--idle-timeout") + 1], "0")

    def test_status_exposes_timeout_from_managed_command(self) -> None:
        state_path = self.manager.state_path
        state_path.parent.mkdir(parents=True)
        state_path.write_text(
            json.dumps({
                "status": "active",
                "pid": os.getpid(),
                "pid_start_ticks": _pid_start_ticks(os.getpid()),
                "command": ["python", "review-serve", "--idle-timeout", "45"],
            }),
            encoding="utf-8",
        )
        self.assertEqual(self.manager.status()["idle_timeout_seconds"], 45)
        persisted = json.loads(state_path.read_text(encoding="utf-8"))
        self.assertEqual(persisted["idle_timeout_seconds"], 45)

    def test_status_reports_active_only_with_live_process_identity(self) -> None:
        state_path = self.manager.state_path
        state_path.parent.mkdir(parents=True)
        state_path.write_text(
            json.dumps({"status": "active", "pid": os.getpid(), "pid_start_ticks": _pid_start_ticks(os.getpid()), "ready_at": "now"}),
            encoding="utf-8",
        )
        self.assertEqual(self.manager.status()["status"], "active")

    def test_exited_failed_startup_has_redacted_log_excerpt(self) -> None:
        self.manager.local_root.mkdir(parents=True)
        self.manager.log_path.write_text("startup failed: api_key=supersecret\n", encoding="utf-8")
        self.manager.state_path.write_text(
            json.dumps({"status": "starting", "pid": 2147483647, "pid_start_ticks": 1, "exit_code": 1}),
            encoding="utf-8",
        )
        state = self.manager.status()
        self.assertEqual(state["status"], "failed")
        self.assertIn("[REDACTED]", state["log_excerpt"])
        self.assertNotIn("supersecret", state["log_excerpt"])

    def test_process_launch_failure_is_persisted(self) -> None:
        with patch("scripts.harness_console.review_service.subprocess.Popen", side_effect=OSError("executable missing")):
            with self.assertRaisesRegex(OSError, "executable missing"):
                self.manager.activate()
        state = self.manager.status()
        self.assertEqual(state["status"], "failed")
        self.assertIn("executable missing", state["reason"])

    def test_process_exit_before_readiness_is_not_reported_stopped(self) -> None:
        self.manager.local_root.mkdir(parents=True)
        self.manager.log_path.write_text("listener bind failed\n", encoding="utf-8")
        self.manager.state_path.write_text(
            json.dumps({"status": "starting", "pid": 2147483647, "pid_start_ticks": 1}),
            encoding="utf-8",
        )
        state = self.manager.status()
        self.assertEqual(state["status"], "failed")
        self.assertIn("before listener readiness", state["reason"])
        self.assertIn("listener bind failed", state["log_excerpt"])

    def test_real_short_lived_child_is_reaped_and_can_be_restarted(self) -> None:
        with patch.object(self.manager, "_build_command", return_value=[sys.executable, "-c", "raise SystemExit(2)"]):
            first = self.manager.activate()
            self.assertEqual(first["status"], "starting")
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                state = self.manager.status()
                if state["status"] == "failed":
                    break
                time.sleep(0.01)
            self.assertEqual(state["status"], "failed")
            self.assertIn("before listener readiness", state["reason"])

            second = self.manager.activate()
            self.assertNotEqual(second["operation_id"], first["operation_id"])
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                state = self.manager.status()
                if state["status"] == "failed":
                    break
                time.sleep(0.01)
            self.assertEqual(state["status"], "failed")

    def test_stop_uses_process_group_escalation_when_grace_expires(self) -> None:
        self.manager.local_root.mkdir(parents=True)
        self.manager.state_path.write_text(json.dumps({"status": "active", "pid": 4242, "pid_start_ticks": 1}), encoding="utf-8")
        with patch("scripts.harness_console.review_service._pid_matches", side_effect=[True, True, False]), patch(
            "scripts.harness_console.review_service.os.killpg"
        ) as killpg, patch("scripts.harness_console.review_service.time.monotonic", side_effect=[0.0, 0.0, 0.0, 2.0]):
            state = self.manager.stop(timeout=0)
        self.assertEqual(state["status"], "stopped")
        self.assertEqual([call.args[1] for call in killpg.call_args_list], [signal.SIGTERM, signal.SIGKILL])

    def test_stop_persists_active_when_process_survives_kill_timeout(self) -> None:
        self.manager.local_root.mkdir(parents=True)
        self.manager.state_path.write_text(json.dumps({"status": "active", "pid": 4242, "pid_start_ticks": 1}), encoding="utf-8")
        with patch("scripts.harness_console.review_service._pid_matches", return_value=True), patch(
            "scripts.harness_console.review_service.os.killpg"
        ), patch("scripts.harness_console.review_service.time.monotonic", side_effect=[0.0, 0.0, 0.0, 2.0]):
            state = self.manager.stop(timeout=0)
        self.assertEqual(state["status"], "active")
        self.assertEqual(state["reason"], "process did not stop before timeout")
