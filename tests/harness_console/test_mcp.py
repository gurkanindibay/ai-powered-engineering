"""Stdio JSON-RPC 2.0 MCP adapter integration tests."""
from __future__ import annotations

import io
import json
import unittest

from scripts import harness_mcp as mcp
from tests.harness_console.fixtures import SyntheticHarnessEnv


class HarnessMcpTests(unittest.TestCase):
    def setUp(self) -> None:
        self.env = SyntheticHarnessEnv()
        self.service = self.env.make_service()

    def tearDown(self) -> None:
        self.service.close()
        self.env.cleanup()

    def test_ndjson_mcp_lifecycle_and_tools(self) -> None:
        requests = [
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26"}},
            {"jsonrpc": "2.0", "method": "notifications/initialized"},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
            {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "get_status", "arguments": {"issue": 550}}},
            {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "list_pickups", "arguments": {}}},
            {"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "dispatch_task", "arguments": {"task": "Add audit check", "financial": True}}},
            {"jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": {"name": "steer_task", "arguments": {"issue": 550, "note": "Use Decimal"}}},
            {"jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": {"name": "handover_task", "arguments": {"issue": 550, "to": "codex"}}},
            {"jsonrpc": "2.0", "id": 8, "method": "tools/call", "params": {"name": "pause_task", "arguments": {"issue": 550}}},
            {"jsonrpc": "2.0", "id": 9, "method": "tools/call", "params": {"name": "kill_task", "arguments": {"run_id": self.env.run_id}}},
        ]
        stdin = io.BytesIO(("\n".join(json.dumps(r) for r in requests) + "\n").encode("utf-8"))
        stdout = io.BytesIO()
        code = mcp.serve_stdio(self.service, stdin=stdin, stdout=stdout)
        self.assertEqual(code, 0)

        responses = [json.loads(line) for line in stdout.getvalue().decode("utf-8").splitlines() if line.strip()]
        self.assertEqual([r["id"] for r in responses], [1, 2, 3, 4, 5, 6, 7, 8, 9])

        tool_names = [t["name"] for t in responses[1]["result"]["tools"]]
        self.assertEqual(
            tool_names,
            ["dispatch_task", "steer_task", "handover_task", "pause_task", "kill_task", "get_status", "list_pickups", "harness"],
        )

        # Verify all tool calls succeeded and wrote transport='mcp' commands.
        for resp in responses[2:]:
            self.assertFalse(resp["result"]["isError"], f"tool error: {resp}")

        self.assertEqual(responses[2]["result"]["structuredContent"]["board"]["items"][0]["issue"], 550)
        self.assertEqual(responses[3]["result"]["structuredContent"]["count"], 1)
        cmds = self.service.store.list_commands(limit=10)
        self.assertTrue(all(c["transport"] == "mcp" for c in cmds))

    def test_harness_status_and_stats_are_read_only(self) -> None:
        status = mcp.call_tool(self.service, "harness", {"action": "status"})
        stats = mcp.call_tool(self.service, "harness", {"action": "stats"})
        self.assertIn("services", status)
        self.assertEqual(stats["action"], "stats")
        for key in ("active_sessions", "active_issues", "active_runs", "pending_t3_handoffs", "pickup_briefs", "open_review_rounds"):
            self.assertIn(key, stats["stats"])

    def test_harness_lifecycle_actions_use_stack_manager(self) -> None:
        from unittest.mock import patch

        completed = __import__("subprocess").CompletedProcess([], 0, '{"ok":true}', "")
        with patch.dict("os.environ", {"HARNESS_ALLOW_LIFECYCLE_CONTROL": "1"}), patch(
            "scripts.harness_mcp.subprocess.run", return_value=completed
        ) as run:
            result = mcp.call_tool(self.service, "harness", {"action": "restart", "actor": "test-operator"})
        self.assertTrue(result["ok"])
        self.assertIn("restart", run.call_args.args[0])
        command = self.service.store.list_commands(limit=1)[0]
        self.assertEqual((command["command"], command["actor"], command["transport"]), ("harness_lifecycle", "test-operator", "mcp"))
        self.assertEqual(command["ack"]["status"], "applied")

    def test_harness_lifecycle_control_requires_local_opt_in(self) -> None:
        from unittest.mock import patch

        with patch.dict("os.environ", {}, clear=False):
            import os
            os.environ.pop("HARNESS_ALLOW_LIFECYCLE_CONTROL", None)
            with patch("scripts.harness_mcp.subprocess.run") as run:
                with self.assertRaisesRegex(mcp.ConsoleError, "HARNESS_ALLOW_LIFECYCLE_CONTROL=1"):
                    mcp.call_tool(self.service, "harness", {"action": "stop"})
        run.assert_not_called()
        command = self.service.store.list_commands(limit=1)[0]
        self.assertEqual(command["ack"]["status"], "failed")

    def test_harness_start_uses_no_ingest_and_accepts_non_json_stack_output(self) -> None:
        from unittest.mock import patch

        completed = __import__("subprocess").CompletedProcess([], 0, "started", "")
        with patch.dict("os.environ", {"HARNESS_ALLOW_LIFECYCLE_CONTROL": "yes"}), patch(
            "scripts.harness_mcp.subprocess.run", return_value=completed
        ) as run:
            result = mcp.call_tool(self.service, "harness", {"action": "start"})
        self.assertEqual(result["details"], {"message": "started"})
        self.assertIn("--no-ingest", run.call_args.args[0])

    def test_harness_lifecycle_failures_are_audited(self) -> None:
        import subprocess
        from unittest.mock import patch

        for failure in (
            subprocess.CompletedProcess([], 2, "", "stack failed"),
            subprocess.TimeoutExpired(["harness_stack.py"], 90),
        ):
            mocked_run = patch("scripts.harness_mcp.subprocess.run", return_value=failure)
            if isinstance(failure, BaseException):
                mocked_run = patch("scripts.harness_mcp.subprocess.run", side_effect=failure)
            with self.subTest(failure=type(failure).__name__), patch.dict(
                "os.environ", {"HARNESS_ALLOW_LIFECYCLE_CONTROL": "1"}
            ), mocked_run:
                with self.assertRaises(mcp.ConsoleError):
                    mcp.call_tool(self.service, "harness", {"action": "restart"})
                command = self.service.store.list_commands(limit=1)[0]
                self.assertEqual(command["ack"]["status"], "failed")

    def test_content_length_framing_and_tool_error_reporting(self) -> None:
        req = {"jsonrpc": "2.0", "id": 42, "method": "tools/call", "params": {"name": "kill_task", "arguments": {}}}
        body = json.dumps(req).encode("utf-8")
        frame = f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body
        stdout = io.BytesIO()
        mcp.serve_stdio(self.service, stdin=io.BytesIO(frame), stdout=stdout)
        raw = stdout.getvalue().decode("utf-8")
        self.assertTrue(raw.startswith("Content-Length: "))
        payload = json.loads(raw.split("\r\n\r\n", 1)[1])
        self.assertEqual(payload["id"], 42)
        self.assertTrue(payload["result"]["isError"])


if __name__ == "__main__":
    unittest.main()
