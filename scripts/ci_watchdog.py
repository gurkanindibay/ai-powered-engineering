#!/usr/bin/env python3
"""Detect stalled SitePulse PR CI jobs and retry them through GitHub Actions."""
from __future__ import annotations

import argparse
from collections.abc import Collection
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
from typing import Any, Callable, Iterator

REPO_ROOT = Path(__file__).resolve().parents[1]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from scripts.token_tracker.probe import write_json_0600  # noqa: E402

WORKFLOW = "sitepulse-ci.yml"
STALL_AFTER = timedelta(minutes=60)
STEP_LIMITS = {"Install psql client": timedelta(minutes=12)}
ACTION_RETRY_AFTER = timedelta(minutes=2)
FORCE_CANCEL_AFTER = timedelta(minutes=3)
MAX_ACTION_REQUESTS = 3
SCAN_INTERVAL = timedelta(minutes=1)
STATE_NAME = "ci_watchdog.json"
Runner = Callable[[list[str]], str]


class WatchdogError(RuntimeError):
    """The watchdog cannot safely determine or change the CI state."""


def _gh(repo_root: Path, args: list[str]) -> str:
    try:
        return subprocess.run(
            ["gh", *args], cwd=repo_root, capture_output=True, check=True, text=True, timeout=15,
        ).stdout
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError) as exc:
        detail = exc.stderr if isinstance(exc, subprocess.CalledProcessError) else str(exc)
        raise WatchdogError((detail or "GitHub request failed").strip()[:240]) from exc


def _get(run: Runner, endpoint: str) -> Any:
    return json.loads(run(["api", endpoint]))


def _list(run: Runner, endpoint: str, key: str | None = None) -> list[dict[str, Any]]:
    expression = f".{key}[]" if key else ".[]"
    lines = run(["api", "--paginate", endpoint, "--jq", expression]).splitlines()
    return [json.loads(line) for line in lines if line.strip()]


def _timestamp(value: str | None) -> datetime | None:
    if not value:
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except (AttributeError, ValueError):
        return None
    return parsed if parsed.tzinfo else None


@contextmanager
def _lock(state_root: Path) -> Iterator[bool]:
    state_root.mkdir(parents=True, exist_ok=True)
    fd = os.open(state_root / "ci_watchdog.lock", os.O_RDWR | os.O_CREAT, 0o600)
    with os.fdopen(fd, "rb") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            yield False
        else:
            yield True


def _running_step(job: dict[str, Any]) -> dict[str, Any] | None:
    if job.get("status") != "in_progress":
        return None
    active = [step for step in (job.get("steps") or []) if step.get("status") == "in_progress"]
    return active[0] if len(active) == 1 else None


def _step_key(job: dict[str, Any], step: dict[str, Any]) -> str:
    return f"{job['id']}:{step['number']}:{step['name']}:{step.get('started_at') or ''}"


def _stale_jobs(
    jobs: list[dict[str, Any]], record: dict[str, Any], now: datetime,
) -> list[tuple[dict[str, Any], str, str, datetime]]:
    observations = record.get("observations", {})
    current = {}
    stale = []
    for job in jobs:
        step = _running_step(job)
        if not step:
            continue
        key = _step_key(job, step)
        started = _timestamp(step.get("started_at")) or _timestamp(observations.get(key)) or now
        current[key] = started.isoformat()
        if now - started >= STEP_LIMITS.get(step["name"], STALL_AFTER):
            stale.append((job, key, step["name"], started))
    record["observations"] = current
    return stale


def _current_pr(workflow: dict[str, Any], pulls: list[dict[str, Any]]) -> dict[str, Any] | None:
    if workflow.get("path", "").split("@", 1)[0] != f".github/workflows/{WORKFLOW}":
        return None
    if workflow.get("event") != "pull_request" or workflow.get("run_attempt") != 1:
        return None
    referenced = {pr["number"] for pr in (workflow.get("pull_requests") or [])}
    matches = [
        pr for pr in pulls if pr.get("state") == "open"
        and (not referenced or pr["number"] in referenced)
        and pr["head"]["sha"] == workflow["head_sha"]
        and (pr["head"].get("repo") or {}).get("id") == (workflow.get("head_repository") or {}).get("id")
        and (workflow.get("head_repository") or {}).get("id") is not None
    ]
    return matches[0] if len(matches) == 1 else None


