#!/usr/bin/env python3
"""Score an issue with the workspace rubric and optionally apply its grade."""

from __future__ import annotations

import argparse
import json
import sys

from issue_priority import IssuePriorityError, apply_grade, grade_issue, resolve_repo


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description=__doc__)
    result.add_argument("--impact", type=int, required=True, help="Impact score, 1 (small) to 5 (systemic)")
    result.add_argument("--urgency", type=int, required=True, help="Urgency score, 1 (no deadline) to 5 (immediate)")
    result.add_argument("--readiness", type=int, required=True, help="Readiness score, 1 (blocked/unclear) to 5 (ready)")
    result.add_argument("--effort", type=int, required=True, help="Effort score, 1 (small) to 5 (large)")
    result.add_argument("--issue", type=int, help="GitHub issue number to grade")
    result.add_argument("--repo", help="GitHub repository OWNER/REPO; defaults to the current repository")
    result.add_argument("--apply", action="store_true", help="Apply the priority label and score marker to the issue")
    result.add_argument("--json", action="store_true", help="Print machine-readable JSON")
    return result


def main(argv: list[str] | None = None) -> int:
    args = parser().parse_args(argv)
    try:
        if args.apply and args.issue is None:
            raise IssuePriorityError("--apply requires --issue")
        grade = grade_issue(args.impact, args.urgency, args.readiness, args.effort)
        applied = False
        if args.apply:
            repo = resolve_repo(args.repo)
            apply_grade(repo, args.issue, grade)
            applied = True
        payload = {"issue": args.issue, **grade.__dict__, "applied": applied}
        if args.json:
            print(json.dumps(payload, sort_keys=True))
        else:
            action = f"Applied to #{args.issue}." if applied else "Recommendation only; use --apply to update GitHub."
            print(f"{grade.priority} (score {grade.score}/100): impact {grade.impact}, urgency {grade.urgency}, "
                  f"readiness {grade.readiness}, effort {grade.effort}. {action}")
        return 0
    except IssuePriorityError as exc:
        print(str(exc), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
