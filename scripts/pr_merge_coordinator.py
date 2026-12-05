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
import re
import subprocess
import sys
import time
from typing import Any, Callable

Runner = Callable[[list[str]], str]
DEFAULT_APPROVER_LOGINS = {"local-reviewer-agent[bot]"}
REVIEW_SKIP_LABEL = "review:skip"
FOLLOW_UP_COMMENT = re.compile(r"(?im)^[ \t]*Minor notes follow-up:[ \t]*#(\d+)[ \t]*$")
MINOR_NOTES_HEADING = re.compile(
    r"(?i)^\s*(?:#{1,6}\s*)?(?:\*\*)?Minor notes(?:\s*\([^)]*\))?:?(?:\*\*)?:?\s*$"
)
MINOR_NOTE_ITEM = re.compile(r"^\s*(?:[-*+]\s+|\d+[.)]\s+)(.+?)\s*$")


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
    allowed_logins = allowed_approver_logins()
    latest: dict[str, dict[str, Any]] = {}
    for review in reviews:
        login = str((review.get("user") or {}).get("login") or "").lower()
        if login not in allowed_logins or review.get("state") == "PENDING":
            continue
        current = latest.get(login)
        if current is None or str(review.get("submitted_at") or "") >= str(current.get("submitted_at") or ""):
            latest[login] = review
    return any(
        item.get("state") == "APPROVED" and item.get("commit_id") == head
        for item in latest.values()
    )


def allowed_approver_logins() -> set[str]:
    """Return the configured reviewer allowlist, normalized once for all checks."""
    configured = os.environ.get("PR_MERGE_COORDINATOR_APPROVER_LOGINS")
    return (
        {item.strip().lower() for item in configured.split(",") if item.strip()}
        if configured is not None else DEFAULT_APPROVER_LOGINS
    )


def has_actionable_minor_notes(reviews: list[dict[str, Any]], head: str) -> bool:
    """Find actionable notes in a current-head approval's standardized section."""
    allowed = allowed_approver_logins()
    latest: dict[str, dict[str, Any]] = {}
    for review in reviews:
        login = str((review.get("user") or {}).get("login") or "").lower()
        if login not in allowed or review.get("commit_id") != head or review.get("state") == "PENDING":
            continue
        current = latest.get(login)
        if current is None or str(review.get("submitted_at") or "") >= str(current.get("submitted_at") or ""):
            latest[login] = review
    for review in latest.values():
        if review.get("state") != "APPROVED":
            continue
        body = str(review.get("body") or "")
        lines = body.splitlines()
        for index, line in enumerate(lines):
            if not MINOR_NOTES_HEADING.match(line):
                continue
            for note_line in lines[index + 1:]:
                if re.match(r"^\s*#{1,6}\s+", note_line):
                    break
                item = MINOR_NOTE_ITEM.match(note_line)
                if item and not re.match(r"(?i)^(?:none|n/a)\b", item.group(1).strip()):
                    return True
    return False


def minor_notes_followed_up(
    comments: list[dict[str, Any]], author: str, issue_labels: Callable[[int], set[str]],
) -> bool:
    """Require the PR author to link a follow-up issue carrying review:skip."""
    for comment in comments:
        if str((comment.get("user") or {}).get("login") or "").lower() != author.lower():
            continue
        match = FOLLOW_UP_COMMENT.search(str(comment.get("body") or ""))
        if match and REVIEW_SKIP_LABEL in issue_labels(int(match.group(1))):
            return True
    return False


def follow_up_issue_numbers(comments: list[dict[str, Any]], author: str) -> list[int]:
    """Return follow-up issue references posted by the PR author, in comment order."""
    numbers: list[int] = []
    for comment in comments:
        if str((comment.get("user") or {}).get("login") or "").lower() != author.lower():
            continue
        match = FOLLOW_UP_COMMENT.search(str(comment.get("body") or ""))
        if match:
            number = int(match.group(1))
            if number not in numbers:
                numbers.append(number)
    return numbers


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
                         "number,state,isDraft,headRefOid,labels,statusCheckRollup,mergeable,reviewDecision,author"]))
    reviews = [json.loads(line) for line in run([
        "api", "--paginate", f"repos/{{owner}}/{{repo}}/pulls/{number}/reviews",
        "--jq", ".[] | {user,state,commit_id,submitted_at,body}",
    ]).splitlines() if line.strip()]
    ok, reason = eligible(pr, reviews)
    if not ok:
        return {"number": number, "status": "skipped", "reason": reason}
    head = str(pr.get("headRefOid") or "")
    if has_actionable_minor_notes(reviews, head):
        comments = [json.loads(line) for line in run([
            "api", "--paginate", f"repos/{{owner}}/{{repo}}/issues/{number}/comments",
            "--jq", ".[] | {user,body}",
        ]).splitlines() if line.strip()]

        author = str((pr.get("author") or {}).get("login") or "")
        issue_numbers = follow_up_issue_numbers(comments, author) if author else []
        valid_follow_up = False
        for issue_number in issue_numbers:
            try:
                issue = json.loads(run(["issue", "view", str(issue_number), "--json", "labels"]))
            except (MergeCoordinatorError, json.JSONDecodeError, ValueError) as exc:
                return {"number": number, "status": "skipped", "reason": f"follow-up issue #{issue_number} could not be verified: {exc}"[:400]}
            labels = {str(label.get("name") or "") for label in issue.get("labels", [])}
            if REVIEW_SKIP_LABEL in labels:
                valid_follow_up = True
                break
        if not valid_follow_up:
            return {"number": number, "status": "skipped", "reason": "approved minor notes need a follow-up issue: add an author comment `Minor notes follow-up: #<issue>` linking an issue labeled review:skip"}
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
    run([
        "pr", "merge", str(number), "--squash", "--delete-branch",
        "--match-head-commit", str(pr["headRefOid"]),
    ])
    return {"number": number, "status": "merge_requested", "head": pr["headRefOid"]}


def run_once(run: Runner, *, number: int | None = None, apply: bool = False) -> list[dict[str, Any]]:
    if number is None:
        try:
            prs = json.loads(run(["pr", "list", "--state", "open", "--limit", "100", "--json", "number"]))
            if not isinstance(prs, list):
                raise ValueError("open PR list response is not an array")
            numbers = [int(item["number"]) for item in prs]
        except (MergeCoordinatorError, json.JSONDecodeError, KeyError, TypeError, ValueError) as exc:
            return [{"number": None, "status": "error", "reason": f"failed to list open PRs: {exc}"[:400]}]
    else:
        numbers = [number]
    results: list[dict[str, Any]] = []
    for item in numbers:
        try:
            results.append(process_pr(item, run, apply=apply))
        except (MergeCoordinatorError, json.JSONDecodeError, KeyError, TypeError, ValueError) as exc:
            results.append({"number": item, "status": "error", "reason": str(exc)[:400]})
    return results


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
                return 1 if any(result.get("status") == "error" for result in results) else 0
            time.sleep(max(5.0, args.interval))
    except (MergeCoordinatorError, json.JSONDecodeError, KeyError, ValueError) as exc:
        print(f"pr_merge_coordinator: {exc}", file=sys.stderr)
        return 2
    except KeyboardInterrupt:
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