def _action(
    run: Runner, endpoint: str, record: dict[str, Any], field: str, now: datetime,
    save: Callable[[], None], apply: bool,
) -> str:
    if not apply:
        return f"would_{field}"
    attempts = record.get(f"{field}_requests", 0)
    previous = _timestamp(record.get(f"{field}_requested_at"))
    if record.get(f"{field}_accepted"):
        return f"waiting_after_{field}"
    if attempts >= MAX_ACTION_REQUESTS:
        return f"{field}_request_limit"
    if previous and now - previous < ACTION_RETRY_AFTER:
        return f"waiting_after_{field}"
    # Persist intent before the network call, including when its outcome is unknown.
    record[f"{field}_requests"] = attempts + 1
    record[f"{field}_requested_at"] = now.isoformat()
    save()
    run(["api", "--method", "POST", endpoint])
    record[f"{field}_accepted"] = True
    return f"{field}_requested"


def _maybe_force_cancel(
    run: Runner, path: str, record: dict[str, Any], unfinished: list[dict[str, Any]],
    recovery_job_ids: list[Any], now: datetime, save: Callable[[], None], apply: bool,
) -> str | None:
    """Escalate a stalled run to force-cancel when a recovery job is still wedged.

    The initial cancel already validated the PR head and run attempt; force-cancel
    only unblocks a wedged runner whose recovery job has not completed, avoiding
    killing healthy `always()` jobs (such as `test-report` or `verify`).
    """
    if not record.get("cancel_requests") or record.get("force_cancel_accepted") or record.get("rerun_requests"):
        return None
    unfinished_ids = {job.get("id") for job in unfinished}
    if not any(jid in unfinished_ids for jid in recovery_job_ids):
        return None
    cancel_at = _timestamp(record.get("cancel_requested_at"))
    if not cancel_at or now - cancel_at < FORCE_CANCEL_AFTER:
        return None
    return _action(run, f"{path}/force-cancel", record, "force_cancel", now, save, apply)


