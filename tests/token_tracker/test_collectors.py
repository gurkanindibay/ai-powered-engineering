"""Unit tests for telemetry collectors using synthetic log fixtures."""
from __future__ import annotations

import json
from pathlib import Path
import tempfile
import unittest

from scripts.token_tracker.ledger import TokenLedger
from scripts.token_tracker.collectors import (
    ClaudeCollector,
    CodexCollector,
    GeminiCollector,
    CopilotCollector,
)


class TestCollectors(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name)
        self.db_path = self.root / "ledger.sqlite3"
        self.ledger = TokenLedger(db_path=self.db_path)

    def tearDown(self):
        self.ledger.close()
        self.temp_dir.cleanup()

    def test_claude_collector_synthetic(self):
        project_dir = self.root / "claude_project"
        project_dir.mkdir(parents=True)
        log_file = project_dir / "session-1.jsonl"

        lines = [
            {"type": "user", "timestamp": "2026-11-27T10:00:00Z", "sessionId": "sess-c1"},
            {
                "type": "assistant",
                "sessionId": "sess-c1",
                "uuid": "msg-1",
                "timestamp": "2026-11-27T10:00:05Z",
                "message": {
                    "id": "msg_001",
                    "model": "claude-sonnet-5-5",
                    "usage": {
                        "input_tokens": 1200,
                        "output_tokens": 350,
                        "cache_read_input_tokens": 400,
                        "cache_creation_input_tokens": 150,
                        "output_tokens_details": {"thinking_tokens": 50},
                    }
                }
            }
        ]
        with open(log_file, "w") as f:
            for l in lines:
                f.write(json.dumps(l) + "\n")

        collector = ClaudeCollector(self.ledger)
        res = collector.collect(source_override=project_dir)
        self.assertEqual(res["new_events"], 1)

        offset1 = collector.get_cursor(str(log_file))
        self.assertGreater(offset1, 0)

        # Run again without changes -> 0 new events
        res2 = collector.collect(source_override=project_dir)
        self.assertEqual(res2["new_events"], 0)

        # Append a new line -> 1 new event
        new_line = {
            "type": "assistant",
            "sessionId": "sess-c1",
            "uuid": "msg-2",
            "timestamp": "2026-11-27T10:01:00Z",
            "message": {
                "id": "msg_002",
                "model": "claude-sonnet-5-5",
                "usage": {
                    "input_tokens": 500,
                    "output_tokens": 100,
                }
            }
        }
        with open(log_file, "a") as f:
            f.write(json.dumps(new_line) + "\n")

        res3 = collector.collect(source_override=project_dir)
        self.assertEqual(res3["new_events"], 1)

    def test_claude_collector_deduplicates_multi_block_messages(self):
        project_dir = self.root / "claude_multi"
        project_dir.mkdir(parents=True)
        log_file = project_dir / "session-multi.jsonl"

        # Two JSONL lines sharing the same message.id (multi-block output / tool use)
        line_a = {
            "type": "assistant",
            "sessionId": "sess-cm",
            "uuid": "u-block-1",
            "timestamp": "2026-11-27T10:00:00Z",
            "message": {
                "id": "msg_turn_123",
                "model": "claude-sonnet-5-5",
                "usage": {"input_tokens": 3000, "output_tokens": 200}
            }
        }
        line_b = {
            "type": "assistant",
            "sessionId": "sess-cm",
            "uuid": "u-block-2",
            "timestamp": "2026-11-27T10:00:02Z",
            "message": {
                "id": "msg_turn_123",
                "model": "claude-sonnet-5-5",
                "usage": {"input_tokens": 3000, "output_tokens": 200}
            }
        }
        with open(log_file, "w") as f:
            f.write(json.dumps(line_a) + "\n" + json.dumps(line_b) + "\n")

        collector = ClaudeCollector(self.ledger)
        res = collector.collect(source_override=project_dir)
        # Deduplicated to exactly 1 event
        self.assertEqual(res["new_events"], 1)

    def test_collector_partial_trailing_line_safety(self):
        project_dir = self.root / "claude_partial"
        project_dir.mkdir(parents=True)
        log_file = project_dir / "session-partial.jsonl"

        complete_line = {
            "type": "assistant",
            "sessionId": "sess-p1",
            "uuid": "u-1",
            "timestamp": "2026-11-27T10:00:00Z",
            "message": {
                "id": "msg_p1",
                "model": "claude-sonnet-5-5",
                "usage": {"input_tokens": 1000, "output_tokens": 100}
            }
        }
        partial_json_fragment = '{"type": "assistant", "sessionId": "sess-p1", "mess'

        # Write 1 complete line + 1 unterminated fragment
        with open(log_file, "w") as f:
            f.write(json.dumps(complete_line) + "\n")
            f.write(partial_json_fragment)

        collector = ClaudeCollector(self.ledger)
        res1 = collector.collect(source_override=project_dir)
        self.assertEqual(res1["new_events"], 1)

        # Append the rest of the second line and newline
        rest_of_line = 'age": {"id": "msg_p2", "model": "claude-sonnet-5-5", "usage": {"input_tokens": 500, "output_tokens": 50}}}\n'
        with open(log_file, "a") as f:
            f.write(rest_of_line)

        # Ingest again -> the second line must be read and NOT lost
        res2 = collector.collect(source_override=project_dir)
        self.assertEqual(res2["new_events"], 1)

        # Total events in DB is 2
        rows = self.ledger.db.execute("SELECT id FROM usage_events WHERE session_id='sess-p1'").fetchall()
        self.assertEqual(len(rows), 2)

    def test_codex_collector_synthetic(self):
        codex_dir = self.root / "codex_sessions" / "2026" / "11" / "27"
        codex_dir.mkdir(parents=True)
        log_file = codex_dir / "rollout-1.jsonl"

        lines = [
            {"type": "session_meta", "payload": {"session_id": "sess-codex-1", "model": "gpt-6-2-sol"}},
            {
                "type": "token_usage_record",
                "timestamp": "2026-11-27T11:00:00Z",
                "ordinal": 5,
                "payload": {
                    "session_id": "sess-codex-1",
                    "response_id": "resp-001",
                    "usage": {
                        "input_tokens": 2500,
                        "cached_input_tokens": 500,
                        "output_tokens": 600,
                        "reasoning_output_tokens": 150,
                    }
                }
            }
        ]
        with open(log_file, "w") as f:
            for l in lines:
                f.write(json.dumps(l) + "\n")

        collector = CodexCollector(self.ledger)
        res = collector.collect(source_override=codex_dir)
        self.assertEqual(res["new_events"], 1)

        row = self.ledger.db.execute(
            "SELECT * FROM usage_events WHERE provider='codex'"
        ).fetchone()
        self.assertIsNotNone(row)
        self.assertEqual(row["input_tokens"], 2500)
        self.assertEqual(row["cache_read_tokens"], 500)
        self.assertEqual(row["output_tokens"], 600)
        self.assertEqual(row["reasoning_tokens"], 150)
        self.assertEqual(row["accuracy"], "exact")

    def test_gemini_collector_synthetic(self):
        brain_dir = self.root / "gemini_brain" / "brain" / "test-gemini-session" / ".system_generated" / "logs"
        brain_dir.mkdir(parents=True)
        log_file = brain_dir / "transcript.jsonl"

        lines = [
            {"step_index": 1, "source": "USER_INPUT", "created_at": "2026-11-27T12:00:00Z"},
            {
                "step_index": 2,
                "source": "PLANNER_RESPONSE",
                "model": "gemini-3-8-flash",
                "created_at": "2026-11-27T12:00:05Z",
                "input_tokens": 1500,
                "output_tokens": 400,
                "cache_read_tokens": 300,
            },
            {
                "step_index": 3,
                "source": "PLANNER_RESPONSE",
                "model": "gemini-3-8-flash",
                "created_at": "2026-11-27T12:00:10Z",
                "content": "This is a response without explicit tokens.",
            }
        ]
        with open(log_file, "w") as f:
            for l in lines:
                f.write(json.dumps(l) + "\n")

        collector = GeminiCollector(self.ledger)
        res = collector.collect(source_override=self.root / "gemini_brain")
        self.assertEqual(res["new_events"], 2)

        # Check accuracy tagging
        rows = self.ledger.db.execute(
            "SELECT source_event_key, accuracy FROM usage_events WHERE provider='gemini' ORDER BY id"
        ).fetchall()
        self.assertEqual(rows[0]["accuracy"], "exact")
        self.assertEqual(rows[1]["accuracy"], "estimated")

    def test_copilot_collector_synthetic(self):
        copilot_dir = self.root / "copilot_logs"
        copilot_dir.mkdir(parents=True)
        log_file = copilot_dir / "copilot.jsonl"

        lines = [
            {
                "id": "ev-1",
                "session_id": "copilot-sess-1",
                "timestamp": "2026-11-27T13:00:00Z",
                "model": "o1",
                "request_count": 2,
            },
            {
                "id": "ev-2",
                "session_id": "copilot-sess-1",
                "timestamp": "2026-11-27T13:05:00Z",
                "model": "deepseek-v3",
                "prompt_tokens": 5000,
                "completion_tokens": 1000,
            }
        ]
        with open(log_file, "w") as f:
            for l in lines:
                f.write(json.dumps(l) + "\n")

        collector = CopilotCollector(self.ledger)
        res = collector.collect(source_override=copilot_dir)
        self.assertEqual(res["new_events"], 2)

        rows = self.ledger.db.execute(
            "SELECT model, premium_requests, accuracy, billing_mode FROM usage_events WHERE provider='copilot' ORDER BY id"
        ).fetchall()
        # o1 has multiplier 3.0 * 2 requests = 6.00 premium requests
        self.assertEqual(rows[0]["model"], "o1")
        self.assertEqual(rows[0]["premium_requests"], "6.00")
        self.assertEqual(rows[0]["accuracy"], "request_metered")
        self.assertEqual(rows[0]["billing_mode"], "subscription")

        # deepseek has billing_mode api
        self.assertEqual(rows[1]["model"], "deepseek-v3")
        self.assertEqual(rows[1]["billing_mode"], "api")
        self.assertEqual(rows[1]["accuracy"], "exact")

    def test_claude_collector_records_exhausted_snapshot_on_weekly_limit(self):
        from datetime import datetime, timezone

        project_dir = self.root / "claude_rate_limit"
        project_dir.mkdir(parents=True)
        log_file = project_dir / "session-limit.jsonl"
        now_iso = datetime.now(timezone.utc).isoformat()
        lines = [
            {
                "type": "assistant",
                "sessionId": "sess-limit",
                "timestamp": now_iso,
                "isApiErrorMessage": True,
                "error": "rate_limit",
                "message": {
                    "role": "assistant",
                    "model": None,
                    "content": [{"type": "text", "text": "You've hit your weekly limit · resets Nov 30, 1am"}],
                },
            }
        ]
        log_file.write_text("\n".join(json.dumps(line) for line in lines) + "\n", encoding="utf-8")

        collector = ClaudeCollector(self.ledger)
        collector.collect(source_override=project_dir)
        health = self.ledger.get_health("claude")
        self.assertEqual(health["providers"]["claude"]["status"], "EXHAUSTED")
        snap = self.ledger.db.execute(
            "SELECT model_family, status, reset_at, source FROM quota_snapshots WHERE provider='claude' ORDER BY id DESC LIMIT 1"
        ).fetchone()
        self.assertEqual(snap["status"], "EXHAUSTED")
        self.assertEqual(snap["source"], "claude_jsonl")
        self.assertEqual(snap["model_family"], "claude-opus")
        self.assertIsNotNone(snap["reset_at"])

    def test_claude_collector_ignores_stale_or_superseded_rate_limits(self):
        from datetime import datetime, timedelta, timezone

        project_dir = self.root / "claude_old_and_new"
        project_dir.mkdir(parents=True)
        now_utc = datetime.now(timezone.utc)
        old_ts = (now_utc - timedelta(days=5)).isoformat()
        recent_limit_ts = (now_utc - timedelta(minutes=30)).isoformat()
        newer_usage_ts = (now_utc - timedelta(minutes=5)).isoformat()

        (project_dir / "old.jsonl").write_text(
            json.dumps({
                "type": "assistant",
                "sessionId": "sess-old",
                "timestamp": old_ts,
                "isApiErrorMessage": True,
                "error": "rate_limit",
                "message": {"content": [{"type": "text", "text": "You've hit your weekly limit"}]},
            }) + "\n",
            encoding="utf-8",
        )
        (project_dir / "newer.jsonl").write_text(
            "\n".join([
                json.dumps({
                    "type": "assistant",
                    "sessionId": "sess-new",
                    "timestamp": recent_limit_ts,
                    "isApiErrorMessage": True,
                    "error": "rate_limit",
                    "message": {"content": [{"type": "text", "text": "You've hit your weekly limit"}]},
                }),
                json.dumps({
                    "type": "assistant",
                    "sessionId": "sess-new",
                    "uuid": "ok-after",
                    "timestamp": newer_usage_ts,
                    "message": {
                        "id": "msg_ok_after",
                        "model": "claude-sonnet-5-5",
                        "usage": {"input_tokens": 200, "output_tokens": 50},
                    },
                }),
            ]) + "\n",
            encoding="utf-8",
        )

        ClaudeCollector(self.ledger).collect(source_override=project_dir)
        health = self.ledger.get_health("claude")
        self.assertEqual(health["providers"]["claude"]["status"], "HEALTHY")


if __name__ == "__main__":
    unittest.main()
