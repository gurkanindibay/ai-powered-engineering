#!/usr/bin/env python3
"""Claim issues (and PRs) so different agent harnesses can identify each other.

A claim is three GitHub labels applied together:

    in progress            the work is taken (AGENTS.md rule 10)
    agent:<name>           readable agent name from scripts/agent_names.py,
                           bound to the model (e.g. agent:Alparslan = Sonnet)
    claim:<harness>/<id>   owner: harness (codex, claude, antigravity, ...) and
                           its session id in ONE label, so they can't drift apart

Any agent can read the labels to see who is working on an issue and, with the
session id, find that session. `claim` refuses an issue another session owns
(including legacy bare `in progress` issues with no owner) unless `--force`.

Usage:
    python3 scripts/issue_claim.py claim 123 --harness claude --session <id> --model <model-id>
    python3 scripts/issue_claim.py sync 123 --pr 130      # copy the issue's labels to its PR
    python3 scripts/issue_claim.py mark-review-skip 123 [--pr 130] # label issue and optional PR
    python3 scripts/issue_claim.py create-review-skip --title "..." --body "..."
    python3 scripts/issue_claim.py status 123 [--json]
    python3 scripts/issue_claim.py release 123 --harness claude --session <id>
    python3 scripts/issue_claim.py claim 123 --harness codex --model gpt-6.2-sol
                                                  # session from $AGENT_SESSION_ID or generated

`claim` needs the model (--model or $AGENT_MODEL). It prints the agent's name
and a session title starting with `[<name>]`; use it as the harness session
title. `release` frees the name.

The PR that delivers an issue carries the same labels, so the PR shows its
owner too: `sync <issue> --pr <pr>` copies them (run it when the PR is opened),
`claim ... --pr <pr>` claims and syncs in one step, and `release ... --pr <pr>`
removes the claim from both. A PR already owned by another session is refused.

Handover (docs/engineering-process/token-aware-harness-and-handover-analysis.md 4.5):
`transfer <n> --harness <old> --session <id> --to-harness <new> --to-session <id>
--to-model <model>` swaps `claim:<old>` -> `claim:<new>` and `agent:<old>` ->
`agent:<new>` with no unclaimed gap (the new label lands before the old one is
removed), and records `handover:count-N` plus `handover:pending`. It refuses at
MAX_HANDOVERS (3) so a task cannot ping-pong forever. The incoming owner runs
`accept <n> --harness <new> --session <id>` to clear `handover:pending`.
`release` clears all `handover:*` labels.

Session id resolution: --session, then $AGENT_SESSION_ID, then the harness
variable ($CLAUDE_SESSION_ID, $CODEX_SESSION_ID, $ANTIGRAVITY_SESSION_ID),
then a generated id that is printed. Keep it: `release` needs the same id
(the harness variables may not be set by every harness).

Exit codes: 0 ok, 1 claim refused (owned by someone else), 2 usage/gh error.
Uses the REST API: `gh issue edit --add-label` fails on the classic-Projects
GraphQL error in this repository.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.parse
import uuid
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Callable

import agent_names
import claim_guards

IN_PROGRESS = "in progress"
CLAIM_PREFIX = "claim:"
KNOWN_HARNESSES = ("codex", "claude", "antigravity")
AGENT_PREFIX = agent_names.LABEL_PREFIX
AGENT_COLOR = "0e8a16"
HANDOVER_PREFIX = "handover:"
HANDOVER_PENDING = f"{HANDOVER_PREFIX}pending"
HANDOVER_COUNT_PREFIX = f"{HANDOVER_PREFIX}count-"
MAX_HANDOVERS = 3  # anti-thrash cap: a task handed over this often parks for the reviewer/human
HANDOVER_COLOR = "d93f0b"
REVIEW_SKIP_LABEL = "review:skip"
LABEL_COLORS = {IN_PROGRESS: "fbca04", CLAIM_PREFIX: "5319e7", REVIEW_SKIP_LABEL: "d4c5f9"}
MAX_LABEL = 50  # GitHub label name limit
_SLUG = re.compile(r"[^a-z0-9._-]+")

Runner = Callable[[list[str]], str]


class ClaimError(Exception):
    """Usage or gh failure (exit 2)."""


@dataclass
class Owner:
    in_progress: bool
    harness: str | None
    session: str | None

    @property
    def owned(self) -> bool:
        return self.harness is not None and self.session is not None


def slug(value: str) -> str:
    return _SLUG.sub("-", value.strip().lower()).strip("-")


def resolve_session(harness: str, explicit: str | None, env: dict[str, str]) -> str:
    candidates = [explicit, env.get("AGENT_SESSION_ID"), env.get(f"{harness.upper()}_SESSION_ID")]
    value = next((c for c in candidates if c and c.strip()), None)
    session = slug(value) if value else uuid.uuid4().hex[:12]
    session = session[: MAX_LABEL - len(CLAIM_PREFIX) - len(harness) - 1].strip("-")
    if not session:
        raise ClaimError("session id is empty after normalisation")
    return session


def claim_label(harness: str, session: str) -> str:
    return f"{CLAIM_PREFIX}{harness}/{session}"


def claims_in(labels: list[str]) -> list[tuple[str, str]]:
    found = []
    for label in sorted(labels):
        if label.startswith(CLAIM_PREFIX) and "/" in label:
            harness, session = label[len(CLAIM_PREFIX):].split("/", 1)
            found.append((harness, session))
    return found


def parse_owner(labels: list[str]) -> Owner:
    """The owner is encoded in ONE label, `claim:<harness>/<session>`, so a
    harness and its session can never be separated or mismatched."""
    claims = claims_in(labels)
    harness, session = claims[0] if claims else (None, None)
    return Owner(IN_PROGRESS in labels or bool(claims), harness, session)


def gh(args: list[str]) -> str:
    try:
        done = subprocess.run(["gh", *args], capture_output=True, text=True, check=False)
    except FileNotFoundError as exc:
        raise ClaimError("gh CLI not found") from exc
    if done.returncode != 0:
        msg = f"{done.stderr.strip()} {done.stdout.strip()}".strip()
        raise ClaimError(f"gh {' '.join(args[:3])} failed: {msg[:300]}")
    return done.stdout


def repo_slug(run: Runner) -> str:
    return run(["repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner"]).strip()


def read_labels(run: Runner, repo: str, number: int) -> list[str]:
    out = run(["api", f"repos/{repo}/issues/{number}", "--jq", "[.labels[].name]"])
    return json.loads(out or "[]")


def ensure_label(run: Runner, repo: str, name: str) -> None:
    if name.startswith(AGENT_PREFIX):
        color = AGENT_COLOR
    elif name.startswith(HANDOVER_PREFIX):
        color = HANDOVER_COLOR
    elif name == REVIEW_SKIP_LABEL:
        color = LABEL_COLORS[REVIEW_SKIP_LABEL]
    else:
        color = LABEL_COLORS[IN_PROGRESS if name == IN_PROGRESS else CLAIM_PREFIX]
    try:
        run(["api", "-X", "POST", f"repos/{repo}/labels", "-f", f"name={name}", "-f", f"color={color}"])
    except ClaimError as exc:
        if "already_exists" not in str(exc):
            raise


def add_labels(run: Runner, repo: str, number: int, names: list[str]) -> None:
    for name in names:
        ensure_label(run, repo, name)
    args = ["api", "-X", "POST", f"repos/{repo}/issues/{number}/labels"]
    for name in names:
        args += ["-f", f"labels[]={name}"]
    run(args)


def remove_label(run: Runner, repo: str, number: int, name: str) -> None:
    quoted = urllib.parse.quote(name, safe="")  # `/` and `:` must not split the path
    try:
        run(["api", "-X", "DELETE", f"repos/{repo}/issues/{number}/labels/{quoted}"])
    except ClaimError as exc:
        if "404" not in str(exc):
            raise


EVENT_RETRIES = 5
EVENT_RETRY_SECONDS = 1.0


def claim_order(run: Runner, repo: str, number: int, labels: list[str], own: str) -> list[str]:
    """Claim labels still on the issue, oldest first by GitHub's own event order.

    The server assigns `labeled` event ids in the order the writes landed, so
    every session that re-reads after its own write agrees on who was first.
    The events API can lag a label write by a few seconds, so retry until our
    own `labeled` event is listed; only then is the order trustworthy.
    """
    order: list[str] = []
    for attempt in range(EVENT_RETRIES):
        out = run(["api", "--paginate", f"repos/{repo}/issues/{number}/events",
                   "--jq", r'.[] | select(.event=="labeled") | "\(.id) \(.label.name)"'])
        order = []
        for line in sorted((l for l in out.splitlines() if l.strip()), key=lambda l: int(l.split(" ", 1)[0])):
            name = line.split(" ", 1)[1]
            if name.startswith(CLAIM_PREFIX) and name in labels and name not in order:
                order.append(name)
        if own in order:
            return order
        if attempt < EVENT_RETRIES - 1:
            time.sleep(EVENT_RETRY_SECONDS)
    # Our event never showed up: do not guess an order that could disagree
    # with the other session's. If anyone else holds a claim label, treat
    # ours as lost (safe: we back off); if nobody does, we are the only claimer.
    others = sorted(l for l in labels if l.startswith(CLAIM_PREFIX) and l != own)
    return others + [own]


def claim(run: Runner, repo: str, number: int, harness: str, session: str, force: bool) -> tuple[bool, str]:
    labels = read_labels(run, repo, number)
    owner = parse_owner(labels)
    mine_label = claim_label(harness, session)
    mine = owner.harness == harness and owner.session == session
    if owner.in_progress and not mine and not force:
        who = f"{owner.harness}/{owner.session}" if owner.owned else "an unidentified agent (bare `in progress`)"
        return False, f"#{number} is already in progress, owned by {who}; pick another issue"
    if force:
        for label in labels:
            if label.startswith(CLAIM_PREFIX) and label != mine_label:
                remove_label(run, repo, number, label)
                drop_unused_claim_label(run, repo, label)
    add_labels(run, repo, number, [l for l in (IN_PROGRESS, mine_label) if l not in labels])
    if force:
        return True, f"#{number} claimed by {harness}/{session}"
    # Concurrent claims: the earliest claim label by server event order wins.
    # A loser removes only its own claim label; `in progress` stays for the winner.
    current = read_labels(run, repo, number)
    first = claim_order(run, repo, number, current, mine_label)[0]
    if first != mine_label:
        remove_label(run, repo, number, mine_label)
        drop_unused_claim_label(run, repo, mine_label)
        return False, f"#{number} was claimed first by {first[len(CLAIM_PREFIX):]}; backed off"
    return True, f"#{number} claimed by {harness}/{session}"


def names_used_by_others(run: Runner, repo: str, own: str) -> set[str]:
    """Agent names on open in-progress issues/PRs owned by another session: the
    only view of agents that do not share this machine's reservation file."""
    out = run(["api", "--paginate",
               f"repos/{repo}/issues?state=open&per_page=100&labels={urllib.parse.quote(IN_PROGRESS)}",
               "--jq", ".[] | [.labels[].name] | @json"])
    taken: set[str] = set()
    for line in filter(str.strip, out.splitlines()):
        labels = json.loads(line)
        if own not in labels:
            taken.update(l[len(AGENT_PREFIX):] for l in labels if l.startswith(AGENT_PREFIX))
    return taken


