"""GitHub Actions watchdog regression tests using a simulated workflow."""
from __future__ import annotations

from copy import deepcopy
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import tempfile
import unittest

from scripts import ci_watchdog as watchdog


NOW = datetime(2026, 12, 4, tzinfo=timezone.utc)
HEAD = "a" * 40
RUN_ID = 47228913479
JOB_ID = 144690656046
PR_NUMBER = 746


class Actions:
    def __init__(self) -> None:
        self.pr = {"number": PR_NUMBER, "state": "open", "head": {"sha": HEAD, "repo": {"id": 7}}}
        self.workflow = {
            "id": RUN_ID, "status": "in_progress", "event": "pull_request", "run_attempt": 1,
            "path": ".github/workflows/sitepulse-ci.yml", "head_sha": HEAD, "head_repository": {"id": 7},
            "pull_requests": [{"number": PR_NUMBER}],
        }
        self.job = {
            "id": JOB_ID, "name": "rust", "status": "in_progress", "conclusion": None,
            "steps": [{"number": 7, "name": "Install psql client", "status": "in_progress"}],
        }
        self.jobs = [self.job]
        self.mutations: list[str] = []
        self.fresh_jobs: list[dict] | None = None
        self.fail_next_mutation = False
        self.rerun_started = False

    def __call__(self, args: list[str]) -> str:
        endpoint = next(arg for arg in args if arg.startswith("repos/"))
        if "POST" in args:
            action = endpoint.rsplit("/", 1)[1]
            if action in {"rerun", "rerun-failed-jobs"} and self.rerun_started:
                raise watchdog.WatchdogError("run is already in_progress")
            self.mutations.append(action)
            if self.fail_next_mutation:
                self.fail_next_mutation = False
                raise watchdog.WatchdogError("request timed out")
            if action in {"rerun", "rerun-failed-jobs"}:
                self.rerun_started = True
            return ""
        if "pulls?" in endpoint:
            return json.dumps(self.pr)
        if "pulls/" in endpoint:
            return json.dumps(self.pr)
        if "workflows/" in endpoint:
            return json.dumps(self.workflow) if self.workflow["status"] == "in_progress" else ""
        if "/jobs?" in endpoint:
            jobs = self.jobs
            if self.fresh_jobs is not None:
                self.jobs, self.fresh_jobs = self.fresh_jobs, None
            return "\n".join(json.dumps(job) for job in jobs)
        if endpoint.endswith(f"/runs/{RUN_ID}"):
            return json.dumps(self.workflow)
        raise AssertionError(args)


