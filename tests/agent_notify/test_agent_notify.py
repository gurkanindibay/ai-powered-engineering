"""Tests for scripts/agent_notify.py."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import agent_notify  # noqa: E402


class AgentNotifyTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name) / "agent-notices.json"
        self.names_state = Path(self.tmp.name) / "agent-names.json"

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_post_deduplicates_list_and_resolve(self) -> None:
        notice, created = agent_notify.post_notice(
            self.state,
            sender="Mihaloğlu Ali Bey",
            kind="blocker",
            ref="#1118",
            message="Fixing utc-now-in-backend-test on PR #1118",
        )
        self.assertTrue(created)
        self.assertEqual(notice["ref"], "#1118")

        dup, created_dup = agent_notify.post_notice(
            self.state,
            sender="Alparslan",
            kind="blocker",
            ref="#1118",
            message="Fixing utc-now-in-backend-test on PR #1118",
        )
        self.assertFalse(created_dup)
        self.assertEqual(dup["id"], notice["id"])

        active = agent_notify.list_notices(self.state)
        self.assertEqual(len(active), 1)

        resolved = agent_notify.resolve_notices(self.state, ref="#1118", resolved_by="Mihaloğlu Ali Bey")
        self.assertEqual(len(resolved), 1)
        self.assertEqual(agent_notify.list_notices(self.state), [])
        self.assertEqual(len(agent_notify.list_notices(self.state, include_all=True)), 1)

    def test_peers_excludes_self(self) -> None:
        self.names_state.write_text(
            json.dumps(
                {
                    "reservations": [
                        {"name": "Mihaloğlu Ali Bey", "model": "gemini-4-hydrogen", "harness": "antigravity", "session": "s1", "issues": [1107]},
                        {"name": "Alparslan", "model": "claude-sonnet-5-5", "harness": "claude", "session": "s2", "issues": [1108]},
                    ]
                }
            ),
            encoding="utf-8",
        )
        peers = agent_notify.list_peers(self.names_state, exclude_session="s1")
        self.assertEqual(len(peers), 1)
        self.assertEqual(peers[0]["name"], "Alparslan")


if __name__ == "__main__":
    unittest.main()
