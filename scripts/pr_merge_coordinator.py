#!/usr/bin/env python3
"""Merge approved, green, claimed PRs after revalidating their current head.

The coordinator is deliberately conservative: it only handles PRs carrying a
``claim:<harness>/<session>`` label, requires a current-head approval and all
reported checks to pass, then asks GitHub to merge with branch protection on.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from typing import Any, Callable

Runner = Callable[[list[str]], str]


class MergeCoordinatorError(RuntimeError):
    """GitHub query or merge operation failed."""


def gh(args: list[str]) -> str:
    try:
        result = subprocess.run(["gh", *args], capture_output=True, text=True, check=False, timeout=30)
    except (FileNotFoundError, subprocess.TimeoutExpired) as exc:
        raise MergeCoordinatorError(f"gh command unavailable or timed out: {exc}") from exc
    if result.returncode:
        raise MergeCoordinatorError((result.stderr or result.stdout).strip()[:400])
    return result.stdout


def ci_passed(rollup: list[dict[str, Any]] | None) -> bool:
    if not rollup:
        return False
    for check in rollup:
        state = (check.get("state") or "").upper()
        status = (check.get("status") or state).upper()
        conclusion = (check.get("conclusion") or state).upper()
        if status not in {"COMPLETED", "SUCCESS"} or conclusion not in {"SUCCESS", "NEUTRAL", "SKIPPED"}:
            return False
    return True


def has_current_approval(reviews: list[dict[str, Any]], head: str) -> bool:
    latest: dict[str, dict[str, Any]] = {}
    for review in reviews:
        login = str((review.get("user") or {}).get("login") or "")
        if not login or review.get("state") == "PENDING":
            continue
        current = latest.get(login)
        if current is None or str(review.get("submitted_at") or "") >= str(current.get("submitted_at") or ""):
            latest[login] = review
    return any(
        item.get("state") == "APPROVED" and item.get("commit_id") == head
        for item in latest.values()
    )


def eligible(pr: dict[str, Any], reviews: list[dict[str, Any]]) -> tuple[bool, str]:
    if pr.get("state") != "OPEN":
        return False, "closed"
    if pr.get("isDraft"):
        return False, "draft"
    labels = {str(label.get("name") or "") for label in pr.get("labels", [])}
    if not any(label.startswith("claim:") for label in labels):
        return False, "unclaimed"
    head = str(pr.get("headRefOid") or "")
    if not head or not has_current_approval(reviews, head):
        return False, "no approval for current head"
    if not ci_passed(pr.get("statusCheckRollup")):
        return False, "checks are not all green"
    if pr.get("mergeable") != "MERGEABLE":
        return False, f"mergeability is {pr.get('mergeable') or 'unknown'}"
    if pr.get("reviewDecision") == "CHANGES_REQUESTED":
        return False, "changes requested"
    return True, "ready"


def process_pr(number: int, run: Runner, *, apply: bool) -> dict[str, Any]:
    pr = json.loads(run(["pr", "view", str(number), "--json",
                         "number,state,isDraft,headRefOid,labels,statusCheckRollup,mergeable,reviewDecision"]))
    reviews = [json.loads(line) for line in run([
        "api", "--paginate", f"repos/{{owner}}/{{repo}}/pulls/{number}/reviews",
        "--jq", ".[] | {user,state,commit_id,submitted_at}",
    ]).splitlines() if line.strip()]
    ok, reason = eligible(pr, reviews)
    if not ok:
        return {"number": number, "status": "skipped", "reason": reason}
    if not apply:
        return {"number": number, "status": "would_merge", "head": pr["headRefOid"]}
    if os.environ.get("PR_MERGE_COORDINATOR_CONFIRM") != "I_UNDERSTAND_MERGE":
        return {"number": number, "status": "skipped", "reason": "runtime merge confirmation is missing"}
    allowed_numbers = {
        item.strip()
        for item in os.environ.get("PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS", "").split(",")
        if item.strip()
    }
    if str(number) not in allowed_numbers:
        return {"number": number, "status": "skipped", "reason": "PR is not in the explicit merge allowlist"}
    # GitHub rechecks branch protection and mergeability atomically at merge time.
    run(["pr", "merge", str(number), "--squash", "--delete-branch"])
    return {"number": number, "status": "merge_requested", "head": pr["headRefOid"]}


def run_once(run: Runner, *, number: int | None = None, apply: bool = False) -> list[dict[str, Any]]:
    if number is None:
        prs = json.loads(run(["pr", "list", "--state", "open", "--limit", "100", "--json", "number"]))
        numbers = [int(item["number"]) for item in prs]
    else:
        numbers = [number]
    return [process_pr(item, run, apply=apply) for item in numbers]


def main(argv: list[str] | None = None, run: Runner = gh) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    once = sub.add_parser("once", help="reconcile open PRs once (dry-run unless --apply)")
    once.add_argument("--pr", type=int)
    once.add_argument("--apply", action="store_true", help="merge eligible PRs using squash")
    once.add_argument("--json", action="store_true", help="emit machine-readable JSON (default format)")
    serve = sub.add_parser("serve", help="keep reconciling open PRs until stopped")
    serve.add_argument("--interval", type=float, default=60.0)
    serve.add_argument("--pr", type=int, help="inspect one PR instead of listing all open PRs")
    serve.add_argument("--apply", action="store_true", help="merge eligible PRs using squash")
    serve.add_argument("--json", action="store_true", help="emit machine-readable JSON (default format)")
    args = parser.parse_args(argv)
    try:
        while True:
            results = run_once(run, number=getattr(args, "pr", None), apply=args.apply)
            print(json.dumps(results), flush=True)
            if args.command == "once":
                return 0
            time.sleep(max(5.0, args.interval))
    except (MergeCoordinatorError, json.JSONDecodeError, KeyError, ValueError) as exc:
        print(f"pr_merge_coordinator: {exc}", file=sys.stderr)
        return 2
    except KeyboardInterrupt:
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
