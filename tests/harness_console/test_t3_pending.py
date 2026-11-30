"""Cockpit listing of queued t3 payloads (#641)."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import unittest

from tests.harness_console.fixtures import SyntheticHarnessEnv


class T3PendingTests(unittest.TestCase):
    def setUp(self) -> None:
        self.env = SyntheticHarnessEnv()
        self.addCleanup(self.env.cleanup)
        self.service = self.env.make_service()
        self.directory = self.env.local_root / "dispatch" / "t3"
        self.directory.mkdir(parents=True)

    def write(self, name: str, **fields) -> None:
        now = datetime.now(timezone.utc)
        payload = {"handover_id": name, "issue": 641, "state": "queued",
                   "queued_at": (now - timedelta(minutes=5)).isoformat(),
                   "accept_deadline": (now + timedelta(minutes=10)).isoformat(),
                   "delegate_task": {"title": "Handover #641", "prompt": "finish"},
                   "requires": {"ack": f"t3-ack {name}"}, **fields}
        (self.directory / f"{name}.json").write_text(json.dumps(payload), encoding="utf-8")

    def test_lists_queued_payloads_with_age_and_time_to_fallback(self) -> None:
        self.write("ho-641-001")
        self.write("ho-641-002", state="accepted")
        self.write("ho-641-003", state="fallback")
        items = self.service.list_t3_pending()
        self.assertEqual([i["dispatch_id"] for i in items], ["ho-641-001"])
        self.assertAlmostEqual(items[0]["age_seconds"], 300, delta=5)
        self.assertAlmostEqual(items[0]["seconds_to_fallback"], 600, delta=5)
        self.assertEqual(items[0]["delegate_task"]["title"], "Handover #641")
        self.assertNotIn("path", items[0])

    def test_status_carries_the_queue(self) -> None:
        self.write("ho-641-001")
        self.assertEqual(len(self.service.status()["t3_pending"]), 1)

    def test_empty_when_nothing_is_queued(self) -> None:
        self.assertEqual(self.service.list_t3_pending(), [])

    def test_apostrophes_survive_and_buttons_do_not_embed_json(self) -> None:
        self.write("ho-641-001", delegate_task={"title": "It's", "prompt": "don't break 'quotes'"})
        item = self.service.list_t3_pending()[0]
        self.assertEqual(item["delegate_task"]["prompt"], "don't break 'quotes'")
        html = (Path(__file__).resolve().parents[2] / "scripts" / "harness_console" / "ui.html"
                ).read_text(encoding="utf-8")
        self.assertNotIn("onclick=\\'copyPickup(", html)
        self.assertIn('data-copy-kind="t3"', html)
        self.assertIn('data-copy-kind="pickup"', html)


if __name__ == "__main__":
    unittest.main()
