"""Unit and lifecycle tests for scripts/harness_stack.py."""
from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import argparse
import io
import json
import os
from pathlib import Path
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

from scripts import harness_stack as stack


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def _run_cli(argv: list[str], *, specs: stack.CommandSpecs | None = None) -> tuple[int, str, str]:
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        try:
            code = stack.main(argv, specs=specs)
        except SystemExit as exc:
            code = int(exc.code or 0)
    return code, out.getvalue(), err.getvalue()


_DUMMY_CONSOLE = """
import http.server, json, signal, sys, time
port = int(sys.argv[1])
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            body = json.dumps({"status": "ok"}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_response(404)
            self.end_headers()
    def log_message(self, fmt, *args):
        pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
print("console ready token=sk-secret-value-1234567890", flush=True)
server.serve_forever()
"""

_DUMMY_COORDINATOR = """
import signal, sys, time
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
print("coordinator loop started", flush=True)
while True:
    time.sleep(0.2)
"""

_DUMMY_INGEST = """
import json
print(json.dumps({"status": "ok", "total_files_scanned": 2, "total_new_events": 5}))
"""


class HarnessStackTests(unittest.TestCase):
    def test_real_stack_start_prepares_runtime_checkout(self) -> None:
        args = stack.build_parser().parse_args(["up", "--repo", "/source", "--state-root", "/state"])
        with mock.patch.object(stack, "_runtime_checkout", side_effect=stack.StackRuntimeError("fetch failed")) as prepare:
            with self.assertRaisesRegex(stack.StackRuntimeError, "fetch failed"):
                stack.run_up(args)
        prepare.assert_called_once_with(Path("/source"), Path("/state"))

    def test_runtime_checkout_tracks_origin_master_and_rejects_dirty_snapshot(self) -> None:
        import subprocess

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            remote = root / "remote.git"
            source = root / "source"
            def git(cwd, *args):
                return subprocess.run(["git", "-C", str(cwd), *args], check=True, capture_output=True, text=True).stdout.strip()
            subprocess.run(["git", "init", "--bare", str(remote)], check=True, capture_output=True)
            subprocess.run(["git", "clone", str(remote), str(source)], check=True, capture_output=True)
            git(source, "config", "user.name", "Test")
            git(source, "config", "user.email", "test@example.invalid")
            git(source, "checkout", "-b", "master")
            (source / "value").write_text("one")
            git(source, "add", "value")
            git(source, "commit", "-m", "first")
            git(source, "push", "origin", "master")
            first = stack._runtime_checkout(source, root / "state")
            self.assertEqual((first / "value").read_text(), "one")
            (source / "value").write_text("two")
            git(source, "commit", "-am", "second")
            git(source, "push", "origin", "master")
            second = stack._runtime_checkout(source, root / "state")
            self.assertNotEqual(first, second)
            self.assertEqual((root / "state" / "runtime-checkouts" / "current").resolve(), second)
            self.assertEqual((first / "value").read_text(), "one")
            self.assertEqual((second / "value").read_text(), "two")
            (second / "value").write_text("modified")
            with self.assertRaises(stack.StackRuntimeError):
                stack._runtime_checkout(source, root / "state")

    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="harness-stack-test-"))
        self.state_root = self.tmp / "state"
        self.repo_root = self.tmp / "repo"
        self.repo_root.mkdir(parents=True, exist_ok=True)
        self.specs = stack.CommandSpecs(
            ingest_cmd=lambda _repo, _state, _ledger: [sys.executable, "-c", _DUMMY_INGEST],
            console_cmd=lambda _repo, args: [sys.executable, "-c", _DUMMY_CONSOLE, str(args.port)],
            coordinator_cmd=lambda _repo, _args: [sys.executable, "-c", _DUMMY_COORDINATOR],
            review_cmd=lambda _repo, _args, _state: [sys.executable, "-c", _DUMMY_COORDINATOR],
            pr_merge_cmd=lambda _repo, _args: [sys.executable, "-c", _DUMMY_COORDINATOR],
        )

    def tearDown(self) -> None:
        _run_cli(["down", "--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json"])
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_help_and_non_loopback_rejected(self) -> None:
        code, out, _ = _run_cli(["--help"])
        self.assertEqual(code, 0)
        self.assertIn("harness_stack.py", out)
        self.assertIn("restart", out)

        code, out, _ = _run_cli([
            "up", "--host", "0.0.0.0", "--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json"
        ], specs=self.specs)
        self.assertEqual(code, 2)
        self.assertFalse(json.loads(out)["ok"])

    def test_default_pr_merge_service_starts_in_dry_run_mode(self) -> None:
        args = argparse.Namespace(interval=60)
        command = stack._default_pr_merge_cmd(self.repo_root, args)
        self.assertIn("serve", command)
        self.assertNotIn("--apply", command)

    def test_full_lifecycle_up_status_logs_down(self) -> None:
        port = _free_port()
        common = ["--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json"]

        code, out, err = _run_cli(["up", "--port", str(port), *common], specs=self.specs)
        self.assertEqual(code, 0, err or out)
        up_data = json.loads(out)
        self.assertTrue(up_data["ok"])
        self.assertFalse(up_data["already_running"])
        self.assertEqual(up_data["last_ingest"]["total_new_events"], 5)
        self.assertTrue(up_data["services"]["console"]["healthy"])
        self.assertTrue(up_data["services"]["coordinator"]["alive"])
        self.assertEqual(up_data["services"]["review_dispatcher"]["status"], "starting")
        self.assertTrue(up_data["services"]["review_dispatcher"]["pid"])
        self.assertTrue(up_data["services"]["pr_merge_coordinator"]["alive"])

        state_file = self.state_root / stack.STATE_FILENAME
        self.assertTrue(state_file.is_file())
        self.assertEqual(stat.S_IMODE(state_file.stat().st_mode), 0o600)

        # Idempotent second `up` keeps same PIDs and avoids duplicate spawns.
        code, out, _ = _run_cli(["up", "--port", str(port), "--no-ingest", *common], specs=self.specs)
        self.assertEqual(code, 0)
        second = json.loads(out)
        self.assertTrue(second["already_running"])
        self.assertTrue(second["services"]["pr_merge_coordinator"]["alive"])
        self.assertTrue(second["services"]["review_dispatcher"]["alive"])
        self.assertEqual(second["services"]["console"]["pid"], up_data["services"]["console"]["pid"])

        # Port conflict while running returns exit 2.
        code, out, _ = _run_cli(["up", "--port", str(_free_port()), *common], specs=self.specs)
        self.assertEqual(code, 2)

        # Status reports running.
        code, out, _ = _run_cli(["status", *common])
        self.assertEqual(code, 0)
        status_data = json.loads(out)
        self.assertEqual(status_data["status"], "running")
        self.assertTrue(status_data["services"]["console"]["healthy"])
        self.assertTrue(status_data["services"]["review_dispatcher"]["alive"])

        # Logs are redacted.
        code, out, _ = _run_cli(["logs", "--lines", "20", *common])
        self.assertEqual(code, 0)
        logs_data = json.loads(out)
        console_lines = "\n".join(logs_data["logs"]["console"]["lines"])
        self.assertNotIn("sk-secret-value-1234567890", console_lines)
        self.assertIn("console ready", console_lines)
        self.assertIn("review_dispatcher", logs_data["logs"])

        # Clean shutdown removes state file and stops processes.
        code, out, _ = _run_cli(["down", *common])
        self.assertEqual(code, 0)
        down_data = json.loads(out)
        self.assertTrue(down_data["ok"])
        self.assertTrue(down_data["services"]["review_dispatcher"]["stopped"])
        self.assertFalse(state_file.exists())

        code, out, _ = _run_cli(["status", *common])
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out)["status"], "stopped")

    def test_scoped_service_start_stop_and_restart(self) -> None:
        port = _free_port()
        common = ["--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json"]

        code, out, err = _run_cli(["up", "--service", "console", "--no-ingest", "--port", str(port), *common], specs=self.specs)
        self.assertEqual(code, 0, err or out)
        started = json.loads(out)
        self.assertIn("console", started["services"])
        self.assertNotIn("coordinator", started["services"])

        code, out, err = _run_cli(["up", "--service", "coordinator", "--no-ingest", "--port", str(port), *common], specs=self.specs)
        self.assertEqual(code, 0, err or out)
        self.assertIn("coordinator", json.loads(out)["services"])

        code, out, err = _run_cli(["down", "--service", "coordinator", *common], specs=self.specs)
        self.assertEqual(code, 0, err or out)
        self.assertTrue(json.loads(out)["ok"])
        self.assertTrue((self.state_root / stack.STATE_FILENAME).exists())
        self.assertTrue(stack.run_status(argparse.Namespace(state_root=str(self.state_root), repo=str(self.repo_root)))["services"]["console"]["healthy"])
        self.assertFalse(stack.run_status(argparse.Namespace(state_root=str(self.state_root), repo=str(self.repo_root)))["services"]["coordinator"]["alive"])
        self.assertFalse(stack.run_status(argparse.Namespace(state_root=str(self.state_root), repo=str(self.repo_root)))["services"]["pr_merge_coordinator"]["alive"])
        self.assertEqual(stack.run_status(argparse.Namespace(state_root=str(self.state_root), repo=str(self.repo_root)))["services"]["review_dispatcher"]["status"], "stopped")

        code, out, err = _run_cli(["restart", "--service", "coordinator", "--port", str(port), *common], specs=self.specs)
        self.assertEqual(code, 0, err or out)
        self.assertTrue(json.loads(out)["ok"])
        status = stack.run_status(argparse.Namespace(state_root=str(self.state_root), repo=str(self.repo_root)))
        self.assertTrue(status["services"]["console"]["healthy"])
        self.assertTrue(status["services"]["coordinator"]["alive"])

        previous_console_pid = status["services"]["console"]["pid"]
        code, out, err = _run_cli(["restart", "--service", "console", "--port", str(port), *common], specs=self.specs)
        self.assertEqual(code, 0, err or out)
        restarted = stack.run_status(argparse.Namespace(state_root=str(self.state_root), repo=str(self.repo_root)))
        self.assertTrue(restarted["services"]["console"]["healthy"])
        self.assertNotEqual(restarted["services"]["console"]["pid"], previous_console_pid)
        self.assertTrue(restarted["services"]["coordinator"]["alive"])

        code, out, err = _run_cli(["down", "--service", "console", *common], specs=self.specs)
        self.assertEqual(code, 0, err or out)
        status = stack.run_status(argparse.Namespace(state_root=str(self.state_root), repo=str(self.repo_root)))
        self.assertFalse(status["services"]["console"]["alive"])
        self.assertTrue(status["services"]["coordinator"]["alive"])

    def test_rollback_when_coordinator_exits_early(self) -> None:
        port = _free_port()
        failing_specs = stack.CommandSpecs(
            ingest_cmd=self.specs.ingest_cmd,
            console_cmd=self.specs.console_cmd,
            coordinator_cmd=lambda _repo, _args: [sys.executable, "-c", "import sys; print('boom'); sys.exit(3)"],
            pr_merge_cmd=self.specs.pr_merge_cmd,
        )
        code, out, _ = _run_cli([
            "up", "--port", str(port), "--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json"
        ], specs=failing_specs)
        self.assertEqual(code, 1)
        data = json.loads(out)
        self.assertFalse(data["ok"])
        self.assertIn("harness_coordinator exited early", data["error"])
        self.assertFalse((self.state_root / stack.STATE_FILENAME).exists())
        # Console was rolled back so the port is free again.
        ok, _ = stack._probe_healthz(f"http://127.0.0.1:{port}", timeout=0.3)
        self.assertFalse(ok)

    def test_down_skips_reused_pid_with_mismatched_start_ticks(self) -> None:
        proc = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(10)"])
        try:
            state_path = self.state_root / stack.STATE_FILENAME
            stack._write_private_json(state_path, {
                "schema_version": 1,
                "host": "127.0.0.1",
                "port": 9096,
                "url": "http://127.0.0.1:9096",
                "services": {
                    "console": {"pid": proc.pid, "pid_start_ticks": 999999999999},
                    "coordinator": {"pid": None, "pid_start_ticks": None},
                },
            })
            with mock.patch("scripts.harness_stack.process_start_ticks", return_value=12345):
                code, out, _ = _run_cli([
                    "down", "--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json"
                ])
            self.assertEqual(code, 0)
            payload = json.loads(out)
            self.assertFalse(payload["services"]["console"]["was_running"])
            self.assertEqual(payload["services"]["console"]["reason"], "pid_reused")
            self.assertIsNone(proc.poll())
        finally:
            proc.terminate()
            proc.wait(timeout=3)

    def test_stale_process_cleanup_targets_only_untracked_processes_from_this_repo(self) -> None:
        processes = [
            {"pid": 101, "pid_start_ticks": 1, "kind": "console", "repo_root": self.repo_root},
            {"pid": 102, "pid_start_ticks": 2, "kind": "console", "repo_root": self.repo_root},
            {"pid": 103, "pid_start_ticks": 3, "kind": "watchdog", "repo_root": self.repo_root},
            {"pid": 104, "pid_start_ticks": 4, "kind": "console", "repo_root": self.tmp / "other"},
        ]

        def common_dir(path: Path) -> Path:
            return Path("/shared/repo/.git") if Path(path) == self.repo_root else Path("/other/repo/.git")

        with mock.patch.object(stack, "_git_common_dir", side_effect=common_dir), \
             mock.patch.object(stack, "_find_harness_processes", return_value=processes), \
             mock.patch.object(stack, "_terminate_entry", return_value={"stopped": True}) as terminate:
            stopped = stack._cleanup_stale_harness_processes(
                self.repo_root, tracked_pids={101}, timeout=1.0, stop_watchdogs=True,
            )

        self.assertEqual([item["pid"] for item in stopped], [102, 103])
        self.assertEqual([call.args[0]["pid"] for call in terminate.call_args_list], [102, 103])

    def test_up_cleanup_keeps_watchdog_from_requested_checkout(self) -> None:
        process = {"pid": 201, "pid_start_ticks": 1, "kind": "watchdog", "repo_root": self.repo_root}
        with mock.patch.object(stack, "_git_common_dir", return_value=Path("/shared/repo/.git")), \
             mock.patch.object(stack, "_find_harness_processes", return_value=[process]), \
             mock.patch.object(stack, "_terminate_entry") as terminate:
            stopped = stack._cleanup_stale_harness_processes(
                self.repo_root, tracked_pids=set(), timeout=1.0, stop_watchdogs=False,
            )

        self.assertEqual(stopped, [])
        terminate.assert_not_called()

    def test_up_refuses_alive_but_unhealthy_console(self) -> None:
        port = _free_port()
        proc = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(10)"])
        try:
            state_path = self.state_root / stack.STATE_FILENAME
            stack._write_private_json(state_path, {
                "schema_version": 1,
                "started_at": "2026-11-27T19:00:00Z",
                "host": "127.0.0.1",
                "port": port,
                "url": f"http://127.0.0.1:{port}",
                "services": {
                    "console": {"pid": proc.pid, "pid_start_ticks": stack.process_start_ticks(proc.pid)},
                    "coordinator": {"pid": proc.pid, "pid_start_ticks": stack.process_start_ticks(proc.pid)},
                },
            })
            code, out, _ = _run_cli([
                "up", "--port", str(port), "--no-ingest",
                "--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json",
            ], specs=self.specs)
            self.assertEqual(code, 1)
            payload = json.loads(out)
            self.assertFalse(payload["ok"])
            self.assertIn("/healthz failed", payload["error"])
            # Original started_at was not overwritten.
            self.assertEqual(stack._read_state(state_path)["started_at"], "2026-11-27T19:00:00Z")
        finally:
            proc.terminate()
            proc.wait(timeout=3)

    def test_down_does_not_sigkill_if_pid_recycled_during_sigterm_wait(self) -> None:
        proc = subprocess.Popen([sys.executable, "-c", "import signal, time; signal.signal(signal.SIGTERM, lambda *_: None); time.sleep(10)"])
        try:
            entry = {"pid": proc.pid, "pid_start_ticks": 111}
            with mock.patch("scripts.harness_stack.process_start_ticks", side_effect=[111, 222]):
                with mock.patch("scripts.harness_stack.os.kill", wraps=os.kill) as kill_spy:
                    res = stack._terminate_entry(entry, timeout=0.5)
            self.assertTrue(res["stopped"])
            self.assertEqual(res["signal"], "pid_reused")
            signals_sent = [call.args[1] for call in kill_spy.call_args_list if len(call.args) >= 2]
            self.assertIn(stack.signal.SIGTERM, signals_sent)
            self.assertNotIn(stack.signal.SIGKILL, signals_sent)
        finally:
            proc.kill()
            proc.wait(timeout=3)

    def test_state_write_failure_rolls_back_spawned_daemons(self) -> None:
        port = _free_port()
        with mock.patch("scripts.harness_stack._write_private_json", side_effect=OSError("disk full")):
            code, out, _ = _run_cli([
                "up", "--port", str(port), "--no-ingest",
                "--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json",
            ], specs=self.specs)
        self.assertEqual(code, 1)
        self.assertIn("disk full", out)
        ok, _ = stack._probe_healthz(f"http://127.0.0.1:{port}", timeout=0.3)
        self.assertFalse(ok)

    def test_ingest_output_is_redacted(self) -> None:
        port = _free_port()
        secret_specs = stack.CommandSpecs(
            ingest_cmd=lambda _r, _s, _l: [sys.executable, "-c", "print('ingest token=sk-secret-ingest-99999999')"],
            console_cmd=self.specs.console_cmd,
            coordinator_cmd=self.specs.coordinator_cmd,
            review_cmd=self.specs.review_cmd,
            pr_merge_cmd=self.specs.pr_merge_cmd,
        )
        code, out, _ = _run_cli([
            "up", "--port", str(port),
            "--state-root", str(self.state_root), "--repo", str(self.repo_root), "--json",
        ], specs=secret_specs)
        self.assertEqual(code, 0, out)
        self.assertNotIn("sk-secret-ingest-99999999", out)
        state_text = (self.state_root / stack.STATE_FILENAME).read_text(encoding="utf-8")
        self.assertNotIn("sk-secret-ingest-99999999", state_text)