def _inspect(
    run: Runner, workflow: dict[str, Any], pulls: list[dict[str, Any]], record: dict[str, Any],
    now: datetime, save: Callable[[], None], apply: bool,
) -> dict[str, Any] | None:
    pr = _current_pr(workflow, pulls)
    if pr is None:
        return None
    run_id = workflow["id"]
    base = "repos/{owner}/{repo}/actions"
    path = f"{base}/runs/{run_id}"
    jobs_path = f"{path}/attempts/1/jobs?per_page=100"
    result = {"run_id": run_id, "pr": pr["number"]}
    recovery_job_id = record.get("job_id")
    recovery_job_ids = list(record.get("job_ids") or ([recovery_job_id] if recovery_job_id is not None else []))
    jobs = _list(run, jobs_path, "jobs")
    if workflow["status"] == "completed":
        cancelled_jobs = sorted(
            (
                job for job in jobs
                if job["id"] in recovery_job_ids and job.get("conclusion") in {"cancelled", "timed_out"}
            ),
            key=lambda job: job["id"],
        )
        if cancelled_jobs and (record.get("cancel_requests") or record.get("force_cancel_requests")):
            fresh_pr = _get(run, f"repos/{{owner}}/{{repo}}/pulls/{pr['number']}")
            fresh_run = _get(run, path)
            if _current_pr(fresh_run, [fresh_pr]) is None or fresh_run.get("status") != "completed":
                return {**result, "status": "reviewed_run_changed"}
            # `cancelled_jobs` is ID-sorted; both multi-job response paths use the lowest ID for `job_id`.
            if len(cancelled_jobs) == 1:
                rerun_endpoint = f"{base}/jobs/{cancelled_jobs[0]['id']}/rerun"
            else:
                # `cancel_requested_at` is local UTC and `completed_at` is GitHub UTC; minor skew
                # only makes the check more conservative (skipping rerun) or excuses a failure at cancel time.
                # Every unfinished job was stalled at cancel time, so any other cancelled job is downstream.
                cancel_at = _timestamp(record.get("cancel_requested_at"))
                unrelated_failures = [
                    job for job in jobs
                    if job["id"] not in recovery_job_ids
                    and job.get("conclusion") in {"failure", "timed_out"}
                    and not (
                        cancel_at is not None
                        and (completed_at := _timestamp(job.get("completed_at"))) is not None
                        and completed_at >= cancel_at
                    )
                ]
                if unrelated_failures:
                    return {
                        **result,
                        "job_id": cancelled_jobs[0]["id"],
                        "job_ids": [j["id"] for j in cancelled_jobs],
                        "status": "rerun_would_include_unrelated_failures",
                    }
                rerun_endpoint = f"{path}/rerun-failed-jobs"
            status = _action(run, rerun_endpoint, record, "rerun", now, save, apply)
            return {
                **result,
                "job_id": cancelled_jobs[0]["id"],
                "job_ids": [j["id"] for j in cancelled_jobs],
                "status": status,
            }
        return None

    unfinished = [job for job in jobs if job.get("status") != "completed"]
    escalated = _maybe_force_cancel(run, path, record, unfinished, recovery_job_ids, now, save, apply)
    if escalated:
        return {**result, "status": escalated}
    stale = _stale_jobs(unfinished, record, now)
    if not stale:
        return {**result, "status": "watching_cancellation"} if record.get("cancel_requests") else None
    job, key, step_name, started = stale[0]
    result.update({
        "job_id": job["id"], "job": job["name"], "job_started_at": job.get("started_at"),
        "step": step_name, "step_since": started.isoformat(),
        "step_age_seconds": int((now - started).total_seconds()),
        "stale_after_seconds": int(STEP_LIMITS.get(step_name, STALL_AFTER).total_seconds()),
    })
    if record.get("cancel_accepted"):
        if job["id"] not in recovery_job_ids:
            return {**result, "status": "cancellation_already_tracked"}
        return {**result, "status": "waiting_after_cancel"}
    if len(stale) != len(unfinished):
        return {**result, "status": "stalled_with_other_unfinished_jobs"}
    stale_job_ids = [item[0]["id"] for item in stale]
    if record.get("cancel_requests") and job["id"] not in recovery_job_ids:
        return {**result, "status": "cancellation_already_tracked"}

    # Cancellation affects the workflow. Revalidate its attempt, PR head and stalled unfinished jobs.
    fresh_pr = _get(run, f"repos/{{owner}}/{{repo}}/pulls/{pr['number']}")
    fresh_run = _get(run, path)
    if _current_pr(fresh_run, [fresh_pr]) is None or fresh_run.get("status") != "in_progress":
        return {**result, "status": "reviewed_run_changed"}
    fresh_jobs = [item for item in _list(run, jobs_path, "jobs") if item.get("status") != "completed"]
    if len(fresh_jobs) != len(stale_job_ids):
        return {**result, "status": "reviewed_job_changed"}
    stale_keys = {item[1] for item in stale}
    for fresh_job in fresh_jobs:
        fresh_step = _running_step(fresh_job)
        if not fresh_step or _step_key(fresh_job, fresh_step) not in stale_keys:
            return {**result, "status": "reviewed_job_changed"}
    tracked_job_ids = (
        sorted(set(recovery_job_ids) | set(stale_job_ids)) if record.get("cancel_requests") else sorted(stale_job_ids)
    )
    record.update({"job_id": job["id"], "job_ids": tracked_job_ids, "pr": pr["number"], "step": step_name})
    status = _action(run, f"{path}/cancel", record, "cancel", now, save, apply)
    return {**result, "status": status}


