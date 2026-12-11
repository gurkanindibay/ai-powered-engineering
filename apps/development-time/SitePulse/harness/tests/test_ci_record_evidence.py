"""The master-only `record-evidence` job must be able to pass every DAG task.

It never runs on a PR, so these tests catch on the PR what would otherwise only fail after merge:
a gate tool the job does not install, or an acceptance test CI can never produce evidence for.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

PROJECT_ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = PROJECT_ROOT.parents[2] / ".github" / "workflows" / "sitepulse-ci.yml"
sys.path.insert(0, str(PROJECT_ROOT / "scripts"))

import feature_traceability as ft  # noqa: E402
import unittest_json_runner  # noqa: E402
from ci_record_task_evidence import AttemptEvidence, GATE_GROUPS  # noqa: E402
from harness.loop.verification_gates import GATES, GLOBAL_GATES  # noqa: E402


def _job(name: str) -> str:
    match = re.search(rf"(?ms)^  {name}:\n(.*?)(?=^  [a-z][a-z0-9-]*:\n|\Z)", WORKFLOW.read_text(encoding="utf-8"))
    assert match, f"job {name} not found"
    return match.group(1)


class RecordEvidenceJobTools(unittest.TestCase):
    def test_no_bytecode_is_committed(self):
        """Importing a committed .pyc's source rewrites it, so the recorder sees a dirty checkout."""
        tracked = subprocess.run(["git", "ls-files", "--", "*.pyc"], cwd=PROJECT_ROOT.parents[2],
                                 capture_output=True, text=True, check=True).stdout.split()
        self.assertEqual(tracked, [])

    def test_native_gate_jobs_install_the_same_nextest(self):
        pins = {job: re.findall(r"tool: (cargo-nextest@\S+)", _job(job))
                for job in ("rust", "flutter")}
        self.assertTrue(pins["rust"])
        self.assertEqual(pins["flutter"], pins["rust"], pins)

    def test_reuses_gate_artifacts_without_starting_a_test_environment(self):
        job = _job("record-evidence")
        self.assertIn("sitepulse-suite-*-attempt-${{ github.run_attempt }}", job)
        self.assertIn("scripts/ci_record_task_evidence.py", job)
        self.assertNotRegex(job, r"services:|rust-toolchain|flutter-action|run_tests.py")
        dag = json.loads((PROJECT_ROOT / ".specify/tasks/task-dag.json").read_text(encoding="utf-8"))
        task_gates = set(GLOBAL_GATES).union(*(task.get("gates", []) for task in dag["tasks"]))
        producer_gates = set().union(*(GATE_GROUPS[group] for group in ("lint", "rust", "flutter", "final")))
        self.assertEqual(task_gates - producer_gates, set())

    def test_runs_on_the_same_python_as_the_gate_jobs(self):
        pattern = r'python-version: "([^"]+)"'
        self.assertEqual(re.findall(pattern, _job("record-evidence")), re.findall(pattern, _job("lint")))

    def test_pages_build_job_consumes_evidence_and_deploys_under_its_lock(self):
        evidence_job = _job("record-evidence")
        pages_job = _job("build-pages")
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("name: sitepulse-evidence", evidence_job)
        self.assertRegex(pages_job, r"(?m)^    needs: .*record-evidence")
        self.assertIn("always()", pages_job)
        self.assertIn("!cancelled()", pages_job)
        self.assertNotRegex(pages_job, r"needs\[['\"]record-evidence['\"]\]\.result\s*==\s*['\"]success")
        self.assertIn("name: sitepulse-evidence", pages_job)
        self.assertIn("--task-evidence-dir", pages_job)
        self.assertIn("group: pages-archive-writer", pages_job)
        self.assertIn("actions/deploy-pages@", pages_job)
        self.assertIn("verify-remote", pages_job)
        self.assertNotRegex(workflow, r"(?m)^  deploy-pages:\n")

    def test_rust_job_validates_fully_qualified_lib_ids_after_building_tests(self):
        rust_job = _job("rust")
        build = rust_job.index("scripts/run_tests.py --group rust")
        inventory = rust_job.index("cargo nextest list")
        validator = rust_job.index("validate_rust_acceptance_ids.py")
        self.assertLess(build, inventory)
        self.assertLess(inventory, validator)
        inventory_command = rust_job[inventory:validator]
        for option in ("--workspace", "--locked", "--profile ci", "--features e2e", "--lib", "--message-format json"):
            self.assertIn(option, inventory_command)