def assign_name(run: Runner, repo: str, number: int, harness: str, session: str, model: str,
                state: Path, *, worktree: str | None = None, branch: str | None = None) -> str:
    """Reserve the agent's name, label the issue with it, return the session title."""
    entry = agent_names.reserve(state, harness, session, model, issue=number,
                                taken_elsewhere=names_used_by_others(run, repo, claim_label(harness, session)),
                                worktree=worktree, branch=branch)
    wanted = agent_names.label_for(entry["name"])
    labels = read_labels(run, repo, number)
    for label in labels:
        if label.startswith(AGENT_PREFIX) and label != wanted:
            remove_label(run, repo, number, label)
    if wanted not in labels:
        add_labels(run, repo, number, [wanted])
    title = run(["api", f"repos/{repo}/issues/{number}", "--jq", ".title"]).strip()
    return agent_names.session_title(entry["name"], number, title)


def drop_unused_claim_label(run: Runner, repo: str, label: str) -> None:
    """Delete a repo-level claim label once no issue or PR carries it."""
    if not label.startswith(CLAIM_PREFIX):
        return
    quoted = urllib.parse.quote(label, safe="")
    users = run(["api", f"repos/{repo}/issues?state=all&per_page=1&labels={quoted}", "--jq", "length"]).strip()
    if users == "0":
        try:
            run(["api", "-X", "DELETE", f"repos/{repo}/labels/{quoted}"])
        except ClaimError as exc:
            if "404" not in str(exc):
                raise


