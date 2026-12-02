#!/usr/bin/env python3
"""Produce a versioned, case-level report for engineering harness CI."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUTPUT = ROOT / "artifacts/engineering-harness"
CATALOG_PATH = ROOT / "specs/engineering-harness/catalog.json"
EVIDENCE_PATH = ROOT / "specs/engineering-harness/evidence.json"
ROUTING_PATH = ROOT / "config/engineering-harness/routing-cases.json"
COORDINATOR_PATH = ROOT / "config/engineering-harness/coordinator-scenarios.json"
REPORT_SCHEMA_VERSION = 1
UNIT_SUITES = (
    ("tests/engineering_harness", "integration"),
    ("tests/issue_claim", "integration"),
    ("tests/handover", "integration"),
    ("tests/harness_coordinator", "integration"),
    ("tests/harness_console", "integration"),
    ("tests/harness_stack", "integration"),
    ("tests/harness_mcp_register", "integration"),
    ("tests/token_guard", "deterministic"),
    ("tests/cargo_target_pool", "integration"),
    ("tests/cleanup_unused_worktrees", "integration"),
    ("tests/review_bot", "integration"),
    ("tests/pr_review_queue", "integration"),
    ("tests/pr_review_watch", "integration"),
    ("tests/token_tracker", "integration"),
    ("apps/development-time/SitePulse/harness/tests", "adapter"),
)
ROUTING_FIXTURE_SUITE = "routing-evaluation"
COORDINATOR_FIXTURE_SUITE = "coordinator-simulation"
FIXTURE_SUITES = frozenset({ROUTING_FIXTURE_SUITE, COORDINATOR_FIXTURE_SUITE})


def missing_evidence_unit_suites(
    evidence: dict[str, Any],
    unit_suites: tuple[tuple[str, str], ...] = UNIT_SUITES,
) -> list[str]:
    """Return evidence suites that neither run as fixtures nor appear in UNIT_SUITES."""
    registered = {suite for suite, _lane in unit_suites}
    missing: list[str] = []
    for item in evidence.get("evidence", []):
        if item.get("case") == "planned" or item.get("lane") == "live":
            continue
        suite = item.get("suite")
        if not isinstance(suite, str) or not suite:
            continue
        if suite in FIXTURE_SUITES or suite in registered or suite in missing:
            continue
        missing.append(suite)
    return sorted(missing)


class ReportError(ValueError):
    """Raised for invalid or incomplete report input."""


class RunCancelled(Exception):
    """Raised when the workflow runner is asked to stop gracefully."""


def _atomic_json(path: Path, value: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, delete=False) as stream:
        json.dump(value, stream, indent=2, sort_keys=True)
        stream.write("\n")
        temporary = Path(stream.name)
    temporary.replace(path)


def _json_file(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise ReportError(f"cannot read {path}: {error.__class__.__name__}") from error
    if not isinstance(value, dict):
        raise ReportError(f"{path} must contain an object")
    return value


def _json_value(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise ReportError(f"cannot read {path}: {error.__class__.__name__}") from error


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _metadata() -> dict[str, Any]:
    try:
        catalog = _json_file(CATALOG_PATH)
        catalog_version = catalog.get("schema_version")
        catalog_hash = _sha256(CATALOG_PATH)
    except (ReportError, OSError):
        catalog_version = None
        catalog_hash = None
    try:
        evidence = _json_file(EVIDENCE_PATH)
        evidence_version = evidence.get("schema_version")
        evidence_hash = _sha256(EVIDENCE_PATH)
    except (ReportError, OSError):
        evidence_version = None
        evidence_hash = None
    attempt_text = os.environ.get("GITHUB_RUN_ATTEMPT", "1")
    try:
        attempt = int(attempt_text)
    except ValueError:
        attempt = 0
    revision = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True, check=False)
    tested_sha = revision.stdout.strip() if revision.returncode == 0 else os.environ.get("GITHUB_SHA", "local")
    return {
        "workflow": os.environ.get("GITHUB_WORKFLOW", "local"),
        "run_id": os.environ.get("GITHUB_RUN_ID", "local"),
        "run_attempt": attempt,
        "tested_sha": tested_sha,
        "catalogue_version": {
            "schema_version": catalog_version,
            "evidence_schema_version": evidence_version,
            "catalog_sha256": catalog_hash,
            "evidence_sha256": evidence_hash,
        },
    }


def _case_statuses(cases: list[dict[str, Any]]) -> dict[str, int]:
    totals: dict[str, int] = {}
    for case in cases:
        status = str(case.get("status", "unknown"))
        totals[status] = totals.get(status, 0) + 1
    return totals


def scenario_rollup(report: dict[str, Any], evidence: dict[str, Any]) -> list[dict[str, Any]]:
    """Resolve named required cases using only complete, same-run suite results."""
    suites: dict[str, dict[str, Any]] = {}
    for suite in report.get("suites", []):
        if isinstance(suite, dict) and isinstance(suite.get("name"), str):
            suites[suite["name"]] = suite
    grouped: dict[str, list[dict[str, Any]]] = {}
    for row in evidence.get("evidence", []):
        if isinstance(row, dict) and isinstance(row.get("scenario"), str):
            grouped.setdefault(row["scenario"], []).append(row)

    rollups: list[dict[str, Any]] = []
    for scenario_id, rows in sorted(grouped.items()):
        required = [row for row in rows if row.get("role") != "supporting"]
        if not required or all(row.get("case") == "planned" for row in required):
            state = "planned"
            passed = failed = skipped = missing = incomplete = unresolved = 0
        else:
            passed = failed = skipped = missing = incomplete = unresolved = 0
            for row in required:
                if row.get("case") == "planned":
                    missing += 1
                    continue
                suite_name = f"fixture:{row['suite']}" if row.get("suite") == "coordinator-simulation" else f"unit:{row['suite']}"
                suite = suites.get(suite_name)
                if suite is None:
                    missing += 1
                    continue
                if not same_run(report, suite) or suite.get("completion") != "complete":
                    incomplete += 1
                    continue
                matched = [case for case in suite.get("cases", []) if case.get("id") == row.get("case")]
                if not matched:
                    if suite.get("completion") == "complete":
                        unresolved += 1
                    else:
                        missing += 1
                elif any(case.get("status") in {"failed", "error", "unexpected_success"} for case in matched):
                    failed += 1
                elif any(case.get("status") == "skipped" for case in matched):
                    skipped += 1
                elif all(case.get("status") == "passed" for case in matched):
                    passed += 1
                else:
                    incomplete += 1
            if failed:
                state = "failing"
            elif missing:
                state = "missing_result"
            elif unresolved:
                state = "unresolved_link"
            elif incomplete:
                state = "incomplete"
            elif skipped:
                state = "skipped"
            elif passed == len(required):
                state = "passing"
            else:
                state = "incomplete"
        rollups.append({
            "id": scenario_id,
            "status": state,
            "required_count": len(required),
            "passed": passed,
            "failed": failed,
            "skipped": skipped,
            "missing": missing,
            "incomplete": incomplete,
            "unresolved": unresolved,
        })
    return rollups


def same_run(report: dict[str, Any], suite: dict[str, Any]) -> bool:
    return all(suite.get(key) == report.get(key) for key in ("workflow", "run_id", "run_attempt", "tested_sha"))


class _JsonTestResult(unittest.TextTestResult):
    """Verbose unittest result that persists safe case IDs and durations."""

    def __init__(self, *args: Any, report_path: Path, report: dict[str, Any], **kwargs: Any) -> None:
        super().__init__(*args, **kwargs)
        self.report_path = report_path
        self.report = report
        self.started_at: dict[int, float] = {}
        self.outcomes: dict[int, str] = {}

    def startTest(self, test: unittest.case.TestCase) -> None:
        self.started_at[id(test)] = time.monotonic()
        self.outcomes[id(test)] = "passed"
        super().startTest(test)

    def _outcome(self, test: unittest.case.TestCase, status: str) -> None:
        self.outcomes[id(test)] = status

    def addFailure(self, test: unittest.case.TestCase, err: Any) -> None:
        self._outcome(test, "failed")
        super().addFailure(test, err)

    def addError(self, test: unittest.case.TestCase, err: Any) -> None:
        self._outcome(test, "error")
        super().addError(test, err)

    def addSkip(self, test: unittest.case.TestCase, reason: str) -> None:
        self._outcome(test, "skipped")
        super().addSkip(test, reason)

    def addExpectedFailure(self, test: unittest.case.TestCase, err: Any) -> None:
        self._outcome(test, "expected_failure")
        super().addExpectedFailure(test, err)

    def addUnexpectedSuccess(self, test: unittest.case.TestCase) -> None:
        self._outcome(test, "unexpected_success")
        super().addUnexpectedSuccess(test)

    def addSubTest(self, test: unittest.case.TestCase, subtest: unittest.case.TestCase, err: Any) -> None:
        if err is not None:
            self._outcome(test, "failed")
        super().addSubTest(test, subtest, err)

    def stopTest(self, test: unittest.case.TestCase) -> None:
        elapsed = time.monotonic() - self.started_at.pop(id(test), time.monotonic())
        self.report["cases"].append({"id": test.id(), "status": self.outcomes.pop(id(test), "error"),
                                     "duration_seconds": round(elapsed, 6)})
        self.report["observed_count"] = len(self.report["cases"])
        self.report["counts"] = _case_statuses(self.report["cases"])
        _atomic_json(self.report_path, self.report)
        super().stopTest(test)


class _JsonTextRunner(unittest.TextTestRunner):
    resultclass = _JsonTestResult

    def __init__(self, *args: Any, report_path: Path, report: dict[str, Any], **kwargs: Any) -> None:
        self._report_path = report_path
        self._report = report
        super().__init__(*args, **kwargs)

    def _makeResult(self) -> _JsonTestResult:
        return self.resultclass(self.stream, self.descriptions, self.verbosity,
                                report_path=self._report_path, report=self._report)


def unit_worker(suite_name: str, lane: str, output_path: Path) -> int:
    suite_path = ROOT / suite_name
    start = time.monotonic()
    base = {"schema_version": REPORT_SCHEMA_VERSION, **_metadata(),
            "name": f"unit:{suite_name}", "kind": "unittest", "suite": suite_name, "lane": lane,
            "status": "running", "completion": "incomplete", "expected_count": 0,
            "observed_count": 0, "cases": [], "counts": {}, "duration_seconds": None}
    _atomic_json(output_path, base)
    try:
        if not suite_path.is_dir():
            raise ReportError("suite directory is missing")
        suite_dir = str(suite_path)
        if suite_dir not in sys.path:
            sys.path.insert(0, suite_dir)
        os.chdir(ROOT)
        tests = unittest.defaultTestLoader.discover(suite_dir, top_level_dir=suite_dir)
        base["expected_count"] = tests.countTestCases()
        _atomic_json(output_path, base)
        runner = _JsonTextRunner(stream=sys.stderr, verbosity=2, report_path=output_path, report=base)
        result = runner.run(tests)
        base["duration_seconds"] = round(time.monotonic() - start, 6)
        base["observed_count"] = len(base["cases"])
        base["completion"] = "complete" if base["expected_count"] > 0 and base["observed_count"] == base["expected_count"] else "incomplete"
        base["counts"] = _case_statuses(base["cases"])
        base["status"] = "passed" if result.wasSuccessful() and base["completion"] == "complete" else "failed"
        base["exit_code"] = 0 if result.wasSuccessful() and base["completion"] == "complete" else 1
    except BaseException as error:
        base["duration_seconds"] = round(time.monotonic() - start, 6)
        base["completion"] = "incomplete"
        base["status"] = "incomplete"
        base["error_type"] = error.__class__.__name__
        base["exit_code"] = 2
    _atomic_json(output_path, base)
    return int(base["exit_code"])


ACTIVE_PROCESS: subprocess.Popen[str] | None = None
JSON_OUTPUT = False


def _signal_handler(signum: int, _frame: Any) -> None:
    raise RunCancelled(f"signal {signum}")


def _run_process(command: list[str], *, env: dict[str, str] | None = None) -> tuple[int, str, float]:
    global ACTIVE_PROCESS
    start = time.monotonic()
    try:
        ACTIVE_PROCESS = subprocess.Popen(command, cwd=ROOT, env=env, text=True,
                                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    except OSError as error:
        print(f"Could not start CI producer ({error.__class__.__name__}).", file=sys.stderr, flush=True)
        return 127, "", round(time.monotonic() - start, 6)
    try:
        output, _ = ACTIVE_PROCESS.communicate()
    except RunCancelled:
        process = ACTIVE_PROCESS
        if process is not None:
            try:
                process.terminate()
            except OSError:
                pass
            try:
                output, _ = process.communicate(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                output, _ = process.communicate()
        raise
    finally:
        code = ACTIVE_PROCESS.returncode
        ACTIVE_PROCESS = None
    if output and not JSON_OUTPUT:
        print(output, end="" if output.endswith("\n") else "\n", flush=True)
    return int(code if code is not None else 2), output, round(time.monotonic() - start, 6)


def _base_record(report: dict[str, Any], name: str, kind: str, lane: str) -> dict[str, Any]:
    return {key: report[key] for key in ("workflow", "run_id", "run_attempt", "tested_sha")} | {
        "name": name, "kind": kind, "lane": lane, "status": "running", "completion": "incomplete",
        "expected_count": 0, "observed_count": 0, "cases": [], "duration_seconds": None,
    }


def _save_report(path: Path, report: dict[str, Any], evidence: dict[str, Any]) -> None:
    report["scenarios"] = scenario_rollup(report, evidence)
    all_records = report["gates"] + report["suites"]
    if report.get("status") in {"cancelled", "incomplete"}:
        pass
    elif (any(item.get("status") != "passed" or item.get("completion", "complete") != "complete" for item in all_records)
          or any(item.get("status") in {"failing", "missing_result", "incomplete", "unresolved_link"} for item in report["scenarios"])):
        report["status"] = "failed"
    else:
        report["status"] = "passed"
    _atomic_json(path, report)


def _record_gate(report: dict[str, Any], output: Path, evidence: dict[str, Any], name: str,
                 command: list[str], env: dict[str, str] | None = None) -> dict[str, Any]:
    record = _base_record(report, name, "gate", "container" if name.startswith(("container-", "docker-")) else "deterministic")
    record["expected_count"] = 1
    report["gates"].append(record)
    _atomic_json(output, report)
    code, _captured, duration = _run_process(command, env=env)
    record.update({"observed_count": 1, "completion": "complete", "duration_seconds": duration,
                   "exit_code": code, "status": "passed" if code == 0 else "failed"})
    _save_report(output, report, evidence)
    return record


def _record_case_gate(report: dict[str, Any], output: Path, evidence: dict[str, Any],
                      suite: dict[str, Any], case_id: str, name: str) -> None:
    case = next((row for row in suite.get("cases", []) if row.get("id") == case_id), None)
    status = case.get("status") if case else "incomplete"
    mapped = {"passed": "passed", "failed": "failed", "error": "failed", "skipped": "skipped"}
    gate = _base_record(report, name, "gate", "container")
    gate.update({"expected_count": 1, "observed_count": int(case is not None),
                 "completion": "complete" if case else "incomplete",
                 "status": mapped.get(status, "incomplete"),
                 "duration_seconds": case.get("duration_seconds") if case else None,
                 "case_id": case_id})
    report["gates"].append(gate)
    _save_report(output, report, evidence)


def _record_unit(report: dict[str, Any], report_path: Path, work_dir: Path, evidence: dict[str, Any],
                 suite: str, lane: str, env: dict[str, str]) -> dict[str, Any]:
    safe_name = suite.replace("/", "__")
    case_path = work_dir / "suites" / f"{safe_name}.json"
    case_path.parent.mkdir(parents=True, exist_ok=True)
    record = _base_record(report, f"unit:{suite}", "unittest", lane)
    record["suite"] = suite
    report["suites"].append(record)
    _save_report(report_path, report, evidence)
    _atomic_json(case_path, {"name": record["name"], "status": "running", "completion": "incomplete",
                             "expected_count": 0, "observed_count": 0, "cases": []})
    command = [sys.executable, "-m", "scripts.engineering_harness.ci_report", "unit-worker",
               "--suite", suite, "--lane", lane, "--output", str(case_path)]
    try:
        code, _captured, duration = _run_process(command, env=env)
    except RunCancelled:
        try:
            worker = _json_file(case_path)
        except ReportError:
            worker = {}
        cases = worker.get("cases", []) if isinstance(worker.get("cases"), list) else []
        record.update({"expected_count": worker.get("expected_count", 0),
                       "observed_count": len(cases), "cases": cases,
                       "counts": _case_statuses(cases), "completion": "incomplete",
                       "status": "incomplete", "duration_seconds": worker.get("duration_seconds"),
                       "exit_code": 130})
        raise
    try:
        worker = _json_file(case_path)
    except ReportError:
        worker = {}
    cases = worker.get("cases", []) if isinstance(worker.get("cases"), list) else []
    completion = worker.get("completion")
    if completion != "complete":
        completion = "incomplete"
    status = "passed" if code == 0 and worker.get("status") == "passed" and completion == "complete" else "failed" if completion == "complete" else "incomplete"
    record.update({"expected_count": worker.get("expected_count", 0), "observed_count": worker.get("observed_count", len(cases)),
                   "cases": cases, "counts": _case_statuses(cases), "duration_seconds": duration,
                   "completion": completion, "status": status, "exit_code": code})
    if worker.get("error_type"):
        record["error_type"] = worker["error_type"]
    _save_report(report_path, report, evidence)
    return record


def _record_fixture(report: dict[str, Any], report_path: Path, evidence: dict[str, Any], *,
                    name: str, lane: str, expected_ids: list[str], command: list[str],
                    result_field: str, id_field: str, pass_field: str) -> dict[str, Any]:
    record = _base_record(report, f"fixture:{name}", "fixture", lane)
    record["suite"] = name
    record["expected_count"] = len(expected_ids)
    report["suites"].append(record)
    _save_report(report_path, report, evidence)
    code, output, duration = _run_process(command)
    try:
        payload = json.loads(output)
    except json.JSONDecodeError:
        payload = None
    rows = payload.get(result_field) if isinstance(payload, dict) else None
    cases: list[dict[str, Any]] = []
    if isinstance(rows, list):
        for row in rows:
            if not isinstance(row, dict) or not isinstance(row.get(id_field), str):
                continue
            cases.append({"id": row[id_field], "status": "passed" if row.get(pass_field) is True else "failed",
                          "duration_seconds": None})
    record["cases"] = cases
    record["observed_count"] = len(cases)
    record["completion"] = "complete" if expected_ids and len(cases) == len(expected_ids) and {case["id"] for case in cases} == set(expected_ids) else "incomplete"
    record["counts"] = _case_statuses(cases)
    record["duration_seconds"] = duration
    record["exit_code"] = code
    record["status"] = "passed" if code == 0 and record["completion"] == "complete" and all(case["status"] == "passed" for case in cases) else "failed" if record["completion"] == "complete" else "incomplete"
    _save_report(report_path, report, evidence)
    return record


def render_summary(report: dict[str, Any]) -> str:
    lines = ["# Engineering harness CI evidence", "",
             f"- Workflow: `{report.get('workflow')}` / run `{report.get('run_id')}` attempt `{report.get('run_attempt')}`",
             f"- Tested SHA: `{report.get('tested_sha')}`",
             f"- Report schema: `{report.get('schema_version')}`",
             f"- Catalogue/evidence schema: `{report.get('catalogue_version', {}).get('schema_version')}` / `{report.get('catalogue_version', {}).get('evidence_schema_version')}`",
             f"- Report status: **{report.get('status', 'incomplete')}**", "",
             "| Suite or gate | Status | Cases | Duration (s) |", "|---|---:|---:|---:|"]
    for row in report.get("gates", []) + report.get("suites", []):
        counts = row.get("counts", {})
        case_text = f"{row.get('observed_count', 0)}/{row.get('expected_count', 0)}"
        if counts:
            case_text += " (" + ", ".join(f"{name}: {count}" for name, count in sorted(counts.items())) + ")"
        duration = row.get("duration_seconds")
        lines.append(f"| `{row.get('name')}` | {row.get('status')} / {row.get('completion', 'complete')} | {case_text} | {duration if duration is not None else '—'} |")
    lines.extend(["", "## Acceptance scenario rollup", "", "| Scenario | Status | Required evidence |", "|---|---:|---:|"])
    for item in report.get("scenarios", []):
        count = item.get("required_count", 0)
        done = item.get("passed", 0)
        lines.append(f"| `{item['id']}` | {item['status']} | {done}/{count} passed |")
    nonpassing = [case for suite in report.get("suites", []) for case in suite.get("cases", [])
                  if case.get("status") != "passed"]
    lines.extend(["", "## Non-passing cases", ""])
    if nonpassing:
        lines.extend(f"- `{case.get('id')}`: {case.get('status')}" for case in nonpassing)
    else:
        lines.append("No failed, errored, skipped, or expected-failure cases.")
    lines.append("")
    return "\n".join(lines)


def write_summary(report: dict[str, Any]) -> None:
    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path:
        with Path(summary_path).open("a", encoding="utf-8") as stream:
            stream.write(render_summary(report))


def run_report(output_dir: Path, *, json_output: bool = False) -> int:
    global JSON_OUTPUT
    JSON_OUTPUT = json_output
    output_dir = output_dir if output_dir.is_absolute() else ROOT / output_dir
    report_path = output_dir / "report.json"
    try:
        evidence = _json_file(EVIDENCE_PATH)
    except ReportError:
        evidence = {"evidence": []}
    metadata = _metadata()
    report: dict[str, Any] = {"schema_version": REPORT_SCHEMA_VERSION, **metadata,
                              "status": "running", "gates": [], "suites": [], "scenarios": []}
    _atomic_json(report_path, report)
    for signum in (signal.SIGTERM, signal.SIGINT):
        signal.signal(signum, _signal_handler)
    try:
        missing_suites = missing_evidence_unit_suites(evidence)
        if missing_suites:
            raise ReportError(
                f"evidence.json references suites missing from UNIT_SUITES: {', '.join(missing_suites)}"
            )
        _record_gate(report, report_path, evidence, "catalogue-validation",
                     [sys.executable, "scripts/validate_harness_catalogue.py", "--json"])
        build = _record_gate(report, report_path, evidence, "docker-fixture-build",
                             ["docker", "build", "-t", "engineering-harness-fixture:ci", "tests/engineering_harness"])
        environment = os.environ.copy()
        if build["status"] == "passed":
            code, image, duration = _run_process(["docker", "image", "inspect", "--format", "{{.Id}}", "engineering-harness-fixture:ci"])
            if code == 0 and image.strip():
                environment["HARNESS_DOCKER_IMAGE"] = image.strip()
            else:
                report["gates"].append({**_base_record(report, "container-image-inspect", "gate", "container"),
                                        "status": "failed", "completion": "complete", "expected_count": 1,
                                        "observed_count": 1, "exit_code": code, "duration_seconds": duration})
                _save_report(report_path, report, evidence)
        for suite, lane in UNIT_SUITES:
            if suite == "tests/engineering_harness" and not environment.get("HARNESS_DOCKER_IMAGE"):
                environment.pop("HARNESS_DOCKER_IMAGE", None)
            suite_record = _record_unit(report, report_path, output_dir, evidence, suite, lane, environment)
            if suite == "tests/engineering_harness":
                _record_case_gate(report, report_path, evidence, suite_record,
                                  "test_docker.DockerTests.test_real_filesystem_and_network_permissions",
                                  "docker-fixture-verification")

        routing_data = _json_value(ROUTING_PATH)
        routing_cases = routing_data if isinstance(routing_data, list) else routing_data.get("cases", [])
        _record_fixture(report, report_path, evidence, name=ROUTING_FIXTURE_SUITE, lane="deterministic",
                        expected_ids=[row["id"] for row in routing_cases],
                        command=[sys.executable, "scripts/development_harness.py", "--json", "evaluate",
                                 "--cases", str(ROUTING_PATH)], result_field="cases", id_field="id", pass_field="matched")
        coordinator_data = _json_file(COORDINATOR_PATH)
        _record_fixture(report, report_path, evidence, name=COORDINATOR_FIXTURE_SUITE, lane="integration",
                        expected_ids=[row["id"] for row in coordinator_data.get("scenarios", [])],
                        command=[sys.executable, "scripts/harness_coordinator.py", "simulate", "--json",
                                 "--cases", str(COORDINATOR_PATH)], result_field="results", id_field="id", pass_field="ok")
    except RunCancelled:
        report["status"] = "cancelled"
        report["cancellation"] = "workflow cancellation or interrupt"
        _save_report(report_path, report, evidence)
        write_summary(report)
        print(json.dumps({"ok": False, "status": report["status"], "report": str(report_path)}) if json_output
              else f"Engineering harness report cancelled: {report_path}")
        return 130
    except ReportError as error:
        report["status"] = "incomplete"
        report["producer_error_type"] = error.__class__.__name__
        report["producer_error"] = str(error)
        _save_report(report_path, report, evidence)
        write_summary(report)
        print(json.dumps({"ok": False, "status": report["status"], "error": str(error), "report": str(report_path)})
              if json_output
              else f"Engineering harness report incomplete ({error}): {report_path}")
        return 2
    except BaseException as error:
        report["status"] = "incomplete"
        report["producer_error_type"] = error.__class__.__name__
        _save_report(report_path, report, evidence)
        write_summary(report)
        print(json.dumps({"ok": False, "status": report["status"], "report": str(report_path)}) if json_output
              else f"Engineering harness report incomplete: {report_path}")
        return 2
    _save_report(report_path, report, evidence)
    write_summary(report)
    ok = report["status"] == "passed"
    print(json.dumps({"ok": ok, "status": report["status"], "report": str(report_path),
                      "gates": len(report["gates"]), "suites": len(report["suites"]),
                      "scenarios": len(report["scenarios"])}) if json_output
          else f"Engineering harness report {report['status']}: {report_path}")
    return 0 if ok else 1


def report_exit_code(path: Path) -> int:
    try:
        report = _json_file(path)
    except ReportError:
        return 1
    if not validate_report(report) or report.get("status") != "passed":
        return 1
    return 0


def validate_report(report: dict[str, Any]) -> bool:
    """Reject malformed, zero-case, or internally inconsistent report artifacts."""
    if report.get("schema_version") != REPORT_SCHEMA_VERSION:
        return False
    if report.get("status") not in {"running", "passed", "failed", "incomplete", "cancelled"}:
        return False
    if not all(isinstance(report.get(key), str) and report.get(key) for key in ("workflow", "run_id", "tested_sha")):
        return False
    if type(report.get("run_attempt")) is not int or report["run_attempt"] < 1:
        return False
    version = report.get("catalogue_version")
    if (not isinstance(version, dict) or type(version.get("schema_version")) is not int
            or type(version.get("evidence_schema_version")) is not int):
        return False
    if report.get("status") == "passed" and any(
        not isinstance(version.get(key), str) or len(version[key]) != 64
        or any(character not in "0123456789abcdef" for character in version[key])
        for key in ("catalog_sha256", "evidence_sha256")
    ):
        return False
    for collection in ("gates", "suites", "scenarios"):
        if not isinstance(report.get(collection), list):
            return False
    for row in report["gates"] + report["suites"]:
        if not isinstance(row, dict) or row.get("status") not in {"running", "passed", "failed", "incomplete", "skipped"}:
            return False
        if not same_run(report, row):
            return False
        if row.get("completion") not in {"complete", "incomplete"}:
            return False
        for key in ("expected_count", "observed_count"):
            if type(row.get(key)) is not int or row[key] < 0:
                return False
        if not isinstance(row.get("cases"), list):
            return False
        if row.get("kind") != "gate" and row.get("observed_count") != len(row["cases"]):
            return False
        if row.get("completion") == "complete" and (row["expected_count"] == 0 or row["observed_count"] != row["expected_count"]):
            return False
        if row.get("kind") != "gate" and row.get("completion") == "complete":
            counts = row.get("counts")
            if (not isinstance(counts, dict)
                    or any(not isinstance(key, str) or type(value) is not int or value < 0 for key, value in counts.items())
                    or sum(counts.values()) != row["observed_count"]
                    or counts != _case_statuses(row["cases"])):
                return False
        if row.get("status") == "passed" and row.get("completion") != "complete":
            return False
        for case in row["cases"]:
            if not isinstance(case, dict) or not isinstance(case.get("id"), str):
                return False
            if case.get("status") not in {"passed", "failed", "error", "skipped", "expected_failure", "unexpected_success"}:
                return False
    for row in report["scenarios"]:
        if not isinstance(row, dict) or not isinstance(row.get("id"), str):
            return False
        if row.get("status") not in {"planned", "passing", "failing", "skipped", "missing_result", "incomplete", "unresolved_link"}:
            return False
    if report.get("status") == "passed" and any(
        row.get("status") != "passed" or row.get("completion") != "complete"
        for row in report["gates"] + report["suites"]
    ):
        return False
    if report.get("status") == "passed" and any(
        row.get("status") not in {"planned", "passing", "skipped"} for row in report["scenarios"]
    ):
        return False
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)
    run_parser = subparsers.add_parser("run", help="run current harness suites and emit structured evidence")
    run_parser.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT)
    run_parser.add_argument("--json", action="store_true", help="print a machine-readable completion summary")
    worker = subparsers.add_parser("unit-worker", help=argparse.SUPPRESS)
    worker.add_argument("--suite", required=True)
    worker.add_argument("--lane", required=True)
    worker.add_argument("--output", type=Path, required=True)
    check = subparsers.add_parser("check", help="return failure unless the report is complete and passing")
    check.add_argument("--report", type=Path, default=DEFAULT_OUTPUT / "report.json")
    check.add_argument("--json", action="store_true", help="print a machine-readable check result")
    args = parser.parse_args()
    if args.command == "run":
        return run_report(args.output_dir, json_output=args.json)
    if args.command == "unit-worker":
        return unit_worker(args.suite, args.lane, args.output)
    code = report_exit_code(args.report)
    try:
        report = _json_file(args.report)
    except ReportError:
        report = {}
    if args.json:
        print(json.dumps({"ok": code == 0, "status": report.get("status", "invalid"),
                          "report": str(args.report)}))
    elif code:
        print(f"Engineering harness report is not passing: {args.report}", file=sys.stderr)
    else:
        print(f"Engineering harness report is valid and passing: {args.report}")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
