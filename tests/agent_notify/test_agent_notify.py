"""Tests for scripts/agent_notify.py."""

from __future__ import annotations

import contextlib
import io
import json
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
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

    def test_post_deduplicates_list_and_resolve_with_trimmed_ref(self) -> None:
        notice, created = agent_notify.post_notice(
            self.state,
            sender="Mihaloğlu Ali Bey",
            kind="blocker",
            ref=" #1118 ",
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

        resolved = agent_notify.resolve_notices(
            self.state, ref=" #1118 ", resolved_by="Mihaloğlu Ali Bey"
        )
        self.assertEqual(len(resolved), 1)
        self.assertEqual(agent_notify.list_notices(self.state), [])
        self.assertEqual(len(agent_notify.list_notices(self.state, include_all=True)), 1)

    def test_expired_notice_excluded_from_list_and_labeled_expired_in_all(self) -> None:
        past = (datetime.now(timezone.utc) - timedelta(hours=2)).isoformat()
        self.state.write_text(
            json.dumps(
                {
                    "notices": [
                        {
                            "id": "deadbeef",
                            "kind": "blocker",
                            "ref": "#999",
                            "sender": "Alparslan",
                            "message": "Old blocker",
                            "created_at": past,
                            "expires_at": past,
                            "resolved_at": None,
                            "resolved_by": None,
                        }
                    ]
                }
            ),
            encoding="utf-8",
        )
        self.assertEqual(agent_notify.list_notices(self.state), [])
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = agent_notify.main(
                ["list", "--all"], env={"AGENT_NOTICES_STATE": str(self.state)}
            )
        self.assertEqual(rc, 0)
        self.assertIn("[blocker/expired]", buf.getvalue())

    def test_validation_and_corrupt_state_errors(self) -> None:
        with self.assertRaises(agent_notify.NotifyError):
            agent_notify.post_notice(
                self.state, sender="A", kind="unknown", message="hello"
            )
        with self.assertRaises(agent_notify.NotifyError):
            agent_notify.post_notice(
                self.state, sender="A", kind="blocker", message="hello", ttl_hours=0
            )
        self.state.write_text("{not-json", encoding="utf-8")
        with self.assertRaises(agent_notify.NotifyError):
            agent_notify.list_notices(self.state)

    def test_cli_round_trip_and_resolve_miss_exit_1(self) -> None:
        env = {"AGENT_NOTICES_STATE": str(self.state)}
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = agent_notify.main(
                [
                    "post",
                    "--sender",
                    "Mihaloğlu Ali Bey",
                    "--kind",
                    "fix",
                    "--ref",
                    "#1119",
                    "--message",
                    "CI wiring",
                    "--json",
                ],
                env=env,
            )
        self.assertEqual(rc, 0)
        posted = json.loads(buf.getvalue())
        self.assertTrue(posted["created"])

        buf_list = io.StringIO()
        with contextlib.redirect_stdout(buf_list):
            rc_list = agent_notify.main(["list", "--json"], env=env)
        self.assertEqual(rc_list, 0)
        self.assertEqual(len(json.loads(buf_list.getvalue())["notices"]), 1)

        with contextlib.redirect_stdout(io.StringIO()):
            rc_miss = agent_notify.main(["resolve", "--ref", "#0000"], env=env)
        self.assertEqual(rc_miss, 1)

    def test_peers_excludes_self_and_expired_reservations(self) -> None:
        now = datetime.now(timezone.utc)
        fresh = now.isoformat()
        stale_idle = (now - timedelta(days=4)).isoformat()
        self.names_state.write_text(
            json.dumps(
                {
                    "reservations": [
                        {
                            "name": "Mihaloğlu Ali Bey",
                            "model": "gemini-4-hydrogen",
                            "harness": "antigravity",
                            "session": "s1",
                            "issues": [1107],
                            "updated_at": fresh,
                        },
                        {
                            "name": "Alparslan",
                            "model": "claude-sonnet-5-5",
                            "harness": "claude",
                            "session": "s2",
                            "issues": [1108],
                            "updated_at": fresh,
                        },
                        {
                            "name": "Stale Agent",
                            "model": "claude-haiku-5-5",
                            "harness": "claude",
                            "session": "s3",
                            "issues": [],
                            "updated_at": stale_idle,
                        },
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