class ScenarioAcceptanceTestsAreRecordableInCi(unittest.TestCase):
    def test_every_scenario_gate_can_get_a_ci_execution_record(self):
        """A `scenario:` gate reads CI's execution history, which only the browser lanes write."""
        catalogue = ft.load_catalogue()
        scenarios = {s.id: s for s in catalogue.scenarios}
        dag = json.loads((PROJECT_ROOT / ".specify" / "tasks" / "task-dag.json").read_text(encoding="utf-8"))
        unrecordable = []
        for task in dag["tasks"]:
            for test_id in task.get("acceptance_tests", []):
                if not test_id.startswith("scenario:"):
                    continue
                scenario = scenarios[test_id.removeprefix("scenario:")]
                browser = scenario.mode == "gherkin" or any(
                    link["file"].startswith("e2e/") for link in catalogue.links.get(scenario.id, []))
                if scenario.mode == "pending" or not browser:
                    unrecordable.append(f"{task['id']} {test_id}")
        self.assertEqual(unrecordable, [], "name the covering test directly (flutter:/rust:/system:) instead")


class NamedAcceptanceTestsExist(unittest.TestCase):
    def test_rust_and_flutter_acceptance_tests_name_tests_that_exist(self):
        """A renamed test otherwise fails its task only in the post-merge recording."""
        backend = PROJECT_ROOT / "backend"
        dag = json.loads((PROJECT_ROOT / ".specify" / "tasks" / "task-dag.json").read_text(encoding="utf-8"))
        missing = []
        for task in dag["tasks"]:
            for test_id in task.get("acceptance_tests", []):
                if test_id.startswith("rust:"):
                    target, name = test_id.removeprefix("rust:").split("::", 1)
                    # `lib` tests live anywhere under src/; any other target is a module of the `it` crate.
                    sources = (list((backend / "src").rglob("*.rs")) if target == "lib"
                               else [backend / "tests" / "it" / f"{target}.rs"])
                    pattern = rf"\bfn\s+{re.escape(name.split('::')[-1])}\b"
                    if not any(path.is_file() and re.search(pattern, path.read_text(encoding="utf-8"))
                               for path in sources):
                        missing.append(f"{task['id']} {test_id}")
                if test_id.startswith("flutter:") and not (PROJECT_ROOT / "flutter" / test_id[8:]).is_file():
                    missing.append(f"{task['id']} {test_id}")
        self.assertEqual(missing, [])

    def test_task06_dues_ledger_acceptance_uses_the_current_library_module_path(self):
        dag = json.loads((PROJECT_ROOT / ".specify" / "tasks" / "task-dag.json").read_text(encoding="utf-8"))
        task = next(task for task in dag["tasks"] if task["id"] == "task-06")
        self.assertIn(
            "rust:lib::domain::dues_ledger::tests::payment_records_paid_amounts_and_never_reduces_the_debt",
            task["acceptance_tests"],
        )


class AttemptEvidenceTests(unittest.TestCase):
    def test_acceptance_requires_exact_cases_and_complete_current_attempt(self):
        identity = {"run_id": "100", "attempt": "2", "commit": "a" * 40}
        requested = ["rust:lib::domain::checks::pass", "rust:lib::other::checks::pass",
                     "rust:it_tests::skip", "scenario:SC-01-01-01"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            producer = root / "sitepulse-suite-rust-attempt-2"
            gates = producer / "gates"
            gates.mkdir(parents=True)
            metadata = {**identity, "job": "rust", "job_result": "success"}
            (producer / "producer.json").write_text(json.dumps(metadata), encoding="utf-8")
            browser = root / "current-scenarios.json"
            browser.write_text(json.dumps({**identity, "attempt": "1", "scenarios": {"SC-01-01-01": "PASS"}}),
                               encoding="utf-8")
            cases = [
                {"native_id": "sitepulse-backend::domain::checks::pass", "status": "passed"},
                {"native_id": "sitepulse-backend::it::it_tests::skip", "status": "skipped"},
            ]
            for index, spec in enumerate(GATES["rust-test"], 1):
                (gates / f"rust-test-{index}.json").write_text(json.dumps({
                    "schema_version": 1, "gate": "rust-test", "command_index": index, "argv": spec.argv,
                    "cwd": spec.cwd, "passed": True, "exit_code": 0, "timed_out": False, "duration_s": 1,
                    "cases": cases, "native_case_count": len(cases), "adapter_case_count": len(cases),
                    "native_runner_totals": {"total": len(cases)}, "runner_errors": [],
                }), encoding="utf-8")
            evidence = AttemptEvidence(root, browser, identity)
            self.assertEqual([r.passed for r in evidence.run_acceptance(requested, root).values()],
                             [True, False, False, False])
            (gates / "rust-test-2.json").unlink()
            evidence = AttemptEvidence(root, browser, identity)
            self.assertFalse(evidence.run_gate("rust-test", root).passed)
            self.assertFalse(evidence.run_acceptance(requested, root)[requested[0]].passed)


class NestedDiscovery(unittest.TestCase):
    def test_json_runner_does_not_reuse_the_shared_loader(self):
        """On Python 3.12.3 the shared loader keeps the outer run's top-level directory."""
        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch.object(unittest.defaultTestLoader, "discover", side_effect=AssertionError("shared")):
            code = unittest_json_runner.main(["-s", tmp, "--json-output", str(Path(tmp) / "results.json")])
        self.assertEqual(code, 0)


if __name__ == "__main__":
    unittest.main()
