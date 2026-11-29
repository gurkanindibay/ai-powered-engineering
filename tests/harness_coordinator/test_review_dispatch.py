"""Tests for event-driven PR review dispatch (scripts/review_dispatcher.py & coordinator)."""
from __future__ import annotations

from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import tempfile
import unittest
import urllib.request

from scripts import harness_coordinator as hc
from scripts import review_dispatcher as rd


def _gh_ready(number: int = 560, head: str = "630ddac753b30eec35c5d36f23d615e76e1bac88", ci_conclusion: str = "SUCCESS"):
    prs = [
        {
            "number": number,
            "title": "Fix PM Workbench",
            "isDraft": False,
            "headRefOid": head,
            "updatedAt": "2026-11-29T00:00:00Z",
            "author": {"login": "gurkanindibay"},
            "statusCheckRollup": [{"__typename": "CheckRun", "status": "COMPLETED", "conclusion": ci_conclusion}],
        }
    ]

    def gh(args: list[str]) -> str:
        joined = " ".join(args)
        if args[:2] == ["pr", "list"]:
            return json.dumps(prs)
        if "/reviews" in joined or "/timeline" in joined:
            return ""
        return "{}"

    return gh


class ReviewDispatcherTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.local = Path(self.tmp.name) / "local"
        self.local.mkdir(parents=True)
        self.registry = {
            "schema_version": 1,
            "targets": [
                {
                    "provider": "claudeAgent",
                    "canonical_provider": "claude",
                    "model": "claude-opus-5-5",
                    "roles": ["coordinator"],
                    "tiers": ["low", "medium", "high", "critical"],
                    "options": {},
                    "tier_options": {"low": {}, "medium": {}, "high": {}, "critical": {}},
                    "max_tokens": 10000,
                    "input_per_million": "15.00",
                    "output_per_million": "75.00",
                    "price_date": "2026-11-28",
                    "benchmark_id": "fixture-only-not-a-model-evaluation",
                    "priority": 1,
                },
                {
                    "provider": "copilot",
                    "canonical_provider": "copilot",
                    "model": "deepseek-chat",
                    "roles": ["coordinator"],
                    "tiers": ["low", "medium", "high", "critical"],
                    "options": {},
                    "tier_options": {"low": {}, "medium": {}, "high": {}, "critical": {}},
                    "max_tokens": 10000,
                    "input_per_million": "0.27",
                    "output_per_million": "1.10",
                    "price_date": "2026-11-28",
                    "benchmark_id": "fixture-only-not-a-model-evaluation",
                    "priority": 2,
                },
            ],
        }
        self.launchers = {
            "launchers": {
                "claude": {"argv": ["claude", "-p", "--model", "{model}", "{prompt}"]},
                "copilot": {"argv": ["copilot", "-p", "{prompt}", "--model", "{model}"]},
            }
        }

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_event_skips_exhausted_claude_and_dispatches_healthy_fallback_once(self) -> None:
        dispatched_calls: list[tuple[list[str], str]] = []

        def fake_probe(argv, timeout):
            if argv[0] == "claude":
                return 0, json.dumps({"is_error": True, "result": "You've hit your weekly limit"}), ""
            return 0, "OK", ""

        def fake_spawner(argv, prompt):
            dispatched_calls.append((argv, prompt))
            return 0, "Review posted", ""

        gh = _gh_ready()
        first = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=gh,
            registry=self.registry,
            launchers=self.launchers,
            live_probe=True,
            probe_runner=fake_probe,
            spawner=fake_spawner,
        )
        self.assertEqual(first["ready_count"], 1)
        self.assertEqual(first["parked"], 0)
        self.assertEqual(first["dispatched"][0]["status"], "dispatched")
        self.assertEqual(first["dispatched"][0]["provider"], "copilot")
        self.assertEqual(len(dispatched_calls), 1)
        self.assertIn("--commit 630ddac753b3", dispatched_calls[0][1])

        # Re-emitting event for the same (PR, head, CI) round is idempotent (dispatched once)
        second = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=gh,
            registry=self.registry,
            launchers=self.launchers,
            live_probe=True,
            probe_runner=fake_probe,
            spawner=fake_spawner,
        )
        self.assertEqual(second["dispatched"][0]["status"], "already_dispatched")
        self.assertEqual(len(dispatched_calls), 1)

    def test_event_parks_when_all_reviewers_exhausted(self) -> None:
        def all_exhausted_probe(argv, timeout):
            return 0, json.dumps({"is_error": True, "result": "You've hit your weekly limit"}), ""

        res = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=_gh_ready(),
            registry=self.registry,
            launchers=self.launchers,
            live_probe=True,
            probe_runner=all_exhausted_probe,
        )
        self.assertEqual(res["parked"], 1)
        self.assertEqual(res["dispatched"][0]["status"], "parked_awaiting_quota")
        self.assertFalse(rd.default_state_path(self.local).exists())

    def test_skips_red_ci_until_green_by_default(self) -> None:
        res = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=_gh_ready(ci_conclusion="FAILURE"),
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
        )
        self.assertEqual(res["dispatched"][0]["status"], "waiting_green_ci")

    def test_local_http_and_dropbox_events_wake_listener(self) -> None:
        events_dir = rd.default_events_dir(self.local)
        listener = rd.ReviewEventListener(events_dir=events_dir).start()
        try:
            req = urllib.request.Request(listener.url, data=json.dumps({"pr": 560}).encode("utf-8"), method="POST")
            with urllib.request.urlopen(req, timeout=2) as resp:
                self.assertEqual(resp.status, 202)
            self.assertTrue(listener.wait(2.0))
            assert listener.last_payload == {"pr": 560}

            rd.emit_local_review_event(events_dir, pr=562, reason="ready_for_review")
            self.assertTrue(listener.wait(2.0))
            consumed = rd.consume_local_events(events_dir)
            self.assertEqual(len(consumed), 1)
            self.assertEqual(consumed[0]["pr"], 562)
        finally:
            listener.close()

    def test_coordinator_review_emit_and_review_event_once(self) -> None:
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = hc.main([
                "review-emit", "--pr", "560", "--reason", "ready_for_review",
                "--state-root", str(self.local), "--json",
            ])
        self.assertEqual(rc, 0)
        events_dir = rd.default_events_dir(self.local)
        self.assertEqual(len(list(events_dir.glob("*.json"))), 1)

    def test_serve_stops_after_inactivity_and_resumes_on_activate(self) -> None:
        from datetime import datetime, timedelta, timezone
        from scripts.token_tracker.probe import touch_probe_activity

        activity_path = rd.default_activity_path(self.local)
        touch_probe_activity(
            activity_path,
            active=True,
            reason="old",
            now=datetime.now(timezone.utc) - timedelta(seconds=600),
        )
        emitted: list[dict] = []
        rc = rd.serve_review_events(
            repo="owner/repo",
            local_root=self.local,
            health_loader=lambda: {"status": "HEALTHY", "providers": {}},
            registry=self.registry,
            launchers=self.launchers,
            gh=_gh_ready(),
            source="local",
            idle_timeout_seconds=60,
            activate=False,
            live_probe=False,
            emit=emitted.append,
        )
        self.assertEqual(rc, 0)
        self.assertEqual(emitted[-1]["status"], "stopped_inactive")

        # Reactivate and run once cleanly
        with redirect_stdout(io.StringIO()):
            self.assertEqual(hc.main(["review-activate", "--state-root", str(self.local), "--json"]), 0)
        emitted.clear()
        rc2 = rd.serve_review_events(
            repo="owner/repo",
            local_root=self.local,
            health_loader=lambda: {"status": "HEALTHY", "providers": {}},
            registry=self.registry,
            launchers=self.launchers,
            gh=_gh_ready(),
            source="local",
            idle_timeout_seconds=60,
            once=True,
            live_probe=False,
            spawner=lambda argv, prompt: (0, "ok", ""),
            emit=emitted.append,
        )
        self.assertEqual(rc2, 0)
        self.assertEqual(emitted[0]["ready_count"], 1)

    def test_same_head_requested_and_unfinished_rounds_dispatch_again(self) -> None:
        head = "630ddac753b30eec35c5d36f23d615e76e1bac88"
        dispatched: list[str] = []

        def fake_spawner(argv, prompt):
            dispatched.append(prompt)
            return 0, "ok", ""

        # Round 1: initial review
        r1 = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=_gh_ready(560, head),
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            spawner=fake_spawner,
        )
        self.assertEqual(r1["dispatched"][0]["status"], "dispatched")

        # Round 2: bot posted COMMENT / REQUEST_CHANGES and author resubmitted SAME head (reason=requested)
        def gh_requested(args: list[str]) -> str:
            joined = " ".join(args)
            if args[:2] == ["pr", "list"]:
                return json.dumps([{
                    "number": 560,
                    "title": "Fix PM Workbench",
                    "isDraft": False,
                    "headRefOid": head,
                    "updatedAt": "2026-11-29T00:10:00Z",
                    "author": {"login": "gurkanindibay"},
                    "statusCheckRollup": [{"__typename": "CheckRun", "status": "COMPLETED", "conclusion": "SUCCESS"}],
                }])
            if "/pulls/560/reviews" in joined:
                return json.dumps({
                    "login": "local-reviewer-agent[bot]",
                    "state": "CHANGES_REQUESTED",
                    "commit_id": head,
                    "submitted_at": "2026-11-29T00:05:00Z",
                })
            if "/issues/560/timeline" in joined:
                return "2026-11-29T00:10:00Z\n"
            return "{}"

        r2 = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=gh_requested,
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            spawner=fake_spawner,
        )
        self.assertEqual(r2["dispatched"][0]["status"], "dispatched")
        self.assertEqual(len(dispatched), 2)

        # Duplicate wake-up on the SAME submitted_at anchor is deduped
        r2_dup = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=gh_requested,
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            spawner=fake_spawner,
        )
        self.assertEqual(r2_dup["dispatched"][0]["status"], "already_dispatched")
        self.assertEqual(len(dispatched), 2)


if __name__ == "__main__":
    unittest.main()
