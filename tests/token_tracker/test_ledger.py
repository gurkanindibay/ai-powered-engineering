"""Unit tests for TokenLedger SQLite WAL database operations."""
from __future__ import annotations

from datetime import datetime, timezone, timedelta
from decimal import Decimal
import os
from pathlib import Path
import stat
import tempfile
import unittest

from scripts.token_tracker.ledger import TokenLedger
from scripts.token_tracker.quotas import QuotaConfig


class TestTokenLedger(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.db_path = Path(self.temp_dir.name) / "test_ledger.sqlite3"
        self.ledger = TokenLedger(db_path=self.db_path)

    def tearDown(self):
        self.ledger.close()
        self.temp_dir.cleanup()

    def test_db_permissions_and_wal(self):
        # Verify file mode 0600
        mode = stat.S_IMODE(self.db_path.stat().st_mode)
        self.assertEqual(mode, 0o600)

        # Verify WAL mode
        cur = self.ledger.db.execute("PRAGMA journal_mode")
        row = cur.fetchone()
        self.assertEqual(row[0].upper(), "WAL")

    def test_record_usage_event_and_idempotence(self):
        # Insert event
        inserted = self.ledger.record_usage_event(
            source_event_key="claude:sess-1:uuid-1",
            recorded_at="2026-11-27T10:00:00Z",
            provider="claude",
            harness="claude_code",
            model="claude-sonnet-5-5",
            session_id="sess-1",
            input_tokens=1000,
            output_tokens=500,
            cache_read_tokens=200,
            cache_write_tokens=100,
            accuracy="exact",
        )
        self.assertTrue(inserted)

        # Re-insert identical key -> should be ignored (idempotent)
        inserted_again = self.ledger.record_usage_event(
            source_event_key="claude:sess-1:uuid-1",
            recorded_at="2026-11-27T10:00:00Z",
            provider="claude",
            harness="claude_code",
            model="claude-sonnet-5-5",
            session_id="sess-1",
            input_tokens=1000,
            output_tokens=500,
        )
        self.assertFalse(inserted_again)

        # Verify record contents
        row = self.ledger.db.execute(
            "SELECT * FROM usage_events WHERE source_event_key=?",
            ("claude:sess-1:uuid-1",)
        ).fetchone()
        self.assertIsNotNone(row)
        self.assertEqual(row["input_tokens"], 1000)
        self.assertEqual(row["output_tokens"], 500)
        self.assertEqual(row["accuracy"], "exact")

    def test_cursor_tracking(self):
        self.assertIsNone(self.ledger.get_cursor("claude:/path/to/log.jsonl"))
        self.ledger.set_cursor("claude:/path/to/log.jsonl", "/path/to/log.jsonl", 1024)
        cur = self.ledger.get_cursor("claude:/path/to/log.jsonl")
        self.assertEqual(cur, ("/path/to/log.jsonl", 1024))

        # Update cursor
        self.ledger.set_cursor("claude:/path/to/log.jsonl", "/path/to/log.jsonl", 2048)
        cur = self.ledger.get_cursor("claude:/path/to/log.jsonl")
        self.assertEqual(cur, ("/path/to/log.jsonl", 2048))

    def test_quota_snapshots_and_health(self):
        # Initially healthy
        health = self.ledger.get_health("claude")
        self.assertEqual(health["providers"]["claude"]["status"], "HEALTHY")

        # Record a 429 rate limit snapshot
        future_time = (datetime.now(timezone.utc) + timedelta(minutes=15)).isoformat()
        self.ledger.record_quota_snapshot(
            provider="claude",
            model_family="claude-sonnet",
            status="EXHAUSTED",
            reset_at=future_time,
            source="429_event",
        )

        health_after = self.ledger.get_health("claude")
        self.assertEqual(health_after["providers"]["claude"]["status"], "EXHAUSTED")
        self.assertEqual(health_after["providers"]["claude"]["reset_at"], future_time)
        self.assertEqual(health_after["status"], "EXHAUSTED")

    def test_gemini_api_pool_is_exposed_and_can_be_parked(self):
        reset_at = (datetime.now(timezone.utc) + timedelta(minutes=15)).isoformat()
        self.ledger.record_quota_snapshot(
            provider="gemini-api",
            model_family="gemini-flash",
            status="EXHAUSTED",
            reset_at=reset_at,
            source="429_event",
        )

        health = self.ledger.get_health()
        self.assertEqual(health["providers"]["gemini-api"]["status"], "EXHAUSTED")
        self.assertEqual(health["providers"]["gemini-api"]["reset_at"], reset_at)
        self.assertEqual(
            self.ledger.get_health("gemini-api")["providers"]["gemini-api"]["status"],
            "EXHAUSTED",
        )

    def _usage(self, key, at, provider="gemini", **tokens):
        self.ledger.record_usage_event(
            source_event_key=key, recorded_at=at, provider=provider, harness="antigravity",
            model="gemini-4-neon", **tokens,
        )

    def test_rolling_window_exhaustion_gets_an_estimated_reset(self):
        now = datetime.now(timezone.utc)
        # Limit is 15M. 10M leaves the window in 2h; 8M in 100h. Dropping the first brings 18M to 8M.
        self._usage("a", (now - timedelta(hours=166)).isoformat(), input_tokens=10_000_000)
        self._usage("b", (now - timedelta(hours=68)).isoformat(), input_tokens=8_000_000)
        info = self.ledger.get_health("gemini")["providers"]["gemini"]
        self.assertEqual(info["status"], "EXHAUSTED")
        self.assertEqual(info["reset_source"], "estimated")
        expected = now - timedelta(hours=166) + timedelta(hours=168)
        got = datetime.fromisoformat(info["reset_at"].replace("Z", "+00:00"))
        self.assertLess(abs((got - expected).total_seconds()), 5)

    def test_provider_reported_reset_wins_over_the_estimate(self):
        reset_at = (datetime.now(timezone.utc) + timedelta(hours=3)).isoformat()
        self.ledger.record_quota_snapshot("gemini", "gemini-flash", "EXHAUSTED", reset_at=reset_at, source="429_event")
        info = self.ledger.get_health("gemini")["providers"]["gemini"]
        self.assertEqual((info["reset_at"], info["reset_source"]), (reset_at, "provider_reported"))

    def test_gemini_cache_reads_are_not_counted_against_the_limit(self):
        now = datetime.now(timezone.utc).isoformat()
        self._usage("c", now, input_tokens=1_000_000, cache_read_tokens=600_000_000)
        gemini = self.ledger.get_health("gemini")["providers"]["gemini"]
        self.assertEqual(gemini["utilization_pct"], "6.67")
        self.assertEqual(gemini["status"], "HEALTHY")
        self.assertEqual(gemini["burn"]["cache_read_tokens"], 600_000_000)
        # Providers that do not opt out keep counting cache reads.
        self._usage("d", now, provider="claude", input_tokens=1_000_000, cache_read_tokens=20_000_000)
        self.assertEqual(self.ledger.get_health("claude")["providers"]["claude"]["status"], "EXHAUSTED")

    def test_exhaustion_episodes_record_start_expected_end_and_actual_end(self):
        t0 = "2026-11-30T10:00:00+00:00"
        opened = self.ledger.observe_exhaustion("gemini", "EXHAUSTED", None, None, t0)
        self.assertEqual(opened["started_at"], "2026-11-30T10:00:00+00:00")
        self.assertIsNone(self.ledger.observe_exhaustion("gemini", "EXHAUSTED", None, None, "2026-11-30T10:05:00+00:00"))
        learned = self.ledger.observe_exhaustion(
            "gemini", "EXHAUSTED", "2026-11-30T14:00:00+00:00", "provider_reported", "2026-11-30T10:10:00+00:00")
        self.assertEqual((learned["expected_end"], learned["expected_end_source"]),
                         ("2026-11-30T14:00:00+00:00", "provider_reported"))
        closed = self.ledger.observe_exhaustion("gemini", "HEALTHY", None, None, "2026-11-30T14:20:00+00:00")
        self.assertEqual(closed["ended_at"], "2026-11-30T14:20:00+00:00")
        self.assertEqual(closed["end_reason"], "confirmed")
        self.assertIsNone(self.ledger.observe_exhaustion("gemini", "HEALTHY", None, None, "2026-11-30T15:00:00+00:00"))
        self.assertEqual(len(self.ledger.list_exhaustion_episodes()), 1)
        self.ledger.observe_exhaustion("gemini", "EXHAUSTED", None, None, "2026-11-30T16:00:00+00:00")
        self.assertEqual(len(self.ledger.list_exhaustion_episodes()), 2)

    def test_stale_expected_reset_closes_episode_as_unconfirmed(self):
        self.ledger.observe_exhaustion(
            "gemini", "EXHAUSTED", "2026-11-01T10:00:00Z", "provider_reported", "2026-11-01T09:00:00Z")
        closed = self.ledger.close_stale_exhaustion_episodes("2026-11-02T11:00:00Z")
        episode = self.ledger.list_exhaustion_episodes()[0]
        self.assertEqual(closed, 1)
        self.assertEqual(episode["ended_at"], "2026-11-02T11:00:00+00:00")
        self.assertEqual(episode["end_reason"], "unconfirmed")
        self.assertEqual(self.ledger.close_stale_exhaustion_episodes("2026-11-03T00:00:00Z"), 0)

    def test_expected_reset_needs_to_be_stale_by_a_day(self):
        self.ledger.observe_exhaustion(
            "gemini", "EXHAUSTED", "2026-11-01T10:00:00Z", "provider_reported", "2026-11-01T09:00:00Z")
        self.assertEqual(self.ledger.close_stale_exhaustion_episodes("2026-11-02T09:00:00Z"), 0)


if __name__ == "__main__":
    unittest.main()