def sync_pr(run: Runner, repo: str, issue: int, pr: int, force: bool = False) -> tuple[bool, str]:
    """Copy claim, agent-name and review-skip labels from the issue to its PR."""
    issue_labels = read_labels(run, repo, issue)
    claims = [f"{CLAIM_PREFIX}{h}/{s}" for h, s in claims_in(issue_labels)]
    if not claims:
        return False, f"#{issue} has no claim label to copy; claim it first"
    pr_labels = read_labels(run, repo, pr)
    foreign = [c for c in claims_in(pr_labels) if f"{CLAIM_PREFIX}{c[0]}/{c[1]}" not in claims]
    if foreign and not force:
        return False, f"PR #{pr} is already owned by {foreign[0][0]}/{foreign[0][1]}; not overwriting"
    for harness, session in foreign:
        remove_label(run, repo, pr, f"{CLAIM_PREFIX}{harness}/{session}")
        drop_unused_claim_label(run, repo, f"{CLAIM_PREFIX}{harness}/{session}")
    names = [l for l in issue_labels if l.startswith(AGENT_PREFIX)]
    if names:
        for label in pr_labels:
            if label.startswith(AGENT_PREFIX) and label not in names:
                remove_label(run, repo, pr, label)
    review_skip = [REVIEW_SKIP_LABEL] if REVIEW_SKIP_LABEL in issue_labels else []
    missing = [l for l in (IN_PROGRESS, *claims, *names, *review_skip) if l not in pr_labels]
    if missing:
        add_labels(run, repo, pr, missing)
    return True, f"PR #{pr} labeled like #{issue} ({', '.join(claims)})"


