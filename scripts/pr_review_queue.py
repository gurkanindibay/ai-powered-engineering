#!/usr/bin/env python3
"""List the open PRs a reviewer agent should review now (AGENTS.md rule 16).

Reviews run in rounds (.agents/rules/pr-review-rounds.md). Any review the bot
submits (APPROVE, REQUEST_CHANGES or COMMENT) ends a round, and the next one
starts only when the author submits the PR again: "Ready for review" on a draft,
or a review request naming the bot. A PR is *ready for review* when it is not a
draft, its CI checks have all finished, and it has a submission the bot has not
answered. The bot's review history and the PR timeline are the state, so nothing
is stored locally. Reasons a PR needs a review:

    new          the bot never reviewed this PR (opened ready, or a draft marked ready)
    new_head     submitted again after the bot's last review, with new commits
    requested    submitted again after the bot's last review, same commit
    unfinished   the bot's last review of this head was dismissed (with
                 --any-change, also when it is a COMMENT)

`--any-change` ignores submissions: any new head, or a head with no final
verdict, needs a review.

A PR that needs a review but whose checks are still running is reported under
`waiting_ci`, not `ready`: look again next cycle (or `gh pr checks <n> --watch`).

Usage:
    python3 scripts/pr_review_queue.py                 # ready PRs, one per line
    python3 scripts/pr_review_queue.py --json          # ready, waiting_ci, skipped
    python3 scripts/pr_review_queue.py --all           # also show waiting_ci and skipped
    python3 scripts/pr_review_queue.py --skip-author my-login

Exit codes: 0 ok (even when nothing is ready), 2 gh/usage error.
Needs an authenticated `gh` (reading only; reviews are posted via review_bot.py).
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from typing import Any, Callable

BOT_LOGIN = "local-reviewer-agent[bot]"
SKIP_REVIEW_LABEL = "review:skip"
DEPENDABOT_LOGINS = frozenset({"app/dependabot", "dependabot[bot]", "dependabot"})
FINAL_STATES = {"APPROVED", "CHANGES_REQUESTED"}
PENDING_STATUSES = {"QUEUED", "IN_PROGRESS", "PENDING", "WAITING", "REQUESTED"}
PENDING_STATES = {"PENDING", "EXPECTED"}
FAILED_CONCLUSIONS = {"FAILURE", "TIMED_OUT", "CANCELLED", "STARTUP_FAILURE", "ACTION_REQUIRED", "ERROR"}

Gh = Callable[[list[str]], str]
# number -> ((PR updatedAt, last bot review time), last submission): one watcher's timeline cache.
Submissions = dict[int, tuple[tuple[str, str], "str | None"]]


class GhError(RuntimeError):
    pass


def run_gh(args: list[str]) -> str:
    try:
        proc = subprocess.run(["gh", *args], capture_output=True, text=True, check=False, timeout=60)
    except FileNotFoundError as exc:
        raise GhError("gh CLI not found") from exc
    except subprocess.TimeoutExpired as exc:
        raise GhError("gh command timed out") from exc
    if proc.returncode != 0:
        raise GhError(f"gh {' '.join(args[:3])} failed: {proc.stderr.strip()[:300]}")
    return proc.stdout


def ci_state(rollup: list[dict[str, Any]] | None) -> str:
    """Summarise statusCheckRollup as none | pending | failed | passed."""
    if not rollup:
        return "none"
    failed = False
    for check in rollup:
        status = (check.get("status") or "").upper()
        state = (check.get("state") or "").upper()
        if status in PENDING_STATUSES or state in PENDING_STATES:
            return "pending"
        conclusion = (check.get("conclusion") or state).upper()
        if conclusion in FAILED_CONCLUSIONS:
            failed = True
    return "failed" if failed else "passed"


def review_reason(head: str, last_review: dict[str, Any] | None) -> str | None:
    """Why the bot still owes a review of `head`, or None when it already gave a verdict."""
    if last_review is None:
        return "new"
    if last_review.get("commit_id") != head:
        return "new_head"
    if last_review.get("state") in FINAL_STATES:
        return None
    return "unfinished"


def round_reason(head: str, last_review: dict[str, Any] | None,
                 submitted_at: str | None) -> tuple[str | None, str]:
    """(why a review is owed, why not) when only an author submission opens a round."""
    if last_review is None or last_review.get("state") == "DISMISSED":
        return review_reason(head, last_review), ""
    same_head = last_review.get("commit_id") == head
    if submitted_at and submitted_at > (last_review.get("submitted_at") or ""):
        return ("requested" if same_head else "new_head"), ""
    return None, ("already_reviewed" if same_head else "not_submitted")


def classify(pr: dict[str, Any], last_review: dict[str, Any] | None, skip_authors: set[str],
             submitted_at: str | None = None, any_change: bool = False) -> dict[str, Any]:
    head = pr.get("headRefOid", "")
    ci = ci_state(pr.get("statusCheckRollup"))
    entry = {
        "number": pr["number"],
        "title": pr.get("title", ""),
        "author": (pr.get("author") or {}).get("login", ""),
        "head": head[:12],
        "ci": ci,
        "last_review": (last_review or {}).get("state"),
        "last_reviewed": ((last_review or {}).get("commit_id") or "")[:12] or None,
        "reviewed_at": (last_review or {}).get("submitted_at"),
        "submitted_at": submitted_at,
    }
    labels = {label.get("name", "") for label in pr.get("labels", []) if isinstance(label, dict)}
    if SKIP_REVIEW_LABEL in labels:
        return {**entry, "bucket": "skipped", "reason": "review_skipped_by_label"}
    if pr.get("isDraft"):
        return {**entry, "bucket": "skipped", "reason": "draft"}
    if entry["author"].casefold() in DEPENDABOT_LOGINS:
        return {**entry, "bucket": "skipped", "reason": "dependabot"}
    if entry["author"] in skip_authors:
        return {**entry, "bucket": "skipped", "reason": "own_pr"}
    approval_at = (last_review or {}).get("approval_at")
    if approval_at is None and (last_review or {}).get("state") == "APPROVED":
        approval_at = (last_review or {}).get("submitted_at")
    approval_is_active = pr.get("reviewDecision") == "APPROVED" or approval_at is not None
    explicitly_resubmitted = bool(submitted_at and approval_at and submitted_at > approval_at)
    # Suppress incidental pushes after approval, but honor an explicit author
    # submission that starts a new round.
    if approval_is_active and not explicitly_resubmitted:
        return {**entry, "bucket": "skipped", "reason": "approved",
                "reviewed_at": approval_at or (last_review or {}).get("submitted_at")}
    explicit_round = bool(
        submitted_at and last_review and submitted_at > (last_review.get("submitted_at") or "")
    )
    if explicit_round:
        same_head = last_review.get("commit_id") == head
        reason, idle = ("requested" if same_head else "new_head"), ""
    elif any_change:
        reason, idle = review_reason(head, last_review), "already_reviewed"
    else:
        reason, idle = round_reason(head, last_review, submitted_at)
    if reason is None:
        return {**entry, "bucket": "skipped", "reason": idle,
                "reviewed_at": (last_review or {}).get("submitted_at")}
    if ci == "pending":
        return {**entry, "bucket": "waiting_ci", "reason": reason}
    return {**entry, "bucket": "ready", "reason": reason}


def last_bot_review(gh: Gh, number: int, bot_login: str) -> dict[str, Any] | None:
    jq = '.[]|select(.state!="PENDING")|{state,commit_id,submitted_at,html_url,login:.user.login}'
    out = gh(["api", f"repos/{{owner}}/{{repo}}/pulls/{number}/reviews", "--paginate", "--jq", jq])
    reviews = [json.loads(line) for line in out.splitlines() if line.strip()]
    reviews.sort(key=lambda r: r.get("submitted_at") or "")
    bot_reviews = [review for review in reviews if review.get("login") == bot_login]

    # Comments do not cancel an approval; only another decisive review from
    # the same reviewer does. Keep the newest still-active approval timestamp
    # so an explicit author submission can be distinguished from a push.
    latest_decision_by_reviewer: dict[str, dict[str, Any]] = {}
    for review in reviews:
        if review.get("state") in FINAL_STATES | {"DISMISSED"}:
            latest_decision_by_reviewer[review.get("login") or ""] = review
    approval_times = [
        review.get("submitted_at") for review in latest_decision_by_reviewer.values()
        if review.get("state") == "APPROVED" and review.get("submitted_at")
    ]
    latest_bot_review = bot_reviews[-1] if bot_reviews else None
    if latest_bot_review is None:
        if not approval_times:
            return None
        latest_bot_review = {"state": None, "commit_id": None, "submitted_at": None}
    return {**latest_bot_review, "approval_at": max(approval_times, default=None)}


def last_submission(gh: Gh, number: int, bot_login: str) -> str | None:
    """When the author last sent the PR to review: "Ready for review", or a request naming the bot."""
    jq = ('.[]|select(.event=="ready_for_review" or (.event=="review_requested" and '
          f'.requested_reviewer.login=="{bot_login}"))|.created_at')
    out = gh(["api", f"repos/{{owner}}/{{repo}}/issues/{number}/timeline", "--paginate", "--jq", jq])
    return max((line.strip() for line in out.splitlines() if line.strip()), default=None)


def cached_submission(gh: Gh, pr: dict[str, Any], review: dict[str, Any], bot_login: str,
                      cache: Submissions | None) -> str | None:
    """`last_submission`, re-read only when the PR or the bot's last review changed.
    A submission updates the PR's `updatedAt`; without that field nothing is cached."""
    updated = pr.get("updatedAt")
    if cache is None or not updated:
        return last_submission(gh, pr["number"], bot_login)
    key = (updated, review.get("submitted_at") or "")
    hit = cache.get(pr["number"])
    if hit is None or hit[0] != key:
        hit = cache[pr["number"]] = (key, last_submission(gh, pr["number"], bot_login))
    return hit[1]