class WatchdogTests(unittest.TestCase):
    def setUp(self) -> None:
        self.parser = stack.build_parser()

    def test_running_stack_is_left_alone(self) -> None:
        with mock.patch.object(stack, "run_status", return_value={"status": "running"}), \
                mock.patch.object(stack, "run_up") as up:
            outcome = stack.run_watch_cycle(self.parser, [])
        self.assertEqual(outcome["action"], "none")
        up.assert_not_called()

    def test_degraded_stack_is_started_again(self) -> None:
        with mock.patch.object(stack, "run_status", return_value={"status": "degraded"}), \
                mock.patch.object(stack, "run_up", return_value={"ok": True}) as up:
            outcome = stack.run_watch_cycle(self.parser, [])
        self.assertEqual(outcome["action"], "up")
        up.assert_called_once()

    def test_unhealthy_console_is_restarted(self) -> None:
        with mock.patch.object(stack, "run_status", return_value={"status": "degraded"}), \
                mock.patch.object(stack, "run_up", side_effect=[stack.StackRuntimeError("unhealthy"), {"ok": True}]), \
                mock.patch.object(stack, "run_restart", return_value={"ok": True}) as restart:
            outcome = stack.run_watch_cycle(self.parser, [])
        self.assertEqual(outcome["action"], "restart_console")
        restart.assert_called_once()


if __name__ == "__main__":
    unittest.main()
