"""Service-layer integration tests against synthetic SQLite fixture state."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

from scripts.engineering_harness import leases
from scripts.harness_console.store import ConsoleError
from scripts.token_tracker.ledger import TokenLedger
from tests.harness_console.fixtures import SyntheticHarnessEnv


class ConsoleServiceTests(unittest.TestCase):
    def setUp(self) -> None:
        self.env = SyntheticHarnessEnv()
        self.service = self.env.make_service()

    def tearDown(self) -> None:
        self.service.close()
        self.env.cleanup()

    def _stack_status(self, coordinator: dict) -> dict:
        return {"status": "degraded", "services": {"console": {"pid": 1, "alive": False}, "coordinator": coordinator}}

    def test_dead_coordinator_pid_is_stopped_and_startable(self) -> None:
        log = Path(self.env.root) / "coord.log"
        log.write_text("x")
        dead = {"pid": 424242, "alive": False, "reason": "not_running", "log": str(log)}
        with patch("scripts.harness_stack.run_status", return_value=self._stack_status(dead)):
            coordinator = self.service.services_status()["services"]["coordinator"]
        self.assertEqual(coordinator["status"], "stopped")
        self.assertTrue(coordinator["managed"])
        self.assertIsNone(coordinator["pid"])
        self.assertIn("exited without a clean shutdown", coordinator["reason"])
        self.assertIn("last log", coordinator["reason"])
        with patch("scripts.harness_console.service.threading.Timer") as timer:
            result = self.service.service_lifecycle_action(name="coordinator", action="start")
        self.assertEqual(result["status"], "scheduled")
        timer.assert_called_once()

    def test_review_service_status_uses_recorded_idle_timeout(self) -> None:
        from scripts import review_dispatcher

        review_dispatcher.deactivate_review_flow(self.env.local_root, reason="inactive_timeout")
        with patch.object(self.service.review_service, "status", return_value={
            "status": "active", "idle_timeout_seconds": 45,
        }):
            review = self.service.services_status()["services"]["review_dispatcher"]
        self.assertEqual(review["status"], "stopping")

    def test_never_started_coordinator_is_stopped(self) -> None:
        with patch("scripts.harness_stack.run_status", return_value=self._stack_status({"alive": False, "reason": "not_started"})):
            coordinator = self.service.services_status()["services"]["coordinator"]
        self.assertEqual((coordinator["status"], coordinator["reason"]), ("stopped", "not started"))

    def test_pr_merge_service_is_visible_and_cockpit_controls_lifecycle(self) -> None:
        status = self.service.services_status()["services"]["pr_merge_coordinator"]
        self.assertEqual(status["status"], "stopped")
        with patch("scripts.harness_console.service.threading.Timer") as timer:
            result = self.service.service_lifecycle_action(name="pr_merge_coordinator", action="start")
        self.assertEqual(result["status"], "scheduled")
        timer.assert_called_once()

    def test_cockpit_can_schedule_whole_stack_lifecycle(self) -> None:
        services = {"console": {"managed": True}}
        with patch.object(self.service, "services_status", return_value={"services": services}), patch(
            "scripts.harness_console.service.threading.Timer"
        ) as timer, patch("scripts.harness_console.service.subprocess.Popen") as popen:
            result = self.service.service_lifecycle_action(name="stack", action="restart")
            timer.call_args.args[1]()
        self.assertEqual(result["status"], "scheduled")
        command = popen.call_args.args[0]
        self.assertTrue(any("harness_stack.py" in item for item in command))
        self.assertIn("restart", command)
        self.assertEqual(command[command.index("--service") + 1], "all")

    def test_stack_start_rejects_console_started_outside_supervisor(self) -> None:
        with patch.object(self.service, "services_status", return_value={"services": {"console": {"managed": False}}}):
            with self.assertRaisesRegex(ConsoleError, "outside harness_stack"):
                self.service.service_lifecycle_action(name="stack", action="start")

    def test_pr_merge_service_defaults_to_dry_run_and_records_operator_stop_reason(self) -> None:
        from unittest.mock import Mock

        manager = self.service.pr_merge_service
        with patch.object(manager, "status", return_value={"status": "stopped"}), patch(
            "scripts.harness_console.pr_merge_service.subprocess.Popen", return_value=Mock(pid=4242)
        ) as popen, patch("scripts.harness_console.pr_merge_service._pid_start_ticks", return_value="42"):
            manager.start()
        self.assertNotIn("--apply", popen.call_args.args[0])

        state = {"status": "active", "pid": 4242}
        with patch.object(manager, "status", return_value=state), patch(
            "scripts.harness_console.pr_merge_service._pid_matches", side_effect=[True, False, False]
        ), patch("scripts.harness_console.pr_merge_service.os.kill"), patch(
            "scripts.harness_console.pr_merge_service.time.monotonic", side_effect=[0.0, 6.0]
        ), patch("scripts.harness_console.pr_merge_service.time.sleep"):
            result = manager.stop()
        self.assertEqual((result["status"], result["reason"]), ("stopped", "stopped by operator"))

    def test_pr_merge_service_stop_after_exit_persists_operator_reason(self) -> None:
        manager = self.service.pr_merge_service
        crashed_state = {"status": "stopped", "reason": "process exited", "pid": 4242}
        with patch.object(manager, "status", return_value=crashed_state), patch(
            "scripts.harness_console.pr_merge_service._pid_matches", return_value=False
        ):
            result = manager.stop()
        self.assertEqual((result["status"], result["reason"]), ("stopped", "stopped by operator"))
        persisted = json.loads(manager.state_path.read_text(encoding="utf-8"))
        self.assertEqual(persisted["reason"], "stopped by operator")

    def test_unmanaged_console_gets_a_restart_hint(self) -> None:
        with patch("scripts.harness_stack.run_status", return_value=self._stack_status({"alive": False})):
            console = self.service.services_status()["services"]["console"]
        self.assertFalse(console["managed"])
        self.assertEqual(console["status"], "running")
        self.assertIn("harness_stack.py up", console["hint"])

    def test_provider_health_and_budget_override(self) -> None:
        health = self.service.provider_health()
        self.assertEqual(health["deepseek_overflow"]["spent_usd"], "12.000000")
        self.assertEqual(health["deepseek_overflow"]["budget_usd"], "25.00")
        self.assertEqual(health["deepseek_overflow"]["status"], "HEALTHY")

        # Lowering cap below $12.00 marks copilot EXHAUSTED without floating point math.
        self.service.set_budget(provider="copilot-deepseek", usd="10.00")
        tight = self.service.provider_health()
        self.assertEqual(tight["deepseek_overflow"]["budget_usd"], "10.00")
        self.assertEqual(tight["deepseek_overflow"]["status"], "EXHAUSTED")
        self.assertTrue(tight["deepseek_overflow"]["override_active"])

        # Raising cap restores HEALTHY.
        self.service.set_budget(provider="copilot-deepseek", usd="50.00")
        relaxed = self.service.provider_health()
        self.assertEqual(relaxed["deepseek_overflow"]["status"], "HEALTHY")
        self.assertGreaterEqual(len(relaxed["t3_instances"]), 1)

    def test_explicit_provider_check_is_scoped_and_records_receipt(self) -> None:
        probe_result = {"provider": "claude", "model": "claude-haiku-5-5", "status": "HEALTHY", "healthy": True, "cached": True, "probed": False, "observed_at": "2026-11-30T12:00:00Z"}
        with patch("scripts.harness_console.service.probe_provider", return_value=probe_result):
            result = self.service.check_provider_quota(provider="claude", force=False)
        self.assertEqual(result["scope"], "claude")
        self.assertEqual(result["providers"]["claude"]["status"], "HEALTHY")
        command = self.service.store.list_commands(limit=1)[0]
        self.assertEqual(command["command"], "provider_check")
        self.assertEqual(command["target_id"], "claude")
        self.assertEqual(command["payload"]["outcome"], "completed")
        self.assertEqual(command["payload"]["correlation_id"], result["correlation_id"])

    def test_explicit_provider_check_rejects_unconfigured_pool(self) -> None:
        with self.assertRaisesRegex(ConsoleError, "not configured"):
            self.service.check_provider_quota(provider="unlisted-provider")
        self.assertEqual(self.service.store.list_commands(limit=1), [])

    def test_check_all_covers_every_configured_quota_pool(self) -> None:
        with patch("scripts.harness_console.service.probe_provider", return_value={"healthy": True, "status": "HEALTHY", "cached": False, "probed": True}) as probe:
            result = self.service.check_provider_quota(force=True)
        self.assertEqual(set(result["providers"]), {"claude", "codex", "gemini", "copilot", "gemini-api"})
        self.assertEqual(probe.call_count, 5)
        opencode_probe = next(call for call in probe.call_args_list if call.args[0] == "opencode")
        self.assertTrue(str(opencode_probe.kwargs["model"]).startswith("google/"))
        copilot_probe = next(call for call in probe.call_args_list if call.args[0] == "copilot")
        self.assertEqual(copilot_probe.kwargs["model"], "deepseek-chat")
        self.assertIn("may consume", result["warning"])

    def test_provider_check_failure_is_recorded_before_error_is_returned(self) -> None:
        with patch("scripts.harness_console.service.probe_provider", side_effect=TimeoutError("probe timeout")):
            with self.assertRaisesRegex(ConsoleError, "probe timeout"):
                self.service.check_provider_quota(provider="claude", force=True)
        receipt = self.service.store.list_commands(limit=1)[0]
        self.assertEqual(receipt["payload"]["outcome"], "failed")
        self.assertEqual(receipt["payload"]["scope"], "claude")
        self.assertTrue(receipt["payload"]["correlation_id"])

    def test_review_activation_records_typed_action_receipt(self) -> None:
        with patch.object(self.service, "_start_review_dispatcher", return_value={"operation_id": "op-1", "status": "starting"}):
            result = self.service.activate_review_service()
        self.assertEqual(result["status"], "starting")
        command = self.service.store.list_commands(limit=1)[0]
        self.assertEqual(command["command"], "review_service_activate")
        self.assertEqual(command["target_id"], "reviewer-service")
        self.assertEqual(command["payload"]["outcome"], "starting")

        with patch.object(self.service, "_start_review_dispatcher", return_value={"operation_id": "op-1", "status": "active", "already_running": True}):
            result = self.service.activate_review_service()
        self.assertEqual(result["status"], "active")
        self.assertEqual(self.service.store.list_commands(limit=1)[0]["payload"]["outcome"], "already_running")

    def test_review_start_runs_through_stack_supervisor_path(self) -> None:
        class FakeReviewManager:
            local_root = self.env.local_root
            state: dict = {"status": "stopped"}

            def status(self) -> dict:
                return self.state

            def activate(self, command_override=None) -> dict:
                self.state = {
                    "status": "active", "pid": 4242, "pid_start_ticks": 1, "command": command_override,
                }
                return self.state

        manager = FakeReviewManager()
        with patch("scripts.harness_stack._runtime_checkout", side_effect=lambda repo, _state: repo), patch("scripts.harness_stack._review_manager", return_value=manager), patch(
            "scripts.harness_stack._service_alive",
            side_effect=lambda entry: (True, "running") if entry and entry.get("pid") == 4242 else (False, "not_recorded"),
        ):
            state = self.service._start_review_dispatcher()
        self.assertEqual(state["status"], "active")
        self.assertIn("review-serve", state["command"])
        self.assertEqual(state["command"][state["command"].index("--recheck") + 1], "1")

    def test_review_start_reactivates_and_joins_existing_listener(self) -> None:
        class ActiveReviewManager:
            local_root = self.env.local_root

            def status(self) -> dict:
                return {"status": "active", "pid": 4242, "pid_start_ticks": 1}

            def activate(self, command_override=None) -> dict:
                raise AssertionError("existing dispatcher must be joined, not duplicated")

        manager = ActiveReviewManager()
        with patch("scripts.harness_stack._runtime_checkout", side_effect=lambda repo, _state: repo), patch("scripts.harness_stack._review_manager", return_value=manager), patch(
            "scripts.harness_stack._service_alive",
            side_effect=lambda entry: (True, "running") if entry and entry.get("pid") == 4242 else (False, "not_recorded"),
        ):
            state = self.service._start_review_dispatcher()
        self.assertTrue(state["already_running"])
        self.assertEqual(state["status"], "active")

    def test_review_recheck_emits_pr_only_event_and_records_receipt(self) -> None:
        with patch.object(self.service, "_start_review_dispatcher", return_value={"operation_id": "op-2", "status": "starting"}):
            result = self.service.recheck_review_round(pr=42)
        self.assertEqual(result["status"], "queued")
        event = json.loads(Path(result["event_path"]).read_text(encoding="utf-8"))
        self.assertEqual(event["pr"], 42)
        self.assertEqual(event["event"], "cockpit_recheck")
        self.assertNotIn("head", event)
        command = self.service.store.list_commands(limit=1)[0]
        self.assertEqual(command["command"], "review_round_recheck")
        self.assertEqual(command["target_id"], "42")
        self.assertEqual(command["payload"]["outcome"], "queued")

    def test_review_recheck_rejects_invalid_pr_number(self) -> None:
        with self.assertRaisesRegex(ConsoleError, "positive"):
            self.service.recheck_review_round(pr=0)
        self.assertEqual(self.service.store.list_commands(limit=1), [])

    def test_review_reconciliation_requires_pending_round_and_records_operator_action(self) -> None:
        from scripts import review_dispatcher

        round_entry = {"number": 42, "head": "abc123def456", "ci": "passed", "reason": "new"}
        round_id = review_dispatcher.round_key(round_entry)
        review_dispatcher.record_dispatch_state(
            review_dispatcher.default_state_path(self.env.local_root), round_id,
            {"pr": 42, "head": round_entry["head"], "status": "verification_pending", "failure_stage": "transport_timeout"},
        )
        result = self.service.reconcile_review_round(pr=42, round_id=round_id, outcome="no_review")
        self.assertEqual(result["status"], "reconciled_no_review")
        record = review_dispatcher.load_dispatch_state(review_dispatcher.default_state_path(self.env.local_root))[round_id]
        self.assertEqual(record["reconciliation"]["outcome"], "no_review")
        command = self.service.store.list_commands(limit=1)[0]
        self.assertEqual(command["command"], "review_round_reconcile")
        self.assertEqual(command["actor"], "operator")

    def test_review_reconciliation_cannot_clear_a_verified_or_missing_round(self) -> None:
        from scripts import review_dispatcher

        path = review_dispatcher.default_state_path(self.env.local_root)
        key = review_dispatcher.round_key({"number": 42, "head": "abc123def456", "ci": "passed", "reason": "new"})
        review_dispatcher.record_dispatch_state(path, key, {"pr": 42, "status": "dispatched"})
        with self.assertRaisesRegex(ConsoleError, "awaiting outcome"):
            self.service.reconcile_review_round(pr=42, round_id=key, outcome="no_review")
        with self.assertRaisesRegex(ConsoleError, "not found"):
            self.service.reconcile_review_round(pr=42, round_id="missing", outcome="no_review")

    def test_overview_uses_unknown_quota_when_ledger_is_missing_and_does_not_probe(self) -> None:
        self.service.ledger_db = self.env.root / "missing-ledger.sqlite3"
        with patch("scripts.token_tracker.probe.probe_all_providers") as probe:
            overview = self.service.cockpit_overview()
        probe.assert_not_called()
        quota = overview["sections"]["provider_quota"]
        self.assertEqual(quota["error"], "token ledger is missing")
        self.assertEqual(quota["providers"]["claude"]["status"], "UNKNOWN")
        self.assertIsNone(quota["providers"]["claude"]["utilization_pct"])
        self.assertEqual(quota["providers"]["claude"]["evidence_type"], "none")
        self.assertEqual(quota["deepseek_overflow"]["status"], "UNKNOWN")
        self.assertIsNone(quota["deepseek_overflow"]["spent_usd"])
        dispatch_health = self.service.provider_health()
        self.assertEqual(dispatch_health["providers"]["claude"]["status"], "HEALTHY")
        self.assertEqual(dispatch_health["deepseek_overflow"]["budget_usd"], "25.00")

    def test_overview_sections_fail_independently(self) -> None:
        with self.assertLogs("scripts.harness_console.overview", level="ERROR"), patch.object(
            self.service, "_attention_section", side_effect=RuntimeError("board unavailable")
        ):
            overview = self.service.cockpit_overview()
        self.assertEqual(overview["sections"]["needs_attention"]["error"], "board unavailable")
        self.assertIsNone(overview["sections"]["provider_quota"]["error"])
        self.assertIsNone(overview["sections"]["review_dispatch"]["error"])

    def test_overview_reads_dormant_listener_and_parked_rounds(self) -> None:
        (self.env.local_root / "probe_activity.json").write_text(
            json.dumps({"active": False, "reason": "stopped_inactive", "last_activity_at": "2026-11-30T10:00:00Z"}),
            encoding="utf-8",
        )
        (self.env.local_root / "review_dispatch_state.json").write_text(
            json.dumps({"dispatches": {"pr-42": {"pr": 42, "head": "abc123", "ci": "success", "status": "parked_awaiting_quota", "dispatched_at": "2026-11-30T10:10:00Z"}}}),
            encoding="utf-8",
        )
        review = self.service.cockpit_overview()["sections"]["review_dispatch"]
        self.assertEqual(review["listener"]["state"], "dormant")
        self.assertEqual(review["listener"]["reason"], "stopped_inactive")
        self.assertIn("idle timeout", review["listener"]["explanation"])

    def test_overview_surfaces_stuck_review_recovery_state(self) -> None:
        (self.env.local_root / "review_dispatch_state.json").write_text(
            json.dumps({"dispatches": {"pr-42": {
                "pr": 42, "head": "abc123", "status": "verification_pending",
                "stuck": True, "verification_attempts": 4,
                "next_verification_at": "2026-12-04T00:05:00+00:00",
            }}}),
            encoding="utf-8",
        )
        review = self.service.cockpit_overview()["sections"]["review_dispatch"]
        self.assertTrue(review["history"][0]["stuck"])
        self.assertEqual(review["history"][0]["verification_attempts"], 4)
        self.assertEqual(review["history"][0]["next_verification_at"], "2026-12-04T00:05:00+00:00")
        attention = self.service.cockpit_overview()["sections"]["needs_attention"]["items"]
        self.assertTrue(any(item["kind"] == "stuck_review" for item in attention))

    def test_overview_marks_expired_cached_probe_evidence_stale(self) -> None:
        (self.env.local_root / "probe_cache.json").write_text(
            json.dumps({"providers": {"claude": {"status": "HEALTHY", "observed_at": "2000-01-01T00:00:00Z"}}}),
            encoding="utf-8",
        )
        provider = self.service.cockpit_overview()["sections"]["provider_quota"]["providers"]["claude"]
        self.assertEqual(provider["evidence_type"], "cached_probe")
        self.assertTrue(provider["stale"])

    def test_overview_staleness_uses_the_selected_ledger_evidence(self) -> None:
        ledger = TokenLedger(db_path=self.env.ledger_db)
        try:
            ledger.record_quota_snapshot(
                provider="claude",
                model_family="claude-sonnet",
                status="HEALTHY",
                source="manual_status",
                observed_at="2000-01-01T00:00:00Z",
            )
        finally:
            ledger.close()
        older = "1999-01-01T00:00:00Z"
        (self.env.local_root / "probe_cache.json").write_text(
            json.dumps({"providers": {"claude": {"status": "HEALTHY", "observed_at": older}}}),
            encoding="utf-8",
        )
        provider = self.service.cockpit_overview()["sections"]["provider_quota"]["providers"]["claude"]
        self.assertEqual(provider["evidence_type"], "manual_snapshot")
        self.assertEqual(provider["evidence_source"], "manual_status")
        self.assertEqual(provider["observed_at"], "2000-01-01T00:00:00+00:00")
        self.assertTrue(provider["stale"])

    def test_active_board_correlates_reservations_leases_and_handovers(self) -> None:
        board = self.service.active_board(issue=550)
        self.assertEqual(len(board["items"]), 1)
        item = board["items"][0]
        self.assertEqual(item["issue"], 550)
        self.assertEqual(item["agent_name"], "Alparslan")
        self.assertEqual(item["handover_count"], 1)
        self.assertEqual(item["context_pct"], "68")

        self.assertEqual(len(board["runs"]), 1)
        run = board["runs"][0]
        self.assertEqual(run["run_id"], self.env.run_id)
        self.assertEqual(run["reserved_tokens"], 4000)
        self.assertEqual(run["correlated_tokens"], 1500)
        self.assertEqual(run["active_attempt"]["transport"], "t3")

    def test_active_board_omits_reservations_without_a_live_lease(self) -> None:
        self.env.agent_names_path.write_text(
            json.dumps({"reservations": [{"name": "Old Agent", "model": "old-model", "issues": [523]}]}),
            encoding="utf-8",
        )
        board = self.service.active_board()
        self.assertEqual([item["issue"] for item in board["items"]], [550])

    def test_kill_cancels_t3_run_and_snapshots_dirty_worktree(self) -> None:
        # Make the repo worktree dirty before kill.
        (self.env.repo_root / "dirty.txt").write_text("uncommitted change\n", encoding="utf-8")
        res = self.service.kill(issue=550, run_id=self.env.run_id)
        self.assertTrue(res["ok"])
        self.assertEqual(res["actions"]["run_cancel"]["status"], "CANCELLED")
        self.assertEqual(len(res["actions"]["t3_task_cancel_required"]), 1)
        self.assertEqual(len(res["actions"]["wip_captures"]), 1)
        self.assertTrue(res["actions"]["wip_captures"][0]["wip_committed"])
        self.assertTrue(self.env.repo_root.is_dir())

    def test_takeover_pin_steer_gate_and_mark_status(self) -> None:
        tk = self.service.takeover(issue=550)
        self.assertEqual(tk["branch"], "feature/issue-550")
        self.assertEqual(tk["worktree"], str(self.env.repo_root))
        self.assertIsNotNone(self.service.store.is_paused(issue=550))

        self.service.resume(issue=550)
        self.service.steer(issue=550, note="Focus on unit tests")
        self.service.handover(issue=550, to="codex")
        self.assertEqual(self.service.store.get_pin(issue=550)["provider"], "codex")

        self.service.set_gate(tier="critical", require_approval=True)
        self.assertTrue(self.service.store.gate_requires_approval("critical"))
        self.service.approve(issue=550)
        self.assertTrue(self.service.store.is_approved(issue=550))

        ms = self.service.mark_status(provider="claude", status="THROTTLED")
        self.assertEqual(ms["status"], "THROTTLED")
        self.assertEqual(self.service.provider_health()["providers"]["claude"]["status"], "THROTTLED")

    def test_privacy_redacts_secrets_and_never_reads_track_b_transcripts(self) -> None:
        canary_transcript_msg = "CANARY_TRANSCRIPT_SECRET_NEVER_EXPOSE"
        fake_transcript = self.env.root / ".claude" / "projects" / "p" / "s.jsonl"
        fake_transcript.parent.mkdir(parents=True, exist_ok=True)
        fake_transcript.write_text(json.dumps({"message": canary_transcript_msg}) + "\n", encoding="utf-8")

        tail = self.service.tail(issue=550, run_id=self.env.run_id)
        joined = json.dumps(tail)
        self.assertNotIn("SECRET_SHOULD_BE_REDACTED", joined)
        self.assertNotIn(canary_transcript_msg, joined)
        self.assertIn("[REDACTED]", joined)

        tl = self.service.timeline(issue=550, pr=560, run_id=self.env.run_id)
        self.assertEqual(tl["burn_summary"]["total_tokens"], 13500)
        self.assertEqual(tl["burn_summary"]["estimated_cost_usd"], "12.008100")
        self.assertNotIn(canary_transcript_msg, json.dumps(tl))

    def test_invalid_inputs_raise_console_error(self) -> None:
        with self.assertRaises(ConsoleError):
            self.service.kill()
        with self.assertRaises(ConsoleError):
            self.service.timeline()
        with self.assertRaises(ConsoleError):
            self.service.pause(all_scopes=True, issue=550)

    def test_kill_does_not_signal_expired_or_stale_lease_unrelated_pid(self) -> None:
        unrelated = subprocess.Popen(["sleep", "30"], cwd="/tmp")
        try:
            ticks = leases.process_start_ticks(unrelated.pid)
            self.assertIsNotNone(ticks)
            old_ts = leases.isoformat(datetime.now(timezone.utc) - timedelta(hours=2))
            store = leases.LeaseStore(self.env.sessions_dir)
            # Overwrite ses_550 with an expired lease pointing at unrelated PID.
            store.write(
                leases.Lease(
                    harness="claude_code",
                    session="ses_550",
                    model="claude-sonnet-5-5",
                    issue=550,
                    worktree=str(self.env.repo_root),
                    branch="feature/issue-550",
                    transport="cli",
                    updated_at=old_ts,
                    ttl_seconds=60,
                    pid=unrelated.pid,
                    pid_start_ticks=ticks,
                )
            )
            (self.env.repo_root / "dirty_expired.txt").write_text("keep me\n", encoding="utf-8")

            res = self.service.kill(issue=550)
            self.assertIsNone(unrelated.poll(), "Unrelated process on expired lease must not be signalled")
            self.assertEqual(res["actions"]["process_kills"][0]["not_signalled"], "lease_expired")
            self.assertEqual(len(res["actions"]["wip_captures"]), 1)
            self.assertTrue(res["actions"]["wip_captures"][0]["wip_committed"])

            # Also verify stale state (1.5x TTL) is not signalled.
            stale_ts = leases.isoformat(datetime.now(timezone.utc) - timedelta(seconds=90))
            store.write(
                leases.Lease(
                    harness="claude_code",
                    session="ses_550",
                    model="claude-sonnet-5-5",
                    issue=550,
                    worktree=str(self.env.repo_root),
                    branch="feature/issue-550",
                    transport="cli",
                    updated_at=stale_ts,
                    ttl_seconds=60,
                    pid=unrelated.pid,
                    pid_start_ticks=ticks,
                )
            )
            res_stale = self.service.kill(issue=550)
            self.assertIsNone(unrelated.poll(), "Unrelated process on stale lease must not be signalled")
            self.assertEqual(res_stale["actions"]["process_kills"][0]["not_signalled"], "lease_expired")
        finally:
            unrelated.kill()
            unrelated.wait(timeout=5)

    def test_kill_verifies_pid_identity_and_worktree_cwd(self) -> None:
        outside = subprocess.Popen(["sleep", "30"], cwd="/tmp")
        try:
            real_ticks = leases.process_start_ticks(outside.pid)
            self.assertIsNotNone(real_ticks)
            store = leases.LeaseStore(self.env.sessions_dir)

            # 1. Mismatched pid_start_ticks on alive lease -> refused.
            store.heartbeat(
                leases.Lease(
                    harness="claude_code",
                    session="ses_550",
                    model="claude-sonnet-5-5",
                    issue=550,
                    worktree=str(self.env.repo_root),
                    pid=outside.pid,
                    pid_start_ticks=real_ticks + 999,
                )
            )
            res = self.service.kill(issue=550)
            self.assertIsNone(outside.poll())
            self.assertEqual(res["actions"]["process_kills"][0]["not_signalled"], "pid_mismatch")

            # 2. Matching ticks, but live cwd outside worktree -> refused.
            store.heartbeat(
                leases.Lease(
                    harness="claude_code",
                    session="ses_550",
                    model="claude-sonnet-5-5",
                    issue=550,
                    worktree=str(self.env.repo_root),
                    pid=outside.pid,
                    pid_start_ticks=real_ticks,
                )
            )
            res_cwd = self.service.kill(issue=550)
            self.assertIsNone(outside.poll())
            self.assertEqual(res_cwd["actions"]["process_kills"][0]["not_signalled"], "cwd_outside_worktree")
        finally:
            outside.kill()
            outside.wait(timeout=5)

    def test_kill_signals_verified_worker_waits_for_exit_then_captures_wip(self) -> None:
        worker = subprocess.Popen(["sleep", "30"], cwd=str(self.env.repo_root))
        try:
            store = leases.LeaseStore(self.env.sessions_dir)
            # heartbeat() auto-records pid_start_ticks when pid is provided.
            lease_path = store.heartbeat(
                leases.Lease(
                    harness="claude_code",
                    session="ses_550",
                    model="claude-sonnet-5-5",
                    issue=550,
                    worktree=str(self.env.repo_root),
                    pid=worker.pid,
                )
            )
            recorded = store.read(lease_path)
            self.assertIsNotNone(recorded.pid_start_ticks)
            (self.env.repo_root / "worker_edit.txt").write_text("wip\n", encoding="utf-8")

            res = self.service.kill(issue=550, wait_seconds=3.0)
            kill_info = res["actions"]["process_kills"][0]
            self.assertTrue(kill_info["attempted"])
            self.assertTrue(kill_info["exited"])
            self.assertIsNotNone(worker.poll())
            self.assertEqual(len(res["actions"]["wip_captures"]), 1)
            self.assertTrue(res["actions"]["wip_captures"][0]["wip_committed"])
        finally:
            if worker.poll() is None:
                worker.kill()
            worker.wait(timeout=5)

    def test_kill_defers_wip_capture_when_process_ignores_sigterm(self) -> None:
        stubborn = subprocess.Popen(
            [
                "python3",
                "-c",
                "import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); print('ready', flush=True); time.sleep(30)",
            ],
            cwd=str(self.env.repo_root),
            stdout=subprocess.PIPE,
            text=True,
        )
        try:
            assert stubborn.stdout is not None
            self.assertEqual(stubborn.stdout.readline().strip(), "ready")
            store = leases.LeaseStore(self.env.sessions_dir)
            store.heartbeat(
                leases.Lease(
                    harness="claude_code",
                    session="ses_550",
                    model="claude-sonnet-5-5",
                    issue=550,
                    worktree=str(self.env.repo_root),
                    pid=stubborn.pid,
                )
            )
            (self.env.repo_root / "stubborn_edit.txt").write_text("still writing\n", encoding="utf-8")

            res = self.service.kill(issue=550, wait_seconds=0.2)
            kill_info = res["actions"]["process_kills"][0]
            self.assertTrue(kill_info["attempted"])
            self.assertFalse(kill_info["exited"])
            self.assertEqual(res["actions"]["wip_captures"][0]["capture_deferred"], True)
            self.assertEqual(res["actions"]["wip_captures"][0]["reason"], "process_still_running")
        finally:
            stubborn.kill()
            stubborn.wait(timeout=5)
            if stubborn.stdout is not None:
                stubborn.stdout.close()

    def test_failed_kill_records_attempted_command_and_failed_ack(self) -> None:
        with self.assertRaises(Exception):
            self.service.kill(run_id="missing-run-id")
        latest = self.service.store.list_commands(limit=1)[0]
        self.assertEqual(latest["command"], "kill")
        self.assertEqual(latest["ack"]["status"], "failed")
        self.assertTrue(self.service.store.audit_chain())

    def test_preflight_live_probe_blocks_exhausted_claude_and_routes_to_healthy_fallback(self) -> None:
        from scripts.engineering_harness.routing import QuotaParkedError

        def probe_runner(argv, timeout):
            # claude hits weekly limit; copilot (or codex/gemini) replies OK
            if argv[0] == "claude":
                return 0, json.dumps({"is_error": True, "result": "You've hit your weekly limit"}), ""
            return 0, "OK", ""

        pre = self.service.preflight_dispatch(
            provider="claudeAgent",
            model="claude-sonnet-5-5",
            role="developer",
            tier="medium",
            live=True,
            force_probe=True,
            probe_runner=probe_runner,
        )
        self.assertFalse(pre["allowed"])
        self.assertEqual(pre["status"], "EXHAUSTED")
        self.assertIsNotNone(pre["fallback"])
        self.assertNotEqual(pre["fallback"]["canonical_provider"], "claude")
        self.assertTrue((self.env.local_root / "probe_cache.json").is_file())

        with self.assertRaises(QuotaParkedError):
            self.service.handover(to="claudeAgent", issue=550)
        with self.assertRaises(QuotaParkedError):
            self.service.pin(to="claude-sonnet-5-5", issue=550)

        forced = self.service.pin(to="claudeAgent", issue=550, allow_exhausted=True)
        self.assertTrue(forced["ok"])

    def test_resolve_canonical_provider_avoids_sol_substring_false_positive(self) -> None:
        from scripts.harness_console.service import _resolve_canonical_provider

        self.assertEqual(_resolve_canonical_provider("gpt-6.1-sol"), "codex")
        self.assertEqual(_resolve_canonical_provider("sol"), "codex")
        self.assertEqual(_resolve_canonical_provider("console"), "console")

    def test_dispatch_task_parks_when_all_providers_exhausted_without_enqueueing(self) -> None:
        from scripts.engineering_harness.routing import QuotaParkedError

        for prov in ("claude", "codex", "gemini", "copilot"):
            self.service.mark_status(provider=prov, status="EXHAUSTED", reset_at="2099-01-01T00:00:00Z")
        before = len(self.service.store.list_commands(limit=50))
        with self.assertRaises(QuotaParkedError):
            self.service.dispatch_task(task="Review PR #560", complexity="critical", scope="fullstack")
        after_cmds = self.service.store.list_commands(limit=50)
        self.assertEqual(len(after_cmds), before)


if __name__ == "__main__":
    unittest.main()
