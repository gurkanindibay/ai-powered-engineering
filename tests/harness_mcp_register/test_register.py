"""Tests for scripts/harness_mcp_register.py (Codex and Antigravity file edits)."""
from __future__ import annotations

import json
from pathlib import Path
import tempfile
import tomllib
import unittest
from unittest import mock

from scripts import harness_mcp_register as reg


class RegisterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp())
        self.codex_path = self.tmp / "config.toml"
        self.ag_path = self.tmp / "mcp_config.json"
        self.codex_path.write_text('[mcp_servers.other]\ncommand = "x"\n', encoding="utf-8")
        self.ag_path.write_text(json.dumps({"mcpServers": {"other": {"command": "x"}}}), encoding="utf-8")
        for target, path in (("_codex_path", self.codex_path), ("_antigravity_path", self.ag_path)):
            patcher = mock.patch.object(reg, target, return_value=path)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_codex_register_is_idempotent_and_valid_toml(self) -> None:
        self.assertTrue(reg.codex("register", False)["changed"])
        self.assertFalse(reg.codex("register", False)["changed"])
        data = tomllib.loads(self.codex_path.read_text(encoding="utf-8"))
        self.assertIn("harness", data["mcp_servers"])
        self.assertIn("other", data["mcp_servers"])
        self.assertNotIn("env", data["mcp_servers"]["harness"])

    def test_lifecycle_flag_sets_env_only_when_requested(self) -> None:
        reg.codex("register", True)
        data = tomllib.loads(self.codex_path.read_text(encoding="utf-8"))
        self.assertEqual(data["mcp_servers"]["harness"]["env"][reg.LIFECYCLE_ENV], "1")

    def test_lifecycle_is_on_by_default_and_can_be_disabled(self) -> None:
        with mock.patch.object(reg, "HANDLERS", {"codex": mock.Mock(return_value={"registered": True})}), \
                mock.patch.object(reg, "CLIENTS", ("codex",)):
            reg.main(["register", "--client", "codex"])
            reg.HANDLERS["codex"].assert_called_with("register", True)
            reg.main(["register", "--client", "codex", "--no-lifecycle"])
            reg.HANDLERS["codex"].assert_called_with("register", False)

    def test_codex_remove_keeps_other_servers(self) -> None:
        reg.codex("register", False)
        reg.codex("remove", False)
        data = tomllib.loads(self.codex_path.read_text(encoding="utf-8"))
        self.assertEqual(list(data["mcp_servers"]), ["other"])
        self.assertFalse(reg.codex("check", False)["registered"])

    def test_antigravity_register_and_remove(self) -> None:
        reg.antigravity("register", False)
        servers = json.loads(self.ag_path.read_text(encoding="utf-8"))["mcpServers"]
        self.assertEqual(servers["harness"]["type"], "stdio")
        self.assertIn("other", servers)
        reg.antigravity("remove", False)
        self.assertNotIn("harness", json.loads(self.ag_path.read_text(encoding="utf-8"))["mcpServers"])
        self.assertTrue(self.ag_path.with_name("mcp_config.json.harness-bak").exists())


if __name__ == "__main__":
    unittest.main()
