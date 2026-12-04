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


def compiled_test_names(document: dict[str, Any]) -> tuple[set[str], set[str]]:
    """Return runnable and ignored test names from `cargo nextest list --message-format json`."""
    suites = document.get("rust-suites")
    if not isinstance(suites, dict):
        raise ValueError("test list is missing the 'rust-suites' object")

    runnable: set[str] = set()
    ignored: set[str] = set()
    for suite_name, suite in suites.items():
        if not isinstance(suite, dict) or not isinstance(suite.get("testcases"), dict):
            raise ValueError(f"test suite '{suite_name}' has no testcases object")
        for name, metadata in suite["testcases"].items():
            if not isinstance(metadata, dict) or metadata.get("kind") != "test":
                continue
            (ignored if metadata.get("ignored") is True else runnable).add(name)
    return runnable, ignored


def validate_acceptance_ids(
    dag: dict[str, Any], runnable: set[str], ignored: set[str]
) -> dict[str, Any]:
    """Compare every `rust:lib::` task ID with the actual compiled unit-test names."""
    tasks = dag.get("tasks")
    if not isinstance(tasks, list):
        raise ValueError("task DAG is missing the 'tasks' array")

    rows: list[dict[str, str]] = []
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
            status = "passed" if name in runnable else "ignored" if name in ignored else "missing"
            rows.append({"task": task_id, "id": test_id, "status": status})

    failures = [row for row in rows if row["status"] != "passed"]
    return {
        "passed": not failures,
        "checked": len(rows),
        "compiled_tests": len(runnable) + len(ignored),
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
        print(json.dumps(report, indent=2, ensure_ascii=False))
    else:
        for failure in report["failures"]:
            print(f"[FAIL] {failure['task']} {failure['id']}: {failure['status']} in compiled Rust library tests")
        if report["passed"]:
            print(f"[PASS] {report['checked']} Rust library acceptance ID(s) matched compiled tests.")
        else:
            print(f"[FAIL] {len(report['failures'])} of {report['checked']} Rust library acceptance ID(s) did not match.")
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