def recheck(
    repo_root: Path, state_root: Path, *, apply: bool = True, pr_number: int | None = None,
    pr_numbers: Collection[int] | None = None, scan_interval: timedelta = SCAN_INTERVAL,
    run: Runner | None = None, now: datetime | None = None,
) -> dict[str, Any]:
    """Run one watchdog pass. Persistent intent lets another pass finish a cancelled run."""
    if run is None:
        def run(args: list[str]) -> str:
            return _gh(repo_root, args)
    now = now or datetime.now(timezone.utc)
    result: dict[str, Any] = {"ok": True, "actions": [], "waiting": 0, "stuck": 0, "rerun": 0}
    scope = set(pr_numbers) if pr_numbers is not None else None
    if pr_number is not None:
        scope = {pr_number} if scope is None else scope & {pr_number}
    errors = (WatchdogError, OSError, TypeError, KeyError, ValueError)
    try:
        with _lock(state_root) as acquired:
            if not acquired:
                return {**result, "status": "busy"}
            state_path = state_root / STATE_NAME
            state = json.loads(state_path.read_text()) if state_path.exists() else {}
            records = state.setdefault("runs", {})
            recent = state.setdefault("last_scan", {})
            if scope is not None:
                # A cancelled check can leave the caller's waiting-CI list before we can rerun it.
                scope.update(record["pr"] for record in records.values() if record.get("cancel_requests"))
                if not scope:
                    return result

            def save() -> None:
                if apply:
                    write_json_0600(state_path, state)

            if apply:
                for key, value in list(recent.items()):
                    checked_at = _timestamp(value)
                    if checked_at is None or now - checked_at >= scan_interval:
                        del recent[key]
                if "all" in recent:
                    return {**result, "status": "backoff"}
                if scope is None:
                    recent["all"] = now.isoformat()
                else:
                    scope = {number for number in scope if str(number) not in recent}
                    if not scope:
                        return {**result, "status": "backoff"}
                    recent.update({str(number): now.isoformat() for number in scope})
                save()

            base = "repos/{owner}/{repo}"
            pulls = _list(run, f"{base}/pulls?state=open&per_page=100")
            if scope is not None:
                pulls = [pr for pr in pulls if pr["number"] in scope]
            workflow_path = f"{base}/actions/workflows/{WORKFLOW}/runs"
            active = _list(run, f"{workflow_path}?event=pull_request&status=in_progress&per_page=100", "workflow_runs")
            workflows = {str(workflow["id"]): workflow for workflow in active if _current_pr(workflow, pulls)}
            for key, record in list(records.items()):
                if key in workflows:
                    continue
                if scope is not None and record.get("pr") not in scope:
                    continue
                if record.get("cancel_requests"):
                    try:
                        workflow = _get(run, f"{base}/actions/runs/{int(key)}")
                        if _current_pr(workflow, pulls):
                            workflows[key] = workflow
                            continue
                    except errors as exc:
                        result["actions"].append({"run_id": key, "status": "error", "detail": str(exc)[:240]})
                        continue
                del records[key]

            for key, workflow in workflows.items():
                record = records.setdefault(key, {})
                try:
                    action = _inspect(run, workflow, pulls, record, now, save, apply)
                    if action:
                        result["actions"].append(action)
                        result["stuck"] += int("step" in action)
                        result["rerun"] += int(action["status"] == "rerun_requested")
                        result["waiting"] += int(action["status"].startswith("waiting_") or action["status"] == "watching_cancellation")
                    elif workflow.get("status") == "completed":
                        del records[key]
                    else:
                        result["waiting"] += 1
                except errors as exc:
                    result["actions"].append({"run_id": key, "status": "error", "detail": str(exc)[:240]})
            save()
            result["ok"] = not any(action["status"] == "error" for action in result["actions"])
    except errors as exc:
        result.update(ok=False, error=str(exc)[:240])
    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=REPO_ROOT, help="local repository checkout")
    parser.add_argument("--state-root", type=Path, help="local state directory (defaults to checkout .agents/local)")
    parser.add_argument("--pr", type=int, help="inspect only this PR")
    parser.add_argument("--apply", action="store_true", help="persist observations and recover eligible runs")
    parser.add_argument("--json", action="store_true", help="print machine-readable JSON")
    args = parser.parse_args(argv)
    result = recheck(args.repo, args.state_root or args.repo / ".agents/local", apply=args.apply, pr_number=args.pr)
    if args.json:
        print(json.dumps(result, sort_keys=True))
    elif result.get("error"):
        print(result["error"], file=sys.stderr)
    else:
        for action in result["actions"]:
            print(f"CI run {action['run_id']}: {action['status']} {action.get('step') or action.get('detail') or ''}".strip())
        if not result["actions"]:
            print("No stalled CI job needs action.")
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
