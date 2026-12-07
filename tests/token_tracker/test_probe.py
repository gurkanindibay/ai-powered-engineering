"""Unit tests for the SQLite-free live canary provider probe."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from zoneinfo import ZoneInfoNotFoundError

from scripts.token_tracker import main as tracker_main
from scripts.token_tracker.probe import (
    REPO_ROOT,
    apply_probe_results,
    parse_reset_at,
    deactivate_probe,
    probe_all_providers,
    probe_provider,
    touch_probe_activity,
)


class TestLiveProbe(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name)
        self.cache_path = self.root / "probe_cache.json"
        # Provider CLIs are not installed on CI runners; tests that mock
        # subprocess.run must not depend on the PATH of the machine.
        which = patch("scripts.token_tracker.probe.shutil.which", return_value="/usr/bin/provider-cli")
        which.start()
        self.addCleanup(which.stop)

    def tearDown(self):
        self.temp_dir.cleanup()

    def test_default_probe_list_excludes_copilot_but_explicit_probe_remains_available(self):
        def fake_runner(argv, timeout):
            return 0, json.dumps({"result": "OK", "is_error": False}), ""

        defaults = probe_all_providers(
            cache_path=None,
            activity_path=None,
            force=True,
            runner=fake_runner,
        )
        self.assertEqual(set(defaults), {"antigravity", "claude", "codex", "gemini"})

        explicit = probe_all_providers(
            providers=["copilot"],
            cache_path=None,
            activity_path=None,
            force=True,
            runner=fake_runner,
        )
        self.assertEqual(set(explicit), {"copilot"})

    def test_probe_healthy_and_ttl_cache_without_sqlite(self):
        calls: list[list[str]] = []

        def fake_runner(argv, timeout):
            calls.append(argv)
            return 0, json.dumps({"result": "OK", "is_error": False}), ""

        first = probe_provider(
            "claude",
            model="claude-opus-5-5",
            cache_path=self.cache_path,
            ttl_seconds=300,
            runner=fake_runner,
        )
        self.assertEqual(first["status"], "HEALTHY")
        self.assertTrue(first["healthy"])
        self.assertTrue(first["probed"])
        self.assertFalse(first["cached"])
        self.assertEqual(len(calls), 1)
        self.assertTrue(self.cache_path.is_file())
        self.assertEqual(list(self.root.glob("*.sqlite*")), [])

        # Second call within TTL uses JSON cache without invoking runner again
        second = probe_provider(
            "claude",
            model="claude-opus-5-5",
            cache_path=self.cache_path,
            ttl_seconds=300,
            runner=fake_runner,
        )
        self.assertEqual(second["status"], "HEALTHY")
        self.assertTrue(second["cached"])
        self.assertFalse(second["probed"])
        self.assertEqual(len(calls), 1)

        # --force bypasses cache
        third = probe_provider(
            "claude",
            model="claude-opus-5-5",
            cache_path=self.cache_path,
            ttl_seconds=300,
            force=True,
            runner=fake_runner,
        )
        self.assertTrue(third["probed"])
        self.assertEqual(len(calls), 2)

    def test_probe_detects_weekly_limit_even_when_exit_zero_json(self):
        def limit_runner(argv, timeout):
            return 0, json.dumps({"is_error": True, "result": "You've hit your weekly limit · resets Nov 30, 1am"}), ""

        res = probe_provider(
            "claude",
            model="claude-opus-5-5",
            cache_path=self.cache_path,
            runner=limit_runner,
        )
        self.assertEqual(res["status"], "EXHAUSTED")
        self.assertFalse(res["healthy"])
        self.assertEqual(res["reason"], "quota_error")

    def test_probe_timeout_or_cli_error_does_not_mark_exhausted(self):
        def timeout_runner(argv, timeout):
            raise subprocess.TimeoutExpired(argv, timeout)

        timed_out = probe_provider("codex", runner=timeout_runner)
        self.assertEqual(timed_out["status"], "ERROR")
        self.assertEqual(timed_out["reason"], "probe_timeout")
        self.assertFalse(timed_out["healthy"])

        def auth_fail_runner(argv, timeout):
            return 1, "", "network TLS handshake failed"

        errored = probe_provider("codex", runner=auth_fail_runner)
        self.assertEqual(errored["status"], "ERROR")
        self.assertEqual(errored["reason"], "probe_exit_1")

    def test_claude_auth_error_is_reprobed_after_credentials_reload(self):
        calls = 0

        def refreshable_runner(argv, timeout):
            nonlocal calls
            calls += 1
            if calls == 1:
                return 1, "", "login reached its time limit and cannot be renewed"
            return 0, json.dumps({"result": "OK", "is_error": False}), ""

        failed = probe_provider(
            "claude", cache_path=self.cache_path, ttl_seconds=300, runner=refreshable_runner,
        )
        recovered = probe_provider(
            "claude", cache_path=self.cache_path, ttl_seconds=300, runner=refreshable_runner,
        )

        self.assertEqual(failed["status"], "ERROR")
        self.assertFalse(failed["cached"])
        self.assertEqual(recovered["status"], "HEALTHY")
        self.assertTrue(recovered["probed"])
        self.assertFalse(recovered["cached"])
        self.assertEqual(calls, 2)

    def test_default_runner_uses_provider_specific_working_directory(self):
        completed = subprocess.CompletedProcess(["codex", "exec"], 0, "OK", "")
        with patch(
            "scripts.token_tracker.probe.subprocess.run",
            return_value=completed,
        ) as run:
            codex_result = probe_provider("codex", cache_path=None)
            claude_result = probe_provider("claude", cache_path=None)

        self.assertEqual(codex_result["status"], "HEALTHY")
        self.assertEqual(claude_result["status"], "HEALTHY")
        self.assertEqual(run.call_count, 2)
        self.assertEqual(run.call_args_list[0].kwargs["cwd"], REPO_ROOT)
        self.assertEqual(
            run.call_args_list[1].kwargs["cwd"], Path(tempfile.gettempdir())
        )

    def test_apply_probe_results_overrides_stale_rolling_estimate_but_keeps_copilot_budget(self):
        base_health = {
            "status": "EXHAUSTED",
            "providers": {
                "codex": {"status": "EXHAUSTED", "utilization_pct": "32029.60"},
                "copilot": {"status": "EXHAUSTED", "utilization_pct": "105.00"},
            },
        }
        merged = apply_probe_results(
            base_health,
            {
                "codex": {"status": "HEALTHY", "observed_at": "2099-01-01T00:00:00+00:00", "reason": "probe_succeeded"},
                "copilot": {"status": "HEALTHY", "observed_at": "2099-01-01T00:00:00+00:00", "reason": "probe_succeeded"},
            },
        )
        self.assertEqual(merged["providers"]["codex"]["status"], "HEALTHY")
        self.assertEqual(merged["providers"]["copilot"]["status"], "EXHAUSTED")

    def test_cli_probe_never_creates_sqlite_ledger(self):
        db_path = self.root / "should_not_exist.sqlite3"
        out = io.StringIO()
        with patch(
            "scripts.token_tracker.probe.subprocess.run",
            return_value=subprocess.CompletedProcess(["claude"], 0, "OK", ""),
        ):
            with patch("sys.stdout", out):
                code = tracker_main([
                    "--db", str(db_path),
                    "probe", "--provider", "claude", "--no-cache", "--json",
                ])
        self.assertEqual(code, 0)
        payload = json.loads(out.getvalue())
        self.assertEqual(payload["status"], "HEALTHY")
        self.assertFalse(db_path.exists())

    def test_inactivity_stops_probing_until_reactivated(self):
        from datetime import datetime, timedelta, timezone

        activity_path = self.root / "probe_activity.json"
        calls: list[list[str]] = []

        def fake_runner(argv, timeout):
            calls.append(argv)
            return 0, "OK", ""

        old = datetime.now(timezone.utc) - timedelta(seconds=600)
        touch_probe_activity(activity_path, active=True, reason="prior_event", now=old)

        dormant = probe_provider(
            "claude",
            activity_path=activity_path,
            idle_timeout_seconds=60,
            runner=fake_runner,
        )
        self.assertEqual(dormant["status"], "DORMANT")
        self.assertFalse(dormant["probed"])
        self.assertEqual(len(calls), 0)

        resumed = probe_provider(
            "claude",
            activity_path=activity_path,
            idle_timeout_seconds=60,
            activate=True,
            runner=fake_runner,
        )
        self.assertEqual(resumed["status"], "HEALTHY")
        self.assertTrue(resumed["probed"])
        self.assertEqual(len(calls), 1)

        deactivate_probe(activity_path, reason="manual_stop")
        stopped = probe_provider(
            "claude",
            activity_path=activity_path,
            idle_timeout_seconds=60,
            runner=fake_runner,
        )
        self.assertEqual(stopped["status"], "DORMANT")
        self.assertEqual(len(calls), 1)

    def test_probe_detects_multiline_jsonl_error_even_on_exit_zero(self):
        jsonl_out = "\n".join([
            json.dumps({"type": "thread.started", "thread_id": "t-1"}),
            json.dumps({"type": "error", "message": "temporary upstream failure"}),
            json.dumps({"type": "turn.failed", "error": {"message": "model backend unavailable"}}),
        ])

        res = probe_provider(
            "codex",
            model="gpt-6.1-sol",
            cache_path=self.cache_path,
            runner=lambda argv, timeout: (0, jsonl_out, ""),
        )
        self.assertEqual(res["status"], "ERROR")
        self.assertFalse(res["healthy"])
        self.assertEqual(res["reason"], "empty_or_error_response")
        self.assertIn("model backend unavailable", res["detail"])

    def test_write_json_0600_is_safe_under_concurrent_writes(self):
        import concurrent.futures
        from scripts.token_tracker.probe import write_json_0600

        target = self.root / "concurrent.json"

        def worker(idx: int) -> None:
            write_json_0600(target, {"idx": idx, "ok": True})

        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            list(pool.map(worker, range(40)))

        parsed = json.loads(target.read_text(encoding="utf-8"))
        self.assertTrue(parsed["ok"])
        self.assertEqual(list(self.root.glob(".*.tmp")), [])

    def test_parse_reset_at_reads_provider_reported_durations(self):
        now = datetime(2026, 11, 30, 20, 0, tzinfo=timezone.utc)
        text = "Individual quota reached. Please upgrade. Resets in 68h53m26s."
        self.assertEqual(parse_reset_at(text, now), "2026-12-03T16:53:26+00:00")
        self.assertEqual(parse_reset_at("Retry-After: 30", now), "2026-11-30T20:00:30+00:00")
        self.assertEqual(parse_reset_at("try again in 5m", now), "2026-11-30T20:05:00+00:00")
        self.assertEqual(parse_reset_at("resets at 2026-12-01T10:00:00Z", now), "2026-12-01T10:00:00+00:00")
        self.assertEqual(parse_reset_at("resets Dec 5, 3pm (UTC)", now), "2026-12-05T15:00:00+00:00")
        self.assertEqual(parse_reset_at("resets Nov 30, 1am (UTC)", now), "2027-11-30T01:00:00+00:00")
        self.assertEqual(parse_reset_at("resets Dec 1, 8:30pm (Europe/Istanbul)", now), "2026-12-01T17:30:00+00:00")
        self.assertIsNone(parse_reset_at("quota reached", now))
        self.assertIsNone(parse_reset_at("try again in 2 more minutes later", now))
        self.assertEqual(parse_reset_at("Resets in 5 minutes", now), "2026-11-30T20:05:00+00:00")

    def test_quota_text_from_each_provider_is_detected(self):
        from scripts.token_tracker.probe import is_quota_error_text
        samples = [
            "You've hit your session limit \u00b7 resets 3:45pm",
            "You've hit your weekly limit \u00b7 resets Mon 12:00am",
            "You've hit your Opus limit",
            "You've hit your monthly spend limit",
            "You're out of extra usage",
            "Credit balance is too low",
            '{"type":"rate_limit_error"}',
            "You've hit your usage limit. Try again at Dec 11th, 2026 3:42 PM.",
            "Usage limit reached. Your included usage is exhausted.",
            "You have exhausted your capacity on this model. Your quota will reset after 2s.",
            "RESOURCE_EXHAUSTED (code 429)",
            "MODEL_CAPACITY_EXHAUSTED",
            "Free usage limit reached. Connect a provider",
            "insufficient_quota",
        ]
        for text in samples:
            self.assertTrue(is_quota_error_text(text), text)
        self.assertFalse(is_quota_error_text("Reply with OK"))

    def test_parse_reset_at_provider_formats(self):
        now = datetime(2026, 12, 7, 20, 0, tzinfo=timezone.utc)  # Monday
        self.assertEqual(parse_reset_at("resets 11pm (UTC)", now), "2026-12-07T23:00:00+00:00")
        self.assertEqual(parse_reset_at("resets 7pm (UTC)", now), "2026-12-08T19:00:00+00:00")
        self.assertEqual(parse_reset_at("resets Mon 12:00am (UTC)", now), "2026-12-14T00:00:00+00:00")
        self.assertEqual(parse_reset_at("resets Wed 9am (UTC)", now), "2026-12-09T09:00:00+00:00")
        self.assertEqual(parse_reset_at("Try again at Dec 11th, 2026 3:42 PM (UTC)", now), "2026-12-11T15:42:00+00:00")
        self.assertEqual(parse_reset_at("Try again in 1 day 23 hours 37 minutes.", now), "2026-12-09T19:37:00+00:00")
        self.assertEqual(parse_reset_at("Your quota will reset after 1h2m3s.", now), "2026-12-07T21:02:03+00:00")

    def test_parse_reset_at_leap_day_skips_non_leap_years(self):
        now = datetime(2025, 1, 1, tzinfo=timezone.utc)
        self.assertEqual(
            parse_reset_at("resets Feb 29, 1am (UTC)", now),
            "2028-02-29T01:00:00+00:00",
        )

    def test_invalid_reset_zone_falls_back_but_unexpected_errors_surface(self):
        now = datetime(2026, 12, 7, 20, 0, tzinfo=timezone.utc)
        local_now = now.astimezone()
        candidate = local_now.replace(hour=23, minute=0, second=0, microsecond=0)
        if candidate <= local_now:
            candidate += timedelta(days=1)
        expected = candidate.astimezone(timezone.utc).isoformat()
        with patch(
            "scripts.token_tracker.probe.ZoneInfo",
            side_effect=ZoneInfoNotFoundError("Invalid/Zone"),
        ):
            self.assertEqual(
                parse_reset_at("resets 11pm (Invalid/Zone)", now),
                expected,
            )
        with patch(
            "scripts.token_tracker.probe.ZoneInfo",
            side_effect=RuntimeError("unexpected zone failure"),
        ):
            with self.assertRaisesRegex(RuntimeError, "unexpected zone failure"):
                parse_reset_at("resets 11pm (Invalid/Zone)", now)

    def test_quota_probe_records_the_reset_and_the_merge_keeps_it(self):
        def runner(argv, timeout):
            return 1, "", "Individual quota reached. Resets in 2h30m."

        res = probe_provider("gemini", model="gemini-4-neon", cache_path=self.cache_path, runner=runner)
        self.assertEqual(res["status"], "EXHAUSTED")
        self.assertIsNotNone(res["reset_at"])
        merged = apply_probe_results({"status": "HEALTHY", "providers": {"gemini": {"status": "HEALTHY"}}}, {"gemini": res})
        self.assertEqual(merged["providers"]["gemini"]["reset_at"], res["reset_at"])
        self.assertEqual(merged["providers"]["gemini"]["reset_source"], "provider_reported")

    def test_exhausted_with_future_reset_is_not_reprobed_past_ttl(self):
        calls = []

        def runner(argv, timeout):
            calls.append(argv)
            return 1, "", "Individual quota reached. Resets in 2h30m."

        probe_provider("gemini", model="m", cache_path=self.cache_path, runner=runner)
        res = probe_provider("gemini", model="m", cache_path=self.cache_path, ttl_seconds=0, runner=runner)
        self.assertEqual(res["status"], "EXHAUSTED")
        self.assertEqual(res["reason"], "reset_pending")
        self.assertEqual(len(calls), 1)

    def test_exhausted_without_reset_falls_back_to_ttl_and_reprobes(self):
        calls = []

        def runner(argv, timeout):
            calls.append(argv)
            return 1, "", "quota reached"

        probe_provider("gemini", model="m", cache_path=self.cache_path, runner=runner)
        probe_provider("gemini", model="m", cache_path=self.cache_path, ttl_seconds=0, runner=runner)
        self.assertEqual(len(calls), 2)

    def test_missing_cli_binary_is_unavailable_without_spawning(self):
        with patch("scripts.token_tracker.probe.shutil.which", return_value=None):
            res = probe_provider("gemini", model="m", cache_path=self.cache_path)
        self.assertEqual(res["status"], "UNAVAILABLE")
        self.assertEqual(res["reason"], "cli_not_installed")


if __name__ == "__main__":
    unittest.main()