class CiWatchdogTests(unittest.TestCase):
    def setUp(self) -> None:
        self.api = Actions()
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.state = Path(temp.name)

    def check(self, minutes: int = 0, *, apply: bool = True, pr_numbers: set[int] | None = None) -> dict:
        return watchdog.recheck(Path("."), self.state, run=self.api, apply=apply,
                                pr_numbers=pr_numbers,
                                now=NOW + timedelta(minutes=minutes))

    def mark_stale(self) -> None:
        self.api.job["steps"][0]["started_at"] = (NOW - timedelta(minutes=13)).isoformat()

    def cancel_finished(self) -> None:
        self.api.workflow.update(status="completed", conclusion="cancelled")
        self.api.job.update(status="completed", conclusion="cancelled")

    def test_observes_missing_start_time_then_recovers_on_later_passes(self) -> None:
        self.assertEqual(self.check()["actions"], [])
        self.assertEqual(self.check(11)["actions"], [])
        self.assertEqual(self.check(12)["actions"][0]["status"], "cancel_requested")
        self.assertEqual(self.check(13)["actions"][0]["status"], "waiting_after_cancel")
        self.cancel_finished()
        self.assertEqual(self.check(14)["actions"][0]["status"], "rerun_requested")
        self.assertEqual(self.check(20)["actions"][0]["status"], "waiting_after_rerun")
        self.api.workflow.update(status="in_progress", run_attempt=2)
        self.assertEqual(self.check(100)["actions"], [])
        self.assertEqual(self.api.mutations, ["cancel", "rerun"])

    def test_later_workflow_attempts_are_left_for_manual_recovery(self) -> None:
        self.mark_stale()
        self.api.workflow.update(run_attempt=2)

        report = self.check(100)

        self.assertEqual(report["actions"], [])
        self.assertEqual(self.api.mutations, [])

    def test_known_step_start_detects_stall_but_dry_run_only_reports(self) -> None:
        self.mark_stale()
        report = self.check(apply=False)
        self.assertEqual(report["actions"][0]["status"], "would_cancel")
        self.assertEqual(self.api.mutations, [])
        self.assertFalse((self.state / watchdog.STATE_NAME).exists())

    def test_stalled_job_does_not_cancel_a_workflow_with_healthy_job(self) -> None:
        self.mark_stale()
        self.api.jobs.append({"id": 562, "status": "in_progress", "steps": []})
        self.assertEqual(self.check()["actions"][0]["status"], "stalled_with_other_unfinished_jobs")
        self.assertEqual(self.api.mutations, [])

    def test_revalidates_that_stale_step_has_not_progressed(self) -> None:
        self.mark_stale()
        fresh = deepcopy(self.api.job)
        fresh["steps"][0].update(number=8, name="Provision runtime role")
        self.api.fresh_jobs = [fresh]
        self.assertEqual(self.check()["actions"][0]["status"], "reviewed_job_changed")
        self.assertEqual(self.api.mutations, [])

    def test_revalidates_pr_head_before_rerun(self) -> None:
        self.mark_stale()
        self.check()
        self.cancel_finished()
        self.api.pr["head"]["sha"] = "b" * 40
        self.assertEqual(self.check(20)["actions"], [])
        self.assertEqual(self.api.mutations, ["cancel"])

    def test_recovers_after_lost_cancel_response_and_coordinator_restart(self) -> None:
        self.mark_stale()
        self.api.fail_next_mutation = True
        self.assertFalse(self.check()["ok"])
        self.cancel_finished()
        self.assertEqual(self.check(1)["actions"][0]["status"], "rerun_requested")
        self.assertEqual(self.api.mutations, ["cancel", "rerun"])

    def test_unrelated_completion_does_not_rerun(self) -> None:
        self.mark_stale()
        self.check()
        self.api.workflow.update(status="completed", conclusion="failure")
        self.api.job.update(status="completed", conclusion="failure")
        self.assertEqual(self.check(2)["actions"], [])
        self.assertEqual(self.api.mutations, ["cancel"])

    def test_untimed_long_step_has_its_own_later_threshold(self) -> None:
        self.api.job["steps"][0]["name"] = "Rust and database gates"
        self.assertEqual(self.check()["actions"], [])
        self.assertEqual(self.check(59)["actions"], [])
        self.assertEqual(self.check(60)["actions"][0]["status"], "cancel_requested")

    def test_scoped_scan_ignores_other_runs_and_finishes_tracked_cancellation(self) -> None:
        self.mark_stale()
        self.assertEqual(self.check(pr_numbers={747})["actions"], [])
        report = self.check(pr_numbers={PR_NUMBER})
        self.assertEqual(report["stuck"], 1)
        self.assertEqual(report["actions"][0]["status"], "cancel_requested")
        self.assertEqual(self.check(pr_numbers={PR_NUMBER})["status"], "backoff")
        self.cancel_finished()
        report = self.check(1, pr_numbers=set())
        self.assertEqual(report["rerun"], 1)
        self.assertEqual(report["actions"][0]["status"], "rerun_requested")

    def test_escalates_to_force_cancel_when_cancel_leaves_run_wedged(self) -> None:
        self.mark_stale()
        self.assertEqual(self.check(0)["actions"][0]["status"], "cancel_requested")
        self.assertEqual(self.check(1)["actions"][0]["status"], "waiting_after_cancel")
        self.assertEqual(self.check(3)["actions"][0]["status"], "force_cancel_requested")
        self.assertEqual(self.api.mutations, ["cancel", "force-cancel"])

    def test_cancels_and_reruns_when_all_unfinished_jobs_are_stalled(self) -> None:
        self.mark_stale()
        second = {
            "id": JOB_ID + 1,
            "name": "e2e (shard 6/8)",
            "status": "in_progress",
            "conclusion": None,
            "steps": [
                {
                    "number": 7,
                    "name": "Install psql client",
                    "status": "in_progress",
                    "started_at": (NOW - timedelta(minutes=13)).isoformat(),
                }
            ],
        }
        self.api.jobs.append(second)
        self.assertEqual(self.check(0)["actions"][0]["status"], "cancel_requested")
        self.cancel_finished()
        second.update(status="completed", conclusion="cancelled")
        report = self.check(2)
        self.assertEqual(report["actions"][0]["status"], "rerun_requested")
        self.assertEqual(self.api.mutations, ["cancel", "rerun-failed-jobs"])

    def test_force_cancel_respects_request_limit_after_failures(self) -> None:
        self.mark_stale()
        self.assertEqual(self.check(0)["actions"][0]["status"], "cancel_requested")
        for minute in (3, 5, 7):
            self.api.fail_next_mutation = True
            self.assertFalse(self.check(minute)["ok"])
        self.assertEqual(self.check(9)["actions"][0]["status"], "force_cancel_request_limit")

    def test_multi_job_stall_with_healthy_job_does_not_cancel(self) -> None:
        self.mark_stale()
        self.api.jobs.append(
            {
                "id": JOB_ID + 1,
                "name": "e2e (shard 6/8)",
                "status": "in_progress",
                "steps": [
                    {
                        "number": 7,
                        "name": "Install psql client",
                        "status": "in_progress",
                        "started_at": (NOW - timedelta(minutes=13)).isoformat(),
                    }
                ],
            }
        )
        self.api.jobs.append({"id": JOB_ID + 2, "name": "e2e (shard 7/8)", "status": "in_progress", "steps": []})
        self.assertEqual(self.check(0)["actions"][0]["status"], "stalled_with_other_unfinished_jobs")
        self.assertEqual(self.api.mutations, [])

    def test_new_stalled_job_after_multi_job_cancel_is_not_recancelled(self) -> None:
        self.mark_stale()
        second = {
            "id": JOB_ID + 1,
            "name": "e2e (shard 6/8)",
            "status": "in_progress",
            "steps": [
                {
                    "number": 7,
                    "name": "Install psql client",
                    "status": "in_progress",
                    "started_at": (NOW - timedelta(minutes=13)).isoformat(),
                }
            ],
        }
        self.api.jobs.append(second)
        self.assertEqual(self.check(0)["actions"][0]["status"], "cancel_requested")
        # Now a different job is the only stalled unfinished job before force-cancel window.
        self.api.jobs = [
            {
                "id": JOB_ID + 2,
                "name": "e2e (shard 7/8)",
                "status": "in_progress",
                "steps": [
                    {
                        "number": 7,
                        "name": "Install psql client",
                        "status": "in_progress",
                        "started_at": (NOW - timedelta(minutes=13)).isoformat(),
                    }
                ],
            }
        ]
        self.assertEqual(self.check(1)["actions"][0]["status"], "cancellation_already_tracked")

    def test_multi_job_rerun_skips_when_unrelated_job_failed(self) -> None:
        self.mark_stale()
        second = {
            "id": JOB_ID + 1,
            "name": "e2e (shard 6/8)",
            "status": "in_progress",
            "conclusion": None,
            "steps": [
                {
                    "number": 7,
                    "name": "Install psql client",
                    "status": "in_progress",
                    "started_at": (NOW - timedelta(minutes=13)).isoformat(),
                }
            ],
        }
        failed_shard = {
            "id": JOB_ID + 2,
            "name": "e2e (shard 3/8)",
            "status": "completed",
            "conclusion": "failure",
            "completed_at": (NOW - timedelta(minutes=1)).isoformat(),
            "steps": [],
        }
        self.api.jobs.extend([second, failed_shard])
        self.assertEqual(self.check(0)["actions"][0]["status"], "cancel_requested")
        self.cancel_finished()
        second.update(status="completed", conclusion="cancelled")
        report = self.check(2)
        self.assertEqual(report["actions"][0]["status"], "rerun_would_include_unrelated_failures")
        self.assertEqual(self.api.mutations, ["cancel"])

    def test_multi_job_rerun_allows_downstream_always_failure_after_cancel(self) -> None:
        self.mark_stale()
        second = {
            "id": JOB_ID + 1,
            "name": "e2e (shard 6/8)",
            "status": "in_progress",
            "conclusion": None,
            "steps": [
                {
                    "number": 7,
                    "name": "Install psql client",
                    "status": "in_progress",
                    "started_at": (NOW - timedelta(minutes=13)).isoformat(),
                }
            ],
        }
        self.api.jobs.append(second)
        self.assertEqual(self.check(0)["actions"][0]["status"], "cancel_requested")
        self.cancel_finished()
        second.update(status="completed", conclusion="cancelled")
        self.api.jobs.append(
            {
                "id": JOB_ID + 2,
                "name": "SitePulse CI / verify",
                "status": "completed",
                "conclusion": "failure",
                "completed_at": (NOW + timedelta(minutes=1)).isoformat(),
                "steps": [],
            }
        )
        report = self.check(2)
        self.assertEqual(report["actions"][0]["status"], "rerun_requested")
        self.assertEqual(self.api.mutations, ["cancel", "rerun-failed-jobs"])

    def test_does_not_force_cancel_when_recovery_job_already_completed(self) -> None:
        self.mark_stale()
        self.assertEqual(self.check(0)["actions"][0]["status"], "cancel_requested")
        self.api.job.update(status="completed", conclusion="cancelled")
        self.api.jobs.append({"id": JOB_ID + 1, "name": "test-report", "status": "in_progress", "steps": []})
        report = self.check(3)
        self.assertEqual(report["actions"][0]["status"], "watching_cancellation")
        self.assertEqual(self.api.mutations, ["cancel"])

    def test_partial_cancel_preserves_all_job_ids_for_rerun(self) -> None:
        self.mark_stale()
        second = {
            "id": JOB_ID + 1,
            "name": "e2e (shard 6/8)",
            "status": "in_progress",
            "conclusion": None,
            "steps": [
                {
                    "number": 7,
                    "name": "Install psql client",
                    "status": "in_progress",
                    "started_at": (NOW - timedelta(minutes=13)).isoformat(),
                }
            ],
        }
        self.api.jobs.append(second)
        self.assertEqual(self.check(0)["actions"][0]["status"], "cancel_requested")
        # First shard obeys cancel while second shard stays wedged at minute 1.
        self.api.job.update(status="completed", conclusion="cancelled")
        self.assertEqual(self.check(1)["actions"][0]["status"], "waiting_after_cancel")
        # Both shards are now cancelled; rerun-failed-jobs must cover both ids.
        self.api.workflow.update(status="completed", conclusion="cancelled")
        second.update(status="completed", conclusion="cancelled")
        report = self.check(2)
        self.assertEqual(report["actions"][0]["status"], "rerun_requested")
        self.assertEqual(report["actions"][0]["job_ids"], [JOB_ID, JOB_ID + 1])
        self.assertEqual(self.api.mutations, ["cancel", "rerun-failed-jobs"])

    def test_unknown_cancel_retry_preserves_job_ids_after_partial_cancel(self) -> None:
        self.mark_stale()
        second = {
            "id": JOB_ID + 1,
            "name": "e2e (shard 6/8)",
            "status": "in_progress",
            "conclusion": None,
            "steps": [
                {
                    "number": 7,
                    "name": "Install psql client",
                    "status": "in_progress",
                    "started_at": (NOW - timedelta(minutes=13)).isoformat(),
                }
            ],
        }
        self.api.jobs = [second, self.api.job]
        self.api.fail_next_mutation = True
        self.assertFalse(self.check(0)["ok"])
        state = json.loads((self.state / watchdog.STATE_NAME).read_text())
        self.assertEqual(state["runs"][str(RUN_ID)]["job_ids"], [JOB_ID, JOB_ID + 1])

        # GitHub applied the cancel despite the timed-out response: one job stopped, one stayed wedged.
        self.api.job.update(status="completed", conclusion="cancelled")
        self.assertEqual(self.check(1)["actions"][0]["status"], "waiting_after_cancel")
        state = json.loads((self.state / watchdog.STATE_NAME).read_text())
        self.assertEqual(state["runs"][str(RUN_ID)]["job_ids"], [JOB_ID, JOB_ID + 1])
        self.assertEqual(self.check(2)["actions"][0]["status"], "cancel_requested")

        self.api.workflow.update(status="completed", conclusion="cancelled")
        second.update(status="completed", conclusion="cancelled")
        report = self.check(3)
        self.assertEqual(report["actions"][0]["status"], "rerun_requested")
        self.assertEqual(report["actions"][0]["job_id"], JOB_ID)
        self.assertEqual(report["actions"][0]["job_ids"], [JOB_ID, JOB_ID + 1])
        self.assertEqual(self.api.mutations, ["cancel", "cancel", "rerun-failed-jobs"])
