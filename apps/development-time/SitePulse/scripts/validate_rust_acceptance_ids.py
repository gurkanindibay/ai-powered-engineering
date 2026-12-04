#!/usr/bin/env python3
"""Check task-DAG Rust library acceptance IDs against Cargo's compiled test inventory."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any


PROJECT_ROOT = Path(__file__).resolve().parents[1]
DAG_PATH = PROJECT_ROOT / ".specify" / "tasks" / "task-dag.json"
RUST_LIB_PREFIX = "rust:lib::"


def compiled_test_names(document: dict[str, Any]) -> tuple[dict[str, set[str]], dict[str, set[str]]]:
    """Map runnable and ignored test names to their Cargo library target identities."""
    suites = document.get("rust-suites")
    if not isinstance(suites, dict):
        raise ValueError("test list is missing the 'rust-suites' object")

    runnable: dict[str, set[str]] = {}
    ignored: dict[str, set[str]] = {}
    library_suites = 0
    for suite_name, suite in suites.items():
        if not isinstance(suite, dict) or not isinstance(suite.get("testcases"), dict):
            raise ValueError(f"test suite '{suite_name}' has no testcases object")
        if suite.get("kind") != "lib":
            continue
        library_suites += 1
        target_id = f"{suite.get('package-id', suite_name)}::{suite.get('binary-id', suite_name)}"
        for name, metadata in suite["testcases"].items():
            if not isinstance(metadata, dict) or metadata.get("kind") != "test":
                continue
            inventory = ignored if metadata.get("ignored") is True else runnable
            inventory.setdefault(name, set()).add(target_id)
    if library_suites == 0:
        raise ValueError("test list contains no library suites in the 'rust-suites' object")
    return runnable, ignored


def validate_acceptance_ids(
    dag: dict[str, Any], runnable: dict[str, set[str]], ignored: dict[str, set[str]]
) -> dict[str, Any]:
    """Compare every `rust:lib::` task ID with the actual compiled unit-test names."""
    tasks = dag.get("tasks")
    if not isinstance(tasks, list):
        raise ValueError("task DAG is missing the 'tasks' array")

    rows: list[dict[str, Any]] = []
    for task in tasks:
        if not isinstance(task, dict):
            continue
        task_id = str(task.get("id", "(unknown task)"))
        acceptance_tests = task.get("acceptance_tests", [])
        if not isinstance(acceptance_tests, list):
            raise ValueError(f"task '{task_id}' has a malformed acceptance_tests field")
        for test_id in acceptance_tests:
            if not isinstance(test_id, str) or not test_id.startswith(RUST_LIB_PREFIX):
                continue
            name = test_id[len(RUST_LIB_PREFIX):]
            runnable_targets = runnable.get(name, set())
            ignored_targets = ignored.get(name, set())
            matching_targets = runnable_targets | ignored_targets
            if len(matching_targets) > 1:
                status = "ambiguous"
            elif runnable_targets:
                status = "passed"
            elif ignored_targets:
                status = "ignored"
            else:
                status = "missing"
            rows.append({
                "task": task_id,
                "id": test_id,
                "status": status,
                "targets": sorted(matching_targets),
            })

    failures = [row for row in rows if row["status"] != "passed"]
    return {
        "passed": not failures,
        "checked": len(rows),
        "compiled_tests": sum(map(len, runnable.values())) + sum(map(len, ignored.values())),
        "results": rows,
        "failures": failures,
    }


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Validate rust:lib task acceptance IDs against a cargo-nextest test inventory."
    )
    parser.add_argument("--test-list", required=True, type=Path,
                        help="JSON output from `cargo nextest list --lib --message-format json`.")
    parser.add_argument("--dag", type=Path, default=DAG_PATH,
                        help=f"Task DAG JSON (default: {DAG_PATH}).")
    parser.add_argument("--json", action="store_true", help="Print machine-readable JSON.")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        test_document = json.loads(args.test_list.read_text(encoding="utf-8"))
        dag_document = json.loads(args.dag.read_text(encoding="utf-8"))
        runnable, ignored = compiled_test_names(test_document)
        report = validate_acceptance_ids(dag_document, runnable, ignored)
    except (OSError, json.JSONDecodeError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    if args.json:
        if report["failures"]:
            print(
                f"[FAIL] {len(report['failures'])} of {report['checked']} Rust library acceptance ID(s) "
                "did not resolve uniquely to a runnable test.",
                file=sys.stderr,
            )
        print(json.dumps(report, indent=2, ensure_ascii=False))
    else:
        for failure in report["failures"]:
            targets = f" ({', '.join(failure['targets'])})" if failure["status"] == "ambiguous" else ""
            print(
                f"[FAIL] {failure['task']} {failure['id']}: {failure['status']} "
                f"in compiled Rust library tests{targets}"
            )
        if report["passed"]:
            print(f"[PASS] {report['checked']} Rust library acceptance ID(s) matched compiled tests.")
        else:
            print(f"[FAIL] {len(report['failures'])} of {report['checked']} Rust library acceptance ID(s) did not match.")
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