def build_queue(gh: Gh, bot_login: str = BOT_LOGIN, skip_authors: set[str] | None = None,
                limit: int = 100, any_change: bool = False,
                submissions: Submissions | None = None) -> dict[str, list[dict[str, Any]]]:
    fields = "number,title,isDraft,headRefOid,updatedAt,author,reviewDecision,statusCheckRollup,labels"
    prs = json.loads(gh(["pr", "list", "--state", "open", "--limit", str(limit), "--json", fields]) or "[]")
    queue: dict[str, list[dict[str, Any]]] = {"ready": [], "waiting_ci": [], "skipped": []}
    for pr in prs:
        # Drafts and Dependabot PRs are skipped without a review lookup.
        author = ((pr.get("author") or {}).get("login") or "").casefold()
        skip_lookup = bool(pr.get("isDraft")) or author in DEPENDABOT_LOGINS
        review = None if skip_lookup else last_bot_review(gh, pr["number"], bot_login)
        # The timeline is read only when an earlier review makes the submission time matter.
        submitted = None
        has_approval = (pr.get("reviewDecision") == "APPROVED"
                        or (review or {}).get("approval_at") is not None)
        if review is not None and (not any_change or has_approval):
            submitted = cached_submission(gh, pr, review, bot_login, submissions)
        entry = classify(pr, review, skip_authors or set(), submitted, any_change)
        queue[entry.pop("bucket")].append(entry)
    return queue