def handover_count(labels: list[str]) -> int:
    """Number of handovers recorded by `handover:count-N` labels (highest wins).

    A soft, label-based cap: removing the label by hand resets the counter, which
    is acceptable (a human deliberately restarting the task), so this is advisory.
    """
    counts = [int(l[len(HANDOVER_COUNT_PREFIX):]) for l in labels
              if l.startswith(HANDOVER_COUNT_PREFIX) and l[len(HANDOVER_COUNT_PREFIX):].isdigit()]
    return max(counts, default=0)


def transfer(run: Runner, repo: str, number: int, harness: str, session: str,
             to_harness: str, to_session: str, force: bool = False,
             pr: int | None = None) -> tuple[bool, str, int]:
    """Swap the claim from one harness identity to another without a gap.

    The new `claim:` label is added before the old one is removed, so the issue
    is never unclaimed and a third idle agent cannot take it mid-handover.
    Records `handover:count-N` and `handover:pending`; refuses at MAX_HANDOVERS,
    which is a soft label-based cap (removing the label resets it by hand).
    Returns (ok, message, new_count).
    """
    labels = read_labels(run, repo, number)
    owner = parse_owner(labels)
    old_label = claim_label(harness, session)
    new_label = claim_label(to_harness, to_session)
    if not owner.owned:
        return False, f"#{number} has no claim label to transfer; claim it first", 0
    if not force and not (owner.harness == harness and owner.session == session):
        return False, f"#{number} is owned by {owner.harness}/{owner.session}, not {harness}/{session}", 0
    source = f"{owner.harness}/{owner.session}" if owner.owned else "unclaimed"
    if old_label == new_label:
        return False, "transfer target is the current owner", handover_count(labels)
    count = handover_count(labels)
    if count >= MAX_HANDOVERS:
        return False, (f"#{number} already had {count} handovers (MAX_HANDOVERS={MAX_HANDOVERS}); "
                       "park it and wake the reviewer or a human"), count
    new_count = count + 1
    new_count_label = f"{HANDOVER_COUNT_PREFIX}{new_count}"
    targets = [number] + ([pr] if pr is not None else [])
    for target in targets:
        current = labels if target == number else read_labels(run, repo, target)
        add_labels(run, repo, target, [l for l in (IN_PROGRESS, new_label, new_count_label, HANDOVER_PENDING)
                                       if l not in current])
        for label in current:  # only after the new claim is in place
            stale_claim = label.startswith(CLAIM_PREFIX) and label != new_label
            stale_count = label.startswith(HANDOVER_COUNT_PREFIX) and label != new_count_label
            if stale_claim or stale_count:
                remove_label(run, repo, target, label)
    drop_unused_claim_label(run, repo, old_label)
    return True, (f"#{number} transferred {source} -> {to_harness}/{to_session} "
                  f"(handover {new_count}/{MAX_HANDOVERS})"), new_count


