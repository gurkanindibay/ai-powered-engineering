#!/usr/bin/env python3
"""Git worktree, branch, PR, and lease guardrails for issue claiming/releasing.

Shared by `scripts/issue_claim.py` and `scripts/token_guard.py` so every
harness enforces clean worktree/PR hygiene and detects orphaned WIP.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import urllib.parse
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

DEFAULT_BRANCHES = frozenset({"master", "main"})
INTERACTIVE_LEASE_TTL_SECONDS = 3600
SKIP_GIT_ENV = "AGENT_CLAIM_SKIP_GIT"

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from engineering_harness import leases as _leases  # type: ignore
except ImportError:
    _leases = None  # pragma: no cover


def git_run(cwd: Path, *args: str) -> subprocess.CompletedProcess[str]:
    """Run git cleanly against `cwd` without refreshing the stat cache."""
    return subprocess.run(
        ["git", "-C", str(cwd), "--no-optional-locks", *args],
        capture_output=True,
        text=True,
        check=False,
    )


def _worktree_git_paths(path: Path) -> tuple[str, Path, Path] | None:
    """Return `(resolved_root, git_dir, common_dir)` in one git subprocess."""
    if not path.exists():
        return None
    res = git_run(path, "rev-parse", "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir")
    if res.returncode != 0:
        return None
    lines = [line.strip() for line in res.stdout.splitlines() if line.strip()]
    if len(lines) < 3:
        return None
    return str(Path(lines[0]).resolve()), Path(lines[1]).resolve(), Path(lines[2]).resolve()


def _current_branch(root: Path) -> str | None:
    """Return the current short branch name, or None for detached HEAD/non-git paths."""
    head = git_run(root, "symbolic-ref", "--quiet", "--short", "HEAD")
    branch = head.stdout.strip() if head.returncode == 0 else ""
    return branch or None


def worktree_root_and_branch(path: Path) -> tuple[str, str | None] | None:
    """Return `(resolved_worktree_root, branch_name_or_none)` or None if not git."""
    probes = _worktree_git_paths(path)
    if probes is None:
        return None
    root = probes[0]
    return root, _current_branch(Path(root))


def is_linked_worktree(path: Path) -> bool:
    """True when `path` is a linked worktree rather than the main checkout."""
    probes = _worktree_git_paths(path)
    return probes is not None and probes[1] != probes[2]


def is_linked_task_worktree(path: Path) -> tuple[str, str] | None:
    """Return `(wt_root, branch)` only for a linked worktree on a non-default branch."""
    probes = _worktree_git_paths(path)
    if probes is None or probes[1] == probes[2]:
        return None
    wt_root = probes[0]
    branch = _current_branch(Path(wt_root))
    if not branch or branch in DEFAULT_BRANCHES:
        return None
    return wt_root, branch


def list_worktrees(repo_path: Path) -> list[tuple[str, str | None]]:
    """Return `[(resolved_path, short_branch_or_none), ...]` from `git worktree list`."""
    res = git_run(repo_path, "worktree", "list", "--porcelain")
    if res.returncode != 0:
        return []
    entries: list[tuple[str, str | None]] = []
    cur_path: str | None = None
    cur_branch: str | None = None
    for raw in res.stdout.splitlines() + [""]:
        line = raw.strip()
        if not line:
            if cur_path:
                entries.append((cur_path, cur_branch))
            cur_path, cur_branch = None, None
        elif line.startswith("worktree "):
            cur_path = str(Path(line[len("worktree "):].strip()).resolve())
        elif line.startswith("branch "):
            ref = line[len("branch "):].strip()
            cur_branch = ref.removeprefix("refs/heads/")
    return entries


def worktree_dirty(path: Path) -> list[str]:
    """Return porcelain status lines when `path` has uncommitted/untracked changes."""
    res = git_run(path, "status", "--porcelain")
    if res.returncode != 0:
        return []
    return [line for line in res.stdout.splitlines() if line.strip()]


def remote_tracking_ref(path: Path, branch: str | None) -> str | None:
    """Return the remote tracking ref for `branch` (ignoring inherited default-branch upstreams)."""
    if not branch or branch in DEFAULT_BRANCHES:
        return None
    up = git_run(path, "rev-parse", "--abbrev-ref", f"{branch}@{{upstream}}")
    if up.returncode == 0 and up.stdout.strip():
        ref = up.stdout.strip()
        remote_leaf = ref.split("/", 1)[-1]
        if remote_leaf not in DEFAULT_BRANCHES and git_run(path, "rev-parse", "--verify", "--quiet", ref).returncode == 0:
            return ref
    origin_ref = f"origin/{branch}"
    if git_run(path, "rev-parse", "--verify", "--quiet", f"refs/remotes/{origin_ref}").returncode == 0:
        return origin_ref
    return None


def has_upstream_ref(path: Path, branch: str | None) -> bool:
    """True when `branch` has an existing upstream ref or `origin/<branch>` ref."""
    return remote_tracking_ref(path, branch) is not None


def unpushed_commit_count(path: Path, branch: str | None) -> int:
    """Count commits on non-default `branch` missing from upstream or origin base."""
    if not branch or branch in DEFAULT_BRANCHES:
        return 0
    ref = remote_tracking_ref(path, branch)
    if ref is not None:
        cnt = git_run(path, "rev-list", "--count", f"{ref}..HEAD")
        return int(cnt.stdout.strip()) if cnt.returncode == 0 and cnt.stdout.strip().isdigit() else 0
    return ahead_of_base_count(path, branch)


def ahead_of_base_count(path: Path, branch: str | None) -> int:
    """Count commits on `branch` ahead of `origin/master`, `origin/main`, or `master`."""
    if not branch or branch in DEFAULT_BRANCHES:
        return 0
    for base in ("origin/master", "origin/main", "master", "main"):
        verify = git_run(path, "rev-parse", "--verify", "--quiet", base)
        if verify.returncode == 0:
            cnt = git_run(path, "rev-list", "--count", f"{base}..HEAD")
            if cnt.returncode == 0 and cnt.stdout.strip().isdigit():
                return int(cnt.stdout.strip())
    return 0


def repo_from_remote(env: dict[str, str] | None = None, cwd: str | Path | None = None) -> str | None:
    """`owner/repo` from $GH_REPO, else the origin URL; None if unknown.

    `gh repo view` is GraphQL (403 in cloud sessions). The remote may be a proxy
    URL, so only its last two path segments count.
    """
    value = (os.environ if env is None else env).get("GH_REPO", "").strip()
    if not value:
        try:
            done = git_run(Path(cwd or os.getcwd()), "remote", "get-url", "origin")
        except OSError:
            return None
        value = done.stdout.strip() if done.returncode == 0 else ""
    parts = [p for p in re.split(r"[/:]", value.rstrip("/").removesuffix(".git")) if p]
    return "/".join(parts[-2:]) if len(parts) >= 2 else None


def pr_states_for_branch(run_gh: Callable[[list[str]], str], branch: str,
                         repo: str | None = None) -> list[str] | None:
    """Return uppercase PR states (`OPEN`, `MERGED`, `CLOSED`) for `branch`, or None.

    REST `head=` filters by `owner:branch`, so PRs opened from a fork are not listed.
    """
    repo = repo or repo_from_remote()
    if not repo:
        return None
    head = urllib.parse.quote(f"{repo.split('/')[0]}:{branch}", safe="")
    states: list[str] = []
    page = 1
    while True:
        try:
            out = run_gh(["api", f"repos/{repo}/pulls?state=all&head={head}&per_page=100&page={page}"])
            parsed = json.loads((out or "").strip())
        except Exception:
            return None
        if not isinstance(parsed, list):
            return None
        states += ["MERGED" if item.get("merged_at") else str(item.get("state") or "open").upper()
                   for item in parsed if isinstance(item, dict)]
        if len(parsed) < 100:
            return states
        page += 1


def has_pr_for_branch(run_gh: Callable[[list[str]], str], branch: str, repo: str | None = None) -> bool | None:
    """Return True if any PR exists for `branch`, False if none, None if indeterminate."""
    states = pr_states_for_branch(run_gh, branch, repo)
    return None if states is None else len(states) > 0


def claims_dir_for(state_path: Path) -> Path:
    return state_path.parent / "claims"


def sessions_dir_for(state_path: Path, env: dict[str, str]) -> Path:
    if env.get("HARNESS_SESSIONS_DIR"):
        return Path(env["HARNESS_SESSIONS_DIR"])
    return state_path.parent / "sessions"


def _atomic_write_json(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)


def claim_file(state_path: Path, issue: int) -> Path:
    return claims_dir_for(state_path) / f"{issue}.json"


def read_claim(state_path: Path, issue: int) -> dict[str, Any] | None:
    path = claim_file(state_path, issue)
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else None
    except (OSError, ValueError):
        return None


def all_claims(state_path: Path) -> list[dict[str, Any]]:
    cdir = claims_dir_for(state_path)
    if not cdir.is_dir():
        return []
    found: list[dict[str, Any]] = []
    for path in sorted(cdir.glob("*.json")):
        if path.name == "compact-state.json":
            continue
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(data, dict) and "issue" in data:
                found.append(data)
        except (OSError, ValueError):
            continue
    return found


def record_claim(
    state_path: Path,
    issue: int,
    harness: str,
    session: str,
    *,
    model: str | None = None,
    worktree: str | None = None,
    branch: str | None = None,
    pr: int | None = None,
) -> dict[str, Any]:
    existing = read_claim(state_path, issue) or {}
    payload: dict[str, Any] = {
        "issue": issue,
        "harness": harness,
        "session": session,
        "model": model or existing.get("model"),
        "worktree": worktree if worktree is not None else existing.get("worktree"),
        "branch": branch if branch is not None else existing.get("branch"),
        "pr": pr if pr is not None else existing.get("pr"),
        "updated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }
    _atomic_write_json(claim_file(state_path, issue), payload)
    return payload


def remove_claim(state_path: Path, issue: int) -> None:
    path = claim_file(state_path, issue)
    try:
        path.unlink()
    except FileNotFoundError:
        pass


def record_compact_state(state_path: Path, payload: dict[str, Any]) -> None:
    """Persist pre-compaction WIP summary locally so recovery survives truncation."""
    try:
        _atomic_write_json(claims_dir_for(state_path) / "compact-state.json", payload)
    except OSError as exc:
        print(f"warning: could not save compact-state.json: {exc}", file=sys.stderr)


def sync_lease(
    sessions_dir: Path,
    harness: str,
    session: str,
    *,
    model: str,
    agent_name: str | None,
    issue: int,
    worktree: str | None,
    branch: str | None,
    pr: int | None = None,
    unfence: bool = False,
) -> None:
    """Write this session's lease. A handed-over fence for the same issue survives
    unless ownership was just (re)assigned to the session (``unfence``)."""
    if _leases is None:
        return
    try:
        store = _leases.LeaseStore(sessions_dir)
        if not unfence:
            path = _leases.lease_path(store.root, harness, session)
            if path.is_file():
                existing = store.read(path)
                if existing.handed_over and existing.issue == issue:
                    return
        lease = _leases.Lease(
            harness=harness,
            session=session,
            model=model,
            agent_name=agent_name,
            issue=issue,
            pr=pr,
            worktree=worktree,
            branch=branch,
            transport="interactive",
            ttl_seconds=INTERACTIVE_LEASE_TTL_SECONDS,
        )
        store.heartbeat(lease)
    except Exception as exc:
        # Local claim metadata stays authoritative; surface lease errors for diagnostics.
        print(f"warning: could not update session lease for {harness}/{session}: {exc}", file=sys.stderr)


def clear_lease(sessions_dir: Path, harness: str, session: str, remaining_issues: list[int]) -> None:
    if _leases is None or remaining_issues:
        return
    try:
        path = _leases.lease_path(sessions_dir, harness, session)
        path.unlink()
    except FileNotFoundError:
        pass
    except Exception as exc:
        print(f"warning: could not clear session lease for {harness}/{session}: {exc}", file=sys.stderr)


def _branch_issue_numbers(branch: str | None) -> set[str]:
    """Extract canonical issue number tokens from repo task branch naming conventions."""
    if not branch or branch in DEFAULT_BRANCHES:
        return set()
    matches = re.finditer(
        r"(?:^|/)(?:issue|task)[-_]?(\d+)(?=$|[-_/])|(?:^|/)(\d+)(?=$|[-_])|[-_/](?:issue|task)[-_]?(\d+)(?=$|[-_/])",
        branch,
    )
    return {next(group for group in match.groups() if group is not None) for match in matches}


def _branch_mentions_issue(branch: str | None, issue: int) -> bool:
    """Match repo task branch naming (`issue-<n>`, `task-<n>`, `<prefix>/<n>-...`)."""
    return str(issue) in _branch_issue_numbers(branch)


def _branch_mentions_other_issue(branch: str | None, issue: int) -> bool:
    """True when a task-style branch explicitly names an issue other than `issue`."""
    return any(number != str(issue) for number in _branch_issue_numbers(branch))


def check_claim_preconditions(
    state_path: Path,
    issue: int,
    harness: str,
    session: str,
    target_cwd: Path,
    *,
    active_session_issues: list[int],
    explicit_worktree: str | None = None,
    allow_multi: bool = False,
    allow_dirty: bool = False,
    force: bool = False,
) -> tuple[bool, str]:
    """Verify worktree cleanliness and one-task-per-session before claiming."""
    others = [i for i in active_session_issues if i != issue]
    if others and not allow_multi and not force:
        other_list = ", ".join(f"#{i}" for i in others)
        return False, (
            f"session {harness}/{session} already owns active issue(s) {other_list} "
            f"(AGENTS.md Rule 9: one task per session). Finish/release {other_list}, "
            "use a fresh session, or pass --allow-multi."
        )

    # Rule 10 allows claiming from the main checkout before `git worktree add` (Rule 11).
    linked = is_linked_task_worktree(target_cwd)
    if linked is None and not explicit_worktree:
        return True, ""

    info = linked or worktree_root_and_branch(target_cwd)
    if info is None:
        return True, ""
    wt_root, branch = info
    if not is_linked_worktree(Path(wt_root)) or branch in DEFAULT_BRANCHES:
        return True, ""

    if not force:
        for meta in all_claims(state_path):
            other_issue = int(meta.get("issue", 0))
            # --allow-multi: one session may bind several of its own issues here (one PR).
            own = (meta.get("harness"), meta.get("session")) == (harness, session)
            if other_issue != issue and meta.get("worktree") == wt_root and not (allow_multi and own):
                return False, (
                    f"worktree {wt_root} is already bound to active issue #{other_issue}. "
                    "Create a fresh worktree for this task (Rule 11) before claiming."
                )

    dirty = worktree_dirty(Path(wt_root))
    if dirty and not allow_dirty and not force:
        same_issue_branch = _branch_mentions_issue(branch, issue)
        existing_self = read_claim(state_path, issue)
        bound_self = bool(existing_self and existing_self.get("worktree") == wt_root)
        if not (same_issue_branch or bound_self):
            return False, (
                f"refusing to claim #{issue}: worktree {wt_root} has {len(dirty)} uncommitted change(s). "
                "Start from a clean worktree (Rule 11) or pass --allow-dirty."
            )
    return True, ""


def _is_task_worktree_info(info: tuple[str, str | None] | None) -> bool:
    """True unless `info` points to the main checkout on a default branch."""
    return bool(info and (info[1] not in DEFAULT_BRANCHES or is_linked_worktree(Path(info[0]))))


def candidate_worktrees_for_release(
    state_path: Path,
    issue: int,
    target_cwd: Path,
    explicit_worktree: str | None,
) -> list[tuple[str, str | None]]:
    """Collect existing linked/task worktrees associated with `issue` for release checks."""
    candidates: dict[str, str | None] = {}
    if explicit_worktree:
        info = worktree_root_and_branch(Path(explicit_worktree))
        if info and _is_task_worktree_info(info):
            candidates[info[0]] = info[1]
        return list(candidates.items())

    recorded = read_claim(state_path, issue)
    if recorded and recorded.get("worktree"):
        info = worktree_root_and_branch(Path(str(recorded["worktree"])))
        if info and _is_task_worktree_info(info):
            candidates[info[0]] = info[1]

    cwd_info = worktree_root_and_branch(target_cwd)
    if cwd_info:
        cwd_root, cwd_branch = cwd_info
        if _branch_mentions_issue(cwd_branch, issue):
            candidates.setdefault(cwd_root, cwd_branch)
        for wt_path, wt_branch in list_worktrees(Path(cwd_root)):
            if _branch_mentions_issue(wt_branch, issue) and Path(wt_path).exists():
                candidates.setdefault(wt_path, wt_branch)
        if not candidates and not _branch_mentions_other_issue(cwd_branch, issue):
            linked_cwd = is_linked_task_worktree(target_cwd)
            if linked_cwd:
                candidates[linked_cwd[0]] = linked_cwd[1]
    return list(candidates.items())


def _check_pr_presence(
    issue: int,
    wt_root: str,
    branch: str,
    ahead: int,
    pr_states: list[str] | None,
) -> tuple[bool, str]:
    """Fail safe when the PR lookup fails or reports no PR for ahead commits."""
    if pr_states is None:
        return False, (
            f"refusing to release #{issue}: branch '{branch}' in {wt_root} has {ahead} commit(s) ahead of "
            "master and GitHub PR state could not be verified (the pulls API call failed or is unavailable). "
            "Verify the PR is merged/open or pass --discard-wip."
        )
    if not pr_states:
        return False, (
            f"refusing to release #{issue}: branch '{branch}' has {ahead} commit(s) ahead of "
            "master with no GitHub PR (Rule 12). Open a PR (`gh pr create --draft`) or pass --discard-wip."
        )
    return True, ""


def check_release_preconditions(
    state_path: Path,
    issue: int,
    target_cwd: Path,
    run_gh: Callable[[list[str]], str],
    *,
    explicit_worktree: str | None = None,
    discard_wip: bool = False,
    handoff: bool = False,
    offline_only: bool = False,
    repo: str | None = None,
) -> tuple[bool, str]:
    """Prevent releasing an issue claim while dirty/unpushed/non-PR WIP remains."""
    if discard_wip or handoff:
        return True, ""

    candidates = candidate_worktrees_for_release(state_path, issue, target_cwd, explicit_worktree)
    for wt_root, branch in candidates:
        wt_path = Path(wt_root)
        dirty = worktree_dirty(wt_path)
        if dirty:
            return False, (
                f"refusing to release #{issue}: worktree {wt_root} has {len(dirty)} uncommitted/untracked "
                "change(s). Commit, push, and open a draft PR (or run handover.py capture --handoff), "
                "or discard changes cleanly / pass --discard-wip."
            )
        if not branch or branch in DEFAULT_BRANCHES:
            continue

        if has_upstream_ref(wt_path, branch):
            unpushed = unpushed_commit_count(wt_path, branch)
            if unpushed > 0:
                return False, (
                    f"refusing to release #{issue}: branch '{branch}' in {wt_root} has {unpushed} unpushed "
                    "commit(s). Push and open a draft PR (`gh pr create --draft`) or pass --discard-wip."
                )
            if not offline_only:
                ahead = ahead_of_base_count(wt_path, branch)
                if ahead > 0:
                    ok, msg = _check_pr_presence(issue, wt_root, branch, ahead, pr_states_for_branch(run_gh, branch, repo))
                    if not ok:
                        return False, msg
            continue

        if offline_only:
            continue

        pr_states = pr_states_for_branch(run_gh, branch, repo)
        if pr_states and any(state in ("MERGED", "CLOSED") for state in pr_states):
            continue  # Remote branch deleted after PR merge/close (Rule 15 squash-merge flow).

        ahead = ahead_of_base_count(wt_path, branch)
        if ahead > 0:
            if pr_states is None:
                return _check_pr_presence(issue, wt_root, branch, ahead, pr_states)
            if not pr_states:
                return False, (
                    f"refusing to release #{issue}: branch '{branch}' in {wt_root} has {ahead} unpushed "
                    "commit(s) ahead of master and no GitHub PR. Push and open a draft PR (`gh pr create --draft`) "
                    "or pass --discard-wip."
                )
            return False, (
                f"refusing to release #{issue}: branch '{branch}' in {wt_root} has {ahead} unpushed "
                f"commit(s) ahead of master with no local tracking ref (`origin/{branch}` missing). Push with "
                f"`git push -u origin {branch}` (or `git fetch`) or pass --discard-wip."
            )
    return True, ""


def run_doctor(
    state_path: Path,
    repo_cwd: Path,
    run_gh: Callable[[list[str]], str],
    reservations: list[dict[str, Any]],
    repo: str | None = None,
) -> dict[str, Any]:
    """Detect orphaned dirty worktrees, un-PR'd branches, and stale claim records."""
    info = worktree_root_and_branch(repo_cwd)
    claims = {int(c["issue"]): c for c in all_claims(state_path)}
    claimed_worktrees = {str(c.get("worktree")): int(c["issue"]) for c in claims.values() if c.get("worktree")}
    reserved_issues = {int(i) for e in reservations for i in e.get("issues", ())}

    orphaned_dirty: list[dict[str, Any]] = []
    untracked_branches: list[dict[str, Any]] = []
    stale_claims: list[dict[str, Any]] = []

    if info is not None:
        for wt_path, branch in list_worktrees(Path(info[0])):
            p = Path(wt_path)
            if not p.exists():
                continue
            dirty = worktree_dirty(p)
            bound_issue = claimed_worktrees.get(wt_path)
            linked = is_linked_worktree(p)
            ahead = ahead_of_base_count(p, branch) if branch and branch not in DEFAULT_BRANCHES else 0
            pr_states = pr_states_for_branch(run_gh, branch, repo) if (ahead > 0 and branch) else None
            merged_or_closed = bool(pr_states and any(s in ("MERGED", "CLOSED") for s in pr_states))
            unpushed = 0 if (not has_upstream_ref(p, branch) and merged_or_closed) else (
                unpushed_commit_count(p, branch) if branch and branch not in DEFAULT_BRANCHES else 0
            )
            has_pr = None if pr_states is None else len(pr_states) > 0

            if (dirty or unpushed > 0) and bound_issue is None and linked:
                orphaned_dirty.append({
                    "worktree": wt_path,
                    "branch": branch,
                    "dirty_count": len(dirty),
                    "unpushed_commits": unpushed,
                    "has_pr": has_pr,
                })
            elif linked and ahead > 0 and has_pr is False:
                untracked_branches.append({
                    "worktree": wt_path,
                    "branch": branch,
                    "ahead_commits": ahead,
                    "claimed_issue": bound_issue,
                })

    for issue_num, meta in sorted(claims.items()):
        wt = str(meta.get("worktree") or "")
        wt_missing = bool(wt) and not Path(wt).exists()
        no_reservation = issue_num not in reserved_issues
        if wt_missing or no_reservation:
            stale_claims.append({
                "issue": issue_num,
                "worktree": wt,
                "worktree_missing": wt_missing,
                "missing_reservation": no_reservation,
            })

    healthy = not orphaned_dirty and not untracked_branches and not stale_claims
    return {
        "ok": healthy,
        "orphaned_dirty_worktrees": orphaned_dirty,
        "branches_without_pr": untracked_branches,
        "stale_claims": stale_claims,
    }
