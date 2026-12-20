"""Cockpit overview read model: one test per acceptance case (#619, #625)."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
from typing import Any
import unittest
from unittest.mock import patch

from scripts import review_dispatcher
from scripts.harness_console import review_snapshot
from scripts.harness_console.overview import exhaustion_text, waiting_on
from scripts.pr_review_queue import GhError
from scripts.token_tracker.ledger import TokenLedger
from tests.harness_console.fixtures import SyntheticHarnessEnv


def iso(delta: timedelta = timedelta()) -> str:
    return (datetime.now(timezone.utc) + delta).isoformat()


class OverviewTestCase(unittest.TestCase):
    def setUp(self) -> None:
        self.env = SyntheticHarnessEnv()
        self.service = self.env.make_service()

    def tearDown(self) -> None:
        self.service.close()
        self.env.cleanup()

    def write_json(self, name: str, payload: dict[str, Any]) -> None:
        (self.env.local_root / name).write_text(json.dumps(payload), encoding="utf-8")

    def snapshot_quota(self, provider: str, status: str, **extra: Any) -> None:
        ledger = TokenLedger(db_path=self.env.ledger_db)
        try:
            ledger.record_quota_snapshot(provider=provider, model_family=provider, status=status,
                                         **{"source": "manual_status", **extra})
        finally:
            ledger.close()

    def probe_cache(self, name: str, status: str, observed_at: str, **extra: Any) -> None:
        self.write_json("probe_cache.json", {"providers": {name: {"status": status, "observed_at": observed_at, **extra}}})

    def sections(self) -> dict[str, Any]:
        return self.service.cockpit_overview()["sections"]

    def pool(self, name: str) -> dict[str, Any]:
        return self.sections()["provider_quota"]["providers"][name]


class QuotaOverviewTests(OverviewTestCase):
    def test_registry_and_configured_pools_without_evidence_are_unknown(self) -> None:
        providers = self.sections()["provider_quota"]["providers"]
        for name in ("codex", "gemini", "gemini-api"):
            self.assertEqual(providers[name]["status"], "UNKNOWN", name)
            self.assertEqual(providers[name]["evidence_type"], "none", name)
            self.assertIsNone(providers[name]["utilization_pct"], name)
            self.assertIsNone(providers[name]["reset_at"], name)

    def test_usage_is_reported_as_a_ledger_estimate(self) -> None:
        claude = self.pool("claude")
        self.assertEqual(claude["evidence_type"], "ledger_estimate")
        self.assertIsNotNone(claude["utilization_pct"])
        self.assertFalse(claude["stale"])

    def test_corrupt_ledger_shows_unknown_and_the_source_error(self) -> None:
        corrupt = self.env.root / "corrupt.sqlite3"
        corrupt.write_bytes(b"not a database" * 100)
        self.service.ledger_db = corrupt
        quota = self.sections()["provider_quota"]
        self.assertIn("cannot be read", quota["error"])
        self.assertEqual(quota["providers"]["claude"]["status"], "UNKNOWN")
        self.assertIsNone(quota["deepseek_overflow"]["spent_usd"])

    def test_cached_probe_is_shown_under_its_quota_pool_without_a_ledger(self) -> None:
        self.service.ledger_db = self.env.root / "missing.sqlite3"
        self.probe_cache("opencode", "HEALTHY", iso(), model="google/gemini-3.6-flash")
        pool = self.pool("gemini-api")
        self.assertEqual((pool["status"], pool["evidence_type"], pool["stale"]), ("HEALTHY", "cached_probe", False))
        self.assertIsNone(pool["utilization_pct"])

    def test_active_restriction_excludes_targets_and_names_the_reset(self) -> None:
        reset = iso(timedelta(hours=5))
        self.snapshot_quota("codex", "EXHAUSTED", reset_at=reset, utilization_pct="100")
        sections = self.sections()
        codex = sections["provider_quota"]["providers"]["codex"]
        self.assertEqual((codex["status"], codex["evidence_type"]), ("EXHAUSTED", "manual_snapshot"))
        self.assertEqual(codex["utilization_pct"], "100.00")
        self.assertTrue(codex["targets"])
        for target in codex["targets"]:
            self.assertFalse(target["eligible"])
            self.assertIn("exhausted", target["reason"])
        blockers = [i for i in sections["needs_attention"]["items"] if i["kind"] == "exhausted_quota"]
        self.assertEqual([i["url"] for i in blockers], ["#pool-codex"])

    def test_probe_exhaustion_shows_the_provider_reported_reset(self):
        reset = iso(timedelta(hours=68, minutes=50))
        self.probe_cache("codex", "EXHAUSTED", iso(), reset_at=reset)
        codex = self.pool("codex")
        self.assertEqual((codex["reset_at"], codex["reset_source"]), (reset, "provider_reported"))
        item = [i for i in self.sections()["needs_attention"]["items"] if i["kind"] == "exhausted_quota"][0]
        self.assertIn(f"Exhausted until {reset} (in 2d 20h)", item["detail"])
        self.assertNotIn("estimated", item["detail"])
        self.assertEqual(item["exhaustion"]["reset_at"], reset)

    def test_unknown_reset_says_so_with_the_last_check_time(self):
        seen = iso()
        self.probe_cache("codex", "EXHAUSTED", seen)
        item = [i for i in self.sections()["needs_attention"]["items"] if i["kind"] == "exhausted_quota"][0]
        self.assertIn(f"Reset time unknown; last checked {seen}", item["detail"])

    def test_estimated_reset_is_labelled(self):
        self.assertIn("(estimated)", exhaustion_text(
            {"reset_at": iso(timedelta(hours=2, minutes=1)), "reset_source": "estimated"}, iso()))

    def test_episodes_record_when_exhaustion_starts_and_actually_ends(self):
        self.probe_cache("codex", "EXHAUSTED", iso(), reset_at=iso(timedelta(hours=3)))
        quota = self.sections()["provider_quota"]
        self.assertTrue(quota["providers"]["codex"]["exhausted_since"])
        self.assertEqual([(e["provider"], e["ended_at"]) for e in quota["exhaustion_episodes"]], [("codex", None)])
        self.probe_cache("codex", "HEALTHY", iso())
        quota = self.sections()["provider_quota"]
        episode = quota["exhaustion_episodes"][0]
        self.assertIsNotNone(episode["ended_at"])
        self.assertIsNotNone(episode["expected_end"])
        self.assertNotIn("exhausted_since", quota["providers"]["codex"])

    def test_fresh_exhaustion_keeps_a_stale_expected_reset_in_the_same_episode(self):
        started = iso(timedelta(hours=-40))
        expected_end = iso(timedelta(hours=-30))
        ledger = TokenLedger(db_path=self.env.ledger_db)
        try:
            ledger.observe_exhaustion("codex", "EXHAUSTED", expected_end, "estimated", started)
        finally:
            ledger.close()
        self.probe_cache("codex", "EXHAUSTED", iso(), reset_at=iso(timedelta(hours=8)))

        quota = self.sections()["provider_quota"]
        episodes = [e for e in quota["exhaustion_episodes"] if e["provider"] == "codex"]
        self.assertEqual(len(episodes), 1)
        self.assertIsNone(episodes[0]["ended_at"])
        self.assertEqual(episodes[0]["started_at"], started)

    def test_page_renders_the_exhaustion_text(self):
        html = (Path(__file__).resolve().parents[2] / "scripts/harness_console/ui.html").read_text(encoding="utf-8")
        for fragment in ("'Exhausted until '", "Reset time unknown; last checked ", "' (estimated)'",
                         "' Exhausted since '", "Recent exhaustion episodes", "End status", "unconfirmed"):
            self.assertIn(fragment, html)
        self.assertIn("title = exhaustedNotes", html)

    def test_review_history_details_preserves_open_state_across_refresh(self):
        html = (Path(__file__).resolve().parents[2] / "scripts/harness_console/ui.html").read_text(encoding="utf-8")
        self.assertIn('<details id="review-history"><summary>Past review attempts', html)
        render_review = html.split("function renderReview(review) {", 1)[1].split("function renderPool(", 1)[0]
        self.assertIn("body.querySelectorAll('details[open]')", render_review)
        self.assertIn("open.forEach(id => { const el = document.getElementById(id); if (el) el.open = true; });", render_review)

    def test_restriction_past_its_reset_is_not_current_evidence(self) -> None:
        self.snapshot_quota("codex", "EXHAUSTED", reset_at=iso(timedelta(hours=-1)))
        codex = self.pool("codex")
        self.assertEqual(codex["status"], "UNKNOWN")
        self.assertTrue(all(t["eligible"] or "T3" in t["reason"] or "launcher" in t["reason"] for t in codex["targets"]))

    def test_expired_probe_exhaustion_is_stale_and_does_not_exclude_routing(self) -> None:
        self.probe_cache("codex", "EXHAUSTED", iso(timedelta(days=-2)))
        codex = self.pool("codex")
        self.assertEqual((codex["status"], codex["stale"]), ("EXHAUSTED", True))
        self.assertFalse(any(t["blocked_by_quota"] for t in codex["targets"]))

    def test_only_overflow_only_pools_are_labelled_paid(self) -> None:
        providers = self.sections()["provider_quota"]["providers"]
        self.assertTrue(providers["copilot"]["paid_overflow"])
        self.assertFalse(providers["claude"]["paid_overflow"])

    def test_evidence_is_ordered_by_time_not_by_timestamp_text(self) -> None:
        # As text the "+03:00" stamp sorts later, but it is two hours earlier.
        self.snapshot_quota("codex", "HEALTHY", observed_at="2000-01-01T10:00:00Z")
        self.probe_cache("codex", "HEALTHY", "2000-01-01T11:00:00+03:00")
        self.assertEqual(self.pool("codex")["evidence_type"], "manual_snapshot")

    def test_escalation_without_an_issue_links_to_the_board(self) -> None:
        board = {"items": [], "escalations": [{"reason": "no issue"}]}
        with patch.object(self.service, "active_board", return_value=board):
            items = self.sections()["needs_attention"]["items"]
        self.assertEqual([i["url"] for i in items if i["kind"] == "escalation"], ["#board-body"])

    def test_paid_overflow_amounts_are_decimal_strings(self) -> None:
        overflow = self.sections()["provider_quota"]["deepseek_overflow"]
        self.assertEqual(overflow["budget_usd"], "25.00")
        self.assertEqual(overflow["spent_usd"], "12.000000")
        self.assertEqual(overflow["remaining_usd"], "13.000000")

    def test_page_data_never_probes_or_calls_github(self) -> None:
        with patch("scripts.token_tracker.probe.probe_provider") as probe, \
                patch("scripts.harness_console.service.probe_provider") as console_probe, \
                patch.object(self.service, "_github_snapshot") as github:
            self.service.cockpit_overview()
        probe.assert_not_called()
        console_probe.assert_not_called()
        github.assert_not_called()

    def test_overview_does_not_change_the_dispatch_health_gate(self) -> None:
        before = self.service.provider_health()["providers"]
        self.probe_cache("codex", "EXHAUSTED", iso())
        self.service.cockpit_overview()
        after = self.service.provider_health()["providers"]
        self.assertEqual({k: v["status"] for k, v in before.items()}, {k: v["status"] for k, v in after.items()})


class ReviewOverviewTests(OverviewTestCase):
    def entry(self, number: int, **extra: Any) -> dict[str, Any]:
        return {"number": number, "head": f"head{number:08d}", "title": f"PR {number}",
                "ci": "passed", "reason": "new", "submitted_at": iso(timedelta(minutes=-10)), **extra}

    def record(self, results: list[dict[str, Any]] | None = None, *, idle_timeout_seconds: int = 900, **queue: Any) -> None:
        review_snapshot.record_queue(
            self.env.local_root, repo="owner/repo",
            queue={"ready": [], "waiting_ci": [], "skipped": [], **queue},
            results=results, idle_timeout_seconds=idle_timeout_seconds,
        )

    def test_rows_show_ci_readiness_age_and_wait_reason(self) -> None:
        self.record(
            ready=[self.entry(1)],
            waiting_ci=[self.entry(2, ci="pending")],
            skipped=[self.entry(3, reason="draft"), self.entry(4, reason="approved")],
            results=[{"pr": 1, "head": "head00000001", "status": "parked_awaiting_quota",
                      "resume_after": "2026-12-01T00:00:00Z"}],
        )
        sections = self.sections()
        rows = {r["pr"]: r for r in sections["review_dispatch"]["rounds"]}
        self.assertEqual(sorted(rows), [1, 2, 3])
        self.assertEqual({n: r["waiting_on"] for n, r in rows.items()},
                         {1: "qualified_provider", 2: "green_ci", 3: "ready_event"})
        self.assertEqual(rows[1]["retry_at"], "2026-12-01T00:00:00Z")
        self.assertGreaterEqual(rows[1]["queue_age_seconds"], 600)
        self.assertEqual(rows[2]["readiness"], "waiting_ci")
        parked = [i for i in sections["needs_attention"]["items"] if i["kind"] == "parked_review"]
        self.assertEqual([i["url"] for i in parked], ["#review-pr-1"])

    def test_payload_dispatch_waits_for_transport_pickup(self) -> None:
        row = {"readiness": "ready", "ci": "passed", "dispatch": {"status": "dispatched", "transport": "t3_payload"}}
        self.assertEqual(waiting_on(row), "transport_pickup")

    def test_github_failure_keeps_rows_with_age_and_error(self) -> None:
        self.record(ready=[self.entry(1)])
        observed = self.sections()["review_dispatch"]["observed_at"]

        def broken_gh(args: list[str]) -> str:
            raise GhError("gh pr list failed: HTTP 502")

        with self.assertRaises(GhError):
            review_dispatcher.process_review_events(
                repo="owner/repo", local_root=self.env.local_root, gh=broken_gh,
                registry={}, launchers={},
            )
        review = self.sections()["review_dispatch"]
        self.assertEqual([r["pr"] for r in review["rounds"]], [1])
        self.assertEqual(review["observed_at"], observed)
        self.assertIn("HTTP 502", review["error"])
        self.assertIsNotNone(review["age_seconds"])
        self.assertIsNotNone(review["error_at"])

    def test_dispatcher_pass_stores_the_queue_and_dry_run_does_not(self) -> None:
        def draft_only(args: list[str]) -> str:
            return json.dumps([{"number": 7, "title": "wip", "isDraft": True, "headRefOid": "f" * 40,
                                "author": {"login": "a"}, "statusCheckRollup": []}])

        arguments = {"repo": "owner/repo", "local_root": self.env.local_root, "gh": draft_only,
                     "registry": {}, "launchers": {}, "live_probe": False}
        review_dispatcher.process_review_events(**arguments, dry_run=True)
        self.assertIsNone(review_snapshot.read_snapshot(self.env.local_root))
        review_dispatcher.process_review_events(**arguments)
        rows = self.sections()["review_dispatch"]["rounds"]
        self.assertEqual([(r["pr"], r["waiting_on"]) for r in rows], [(7, "ready_event")])

    def test_dispatch_outcome_survives_a_later_pass(self) -> None:
        parked = {"pr": 1, "head": "head00000001", "status": "parked_awaiting_quota"}
        self.record(ready=[self.entry(1)], results=[parked])
        self.record(ready=[self.entry(1)])
        self.assertEqual(self.sections()["review_dispatch"]["rounds"][0]["waiting_on"], "qualified_provider")

    def test_listener_states_need_evidence(self) -> None:
        listener = self.sections()["review_dispatch"]["listener"]
        self.assertEqual(listener["state"], "unknown")
        self.write_json("probe_activity.json", {"active": True, "last_activity_at": iso()})
        self.assertEqual(self.sections()["review_dispatch"]["listener"]["state"], "unknown")
        with patch.object(self.service, "review_service_status", return_value={"status": "active", "operation_id": "op"}):
            self.assertEqual(self.sections()["review_dispatch"]["listener"]["state"], "ready")
        with patch.object(self.service, "review_service_status",
                          return_value={"status": "stopped", "operation_id": "op", "reason": "Review service exited cleanly"}):
            listener = self.sections()["review_dispatch"]["listener"]
        self.assertEqual((listener["state"], listener["reason"]), ("stopped", "Review service exited cleanly"))

    def test_persistent_listener_does_not_show_probe_expiry_as_dormant(self) -> None:
        self.record(idle_timeout_seconds=0)
        self.write_json("probe_activity.json", {
            "active": False,
            "reason": "inactive_timeout",
            "last_activity_at": iso(),
        })
        with patch.object(self.service, "review_service_status", return_value={"status": "active", "operation_id": "op"}):
            listener = self.sections()["review_dispatch"]["listener"]
        self.assertEqual(listener["state"], "ready")

    def test_configured_idle_timeout_explains_dormancy(self) -> None:
        self.record()
        self.write_json("probe_activity.json", {"active": True, "last_activity_at": iso(timedelta(minutes=-20))})
        listener = self.sections()["review_dispatch"]["listener"]
        self.assertEqual((listener["state"], listener["idle_timeout_seconds"], listener["idle_timeout_source"]),
                         ("dormant", 900, "listener"))
        self.assertIn("900s", listener["explanation"])

    def test_startup_error_needs_attention(self) -> None:
        failed = {"status": "failed", "operation_id": "op", "reason": "exited before readiness"}
        with patch.object(self.service, "review_service_status", return_value=failed):
            items = self.sections()["needs_attention"]["items"]
        self.assertEqual([i["url"] for i in items if i["kind"] == "startup_error"], ["#review-service"])

    def test_unreadable_snapshot_leaves_other_sections_working(self) -> None:
        review_snapshot.snapshot_path(self.env.local_root).write_text("{", encoding="utf-8")
        sections = self.sections()
        self.assertIn("cannot be read", sections["review_dispatch"]["error"])
        self.assertIsNone(sections["provider_quota"]["error"])
        self.assertIn("review dispatch unavailable", sections["needs_attention"]["error"])

    def test_pending_handover_links_to_its_brief(self) -> None:
        pickups = self.service.list_pickups()
        self.assertTrue(pickups, "the fixture seeds a pickup brief")
        items = self.sections()["needs_attention"]["items"]
        urls = [i["url"] for i in items if i["kind"] == "pending_handover"]
        self.assertEqual(urls, [f"#pickup-{p['handover_id']}" for p in pickups])


if __name__ == "__main__":
    unittest.main()
