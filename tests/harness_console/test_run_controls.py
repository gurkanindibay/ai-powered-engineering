"""Command receipts and the run/issue detail view (#622)."""
from __future__ import annotations

from typing import Any
import unittest
from unittest.mock import patch

from scripts.harness_console.store import ConsoleError
from tests.harness_console.fixtures import SyntheticHarnessEnv


class RunControlsTests(unittest.TestCase):
    def setUp(self) -> None:
        self.env = SyntheticHarnessEnv()
        self.service = self.env.make_service()

    def tearDown(self) -> None:
        self.service.close()
        self.env.cleanup()

    def receipt(self, command_id: str) -> dict[str, Any]:
        return next(r for r in self.service.command_receipts(limit=50) if r["command_id"] == command_id)

    def test_queued_command_is_pending_until_the_coordinator_acknowledges_it(self) -> None:
        command_id = self.service.steer(issue=550, note="Keep decimal strings")["command"]["command_id"]
        pending = self.receipt(command_id)
        self.assertEqual(pending["state"], "pending")
        self.assertIsNotNone(pending["accepted_at"])
        self.assertIsNone(pending["acknowledged_at"])
        self.assertIsNone(pending["observed"])

        self.service.store.acknowledge(command_id, status="applied", result={"handover_id": "ho-1"})
        acknowledged = self.receipt(command_id)
        self.assertEqual((acknowledged["state"], acknowledged["acknowledged_by"]), ("acknowledged", "coordinator"))
        # Acknowledged is not yet an observed outcome: the note is still unconsumed.
        self.assertIsNone(acknowledged["observed"])

        notes = self.service.store.pending_steering(issue=550)
        self.service.store.mark_steering_consumed([int(n["id"]) for n in notes])
        self.assertIn("delivered", self.receipt(command_id)["observed"])

    def test_handover_outcome_comes_from_the_coordinator_result(self) -> None:
        command_id = self.service.handover(to="codex", issue=550)["command"]["command_id"]
        self.assertIsNone(self.receipt(command_id)["observed"])
        self.service.store.acknowledge(command_id, result={"handover_id": "ho-550-001", "status": "dispatched"})
        self.assertEqual(self.receipt(command_id)["observed"], "checkpoint ho-550-001 was dispatched")

    def test_failed_command_keeps_its_reason(self) -> None:
        command_id = self.service.pause(issue=550)["command"]["command_id"]
        self.service.store.acknowledge(command_id, status="failed", result={"error": "worker did not respond"})
        for _ in range(2):
            receipt = self.receipt(command_id)
            self.assertEqual((receipt["state"], receipt["failure_reason"]), ("failed", "worker did not respond"))
        detail = self.service.work_detail(issue=550)
        self.assertEqual(detail["receipts"][0]["failure_reason"], "worker did not respond")

    def test_console_side_actions_are_not_left_pending(self) -> None:
        self.service.store.enqueue(command="provider_check", target_type="provider", target_id="claude",
                                   payload={"outcome": "failed", "error": "probe timed out"})
        receipt = self.service.command_receipts(limit=1)[0]
        self.assertEqual((receipt["state"], receipt["failure_reason"]), ("failed", "probe timed out"))

    def test_pause_and_resume_report_the_state_they_left(self) -> None:
        paused = self.service.pause(issue=550)["command"]["command_id"]
        self.assertEqual(self.receipt(paused)["observed"], "this pause is in force")
        resumed = self.service.resume(issue=550)["command"]["command_id"]
        self.assertEqual(self.receipt(paused)["observed"], "this pause is no longer in force")
        self.assertEqual(self.receipt(resumed)["observed"], "this scope has no pause of its own")

    def test_issue_detail_shows_scope_checkpoint_and_destinations(self) -> None:
        self.service.steer(issue=550, note="note for 550")
        self.service.steer(issue=551, note="note for another issue")
        detail = self.service.work_detail(issue=550)
        self.assertEqual(detail["scope"], "issue #550")
        self.assertEqual(detail["checkpoint"]["issue"], 550)
        self.assertIn("codex", {d["name"] for d in detail["destinations"]})
        self.assertEqual([n["note"] for n in detail["pending_steering"]], ["note for 550"])
        self.assertEqual({r["target_id"] for r in detail["receipts"]}, {"550"})

    def test_detail_says_when_a_wider_pause_holds_the_scope(self) -> None:
        self.service.pause(all_scopes=True)
        detail = self.service.work_detail(run_id=self.env.run_id)
        self.assertEqual(detail["scope"], f"run {self.env.run_id}")
        self.assertEqual(detail["pause"]["scope_key"], "all")
        self.assertFalse(detail["pause_is_own_scope"])

    def test_detail_requires_exactly_one_known_target(self) -> None:
        for kwargs in ({}, {"issue": 550, "run_id": self.env.run_id}, {"run_id": "missing"}):
            with self.assertRaises(ConsoleError):
                self.service.work_detail(**kwargs)

    def test_existing_validation_still_applies(self) -> None:
        with self.assertRaisesRegex(ConsoleError, "non-empty"):
            self.service.steer(issue=550, note="  ")
        with patch.object(self.service, "_assert_provider_not_exhausted", side_effect=ConsoleError("exhausted")):
            with self.assertRaisesRegex(ConsoleError, "exhausted"):
                self.service.handover(to="codex", issue=550)
        self.assertEqual(self.service.command_receipts(), [])


if __name__ == "__main__":
    unittest.main()
