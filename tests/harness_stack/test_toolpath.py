"""Tests for scripts/engineering_harness/toolpath.py."""
from __future__ import annotations

from pathlib import Path
import tempfile
import unittest

from scripts.engineering_harness.toolpath import ensure_user_tool_path


class EnsureUserToolPathTest(unittest.TestCase):
    def test_appends_existing_dirs_only_once(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            (home / ".local/bin").mkdir(parents=True)
            env = {"PATH": "/usr/bin"}
            added = ensure_user_tool_path(env, home)
            self.assertEqual(added, [str(home / ".local/bin")])
            self.assertEqual(env["PATH"], f"/usr/bin:{home / '.local/bin'}")
            self.assertEqual(ensure_user_tool_path(env, home), [])

    def test_missing_dirs_are_skipped(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            env = {"PATH": "/usr/bin"}
            self.assertEqual(ensure_user_tool_path(env, Path(tmp)), [])
            self.assertEqual(env["PATH"], "/usr/bin")


if __name__ == "__main__":
    unittest.main()
