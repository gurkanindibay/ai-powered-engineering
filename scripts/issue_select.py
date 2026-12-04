#!/usr/bin/env python3
"""List open, unclaimed, unblocked issues in workspace priority order."""

from __future__ import annotations

import argparse
import json
import sys
from typing import Any

from issue_priority import (IssuePriorityError, gh_json, readiness_from_body, recorded_grade_matches_priority,
                            resolve_repo, score_from_body)

PRIORITY_ORDER = {"P1": 0, "P2": 1, "P3": 2}


def priority_from_labels(labels: set[str]) -> str | None:
    return next((priority for priority in PRIORITY_ORDER if f"priority:{priority}" in labels), None)


def created_key(issue: dict[str, Any]) -> str:
    return str(issue.get("createdAt") or "9999")


def rank(issue: dict[str, Any]) -> tuple[int, int, int, str, int]:
    labels = {str(label.get("name")) for label in issue.get("labels", []) if isinstance(label, dict)}
    priority = priority_from_labels(labels)
    grade_rank = PRIORITY_ORDER.get(priority or "", 3)
    body = issue.get("body")
    grade_is_current = recorded_grade_matches_priority(body, priority)
    score = score_from_body(body) if grade_is_current else None
    readiness = (readiness_from_body(body) or 0) if grade_is_current else 0
    return (grade_rank, -score if score is not None else 0, -readiness, created_key(issue), int(issue.get("number", 0)))


def select_candidates(issues: list[dict[str, Any]], *, include_ungraded: bool = True) -> tuple[list[dict[str, Any]], dict[str, int | bool]]:
    candidates: list[dict[str, Any]] = []
    counts: dict[str, int | bool] = {"claimed": 0, "blocked": 0, "ungraded": 0, "eligible": 0, "truncated": False}
    for issue in issues:
        labels = {str(label.get("name")) for label in issue.get("labels", []) if isinstance(label, dict)}
        if "in progress" in labels or any(label.startswith("claim:") for label in labels):
            counts["claimed"] += 1
            continue
        if "blocked" in labels or "handover:pending" in labels:
            counts["blocked"] += 1
            continue
        has_priority = any(label in {f"priority:{name}" for name in PRIORITY_ORDER} for label in labels)
        if not has_priority:
            counts["ungraded"] += 1
            if not include_ungraded:
                continue
        candidates.append(issue)
    candidates.sort(key=rank)
    counts["eligible"] = len(candidates)
    return candidates, counts


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description=__doc__)
    result.add_argument("--repo", help="GitHub repository OWNER/REPO; defaults to the current repository")
    result.add_argument("--limit", type=int, default=10, help="Maximum candidates to print (default: 10)")
    result.add_argument("--only-graded", action="store_true", help="Exclude issues that have no priority label")
    result.add_argument("--json", action="store_true", help="Print machine-readable JSON")
    return result


def main(argv: list[str] | None = None) -> int:
    args = parser().parse_args(argv)
    if args.limit < 1:
        print("--limit must be at least 1", file=sys.stderr)
        return 2
    try:
        repo = resolve_repo(args.repo)
        issues = gh_json(["issue", "list", "--repo", repo, "--state", "open", "--limit", "1000",
                          "--json", "number,title,body,labels,url,createdAt" ])
        if not isinstance(issues, list):
            raise IssuePriorityError("GitHub returned an unexpected issue list")
        candidates, counts = select_candidates(issues, include_ungraded=not args.only_graded)
        counts["truncated"] = len(issues) == 1000
        selected = candidates[:args.limit]
        rows = []
        for issue in selected:
            labels = {str(label.get("name")) for label in issue.get("labels", []) if isinstance(label, dict)}
            priority = priority_from_labels(labels) or "UNRATED"
            body = issue.get("body")
            score = score_from_body(body) if recorded_grade_matches_priority(body, priority) else None
            rows.append({"number": issue.get("number"), "title": issue.get("title"), "priority": priority,
                         "score": score, "url": issue.get("url")})
        payload = {"repository": repo, "candidates": rows, "counts": counts}
        if args.json:
            print(json.dumps(payload, sort_keys=True))
        else:
            if not rows:
                print("No eligible open issues found.")
            for row in rows:
                score = f" score={row['score']}" if row["score"] is not None else ""
                print(f"{row['priority']:<6}{score:<10} #{row['number']} {row['title']}\n       {row['url']}")
            print(f"Eligible: {counts['eligible']}; claimed: {counts['claimed']}; blocked: {counts['blocked']}; "
                  f"unrated: {counts['ungraded']}")
            if counts["truncated"]:
                print("Warning: fetched the 1000-issue maximum; results may be truncated. Narrow the queue before selecting.",
                      file=sys.stderr)
        return 0
    except IssuePriorityError as exc:
        print(str(exc), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