def format_text(queue: dict[str, list[dict[str, Any]]], show_all: bool) -> str:
    lines = [f"#{e['number']}\t{e['reason']}\tci={e['ci']}\t{e['head']}\t{e['title'][:70]}" for e in queue["ready"]]
    if show_all:
        lines += [f"#{e['number']}\twaiting_ci({e['reason']})\t{e['head']}\t{e['title'][:70]}" for e in queue["waiting_ci"]]
        lines += [f"#{e['number']}\tskip:{e['reason']}" for e in queue["skipped"]]
    return "\n".join(lines) if lines else "nothing to review"


def parse_args(argv: list[str]) -> argparse.Namespace:
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    p.add_argument("--json", action="store_true", help="machine-readable output (all buckets)")
    p.add_argument("--all", action="store_true", help="also list waiting_ci and skipped PRs in text mode")
    p.add_argument("--bot-login", default=BOT_LOGIN, help=f"reviewer login (default {BOT_LOGIN})")
    p.add_argument("--skip-author", action="append", default=[], metavar="LOGIN", help="skip PRs by this author (repeatable)")
    p.add_argument("--limit", type=int, default=100, help="max open PRs to inspect")
    p.add_argument("--any-change", action="store_true",
                   help="review every new head, without waiting for the author to submit it")
    return p.parse_args(argv)


def main(argv: list[str] | None = None, gh: Gh = run_gh) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    try:
        queue = build_queue(gh, args.bot_login, set(args.skip_author), args.limit, args.any_change)
    except (GhError, json.JSONDecodeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    print(json.dumps(queue, indent=2) if args.json else format_text(queue, args.all))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