def accept(run: Runner, repo: str, number: int, harness: str, session: str, pr: int | None = None) -> tuple[bool, str]:
    """The incoming owner confirms the handover: clears `handover:pending`."""
    labels = read_labels(run, repo, number)
    owner = parse_owner(labels)
    if not (owner.harness == harness and owner.session == session):
        return False, f"#{number} is owned by {owner.harness}/{owner.session}, not {harness}/{session}"
    for target in [number] + ([pr] if pr is not None else []):
        remove_label(run, repo, target, HANDOVER_PENDING)
    return True, f"#{number} handover accepted by {harness}/{session}"


def release(run: Runner, repo: str, number: int, harness: str, session: str, force: bool,
            pr: int | None = None) -> tuple[bool, str]:
    labels = read_labels(run, repo, number)
    owner = parse_owner(labels)
    if owner.in_progress and not force and not (owner.harness == harness and owner.session == session):
        return False, f"#{number} is owned by {owner.harness}/{owner.session}, not {harness}/{session}"
    pr_labels = read_labels(run, repo, pr) if pr is not None else []
    owned_prefixes = (CLAIM_PREFIX, AGENT_PREFIX, HANDOVER_PREFIX)
    for label in dict.fromkeys([IN_PROGRESS, *(l for l in labels + pr_labels if l.startswith(owned_prefixes))]):
        if pr is not None:
            remove_label(run, repo, pr, label)  # PR first: the repo label is dropped once unused
        remove_label(run, repo, number, label)
        drop_unused_claim_label(run, repo, label)
    return True, f"#{number} released" + (f" (and PR #{pr})" if pr is not None else "")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("action", choices=["claim", "status", "release", "sync", "mark-review-skip", "create-review-skip", "transfer", "accept", "doctor"])
    parser.add_argument("number", nargs="?", type=int, help="issue or PR number (omitted for doctor)")
    parser.add_argument("--harness", help=f"harness name, e.g. {', '.join(KNOWN_HARNESSES)}")
    parser.add_argument("--session", help="harness session id (default: env or generated)")
    parser.add_argument("--model", help="model id, e.g. claude-sonnet-5-5; picks the agent name (claim; default: $AGENT_MODEL)")
    parser.add_argument("--pr", type=int, help="PR delivering the issue: labeled like the issue (claim/sync) or cleared (release)")
    parser.add_argument("--worktree", help="worktree path for claim/release/doctor git checks (default: cwd)")
    parser.add_argument("--discard-wip", action="store_true", help="release even if the worktree has dirty/unpushed/non-PR WIP")
    parser.add_argument("--handoff", action="store_true", help="release after handover capture without failing dirty/unpushed checks")
    parser.add_argument("--allow-multi", action="store_true", help="allow claiming another active issue in the same session")
    parser.add_argument("--allow-dirty", action="store_true", help="allow claiming when target worktree has uncommitted changes")
    parser.add_argument("--to-harness", help="transfer: harness of the incoming owner")
    parser.add_argument("--to-session", help="transfer: session id of the incoming owner")
    parser.add_argument("--to-model", help="transfer: model id of the incoming owner (picks its agent name)")
    parser.add_argument("--repo", help="owner/name (default: current repo)")
    parser.add_argument("--title", help="title for create-review-skip")
    parser.add_argument("--body", help="body for create-review-skip")
    parser.add_argument("--force", action="store_true", help="take over / release another owner's claim")
    parser.add_argument("--json", action="store_true", help="machine-readable output")
    return parser


