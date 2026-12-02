"""Tests for public-safe engineering harness CI report reconciliation."""

import contextlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import scripts.engineering_harness.ci_report as ci_report
from scripts.engineering_harness.ci_report import (
    EVIDENCE_PATH,
    REPORT_SCHEMA_VERSION,
    ReportError,
    _json_file,
    missing_evidence_unit_suites,
    render_summary,
    report_exit_code,
    run_report,
    scenario_rollup,
)


class ScenarioRollupTests(unittest.TestCase):
    def setUp(self) -> None:
        self.report = {
            "schema_version": REPORT_SCHEMA_VERSION,
            "workflow": "Engineering harness",
            "run_id": "1234",
            "run_attempt": 2,
            "tested_sha": "abc123",
            "suites": [],
        }
        self.case_id = "test_engine.EngineTests.test_full_flow_integrates_and_verifies_without_touching_user_tree"
        self.evidence = {"evidence": [{"scenario": "HSC-01-01-01", "lane": "integration",
                                      "suite": "tests/engineering_harness", "case": self.case_id}]}

    def suite(self, *, cases: list[dict], expected: int | None = None, attempt: int = 2,
              sha: str = "abc123", completion: str = "complete", status: str = "passed") -> dict:
        return {
            "name": "unit:tests/engineering_harness",
            "workflow": self.report["workflow"],
            "run_id": self.report["run_id"],
            "run_attempt": attempt,
            "tested_sha": sha,
            "status": status,
            "completion": completion,
            "expected_count": len(cases) if expected is None else expected,
            "observed_count": len(cases),
            "cases": cases,
        }

    def test_required_case_passes_only_in_complete_same_run_suite(self) -> None:
        self.report["suites"] = [self.suite(cases=[{"id": self.case_id, "status": "passed"}])]
        self.assertEqual(scenario_rollup(self.report, self.evidence)[0]["status"], "passing")

    def test_failure_on_linked_case_wins_even_when_an_unrelated_case_passes(self) -> None:
        second_id = "test_engine.EngineTests.test_reserved_budget_prevents_dispatch"
        evidence = {"evidence": [
            {"scenario": "HSC-02-01-01", "lane": "integration", "suite": "tests/engineering_harness", "case": self.case_id},
            {"scenario": "HSC-02-01-01", "lane": "integration", "suite": "tests/engineering_harness", "case": second_id},
        ]}
        self.report["suites"] = [self.suite(cases=[
            {"id": self.case_id, "status": "failed"},
            {"id": second_id, "status": "passed"},
            {"id": "unrelated.test_case", "status": "passed"},
        ])]
        result = scenario_rollup(self.report, evidence)[0]
        self.assertEqual(result["status"], "failing")
        self.assertEqual(result["failed"], 1)
        self.assertEqual(result["passed"], 1)

    def test_skip_missing_zero_case_and_mixed_attempts_remain_distinct(self) -> None:
        self.report["suites"] = [self.suite(cases=[{"id": self.case_id, "status": "skipped"}])]
        self.assertEqual(scenario_rollup(self.report, self.evidence)[0]["status"], "skipped")

        self.report["suites"] = []
        self.assertEqual(scenario_rollup(self.report, self.evidence)[0]["status"], "missing_result")

        self.report["suites"] = [self.suite(cases=[], expected=0, completion="incomplete")]
        self.assertEqual(scenario_rollup(self.report, self.evidence)[0]["status"], "incomplete")

        self.report["suites"] = [self.suite(cases=[{"id": self.case_id, "status": "passed"}], attempt=1)]
        self.assertEqual(scenario_rollup(self.report, self.evidence)[0]["status"], "incomplete")

    def test_one_case_can_support_multiple_scenarios(self) -> None:
        evidence = {"evidence": [
            {"scenario": "HSC-01-01-01", "suite": "tests/engineering_harness", "case": self.case_id},
            {"scenario": "HSC-01-01-02", "suite": "tests/engineering_harness", "case": self.case_id},
        ]}
        self.report["suites"] = [self.suite(cases=[{"id": self.case_id, "status": "passed"}])]
        self.assertEqual([row["status"] for row in scenario_rollup(self.report, evidence)], ["passing", "passing"])

    def test_missing_case_in_a_complete_suite_is_an_unresolved_link(self) -> None:
        self.report["suites"] = [self.suite(cases=[{"id": "different.test_case", "status": "passed"}])]
        self.assertEqual(scenario_rollup(self.report, self.evidence)[0]["status"], "unresolved_link")

    def test_planned_live_evidence_stays_planned(self) -> None:
        evidence = {"evidence": [{"scenario": "HSC-08-01-01", "lane": "live",
                                  "suite": "operator-pilot", "case": "planned"}]}
        self.assertEqual(scenario_rollup(self.report, evidence)[0]["status"], "planned")

    def test_simulation_fixture_case_is_reconciled_by_exact_id(self) -> None:
        evidence = {"evidence": [{"scenario": "HSC-02-01-01", "lane": "integration",
                                  "suite": "coordinator-simulation", "case": "t3-429-fails-over-intra-t3"}]}
        self.report["suites"] = [{
            "name": "fixture:coordinator-simulation", "workflow": "Engineering harness",
            "run_id": "1234", "run_attempt": 2, "tested_sha": "abc123",
            "completion": "complete", "status": "passed", "cases": [
                {"id": "t3-429-fails-over-intra-t3", "status": "passed"},
                {"id": "unrelated-fixture", "status": "passed"},
            ],
        }]
        self.assertEqual(scenario_rollup(self.report, evidence)[0]["status"], "passing")


