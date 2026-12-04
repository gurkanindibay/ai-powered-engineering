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


def worktree_root_and_branch(path: Path) -> tuple[str, str | None] | None:
    """Return `(resolved_worktree_root, branch_name_or_none)` or None if not git."""
    if not path.exists():
        return None
    top = git_run(path, "rev-parse", "--show-toplevel")
    if top.returncode != 0 or not top.stdout.strip():
        return None
    root = str(Path(top.stdout.strip()).resolve())
    head = git_run(Path(root), "symbolic-ref", "--quiet", "--short", "HEAD")
    branch = head.stdout.strip() if head.returncode == 0 and head.stdout.strip() else None
    return root, branch


def is_linked_worktree(path: Path) -> bool:
    """True when `path` is a linked worktree rather than the main checkout."""
    git_dir = git_run(path, "rev-parse", "--path-format=absolute", "--git-dir")
    common = git_run(path, "rev-parse", "--path-format=absolute", "--git-common-dir")
    if git_dir.returncode != 0 or common.returncode != 0:
        return False
    return Path(git_dir.stdout.strip()).resolve() != Path(common.stdout.strip()).resolve()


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


def unpushed_commit_count(path: Path, branch: str | None) -> int:
    """Count commits on non-default `branch` missing from upstream or origin base."""
    if not branch or branch in DEFAULT_BRANCHES:
        return 0
    up = git_run(path, "rev-parse", "--abbrev-ref", f"{branch}@{{upstream}}")
    if up.returncode == 0 and up.stdout.strip():
        cnt = git_run(path, "rev-list", "--count", f"{up.stdout.strip()}..HEAD")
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


def has_pr_for_branch(run_gh: Callable[[list[str]], str], branch: str) -> bool | None:
    """Return True if any PR exists for `branch`, False if none, None if indeterminate."""
    try:
        out = run_gh(["pr", "list", "--head", branch, "--state", "all", "--json", "number"])
    except Exception:
        return None
    stripped = (out or "").strip()
    if not stripped:
        return None
    try:
        parsed = json.loads(stripped)
        if isinstance(parsed, list):
            return len(parsed) > 0
    except ValueError:
        pass
    if stripped.isdigit():
        return int(stripped) > 0
    return None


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
) -> None:
    if _leases is None:
        return
    try:
        store = _leases.LeaseStore(sessions_dir)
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
    except Exception:
        pass  # Local claim metadata stays authoritative; never fail GitHub sync over lease IO.


def clear_lease(sessions_dir: Path, harness: str, session: str, remaining_issues: list[int]) -> None:
    if _leases is None or remaining_issues:
        return
    try:
        path = _leases.lease_path(sessions_dir, harness, session)
        path.unlink()
    except FileNotFoundError:
        pass
    except Exception:
        pass


def _branch_mentions_issue(branch: str | None, issue: int) -> bool:
    if not branch or branch in DEFAULT_BRANCHES:
        return False
    return bool(re.search(rf"(?:^|[^0-9]){issue}(?:[^0-9]|$)", branch))


def check_claim_preconditions(
    state_path: Path,
    issue: int,
    harness: str,
    session: str,
    target_cwd: Path,
    *,
    active_session_issues: list[int],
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

    info = worktree_root_and_branch(target_cwd)
    if info is None:
        return True, ""
    wt_root, branch = info

    if not force:
        for meta in all_claims(state_path):
            other_issue = int(meta.get("issue", 0))
            if other_issue != issue and meta.get("worktree") == wt_root:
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


def candidate_worktrees_for_release(
    state_path: Path,
    issue: int,
    target_cwd: Path,
    explicit_worktree: str | None,
) -> list[tuple[str, str | None]]:
    """Collect existing worktrees associated with `issue` for release checks."""
    candidates: dict[str, str | None] = {}
    if explicit_worktree:
        info = worktree_root_and_branch(Path(explicit_worktree))
        if info:
            candidates[info[0]] = info[1]
        return list(candidates.items())

    recorded = read_claim(state_path, issue)
    if recorded and recorded.get("worktree"):
        info = worktree_root_and_branch(Path(str(recorded["worktree"])))
        if info and (info[1] not in DEFAULT_BRANCHES or worktree_dirty(Path(info[0]))):
            candidates[info[0]] = info[1]

    cwd_info = worktree_root_and_branch(target_cwd)
    if cwd_info:
        cwd_root, cwd_branch = cwd_info
        if cwd_branch not in DEFAULT_BRANCHES or is_linked_worktree(Path(cwd_root)):
            if cwd_branch not in DEFAULT_BRANCHES:
                candidates.setdefault(cwd_root, cwd_branch)
        for wt_path, wt_branch in list_worktrees(Path(cwd_root)):
            if _branch_mentions_issue(wt_branch, issue) and Path(wt_path).exists():
                candidates.setdefault(wt_path, wt_branch)
    return list(candidates.items())


def check_release_preconditions(
    state_path: Path,
    issue: int,
    target_cwd: Path,
    run_gh: Callable[[list[str]], str],
    *,
    explicit_worktree: str | None = None,
    discard_wip: bool = False,
    handoff: bool = False,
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
        if branch and branch not in DEFAULT_BRANCHES:
            unpushed = unpushed_commit_count(wt_path, branch)
            if unpushed > 0:
                return False, (
                    f"refusing to release #{issue}: branch '{branch}' in {wt_root} has {unpushed} unpushed "
                    "commit(s). Push and open a draft PR (`gh pr create --draft`) or pass --discard-wip."
                )
            ahead = ahead_of_base_count(wt_path, branch)
            if ahead > 0:
                has_pr = has_pr_for_branch(run_gh, branch)
                if has_pr is False:
                    return False, (
                        f"refusing to release #{issue}: branch '{branch}' has {ahead} commit(s) ahead of "
                        "master with no GitHub PR (Rule 12). Open a PR (`gh pr create --draft`) or pass --discard-wip."
                    )
    return True, ""


def run_doctor(
    state_path: Path,
    repo_cwd: Path,
    run_gh: Callable[[list[str]], str],
    reservations: list[dict[str, Any]],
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
            unpushed = unpushed_commit_count(p, branch) if branch and branch not in DEFAULT_BRANCHES else 0
            ahead = ahead_of_base_count(p, branch) if branch and branch not in DEFAULT_BRANCHES else 0
            has_pr = has_pr_for_branch(run_gh, branch) if (ahead > 0 and branch) else None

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