def _format_doctor_text(report: dict) -> str:
    if report["ok"]:
        return "doctor: clean (no orphaned dirty worktrees, un-PR'd branches, or stale claims)"
    lines = []
    for item in report["orphaned_dirty_worktrees"]:
        lines.append(
            f"ORPHANED WIP: {item['worktree']} (branch={item['branch']}, "
            f"dirty={item['dirty_count']}, unpushed={item['unpushed_commits']})"
        )
    for item in report["branches_without_pr"]:
        lines.append(
            f"UN-PR'D BRANCH: {item['worktree']} (branch={item['branch']}, "
            f"ahead={item['ahead_commits']}, issue={item['claimed_issue']})"
        )
    for item in report["stale_claims"]:
        lines.append(
            f"STALE CLAIM: #{item['issue']} (worktree={item['worktree']}, "
            f"missing_wt={item['worktree_missing']}, missing_res={item['missing_reservation']})"
        )
    return "\n".join(lines)


def main(argv: list[str] | None = None, run: Runner = gh, env: dict[str, str] | None = None,
         cwd: str | Path | None = None) -> int:
    args = build_parser().parse_args(argv)
    env = dict(os.environ) if env is None else env
    target_cwd = Path(args.worktree or cwd or env.get("AGENT_WORKTREE") or os.getcwd())
    skip_git = env.get(claim_guards.SKIP_GIT_ENV, "").lower() in {"1", "true", "yes"}
    try:
        if args.action == "create-review-skip":
            if not args.title or not args.body:
                raise ClaimError("--title and --body are required for create-review-skip")
            repo = args.repo or repo_slug(run)
            ensure_label(run, repo, REVIEW_SKIP_LABEL)
            url = run(["issue", "create", "--title", args.title, "--body", args.body,
                       "--label", REVIEW_SKIP_LABEL]).strip()
            match = re.search(r"/issues/(\d+)(?:\D|$)", url)
            if not match:
                raise ClaimError(f"gh issue create returned an unrecognized issue URL: {url[:200]}")
            payload = {"ok": True, "issue": int(match.group(1)), "url": url}
            print(json.dumps(payload) if args.json else url)
            return 0
        if args.action == "doctor":
            state = agent_names.default_state_path(env)
            reservations = [e for e in agent_names.read_state(state) if agent_names.alive(e, agent_names.now_utc())]
            report = claim_guards.run_doctor(state, target_cwd, run, reservations)
            print(json.dumps(report, ensure_ascii=False) if args.json else _format_doctor_text(report))
            return 0 if report["ok"] else 1
        if args.number is None:
            raise ClaimError(f"issue/PR number is required for {args.action}")
        repo = args.repo or repo_slug(run)
        if args.action == "mark-review-skip":
            add_labels(run, repo, args.number, [REVIEW_SKIP_LABEL])
            message = f"Applied {REVIEW_SKIP_LABEL} to issue #{args.number}"
            if args.pr is not None:
                add_labels(run, repo, args.pr, [REVIEW_SKIP_LABEL])
                message += f" and PR #{args.pr}"
            print(json.dumps({"ok": True, "message": message}) if args.json else message)
            return 0
        if args.action == "status":
            owner = parse_owner(read_labels(run, repo, args.number))
            payload = {"issue": args.number, **asdict(owner), "owned": owner.owned}
            print(json.dumps(payload) if args.json else
                  f"#{args.number}: in_progress={owner.in_progress} harness={owner.harness} session={owner.session}")
            return 0
        if args.action == "sync":
            if args.pr is None:
                raise ClaimError("--pr is required for sync")
            ok, message = sync_pr(run, repo, args.number, args.pr, args.force)
            if ok:
                state = agent_names.default_state_path(env)
                linked = claim_guards.is_linked_task_worktree(target_cwd)
                meta = claim_guards.read_claim(state, args.number) or {}
                harness_id = str(meta.get("harness") or "")
                session_id = str(meta.get("session") or "")
                if harness_id and session_id:
                    updated = claim_guards.record_claim(
                        state, args.number, harness_id, session_id,
                        worktree=linked[0] if linked else meta.get("worktree"),
                        branch=linked[1] if linked else meta.get("branch"),
                        pr=args.pr,
                    )
                    if updated.get("model"):
                        claim_guards.sync_lease(
                            claim_guards.sessions_dir_for(state, env),
                            harness_id, session_id,
                            model=str(updated["model"]), agent_name=None,
                            issue=args.number, worktree=updated.get("worktree"),
                            branch=updated.get("branch"), pr=args.pr,
                        )
            print(json.dumps({"ok": ok, "message": message}) if args.json else message)
            return 0 if ok else 1
        if not args.harness:
            raise ClaimError("--harness is required for claim/release")
        harness = slug(args.harness)
        session = resolve_session(harness, args.session, env)
        extra: dict[str, object] = {}
        if args.action == "accept":
            ok, message = accept(run, repo, args.number, harness, session, args.pr)
        elif args.action == "transfer":
            if not (args.to_harness and args.to_session):
                raise ClaimError("--to-harness and --to-session are required for transfer")
            model = args.to_model or env.get("AGENT_MODEL")
            if not model:
                raise ClaimError("--to-model (or $AGENT_MODEL) is required for transfer: it picks the incoming agent name")
            state = agent_names.default_state_path(env)
            agent_names.read_state(state)
            agent_names.require_family(agent_names.load_roster(), model)
            to_harness = slug(args.to_harness)
            to_session = resolve_session(to_harness, args.to_session, env)
            ok, message, count = transfer(run, repo, args.number, harness, session, to_harness, to_session,
                                          args.force, args.pr)
            if ok:
                agent_names.release(state, harness, session, issue=args.number)
                linked = claim_guards.is_linked_task_worktree(target_cwd)
                wt_root = linked[0] if linked else None
                branch = linked[1] if linked else None
                title = assign_name(run, repo, args.number, to_harness, to_session, model, state,
                                    worktree=wt_root, branch=branch)
                agent_name = title[1:title.index("]")]
                claim_guards.record_claim(
                    state, args.number, to_harness, to_session, model=model,
                    worktree=wt_root, branch=branch, pr=args.pr,
                )
                claim_guards.sync_lease(
                    claim_guards.sessions_dir_for(state, env),
                    to_harness, to_session, model=model, agent_name=agent_name,
                    issue=args.number, worktree=wt_root, branch=branch, pr=args.pr,
                    unfence=True,
                )
                if args.pr is not None:
                    sync_pr(run, repo, args.number, args.pr, True)
                extra = {"agent": agent_name, "session_title": title,
                         "handover_count": count, "to_harness": to_harness, "to_session": to_session}
                message = f"{message}; incoming agent {extra['agent']}"
            else:
                extra = {"handover_count": count}
        elif args.action == "release":
            state = agent_names.default_state_path(env)
            ok, message = (True, "")
            if not skip_git:
                ok, message = claim_guards.check_release_preconditions(
                    state, args.number, target_cwd, run,
                    explicit_worktree=args.worktree,
                    discard_wip=args.discard_wip,
                    handoff=args.handoff,
                )
            if ok:
                owners = claims_in(read_labels(run, repo, args.number)) or [(harness, session)]
                ok, message = release(run, repo, args.number, harness, session, args.force, args.pr)
                if ok:
                    claim_guards.remove_claim(state, args.number)
                    sessions_dir = claim_guards.sessions_dir_for(state, env)
                    for owner_harness, owner_session in owners:
                        agent_names.release(state, owner_harness, owner_session, issue=args.number)
                        remaining = agent_names.active_issues_for_session(state, owner_harness, owner_session)
                        claim_guards.clear_lease(sessions_dir, owner_harness, owner_session, remaining)
        else:
            model = args.model or env.get("AGENT_MODEL")
            if not model:
                raise ClaimError("--model (or $AGENT_MODEL) is required for claim: it picks your agent name")
            state = agent_names.default_state_path(env)
            # Fail before touching GitHub on a broken state file or an unlisted model.
            agent_names.read_state(state)
            agent_names.require_family(agent_names.load_roster(), model)
            active_issues = agent_names.active_issues_for_session(state, harness, session)
            ok, message = (True, "")
            if not skip_git:
                ok, message = claim_guards.check_claim_preconditions(
                    state, args.number, harness, session, target_cwd,
                    active_session_issues=active_issues,
                    explicit_worktree=args.worktree,
                    allow_multi=args.allow_multi,
                    allow_dirty=args.allow_dirty,
                    force=args.force,
                )
            if ok:
                previous = claims_in(read_labels(run, repo, args.number)) if args.force else []
                ok, message = claim(run, repo, args.number, harness, session, args.force)
                if ok:
                    for owner_harness, owner_session in previous:
                        if (owner_harness, owner_session) != (harness, session):
                            agent_names.release(state, owner_harness, owner_session, issue=args.number)
                    linked = claim_guards.is_linked_task_worktree(target_cwd)
                    wt_root = linked[0] if linked else None
                    branch = linked[1] if linked else None
                    title = assign_name(run, repo, args.number, harness, session, model, state,
                                        worktree=wt_root, branch=branch)
                    agent_name = title[1:title.index("]")]
                    claim_guards.record_claim(
                        state, args.number, harness, session, model=model,
                        worktree=wt_root, branch=branch, pr=args.pr,
                    )
                    claim_guards.sync_lease(
                        claim_guards.sessions_dir_for(state, env),
                        harness, session, model=model, agent_name=agent_name,
                        issue=args.number, worktree=wt_root, branch=branch, pr=args.pr,
                    )
                    extra = {"agent": agent_name, "session_title": title}
                    message = f"{message} as {extra['agent']}"
                if ok and args.pr is not None:
                    ok, pr_message = sync_pr(run, repo, args.number, args.pr, args.force)
                    message = f"{message}; {pr_message}"
        payload = {"ok": ok, "message": message, "harness": harness, "session": session, **extra}
        text = f"{message} (session id: {session})"
        if "session_title" in extra:
            text += f"\nset your harness session title to: {extra['session_title']}"
        print(json.dumps(payload) if args.json else text)
        return 0 if ok else 1
    except (ClaimError, agent_names.RosterError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}) if args.json else f"error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
