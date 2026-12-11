#!/usr/bin/env python3
"""Record SitePulse task evidence from the current Actions attempt."""

import argparse
import json
import os
import sys
from functools import cache
from graphlib import TopologicalSorter
from pathlib import Path

from run_tests import GATE_GROUPS, ROOT
from harness.graph.task_dag import TaskDag
from harness.loop.loop_runner import LoopRunner, git_state, write_evidence
from harness.loop.verification_gates import GATES, GateResult


def read_object(path: Path) -> dict:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return value if isinstance(value, dict) else {}


class AttemptEvidence:
    def __init__(self, artifacts: Path, browser: Path, identity: dict):
        self.identity = identity
        self.producers = {}
        jobs = {"lint": "lint", "rust": "rust", "flutter": "flutter", "final": "verify"}
        for group, job in jobs.items():
            folder = artifacts / f"sitepulse-suite-{job}-attempt-{identity['attempt']}"
            metadata = read_object(folder / "producer.json")
            if all(metadata.get(key) == value for key, value in identity.items()) and (
                metadata.get("job"), metadata.get("job_result")
            ) == (job, "success"):
                self.producers.update({gate: folder / "gates" for gate in GATE_GROUPS[group]})
        browser_evidence = read_object(browser)
        self.scenarios = (
            browser_evidence.get("scenarios", {})
            if all(browser_evidence.get(key) == value for key, value in identity.items()) else {}
        )

    @cache
    def commands(self, name: str) -> tuple:
        if name not in self.producers:
            return ()
        rows = []
        for index, spec in enumerate(GATES[name], 1):
            row = read_object(self.producers[name] / f"{name}-{index}.json")
            if (
                row.get("schema_version") != 1 or row.get("gate") != name
                or row.get("command_index") != index or row.get("argv") != list(spec.argv)
                or row.get("cwd") != spec.cwd or row.get("passed") is not True
                or row.get("exit_code") != 0 or row.get("timed_out") is not False
            ):
                return ()
            rows.append(row)
        return tuple(rows)

    @cache
    def run_gate(self, name: str, _root: Path) -> GateResult:
        rows = self.commands(name)
        if not rows:
            return GateResult(name, False, ["Missing passing command results from this CI attempt"])
        return GateResult(
            name, True, command=" && ".join(" ".join(row["argv"]) for row in rows),
            duration_s=sum(row["duration_s"] for row in rows), exit_code=0,
        )

    @cache
    def cases(self, gate: str) -> dict:
        commands = self.commands(gate)
        if not commands:
            return {}
        # The first rust-test command is nextest; the second runs doctests.
        row = commands[0]
        cases = row.get("cases", [])
        totals = row.get("native_runner_totals") or {}
        if (
            row.get("runner_errors") != [] or totals.get("complete") is False
            or not cases or len(cases) != totals.get("total")
            or len(cases) != row.get("native_case_count") or len(cases) != row.get("adapter_case_count")
        ):
            return {}
        by_id = {}
        for case in cases:
            case_id = case["native_id"]
            if gate == "flutter-test":
                case_id = case_id.split("::", 1)[0]
            by_id.setdefault(case_id, []).append(case["status"])
        return by_id

    def run_acceptance(self, test_ids: list[str], _root: Path) -> dict[str, GateResult]:
        results = {}
        for test_id in test_ids:
            runner, name = test_id.split(":", 1)
            if runner == "scenario":
                source = "browser execution records"
                passed = self.scenarios.get(name) == "PASS"
            else:
                source = {"rust": "rust-test", "flutter": "flutter-test", "system": "api-system"}[runner]
                if runner == "rust":
                    target, name = name.split("::", 1)
                    name = f"sitepulse-backend::{name}" if target == "lib" else f"sitepulse-backend::it::{target}::{name}"
                elif runner == "flutter":
                    name = f"flutter/{name}"
                statuses = self.cases(source).get(name, [])
                passed = bool(statuses) and all(status == "passed" for status in statuses)
            results[test_id] = GateResult(
                test_id, passed, [] if passed else [f"No complete passing result in this attempt's {source}"],
                command=f"CI artifact: {source}",
            )
        return results


def record(root: Path, output: Path, evidence: AttemptEvidence, git: dict) -> dict:
    dag_path = output / "tasks" / "task-dag.json"
    dag_path.parent.mkdir(parents=True, exist_ok=True)
    dag_path.write_bytes((root / ".specify/tasks/task-dag.json").read_bytes())
    dag = TaskDag(dag_path)
    runner = LoopRunner()
    failed = {}
    recorded = 0
    for task_id in TopologicalSorter(dag.dependencies).static_order():
        task = dag.tasks[task_id]
        blocked_by = dag.incomplete_dependencies(task_id)
        if blocked_by or task["status"] == "BLOCKED":
            failed[task_id] = [f"Incomplete prerequisites: {', '.join(blocked_by)}"] if blocked_by else [
                "Retry budget exhausted"
            ]
            continue
        result = runner.run_task_gates(task, root, gate_runner=evidence.run_gate,
                                       acceptance_runner=evidence.run_acceptance)
        attempts = 0 if result["passed"] else task.get("attempts", 0) + 1
        status = LoopRunner(max_budget=task.get("max_attempts", 3)).next_status(result["passed"], attempts)
        write_evidence(output / "evidence", result, git, attempts)
        dag.update_task(task_id, status=status, attempts=attempts, evidence=f".specify/evidence/{task_id}.json")
        recorded += 1
        if not result["passed"]:
            failed[task_id] = result["diagnostics"]
    return {"recorded": recorded, "failed": failed}


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifacts", type=Path, required=True, help="Downloaded CI gate artifacts")
    parser.add_argument("--browser", type=Path, required=True, help="Same-attempt browser scenario evidence JSON")
    parser.add_argument("--output", type=Path, required=True, help="Directory for the recorded DAG and task evidence")
    parser.add_argument("--json", action="store_true", help="Print the recording summary as JSON")
    args = parser.parse_args(argv)
    identity = {"run_id": os.getenv("GITHUB_RUN_ID"), "attempt": os.getenv("GITHUB_RUN_ATTEMPT"),
                "commit": os.getenv("GITHUB_SHA")}
    git = git_state(ROOT)
    if not all(identity.values()) or git != {"commit": identity["commit"], "dirty": False}:
        parser.error("Actions run ID, attempt and SHA must identify the clean checkout")
    try:
        summary = record(ROOT, args.output, AttemptEvidence(args.artifacts, args.browser, identity), git)
    except (OSError, KeyError, TypeError, ValueError) as exc:
        parser.error(str(exc))
    if args.json:
        print(json.dumps(summary, indent=2))
    else:
        print(f"Recorded {summary['recorded']} tasks. Failed or blocked: {len(summary['failed'])}.")
        for task_id, diagnostics in summary["failed"].items():
            print(f"{task_id}:")
            print("\n".join(diagnostics))
    return int(bool(summary["failed"]))


if __name__ == "__main__":
    sys.exit(main())
