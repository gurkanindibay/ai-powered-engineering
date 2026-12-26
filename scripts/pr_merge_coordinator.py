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
DEPENDABOT_LOGINS = {"dependabot[bot]", "app/dependabot"}
FOLLOW_UP_COMMENT = re.compile(r"(?im)^[ \t]*Minor notes follow-up:[ \t]*this session[ \t]*$")
MINOR_NOTES_HEADING = re.compile(
    r"(?i)^\s*(?:#{1,6}\s*)?(?:\*\*)?Minor notes(?:\s*\([^)]*\))?:?(?:\*\*)?:?\s*$"
)
MINOR_NOTE_ITEM = re.compile(r"^\s*(?:[-*+]\s+|\d+[.)]\s+)(.+?)\s*$")
GRAPHQL_REFUSED = "GraphQL is not available"
REPO_API = "repos/{owner}/{repo}"


class MergeCoordinatorError(RuntimeError):
    """GitHub query or merge operation failed."""


def gh(args: list[str]) -> str:
    """Run gh, answering `gh pr` commands over REST where GraphQL is refused."""
    try:
        return _gh_cli(args)
    except MergeCoordinatorError as exc:
        if args[:1] != ["pr"] or GRAPHQL_REFUSED not in str(exc):
            raise
    return rest_pr(args, _gh_cli)


def _gh_cli(args: list[str]) -> str:
    try:
        result = subprocess.run(["gh", *args], capture_output=True, text=True, check=False, timeout=30)
    except (FileNotFoundError, subprocess.TimeoutExpired) as exc:
        raise MergeCoordinatorError(f"gh command unavailable or timed out: {exc}") from exc
    if result.returncode:
        raise MergeCoordinatorError((result.stderr or result.stdout).strip()[:400])
    return result.stdout


def _rest_pages(run: Runner, path: str, key: str | None = None) -> list[dict[str, Any]]:
    """Read every page by number: `--paginate` can stop early behind a proxy."""
    items: list[dict[str, Any]] = []
    separator = "&" if "?" in path else "?"
    page = 1
    while True:
        data = json.loads(run(["api", f"{path}{separator}per_page=100&page={page}"]))
        batch = data[key] if key else data
        items.extend(batch)
        if len(batch) < 100:
            return items
        page += 1


def _rest_review_decision(reviews: list[dict[str, Any]]) -> str:
    """CHANGES_REQUESTED while any reviewer's latest verdict asks for changes."""
    latest: dict[str, str] = {}
    for review in sorted(reviews, key=lambda item: str(item.get("submitted_at") or "")):
        if review.get("state") in {"APPROVED", "CHANGES_REQUESTED", "DISMISSED"}:
            latest[str((review.get("user") or {}).get("login") or "")] = review["state"]
    return "CHANGES_REQUESTED" if "CHANGES_REQUESTED" in latest.values() else ""


def _rest_view(number: str, run: Runner) -> dict[str, Any]:
    pr = json.loads(run(["api", f"{REPO_API}/pulls/{number}"]))
    head = pr["head"]["sha"]
    checks = _rest_pages(run, f"{REPO_API}/commits/{head}/check-runs", "check_runs")
    statuses = _rest_pages(run, f"{REPO_API}/commits/{head}/status", "statuses")
    reviews = _rest_pages(run, f"{REPO_API}/pulls/{number}/reviews")
    return {
        "number": pr["number"],
        "state": pr["state"].upper(),
        "isDraft": pr["draft"],
        "headRefOid": head,
        "labels": pr.get("labels", []),
        "statusCheckRollup": [
            {"status": c.get("status"), "conclusion": c.get("conclusion")} for c in checks
        ] + [{"state": item.get("state")} for item in statuses],
        "mergeable": {True: "MERGEABLE", False: "CONFLICTING"}.get(pr.get("mergeable"), "UNKNOWN"),
        "reviewDecision": _rest_review_decision(reviews),
        "author": {"login": (pr.get("user") or {}).get("login")},
    }


def _rest_merge(number: str, head: str, run: Runner) -> str:
    pr = json.loads(run(["api", f"{REPO_API}/pulls/{number}"]))
    # `sha` makes GitHub refuse the merge if the head moved, as --match-head-commit does.
    result = run(["api", "-X", "PUT", f"{REPO_API}/pulls/{number}/merge",
                  "-f", "merge_method=squash", "-f", f"sha={head}"])
    source = pr["head"].get("repo") or {}
    if source.get("full_name") == pr["base"]["repo"]["full_name"]:
        try:
            run(["api", "-X", "DELETE", f"{REPO_API}/git/refs/heads/{pr['head']['ref']}"])
        except MergeCoordinatorError as exc:
            # The merge is done; a leftover branch must not be reported as a failed merge.
            print(f"pr_merge_coordinator: branch not deleted: {exc}", file=sys.stderr)
    return result


def rest_pr(args: list[str], run: Runner) -> str:
    """REST answers for the three `gh pr` commands the coordinator sends."""
    command = args[1]
    if command == "view":
        return json.dumps(_rest_view(args[2], run))
    if command == "list":
        return json.dumps([{"number": pr["number"]} for pr in
                           _rest_pages(run, f"{REPO_API}/pulls?state=open")])
    if command == "merge":
        return _rest_merge(args[2], args[args.index("--match-head-commit") + 1], run)
    raise MergeCoordinatorError(f"no REST equivalent for gh pr {command}")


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
                if not note_line.strip():
                    continue
                item = MINOR_NOTE_ITEM.match(note_line)
                if not item:
                    break
                if not re.match(r"(?i)^(?:none|n/a)\b", item.group(1).strip()):
                    return True
    return False


def minor_notes_acknowledged(comments: list[dict[str, Any]], author: str, maintainers: set[str] | None = None) -> bool:
    """Require the PR author to commit to fixing the notes in the same session."""
    return any(
        (str((comment.get("user") or {}).get("login") or "").lower() == author.lower()
         or (author.lower() in DEPENDABOT_LOGINS and
             str((comment.get("user") or {}).get("login") or "").lower() in (maintainers or set())))
        and FOLLOW_UP_COMMENT.search(str(comment.get("body") or ""))
        for comment in comments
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

        maintainers: set[str] = set()
        if author.lower() in DEPENDABOT_LOGINS:
            logins = {str((comment.get("user") or {}).get("login") or "").lower()
                      for comment in comments if FOLLOW_UP_COMMENT.search(str(comment.get("body") or ""))}
            for login in logins:
                if login and not login.endswith("[bot]"):
                    permission = json.loads(run(["api", f"repos/{{owner}}/{{repo}}/collaborators/{login}/permission"]))
                    if permission.get("permission") in {"admin", "maintain", "write"}:
                        maintainers.add(login)
        if not author or not minor_notes_acknowledged(comments, author, maintainers):
            return {"number": number, "status": "skipped", "reason": "approved minor notes need an author comment (or a write-access maintainer for Dependabot) `Minor notes follow-up: this session`"}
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