class ReportExitCodeTests(unittest.TestCase):
    @staticmethod
    def passing_report() -> dict:
        return {
            "schema_version": REPORT_SCHEMA_VERSION,
            "status": "passed",
            "workflow": "Engineering harness",
            "run_id": "1234",
            "run_attempt": 1,
            "tested_sha": "abc123",
            "catalogue_version": {"schema_version": 1, "evidence_schema_version": 1,
                                  "catalog_sha256": "a" * 64, "evidence_sha256": "b" * 64},
            "gates": [], "suites": [], "scenarios": [],
        }

    def test_failed_and_cancelled_reports_preserve_failure(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.json"
            for status in ("failed", "cancelled", "incomplete"):
                report = self.passing_report()
                report["status"] = status
                path.write_text(json.dumps(report))
                self.assertEqual(report_exit_code(path), 1)

    def test_missing_and_malformed_artifacts_fail_closed(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "missing.json"
            self.assertEqual(report_exit_code(path), 1)
            path.write_text("not-json")
            self.assertEqual(report_exit_code(path), 1)
            with self.assertRaises(ReportError):
                _json_file(path)

    def test_passing_report_requires_supported_schema(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.json"
            report = self.passing_report()
            path.write_text(json.dumps(report))
            self.assertEqual(report_exit_code(path), 0)
            report["schema_version"] = 99
            path.write_text(json.dumps(report))
            self.assertEqual(report_exit_code(path), 1)

    def test_passing_report_cannot_hide_a_missing_scenario_result(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.json"
            report = self.passing_report()
            report["scenarios"] = [{"id": "HSC-01-01-01", "status": "missing_result"}]
            path.write_text(json.dumps(report))
            self.assertEqual(report_exit_code(path), 1)

    def test_passing_report_rejects_complete_suite_count_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.json"
            report = self.passing_report()
            report["suites"] = [{
                "name": "unit:tests/example", "kind": "unittest", "lane": "integration",
                "workflow": report["workflow"], "run_id": report["run_id"],
                "run_attempt": report["run_attempt"], "tested_sha": report["tested_sha"],
                "status": "passed", "completion": "complete", "expected_count": 1,
                "observed_count": 1, "cases": [{"id": "example.Test.test_case", "status": "passed"}],
                "counts": {"failed": 1},
            }]
            path.write_text(json.dumps(report))
            self.assertEqual(report_exit_code(path), 1)


class EvidenceSuiteRegistrationTests(unittest.TestCase):
    def test_real_evidence_suites_are_all_registered_in_unit_suites(self) -> None:
        evidence = _json_file(EVIDENCE_PATH)
        self.assertEqual(missing_evidence_unit_suites(evidence), [])

    def test_missing_evidence_unit_suites_detects_unregistered_suite(self) -> None:
        evidence = {
            "evidence": [
                {"scenario": "HSC-01-01-01", "lane": "integration", "suite": "tests/engineering_harness", "case": "c1"},
                {"scenario": "HSC-02-01-01", "lane": "integration", "suite": "coordinator-simulation", "case": "c2"},
                {"scenario": "HSC-08-01-01", "lane": "live", "suite": "operator-pilot", "case": "planned"},
                {"scenario": "HSC-99-01-01", "lane": "integration", "suite": "tests/unregistered_suite", "case": "c3"},
            ]
        }
        self.assertEqual(
            missing_evidence_unit_suites(evidence, unit_suites=(("tests/engineering_harness", "integration"),)),
            ["tests/unregistered_suite"],
        )

    def test_run_report_preserves_missing_suite_error_message(self) -> None:
        self.addCleanup(setattr, ci_report, "JSON_OUTPUT", ci_report.JSON_OUTPUT)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            evidence_path = root / "evidence.json"
            evidence_path.write_text(json.dumps({
                "evidence": [
                    {"scenario": "HSC-99-01-01", "lane": "integration", "suite": "tests/unregistered_suite", "case": "c3"},
                ]
            }))
            output_dir = root / "out"
            stdout = io.StringIO()
            with mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": ""}), \
                 mock.patch.object(ci_report.signal, "signal"), \
                 mock.patch.object(ci_report, "EVIDENCE_PATH", evidence_path), \
                 mock.patch.object(ci_report, "CATALOG_PATH", root / "missing_catalog.json"), \
                 contextlib.redirect_stdout(stdout):
                exit_code = run_report(output_dir, json_output=True)
            self.assertEqual(exit_code, 2)
            report = json.loads((output_dir / "report.json").read_text())
            self.assertEqual(report["status"], "incomplete")
            self.assertEqual(report["producer_error_type"], "ReportError")
            self.assertIn("tests/unregistered_suite", report["producer_error"])
            self.assertIn("tests/unregistered_suite", stdout.getvalue())
            summary = render_summary(report)
            self.assertIn("Producer error:", summary)
            self.assertIn("tests/unregistered_suite", summary)


if __name__ == "__main__":
    unittest.main()
