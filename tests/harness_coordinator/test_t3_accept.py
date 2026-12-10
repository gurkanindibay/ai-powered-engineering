"""t3 dispatch acceptance protocol: t3-ack, deferred claim transfer, timeout fallback (#641)."""
from datetime import datetime, timedelta, timezone
import json
import threading
from pathlib import Path
import tempfile
import unittest
from unittest import mock

from scripts import harness_coordinator as cli
from scripts.engineering_harness import coordinator
from tests.harness_coordinator.test_cli import call, envelope, git_repo

HANDOVER = "ho-549-001"


class T3AcceptTests(unittest.TestCase):
    def setUp(self):
        preflight = mock.patch.object(cli.coordinator, "preflight_cli", return_value=None)
        preflight.start()  # never launch a real model CLI from a test
        self.addCleanup(preflight.stop)
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.state = root / "local"
        self.repo = git_repo(root / "repo", "feature/issue-549")
        (self.state / "handovers").mkdir(parents=True)
        (self.state / "handovers" / "549-001.json").write_text(json.dumps(envelope()))
        self.payload_path = self.state / "dispatch" / "t3" / f"{HANDOVER}.json"
        self.transfers: list[list[str]] = []

    def tearDown(self):
        self.tmp.cleanup()

    def transfer(self, argv, repo):
        self.transfers.append(list(argv))
        return {"ok": True}

    def serve(self):
        with mock.patch.object(cli, "run_issue_claim", self.transfer):
            return call(["serve", "--once", "--offline", "--no-recover", "--repo", str(self.repo),
                         "--state-root", str(self.state), "--json"])

    def payload(self) -> dict:
        return json.loads(self.payload_path.read_text())

    def expire(self):
        data = self.payload()
        data["accept_deadline"] = (datetime.now(timezone.utc) - timedelta(seconds=1)).isoformat()
        self.payload_path.write_text(json.dumps(data))

    def fallback_pass(self):
        prepared = Path(self.tmp.name) / "incoming"
        prepared.mkdir(exist_ok=True)
        dispatched = []

        def fake_dispatch(decision, env, options):
            dispatched.append(decision.transport)
            return {"status": "completed", "transport": decision.transport}

        with mock.patch.object(cli.coordinator, "dispatch", fake_dispatch), \
                mock.patch.object(cli.coordinator, "prepare_worktree", return_value=prepared):
            code, out, _ = self.serve()
        return code, json.loads(out), dispatched

    def test_queue_defers_the_claim_transfer(self):
        code, out, _ = self.serve()
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out)["handled"][0]["transfer"], {"ok": True, "deferred": "t3-ack"})
        self.assertEqual(self.transfers, [])
        data = self.payload()
        self.assertEqual(data["state"], "queued")
        self.assertEqual(data["claim_transfer"][0], "transfer")
        self.assertIn("t3-ack", data["requires"]["ack"])
        code, out, _ = call(["t3-pending", "--state-root", str(self.state), "--json"])
        pending = json.loads(out)["pending"]
        self.assertEqual([p["dispatch_id"] for p in pending], [HANDOVER])
        self.assertGreater(pending[0]["seconds_to_fallback"], 0)

    def test_ack_transfers_the_claim_and_a_second_ack_is_rejected(self):
        self.serve()
        with mock.patch.object(cli, "run_issue_claim", self.transfer):
            code, _, _ = call(["t3-ack", HANDOVER, "--thread", "thr_child",
                               "--state-root", str(self.state), "--json"])
            again, _, err = call(["t3-ack", HANDOVER, "--thread", "thr_other",
                                  "--state-root", str(self.state)])
        self.assertEqual(code, 0)
        self.assertEqual(len(self.transfers), 1)
        self.assertEqual(self.payload()["state"], "accepted")
        self.assertEqual(self.payload()["thread_id"], "thr_child")
        self.assertEqual(again, 2)
        self.assertIn("already acknowledged", err)
        _, out, _ = call(["t3-pending", "--state-root", str(self.state), "--json"])
        self.assertEqual(json.loads(out)["count"], 0)

    def test_failed_transfer_leaves_the_payload_queued(self):
        self.serve()
        with mock.patch.object(cli, "run_issue_claim", lambda argv, repo: {"ok": False, "error": "owned"}):
            code, _, err = call(["t3-ack", HANDOVER, "--thread", "thr", "--state-root", str(self.state)])
        self.assertEqual(code, 2)
        self.assertIn("owned", err)
        self.assertEqual(self.payload()["state"], "queued")

    def test_nothing_falls_back_before_the_deadline(self):
        self.serve()
        _, out, dispatched = self.fallback_pass()
        self.assertEqual(out["handled"], [])
        self.assertEqual(dispatched, [])
        self.assertEqual(self.payload()["state"], "queued")

    def test_timeout_reroutes_to_cli_with_an_escalation_and_rejects_a_late_ack(self):
        self.serve()
        self.expire()
        code, out, dispatched = self.fallback_pass()
        self.assertEqual(code, 1)
        record = out["handled"][0]
        self.assertEqual(record["status"], "t3_fallback")
        self.assertNotEqual(record["fallback_transport"], "t3")
        self.assertEqual(dispatched, [record["fallback_transport"]])
        self.assertEqual(self.payload()["state"], "fallback")
        # The claim moved once, to the fallback worker, not to a t3 identity.
        self.assertEqual(len(self.transfers), 1)
        self.assertNotIn("t3", self.transfers[0][self.transfers[0].index("--to-harness") + 1])
        escalation = json.loads((self.state / "coordinator" / "escalations"
                                 / f"{HANDOVER}-t3-timeout.json").read_text())
        self.assertEqual(escalation["reason"], coordinator.T3_ACCEPT_TIMEOUT)
        self.assertIn("t3", escalation["detail"])
        self.assertIn(record["fallback_transport"], escalation["detail"])
        with mock.patch.object(cli, "run_issue_claim", self.transfer):
            late, _, err = call(["t3-ack", HANDOVER, "--thread", "thr_late",
                                 "--state-root", str(self.state)])
        self.assertEqual(late, 2)
        self.assertIn("task_cancel", err)
        self.assertEqual(len(self.transfers), 1)
        # A later pass never dispatches the handover a second time.
        _, out, dispatched = self.fallback_pass()
        self.assertEqual(dispatched, [])

    def test_timeout_without_a_fallback_target_escalates_and_stays_queued(self):
        self.serve()
        self.expire()
        parked = coordinator.Decision("park", coordinator.NO_QUALIFIED_PROVIDER, "none")
        with mock.patch.object(cli.coordinator, "decide", return_value=parked), \
                mock.patch.object(cli, "run_issue_claim", self.transfer):
            _, out, _ = call(["serve", "--once", "--offline", "--no-recover", "--repo", str(self.repo),
                              "--state-root", str(self.state), "--json"])
        self.assertEqual(json.loads(out)["handled"][0]["status"], "t3_fallback_parked")
        self.assertEqual(self.payload()["state"], "queued")
        self.assertGreater(coordinator.t3_pending(self.state)[0]["seconds_to_fallback"], 0)
        self.assertTrue((self.state / "coordinator" / "escalations"
                         / f"{HANDOVER}-t3-timeout.json").is_file())

    def test_fallback_marked_during_an_ack_cannot_also_succeed(self):
        self.serve()
        outcome = {}

        def racing_fallback():
            try:
                coordinator.t3_mark_fallback(self.state, HANDOVER, to="cli")
                outcome["fallback"] = "ok"
            except coordinator.CoordinatorError as exc:
                outcome["fallback"] = str(exc)

        def slow_transfer(argv):
            worker = threading.Thread(target=racing_fallback)
            worker.start()
            worker.join(0.3)
            outcome["blocked_during_ack"] = worker.is_alive()
            outcome["thread"] = worker
            return {"ok": True}

        coordinator.t3_ack(self.state, HANDOVER, "thr", transfer_fn=slow_transfer)
        outcome["thread"].join(5)
        self.assertTrue(outcome["blocked_during_ack"])
        self.assertIn("not queued", outcome["fallback"])
        self.assertEqual(self.payload()["state"], "accepted")

    def test_ack_attempted_while_a_fallback_holds_the_lock_is_rejected(self):
        self.serve()
        entered, release = threading.Event(), threading.Event()
        results = {}

        def hold_lock():
            with coordinator._t3_lock(self.state, HANDOVER):
                entered.set()
                release.wait(5)
                data = self.payload()
                data["state"] = "fallback"
                self.payload_path.write_text(json.dumps(data))

        def late_ack():
            try:
                coordinator.t3_ack(self.state, HANDOVER, "thr")
                results["ack"] = "ok"
            except coordinator.CoordinatorError as exc:
                results["ack"] = str(exc)

        holder = threading.Thread(target=hold_lock)
        holder.start()
        entered.wait(5)
        acker = threading.Thread(target=late_ack)
        acker.start()
        acker.join(0.3)
        self.assertTrue(acker.is_alive())
        release.set()
        holder.join(5)
        acker.join(5)
        self.assertIn("fallback", results["ack"])

    def test_invalid_envelope_at_fallback_escalates_once_and_closes_the_payload(self):
        self.serve()
        self.expire()
        (self.state / "handovers" / "549-001.json").unlink()
        _, out, _ = self.serve_raw()
        record = json.loads(out)["handled"][0]
        self.assertEqual(record["status"], "t3_fallback_invalid")
        self.assertEqual(self.payload()["state"], "invalid")
        self.assertTrue((self.state / "coordinator" / "escalations"
                         / f"{HANDOVER}-t3-timeout.json").is_file())
        code, out, _ = self.serve_raw()
        self.assertEqual(json.loads(out)["handled"], [])

    def test_invalid_fallback_counts_as_an_escalation(self):
        self.serve()
        self.expire()
        (self.state / "handovers" / "549-001.json").unlink()
        code, _, _ = self.serve_raw()
        self.assertEqual(code, 1)

    def test_deadline_extension_never_reverts_an_accepted_payload(self):
        self.serve()
        stale = self.payload()
        coordinator.t3_ack(self.state, HANDOVER, "thr")
        self.assertFalse(coordinator.t3_extend_deadline(self.state, HANDOVER, 900))
        after = self.payload()
        self.assertEqual(after["state"], "accepted")
        self.assertEqual(after["accept_deadline"], stale["accept_deadline"])

    def test_no_target_branch_extends_only_the_deadline(self):
        self.serve()
        self.expire()
        parked = coordinator.Decision("park", coordinator.NO_QUALIFIED_PROVIDER, "none")
        real = cli.coordinator.t3_extend_deadline

        def ack_then_extend(root, dispatch_id, seconds, **kw):
            coordinator.t3_ack(root, dispatch_id, "thr")  # the ack lands before the extension
            return real(root, dispatch_id, seconds, **kw)

        with mock.patch.object(cli.coordinator, "t3_fallback_decision", return_value=(None, ["cli: park"])), \
                mock.patch.object(cli.coordinator, "t3_extend_deadline", ack_then_extend):
            self.serve_raw()
        self.assertEqual(self.payload()["state"], "accepted")

    def test_execute_failure_after_fallback_is_escalated(self):
        self.serve()
        self.expire()
        with mock.patch.object(cli, "execute", side_effect=OSError("boom")):
            _, out, _ = self.serve_raw()
        self.assertEqual(json.loads(out)["handled"][0]["status"], "error")
        escalation = json.loads((self.state / "coordinator" / "escalations"
                                 / f"{HANDOVER}-t3-timeout.json").read_text())
        self.assertEqual(escalation["reason"], coordinator.DISPATCH_FAILED)

    def test_pending_sorts_by_queued_at_falling_back_to_created_at(self):
        self.serve()
        legacy = self.payload()
        legacy.update(handover_id="ho-000", created_at="2000-01-01T00:00:00+00:00")
        legacy.pop("queued_at")
        (self.state / "dispatch" / "t3" / "ho-000.json").write_text(json.dumps(legacy))
        ids = [p["dispatch_id"] for p in coordinator.t3_pending(self.state)]
        self.assertEqual(ids, ["ho-000", HANDOVER])

    def serve_raw(self):
        with mock.patch.object(cli, "run_issue_claim", self.transfer):
            return call(["serve", "--once", "--offline", "--no-recover", "--repo", str(self.repo),
                         "--state-root", str(self.state), "--json"])

    def test_accept_timeout_comes_from_the_registry(self):
        self.assertEqual(coordinator.t3_accept_timeout({"coordinator": {"t3_accept_timeout_seconds": 60}}), 60)
        self.assertEqual(coordinator.t3_accept_timeout({}), coordinator.T3_ACCEPT_TIMEOUT_DEFAULT)
        registry = coordinator.load_registry()
        self.assertEqual(coordinator.t3_accept_timeout(registry), 900)


if __name__ == "__main__":
    unittest.main()
