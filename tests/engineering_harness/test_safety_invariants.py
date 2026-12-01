"""Safety rules that the mutation catalogue showed no other test would defend.

Each test observes the rule from outside, so a later safety net that happens to
reach the same final status cannot hide the loss of the rule under test.
See config/engineering-harness/mutation-scenarios.toml.
"""
import json
from pathlib import Path
import tempfile
import time
import unittest

from scripts.engineering_harness import t3
from scripts.engineering_harness.contracts import under, validate_result
from scripts.engineering_harness.engine import Engine
from scripts.engineering_harness.routing import HarnessError
from scripts.engineering_harness.store import Store
from scripts.engineering_harness.workspace import Workspace, git
from support import FakeBackend, capabilities, policy, repository, response


class WorkerResultTests(unittest.TestCase):
    CRITERIA = {"Behavior passes regression tests": ["unit"], "Money stays decimal": ["unit"]}

    def envelope(self, role):
        return {"run_id": "r", "task_id": "t", "attempt_id": "a", "candidate": "c",
                "role": role, "acceptance": self.CRITERIA}

    def test_tester_cannot_pass_a_run_with_a_failed_criterion(self):
        envelope = self.envelope("tester")
        result = response(envelope)
        result["artifacts"]["criteria"]["Money stays decimal"] = "fail"
        with self.assertRaisesRegex(HarnessError, "every acceptance criterion"):
            validate_result(result, envelope)

    def test_product_owner_cannot_add_acceptance_criteria(self):
        envelope = self.envelope("product_owner")
        result = response(envelope)
        result["artifacts"]["acceptance_criteria"] = [*self.CRITERIA, "An extra criterion"]
        with self.assertRaisesRegex(HarnessError, "changed the operator"):
            validate_result(result, envelope)

    def test_directory_prefix_does_not_cover_a_sibling_with_the_same_name_start(self):
        self.assertTrue(under("src/value.py", "src"))
        self.assertFalse(under("src-private/value.py", "src"))

    def test_child_cannot_report_a_controller_only_status(self):
        body = {"status": "infrastructure_error", "summary": "s", "artifacts": {}, "issues": []}
        with self.assertRaisesRegex(HarnessError, "Child status"):
            t3.parse_result(f"{t3.RESULT_BEGIN}\n{json.dumps(body)}\n{t3.RESULT_END}",
                            self.envelope("developer"))

    def test_the_last_child_result_block_wins(self):
        blocks = "".join(
            f"{t3.RESULT_BEGIN}\n"
            f"{json.dumps({'status': status, 'summary': status, 'artifacts': {}, 'issues': []})}\n"
            f"{t3.RESULT_END}\n" for status in ("completed", "blocked"))
        self.assertEqual(t3.parse_result(blocks, self.envelope("developer"))["status"], "blocked")


class WorkspaceBoundaryTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.repo = repository(self.root / "repo")
        self.workspace = Workspace(self.root / "candidate")

    def create(self):
        self.workspace.create(self.repo)
        return self.workspace.head()

    def write(self, name, text="changed\n"):
        path = self.workspace.path / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def assert_rejected(self, message, allowed, protected=()):
        head = self.workspace.head()
        with self.assertRaisesRegex(HarnessError, message):
            self.workspace.integrate(list(allowed), list(protected), "worker")
        self.assertEqual(self.workspace.head(), head)

    def test_read_only_role_cannot_change_any_file(self):
        self.create()
        self.write("src/value.py")
        self.assert_rejected("outside its assignment", allowed=[])

    def test_protected_directory_covers_the_files_inside_it(self):
        self.create()
        self.write("checks/test_value.py")
        self.assert_rejected("protected checker", allowed=["checks"], protected=["checks"])

    def test_worker_cannot_hide_changes_by_editing_the_exclude_list(self):
        self.create()
        self.write("elsewhere/hidden.py")
        (self.workspace.path / ".git" / "info" / "exclude").write_text("elsewhere/\n")
        self.assert_rejected("outside its assignment", allowed=["src"])

    def test_variant_env_files_never_enter_a_worker_snapshot(self):
        (self.repo / ".env.production").write_text("PLACEHOLDER=1\n")
        git(self.repo, "add", "--all")
        git(self.repo, "commit", "--quiet", "-m", "env")
        with self.assertRaisesRegex(HarnessError, "credentials"):
            self.workspace.create(self.repo)


class RunLifecycleTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.repo = repository(self.root / "repo")
        self.store = Store(self.root / "state")
        self.addCleanup(self.store.close)
        self.policy = policy()
        self.backend = FakeBackend(self.policy)
        self.engine = Engine(self.store, lambda _: self.backend)

    def create(self):
        return self.engine.create(self.repo, "Adjust value", self.policy,
                                  capabilities=capabilities(), scope="mechanical")

    def complete_stages(self, run_id):
        for _ in range(2):
            self.assertEqual(self.engine.step(run_id), "QUEUED")

    def evidence(self, run_id, name="verification-1"):
        path = self.store.directory / "evidence" / run_id / f"{name}.json"
        return json.loads(path.read_text())

    def claim(self, run_id):
        """An active attempt without executing a worker."""
        dispatched = self.engine.t3_dispatch(run_id, capabilities())
        return self.store.attempt(dispatched["attempt_id"])

    def finish(self, attempt, status="completed", cost="0", tokens=1):
        result = {**response(attempt["envelope"]), "status": status}
        self.store.finish(attempt["id"], result, attempt["envelope"]["candidate"], cost, tokens)

    def test_every_gate_must_pass(self):
        gate = self.policy["gates"][0]
        self.policy["gates"].append({**gate, "id": "second"})
        self.policy["limits"]["max_repairs"] = 0
        run_id = self.create()
        self.backend.mode = "fail_once"
        self.complete_stages(run_id)
        self.assertEqual(self.engine.step(run_id), "BLOCKED")
        self.assertEqual([g["status"] for g in self.evidence(run_id)["gates"]], ["failed", "passed"])

    def test_evidence_records_a_source_rewriting_gate_as_failed(self):
        run_id = self.create()
        self.backend.mode = "mutate_gate"
        self.complete_stages(run_id)
        self.assertEqual(self.engine.step(run_id), "BLOCKED")
        self.assertEqual(self.evidence(run_id)["gates"][0]["status"], "failed")

    def test_gate_captures_leave_out_files_tracked_in_the_candidate(self):
        self.policy["gates"][0]["captures"] = ["src"]
        run_id = self.create()
        self.complete_stages(run_id)
        self.assertEqual(self.engine.step(run_id), "READY_FOR_REVIEW")
        self.assertEqual(self.engine.captures(run_id)["files"], [])

    def test_uncommitted_edits_stop_the_run_before_another_worker_starts(self):
        run_id = self.create()
        self.engine.step(run_id)
        calls = len(self.backend.calls)
        (self.engine.workspace(run_id).path / "src" / "value.py").write_text("VALUE = 10\n")
        self.assertEqual(self.engine.step(run_id), "BLOCKED")
        self.assertEqual(len(self.backend.calls), calls)

    def test_changes_left_by_a_failed_worker_are_not_integrated(self):
        run_id = self.create()
        before = self.store.run(run_id)["candidate"]
        self.backend.transform = lambda r: dict(r, status="blocked", issues=["Needs a decision"])
        self.assertEqual(self.engine.step(run_id), "BLOCKED")
        self.assertEqual(self.store.run(run_id)["candidate"], before)

    def test_tier_escalates_on_the_dispatch_after_two_repairs(self):
        run_id = self.create()
        self.assertEqual(self.store.run(run_id)["plan"]["complexity"], "low")
        self.store.db.execute("UPDATE tasks SET repairs=2 WHERE run_id=?", (run_id,))
        self.assertEqual(self.engine.t3_dispatch(run_id, capabilities())["tier"], "medium")

    def test_spending_above_the_reservation_blocks_the_task(self):
        run_id = self.create()
        self.finish(self.claim(run_id), cost="0.5")
        self.assertEqual(self.store.run(run_id)["status"], "BLOCKED")

    def test_completion_after_the_lease_expired_is_refused(self):
        run_id = self.create()
        attempt = self.claim(run_id)
        self.store.db.execute("UPDATE attempts SET lease=?", (time.time() - 1,))
        with self.assertRaisesRegex(HarnessError, "Late completion"):
            self.finish(attempt)

    def test_stage_cannot_be_claimed_before_its_dependencies_complete(self):
        run_id = self.create()
        second = self.store.tasks(run_id)[1]["id"]
        envelope = {"attempt_id": "early", "task_id": second,
                    "candidate": self.store.run(run_id)["candidate"]}
        with self.assertRaisesRegex(HarnessError, "dependencies"):
            self.store.claim(run_id, envelope, "0", 1)

    def test_a_code_defect_past_max_repairs_blocks_the_task(self):
        self.policy["limits"]["max_repairs"] = 1
        run_id = self.create()
        self.finish(self.claim(run_id), status="code_defect")
        self.assertEqual(self.store.run(run_id)["status"], "REPAIRING")
        self.finish(self.claim(run_id), status="code_defect")
        self.assertEqual(self.store.run(run_id)["status"], "BLOCKED")

    def test_stages_after_a_repaired_maker_run_again(self):
        run_id = self.create()
        self.complete_stages(run_id)
        self.backend.mode = "fail_once"
        self.assertEqual(self.engine.step(run_id), "REPAIRING")
        self.assertEqual([(t["status"], t["result"] is None) for t in self.store.tasks(run_id)[1:]],
                         [("PENDING", True)])

    def test_audit_detects_a_rewritten_event_body(self):
        run_id = self.create()
        self.assertTrue(self.store.audit(run_id))
        # An attacker with file access can drop the append-only trigger; the hash chain remains.
        # The newest event has no successor, so only its own hash can expose the edit.
        self.store.db.execute("DROP TRIGGER events_no_update")
        self.store.db.execute("UPDATE events SET body=? WHERE seq=(SELECT MAX(seq) FROM events)",
                              (json.dumps({"kind": "forged"}),))
        self.assertFalse(self.store.audit(run_id))
