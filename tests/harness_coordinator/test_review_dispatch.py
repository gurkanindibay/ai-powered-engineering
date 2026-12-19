"""Tests for event-driven PR review dispatch (scripts/review_dispatcher.py & coordinator)."""
from __future__ import annotations

from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest
import unittest.mock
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
    def test_real_registry_keeps_sol_for_work_and_astra_for_reviews(self) -> None:
        from scripts.engineering_harness import t3

        registry = json.loads(t3.DEFAULT_REGISTRY.read_text())
        catalog = {"providers": [{"providerInstanceId": "codex", "canRunChildTask": True,
            "models": [{"id": model, "options": [{"id": "reasoningEffort", "values": ["low", "medium", "high"]}]}
                       for model in ("gpt-6.2-sol", "gpt-6.3-astra")]}]}
        live = t3.capabilities_from_catalog(registry, catalog)
        self.assertTrue(any(t["model"] == "gpt-6.2-sol" and "developer" in t["roles"] and "tester" in t["roles"] for t in live["targets"]))
        self.assertFalse(any(t["model"] == "gpt-6.3-astra" for t in live["targets"]))
        from scripts.engineering_harness import coordinator
        work_targets = coordinator.targets_from_registry(registry)
        self.assertFalse(any(t["model"] == "gpt-6.3-astra" for t in work_targets))
        target = rd.select_reviewer_target({"models": {"claude-opus-5-5": {"status": "EXHAUSTED"}}}, registry)
        self.assertEqual(target["model"], "gpt-6.3-astra")

    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.local = Path(self.tmp.name) / "local"
        self.local.mkdir(parents=True)
        self.registry = {"schema_version": 1, "targets": [
            {"provider": provider, "canonical_provider": canon, "model": model,
             "roles": ["coordinator"], "tiers": [target_tier],
             "options": options,
             "tier_options": {target_tier: tier_options},
             "max_tokens": 10000, "input_per_million": "1", "output_per_million": "1",
             "price_date": "2026-11-29", "benchmark_id": "fixture-only-not-a-model-evaluation",
             "priority": 1}
            for provider, canon, model, target_tier, options, tier_options in (
                ("claudeAgent", "claude", "claude-opus-5-5", "high", {"effort": ["high"]}, {"effort": "high"}),
                ("codex", "codex", "gpt-6.3-astra", "medium", {"reasoningEffort": ["medium"]}, {"reasoningEffort": "medium"}),
                ("antigravity", "gemini", "gemini-4-neon", "high", {"thought_level": ["high"]}, {"thought_level": "high"}),
                ("opencode", "gemini-api", "google/gemini-4-neon", "medium", {"variant": ["medium"]}, {"variant": "medium"}),
                ("opencode", "opencode", "evren/deepseek-v4.1-flash", "medium", {"variant": ["high"]}, {"variant": "high"}),
                ("opencode", "opencode", "deepseek/deepseek-v4-pro", "medium", {"variant": ["high"]}, {"variant": "high"}),
                ("opencode", "opencode", "deepseek/deepseek-flash", "medium", {"variant": ["high"]}, {"variant": "high"}),
            )
        ]}
        self.launchers = {
            "launchers": {
                "claude": {"argv": ["claude", "-p", "--model", "{model}", "{prompt}"]},
                "codex": {"argv": ["codex", "exec", "--model", "{model}", "-c", "model_reasoning_effort={effort}", "{prompt}"]},
                "antigravity": {"argv": ["agy", "--print", "{prompt}", "--model", "{model}"]},
                "gemini": {"argv": ["gemini", "-p", "{prompt}", "--model", "{model}"]},
                "opencode": {"argv": ["opencode", "run", "--model", "{model}", "{prompt}"]},
            }
        }

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_review_prompt_requires_standard_minor_notes_section(self) -> None:
        prompt = rd.build_review_prompt(
            {"number": 878, "head": "head-sha", "reason": "new", "ci": "passed", "title": "Review"},
            "owner/repo", "model-name",
        )
        self.assertIn("include a `Minor notes:` section", prompt)
        self.assertIn("use exactly `- None`", prompt)

    def test_bot_review_verification_retries_github_visibility_race(self) -> None:
        review = {
            "login": "local-reviewer-agent[bot]",
            "commit_id": "head-sha-0123456789",
            "state": "APPROVED",
        }
        with unittest.mock.patch.object(
            rd.queue_tool, "last_bot_review", side_effect=[None, None, None, None, None, review]
        ) as last_review, unittest.mock.patch.object(rd.time, "sleep") as sleep:
            self.assertTrue(
                rd.bot_review_matches_head(
                    lambda _args: "", 598, "head-sha-012", "local-reviewer-agent[bot]"
                )
            )
        self.assertEqual(last_review.call_count, 6)
        self.assertEqual(sleep.call_count, 5)

    def test_bot_review_verification_matches_short_queue_head_to_full_commit_id(self) -> None:
        full = "26f0167fa8089ed3869fecfdf9c9c4883674f413"
        login = "local-reviewer-agent[bot]"
        for state in ("APPROVED", "CHANGES_REQUESTED", "COMMENTED"):
            review = {"login": login, "commit_id": full, "state": state}
            with self.subTest(state=state), unittest.mock.patch.object(
                rd.queue_tool, "last_bot_review", return_value=review
            ), unittest.mock.patch.object(rd.time, "sleep"):
                self.assertTrue(rd.bot_review_matches_head(lambda _args: "", 603, full[:12], login))

    def test_bot_review_verification_rejects_other_or_missing_head(self) -> None:
        login = "local-reviewer-agent[bot]"
        review = {"login": login, "commit_id": "a" * 40, "state": "APPROVED"}
        for head in ("b" * 12, ""):
            with self.subTest(head=head), unittest.mock.patch.object(
                rd.queue_tool, "last_bot_review", return_value=review
            ), unittest.mock.patch.object(rd.time, "sleep"):
                self.assertFalse(rd.bot_review_matches_head(lambda _args: "", 603, head, login))

    def test_reviewer_model_order_and_medium_codex_effort(self) -> None:
        expected = [
            ("claudeAgent", "claude-opus-5-5", "claude"),
            ("codex", "gpt-6.3-astra", "codex"),
            ("antigravity", "gemini-4-neon", "gemini"),
            ("opencode", "google/gemini-4-neon", "gemini-api"),
            ("opencode", "evren/deepseek-v4.1-flash", "opencode"),
        ]
        exhausted: dict[str, dict[str, str]] = {}
        models: dict[str, dict[str, str]] = {}
        for provider, model, quota_key in expected:
            selected = rd.select_reviewer_target({"providers": exhausted, "models": models}, self.registry)
            self.assertEqual((selected["provider"], selected["model"]), (provider, model))
            if model == "gpt-6.3-astra":
                self.assertEqual(selected["selected_options"], {"reasoningEffort": "medium"})
            models[model] = {"status": "EXHAUSTED"}
            if not any(later_quota_key == quota_key for _, _, later_quota_key in expected[len(models):]):
                exhausted[quota_key] = {"status": "EXHAUSTED"}
        with self.assertRaisesRegex(ValueError, "All configured reviewer targets"):
            rd.select_reviewer_target({"providers": exhausted, "models": models}, self.registry)

    def test_model_probe_status_overrides_provider_health(self) -> None:
        model_exhausted = rd.select_reviewer_target(
            {
                "providers": {"claude": {"status": "HEALTHY"}},
                "models": {"claude-opus-5-5": {"status": "EXHAUSTED"}},
            },
            self.registry,
        )
        self.assertEqual(model_exhausted["model"], "gpt-6.3-astra")

        model_healthy = rd.select_reviewer_target(
            {
                "providers": {"claude": {"status": "EXHAUSTED"}},
                "models": {"claude-opus-5-5": {"status": "HEALTHY"}},
            },
            self.registry,
        )
        self.assertEqual(model_healthy["model"], "claude-opus-5-5")

    def test_provider_error_status_is_skipped(self) -> None:
        target = rd.select_reviewer_target(
            {
                "providers": {
                    "claude": {"status": "ERROR"},
                    "codex": {"status": "HEALTHY"},
                },
            },
            self.registry,
        )
        self.assertEqual(target["model"], "gpt-6.3-astra")

    def test_lazy_probe_skips_failed_providers_and_stops_at_first_healthy(self) -> None:
        probed: list[str] = []
        statuses = {"claudeagent": "ERROR", "codex": "UNAVAILABLE", "antigravity": "HEALTHY"}

        def probe(provider: str) -> dict[str, str]:
            probed.append(provider)
            return {"status": statuses.get(provider.lower(), "HEALTHY")}

        target = rd.select_reviewer_target({"providers": {}}, self.registry, probe=probe)
        self.assertEqual(target["model"], "gemini-4-neon")
        self.assertEqual(probed, ["claudeAgent", "codex", "antigravity"])

    def test_fresh_probe_overrides_stale_ledger_exhaustion(self) -> None:
        target = rd.select_reviewer_target(
            {"providers": {"claude": {"status": "EXHAUSTED"}}},
            self.registry,
            probe=lambda _p: {"status": "HEALTHY"},
        )
        self.assertEqual(target["model"], "claude-opus-5-5")

    def test_healthy_provider_probe_preserves_active_model_quota_reset(self) -> None:
        target = rd.select_reviewer_target(
            {
                "providers": {"claude": {"status": "HEALTHY"}},
                "models": {
                    "claude-opus-5-5": {
                        "status": "EXHAUSTED",
                        "reset_at": "2099-01-01T00:00:00+00:00",
                    },
                },
            },
            self.registry,
            probe=lambda _p: {"status": "HEALTHY"},
        )
        self.assertEqual(target["model"], "gpt-6.3-astra")

    def test_lazy_probe_all_failed_parks(self) -> None:
        with self.assertRaises(rd.routing.QuotaParkedError):
            rd.select_reviewer_target(
                {"providers": {}}, self.registry, probe=lambda _p: {"status": "ERROR"}
            )

    def test_unavailable_health_status_is_skipped(self) -> None:
        target = rd.select_reviewer_target(
            {"providers": {"claude": {"status": "UNAVAILABLE"}}}, self.registry
        )
        self.assertEqual(target["model"], "gpt-6.3-astra")

    def test_antigravity_probe_exhausted_falls_back_to_opencode(self) -> None:
        target = rd.select_reviewer_target(
            {
                "providers": {
                    "claude": {"status": "EXHAUSTED"},
                    "codex": {"status": "EXHAUSTED"},
                    "antigravity": {"status": "EXHAUSTED"},
                },
            },
            self.registry,
        )
        self.assertEqual(target["provider"], "opencode")
        self.assertEqual(target["model"], "google/gemini-4-neon")

    def test_temporary_model_errors_retry_three_attempts_with_exponential_backoff(self) -> None:
        calls: list[str] = []

        def transient_then_fallback(argv, _prompt):
            calls.append(argv[0])
            if argv[0] == "claude":
                return 1, "temporary network error: connection reset", ""
            return 0, "Review posted", ""

        with unittest.mock.patch.object(rd.time, "sleep") as sleep:
            result = rd.process_review_events(
                repo="owner/repo",
                local_root=self.local,
                gh=_gh_ready(),
                registry=self.registry,
                launchers=self.launchers,
                live_probe=False,
                spawner=transient_then_fallback,
                review_verifier=lambda _number, _head: True,
            )

        self.assertEqual(calls, ["claude", "claude", "claude", "codex"])
        self.assertEqual([call.args[0] for call in sleep.call_args_list], [1.0, 2.0])
        self.assertEqual(result["dispatched"][0]["model"], "gpt-6.3-astra")
        self.assertEqual(len(result["dispatched"][0]["attempts"]), 3)

    def test_quota_error_skips_current_model_without_retry(self) -> None:
        calls: list[str] = []

        def quota_then_fallback(argv, _prompt):
            calls.append(argv[0])
            if argv[0] == "claude":
                return 1, "quota exceeded", ""
            return 0, "Review posted", ""

        with unittest.mock.patch.object(rd.time, "sleep") as sleep:
            result = rd.process_review_events(
                repo="owner/repo",
                local_root=self.local,
                gh=_gh_ready(),
                registry=self.registry,
                launchers=self.launchers,
                live_probe=False,
                spawner=quota_then_fallback,
                review_verifier=lambda _number, _head: True,
            )

        self.assertEqual(calls, ["claude", "codex"])
        sleep.assert_not_called()
        self.assertEqual(result["dispatched"][0]["model"], "gpt-6.3-astra")

    def test_event_skips_exhausted_opus_and_codex_and_dispatches_healthy_fallback_once(self) -> None:
        dispatched_calls: list[tuple[list[str], str]] = []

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
            live_probe=False,
            base_health={"providers": {"claude": {"status": "EXHAUSTED"}, "codex": {"status": "EXHAUSTED"}}},
            spawner=fake_spawner,
            review_verifier=lambda _number, _head: True,
        )
        self.assertEqual(first["ready_count"], 1)
        self.assertEqual(first["parked"], 0)
        self.assertEqual(first["dispatched"][0]["status"], "dispatched")
        self.assertEqual(first["dispatched"][0]["provider"], "gemini")
        self.assertEqual(len(dispatched_calls), 1)

        second = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=gh,
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            base_health={"providers": {"claude": {"status": "EXHAUSTED"}, "codex": {"status": "EXHAUSTED"}}},
            spawner=fake_spawner,
            review_verifier=lambda _number, _head: True,
        )
        self.assertEqual(second["dispatched"][0]["status"], "dispatched")
        self.assertEqual(len(dispatched_calls), 1)

    def test_structured_exit_zero_error_falls_through_model_order_and_is_retryable(self) -> None:
        calls: list[list[str]] = []

        def failing_spawner(argv, prompt):
            calls.append(argv)
            return 0, json.dumps({
                "type": "item.completed",
                "item": {"type": "error", "message": "Exceeded skills context budget"},
            }), ""

        failed = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=_gh_ready(),
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            spawner=failing_spawner,
        )
        self.assertEqual(failed["failed"], 1)
        self.assertEqual(failed["dispatched"][0]["status"], "failed")
        self.assertEqual([argv[0] for argv in calls], ["claude", "codex", "agy", "opencode", "opencode"])
        key = rd.round_key({**failed["dispatched"][0], "number": failed["dispatched"][0]["pr"]})
        self.assertEqual(rd.load_dispatch_state(rd.default_state_path(self.local))[key]["status"], "failed")

        retried = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=_gh_ready(),
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            spawner=lambda argv, prompt: (0, "Review posted", ""),
            review_verifier=lambda _number, _head: True,
        )
        self.assertEqual(retried["dispatched"][0]["status"], "dispatched")
        self.assertEqual(retried["dispatched"][0]["model"], "claude-opus-5-5")

    def test_unclear_prior_dispatch_requires_reconciliation_before_retry(self) -> None:
        key = rd.round_key({
            "number": 560,
            "head": "630ddac753b30eec35c5d36f23d615e76e1bac88",
            "ci": "passed",
            "reason": "new",
        })
        rd.record_dispatch_state(rd.default_state_path(self.local), key, {
            "status": "dispatched",
            "transport": "cli",
            "returncode": 0,
            "detail": "{\"type\":\"error\",\"message\":\"Exceeded skills context budget",
        })
        verification_calls = 0

        def review_not_visible(_number, _head):
            nonlocal verification_calls
            verification_calls += 1
            return False

        res = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=_gh_ready(),
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            spawner=lambda argv, prompt: (0, "Review posted", ""),
            review_verifier=review_not_visible,
        )
        self.assertEqual(res["dispatched"][0]["status"], "verification_pending")
        self.assertEqual(res["dispatched"][0]["failure_stage"], "review_verification")
        self.assertEqual(verification_calls, 1)

    def test_review_is_not_dispatched_until_bot_posts_on_the_requested_head(self) -> None:
        calls: list[list[str]] = []

        def no_review_spawner(argv, prompt):
            calls.append(argv)
            return 0, json.dumps({
                "type": "item.completed",
                "item": {
                    "type": "agent_message",
                    "text": "REVIEW_NOT_POSTED: step=whoami reason=review bot identity lookup failed.",
                },
            }), ""

        res = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=_gh_ready(),
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            spawner=no_review_spawner,
            review_verifier=lambda _number, _head: False,
        )
        self.assertEqual(res["failed"], 1)
        self.assertEqual(res["dispatched"][0]["status"], "verification_pending")
        self.assertEqual(len(calls), 1)
        key = rd.round_key({
            "number": 560,
            "head": "630ddac753b30eec35c5d36f23d615e76e1bac88",
            "ci": "passed",
            "reason": "new",
        })
        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[key]
        self.assertEqual(stored["status"], "verification_pending")
        self.assertEqual(stored["review_attempt_diagnostics"][0]["outcome"], "agent_reported_no_review")
        self.assertIn("step=whoami", stored["review_attempt_diagnostics"][0]["message_excerpt"])
        log_path = self.local / "review_no_post.log"
        self.assertTrue(log_path.is_file())
        self.assertEqual(log_path.stat().st_mode & 0o777, 0o600)
        logged = json.loads(log_path.read_text().splitlines()[0])
        self.assertEqual(logged["pr"], 560)
        self.assertEqual(logged["head"], "630ddac753b3")

    def test_no_review_diagnostic_redacts_secrets_and_contact_details(self) -> None:
        sample_token = "ghp_" + "abcdefghijklmnopqrstuvwxyz0123456789"
        diagnostic = rd._review_run_diagnostic(
            f"REVIEW_NOT_POSTED: step=post reason=token {sample_token}\n"
            "contact reviewer@example.com at +1 (555) 123-4567",
            "",
            0,
        )
        excerpt = diagnostic["message_excerpt"] or ""
        self.assertNotIn("ghp_", excerpt)
        self.assertNotIn("reviewer@example.com", excerpt)
        self.assertNotIn("555", excerpt)

    def test_event_parks_when_all_reviewers_exhausted(self) -> None:
        res = rd.process_review_events(
            repo="owner/repo",
            local_root=self.local,
            gh=_gh_ready(),
            registry=self.registry,
            launchers=self.launchers,
            live_probe=False,
            base_health={"providers": {
                "claude": {"status": "EXHAUSTED"},
                "codex": {"status": "EXHAUSTED"},
                "gemini": {"status": "EXHAUSTED"},
                "gemini-api": {"status": "EXHAUSTED"},
                "opencode": {"status": "EXHAUSTED"},
            }},
        )
        self.assertEqual(res["parked"], 1)
        self.assertEqual(res["dispatched"][0]["status"], "parked_awaiting_quota")
        record = next(iter(rd.load_dispatch_state(rd.default_state_path(self.local)).values()))
        self.assertEqual(record["failure_stage"], "provider_capacity")
        self.assertIn("resume_after", record)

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

    def test_listener_and_one_shot_share_atomic_round_claim(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        calls: list[str] = []
        barrier = threading.Barrier(3)
        results: list[dict[str, object]] = []

        def spawner(_argv, _prompt):
            calls.append("launch")
            return 0, "Review posted", ""

        def dispatch():
            barrier.wait()
            results.append(rd.dispatch_review_round(
                entry, repo="owner/repo", local_root=self.local, registry=self.registry,
                launchers=self.launchers, live_probe=False, spawner=spawner,
                review_verifier=lambda _number, _head: True,
            ))

        workers = [threading.Thread(target=dispatch) for _ in range(2)]
        for worker in workers:
            worker.start()
        barrier.wait()
        for worker in workers:
            worker.join(timeout=5)
        self.assertTrue(all(not worker.is_alive() for worker in workers))
        self.assertEqual(len(calls), 1)
        self.assertEqual({result["status"] for result in results}, {"dispatched"})
        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[rd.round_key(entry)]
        self.assertEqual(stored["status"], "dispatched")
        self.assertEqual(stored["review_outcome"], "posted")
        self.assertTrue(stored["provider"])
        self.assertTrue(stored["model"])
        self.assertEqual(stored["transport"], "cli")
        self.assertEqual(stored["posted_review"], {"outcome": "posted"})

    def test_retries_unclear_round_after_exited_worker_and_verified_absence(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        rd.record_dispatch_state(rd.default_state_path(self.local), key, {
            "pr": 560, "head": entry["head"], "ci": "passed", "status": "verification_pending",
            "failure_stage": "review_verification", "transport": "cli", "provider": "gemini",
            "canonical_provider": "google", "model": "google/gemini-3.6-flash",
            "payload_path": "/tmp/review-payload.json", "dispatched_at": "2026-11-30T12:00:00+00:00",
            "worker_state": "exited", "review_outcome": "unknown", "detail": "review not visible",
        })

        verification_results = iter([None, {"state": "COMMENTED"}])
        launches: list[list[str]] = []

        def spawner(argv, _prompt):
            launches.append(argv)
            return 0, "Review posted", ""

        result = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=spawner,
            review_verifier=lambda _number, _head: next(verification_results),
        )

        self.assertEqual(result["status"], "dispatched")
        self.assertEqual(len(launches), 1)
        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[key]
        self.assertEqual(stored["status"], "dispatched")
        self.assertEqual(stored["review_outcome"], "posted")

    def test_caps_automatic_redispatches_when_worker_never_posts(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        launches: list[list[str]] = []

        def never_posts(argv, _prompt):
            launches.append(argv)
            return 0, "Review task complete", ""

        def no_review(_number, _head):
            return None

        first = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=never_posts,
            review_verifier=no_review,
        )
        self.assertEqual(first["status"], "verification_pending")

        state_path = rd.default_state_path(self.local)
        stored = rd.load_dispatch_state(state_path)[key]
        stored["next_verification_at"] = "2026-01-01T00:00:00+00:00"
        rd.record_dispatch_state(state_path, key, stored)
        second = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=never_posts,
            review_verifier=no_review,
        )
        self.assertEqual(second["status"], "verification_pending")
        self.assertEqual(second["redispatch_count"], 1)

        stored = rd.load_dispatch_state(state_path)[key]
        stored["next_verification_at"] = "2026-01-01T00:00:00+00:00"
        rd.record_dispatch_state(state_path, key, stored)
        stopped = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=never_posts,
            review_verifier=no_review,
        )

        self.assertEqual(stopped["status"], "failed")
        self.assertEqual(stopped["failure_stage"], "review_redispatch_limit")
        self.assertTrue(stopped["stuck"])
        self.assertTrue(stopped["needs_attention"])
        self.assertEqual(stopped["redispatch_count"], 1)
        self.assertEqual(len(launches), 2)
        stored = rd.load_dispatch_state(state_path)[key]
        self.assertEqual(stored["status"], "failed")
        self.assertTrue(stored["stuck"])
        self.assertEqual(len(stored["review_attempt_diagnostics"]), 2)
        self.assertTrue(all(item["log_path"].endswith("review_no_post.log") for item in stored["review_attempt_diagnostics"]))
        repeated = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=never_posts,
            review_verifier=no_review,
        )
        self.assertEqual(repeated["status"], "failed")
        self.assertIn("next_auto_retry_at", repeated)
        self.assertEqual(len(launches), 2)

        stored = rd.load_dispatch_state(state_path)[key]
        stored["next_auto_retry_at"] = "2020-01-01T00:00:00+00:00"
        rd.record_dispatch_state(state_path, key, stored)
        recovered = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=never_posts,
            review_verifier=no_review,
        )
        self.assertIn(recovered["status"], {"dispatched", "verification_pending"})
        self.assertEqual(len(launches), 3)
        stored = rd.load_dispatch_state(state_path)[key]
        self.assertEqual(len(stored["retry_history"]), 1)

    def test_keeps_unclear_round_pending_when_review_lookup_fails(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        rd.record_dispatch_state(rd.default_state_path(self.local), key, {
            "pr": 560, "head": entry["head"], "ci": "passed", "status": "verification_pending",
            "failure_stage": "review_verification", "transport": "cli", "provider": "gemini",
            "model": "google/gemini-3.6-flash", "worker_state": "exited", "review_outcome": "unknown",
        })

        def unavailable(_number, _head):
            raise OSError("GitHub API unavailable")

        launches: list[list[str]] = []
        result = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False,
            spawner=lambda argv, _prompt: (launches.append(argv) or (0, "", "")),
            review_verifier=unavailable,
        )

        self.assertEqual(result["status"], "verification_pending")
        self.assertEqual(launches, [])

    def test_watchdog_marks_stuck_round_and_retries_verification_with_backoff(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        rd.record_dispatch_state(rd.default_state_path(self.local), key, {
            "pr": 560, "head": entry["head"], "ci": "passed", "status": "verification_pending",
            "failure_stage": "review_verification", "transport": "cli", "worker_state": "exited",
            "review_outcome": "unknown", "dispatched_at": "2026-01-01T00:00:00+00:00",
        })
        verifier_calls: list[str] = []

        def unavailable(_number, _head):
            verifier_calls.append("unavailable")
            raise OSError("GitHub API unavailable")

        pending = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, review_verifier=unavailable,
        )
        self.assertEqual(pending["status"], "verification_pending")
        self.assertTrue(pending["stuck"])
        self.assertEqual(pending["verification_attempts"], 1)
        self.assertTrue(pending["next_verification_at"])

        throttled = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False,
            review_verifier=lambda _number, _head: verifier_calls.append("unexpected") or None,
        )
        self.assertEqual(throttled["status"], "verification_pending")
        self.assertTrue(throttled["stuck"])
        self.assertEqual(verifier_calls, ["unavailable"])

        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[key]
        stored["next_verification_at"] = "2026-01-01T00:00:00+00:00"
        rd.record_dispatch_state(rd.default_state_path(self.local), key, stored)
        verification_results = iter([None, {"state": "COMMENTED"}])
        launches: list[list[str]] = []
        recovered = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False,
            spawner=lambda argv, _prompt: (launches.append(argv) or (0, "Review posted", "")),
            review_verifier=lambda _number, _head: next(verification_results),
        )
        self.assertEqual(recovered["status"], "dispatched")
        self.assertEqual(len(launches), 1)

    def test_dispatch_not_due_does_not_rewrite_unchanged_state(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        state_path = rd.default_state_path(self.local)
        rd.record_dispatch_state(state_path, key, {
            "pr": 560, "head": entry["head"], "ci": "passed", "reason": "new",
            "repo": "owner/repo", "pr_url": "https://github.com/owner/repo/pull/560",
            "status": "dispatched", "transport": "cli", "worker_state": "running",
            "review_outcome": "pending", "stuck": False,
            "dispatched_at": "2999-01-01T00:00:00+00:00",
            "next_verification_at": "2999-01-01T00:00:00+00:00",
        })

        with unittest.mock.patch.object(rd, "record_dispatch_state") as save:
            result = rd.dispatch_review_round(
                entry, repo="owner/repo", local_root=self.local, registry=self.registry,
                launchers=self.launchers, live_probe=False,
                review_verifier=lambda _number, _head: self.fail("verification is not due"),
            )

        self.assertEqual(result["status"], "dispatched")
        save.assert_not_called()

    def test_default_cli_timeout_terminates_the_process_group(self) -> None:
        class Process:
            pid = 1234
            returncode = -15

            def __init__(self) -> None:
                self.calls = 0

            def communicate(self, timeout: int):
                self.calls += 1
                if self.calls == 1:
                    raise subprocess.TimeoutExpired("review-agent", timeout)
                return "", "terminated"

        process = Process()
        signals: list[int] = []

        def kill_group(_pid: int, sig: int) -> None:
            if sig == 0:
                raise ProcessLookupError
            signals.append(sig)

        with unittest.mock.patch.object(rd.subprocess, "Popen", return_value=process), \
                unittest.mock.patch.object(rd.os, "killpg", side_effect=kill_group):
            with self.assertRaises(rd.ReviewerProcessTimeout) as raised:
                rd._default_spawner(["review-agent"], "review")

        self.assertEqual(signals, [rd.signal.SIGTERM])
        self.assertEqual(raised.exception.worker_state, "exited")
        self.assertEqual(raised.exception.worker_pgid, process.pid)

    def test_unconfirmed_cli_timeout_keeps_worker_unknown_and_blocks_redispatch(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        launches = 0

        def spawner(_argv, _prompt):
            nonlocal launches
            launches += 1
            raise subprocess.TimeoutExpired("review-agent", 600)

        first = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=spawner,
            review_verifier=lambda _number, _head: None,
        )
        self.assertEqual(first["status"], "verification_pending")
        self.assertEqual(rd.load_dispatch_state(rd.default_state_path(self.local))[key]["worker_state"], "unknown")

        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[key]
        stored["next_verification_at"] = "2026-01-01T00:00:00+00:00"
        rd.record_dispatch_state(rd.default_state_path(self.local), key, stored)
        held = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=spawner,
            review_verifier=lambda _number, _head: None,
        )
        self.assertEqual(held["status"], "verification_pending")
        self.assertEqual(launches, 1)

    def test_unknown_timeout_worker_is_promoted_only_after_group_exit(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        state_path = rd.default_state_path(self.local)
        rd.record_dispatch_state(state_path, key, {
            "pr": 560, "head": entry["head"], "ci": "passed", "reason": "new",
            "repo": "owner/repo", "pr_url": "https://github.com/owner/repo/pull/560",
            "status": "verification_pending", "transport": "cli",
            "worker_state": "unknown", "worker_pgid": 1234,
            "review_outcome": "unknown", "stuck": False,
            "dispatched_at": "2999-01-01T00:00:00+00:00",
            "next_verification_at": "2999-01-01T00:00:00+00:00",
        })

        with unittest.mock.patch.object(rd.os, "killpg") as kill_group, \
                unittest.mock.patch.object(rd, "record_dispatch_state") as save:
            held = rd.dispatch_review_round(
                entry, repo="owner/repo", local_root=self.local, registry=self.registry,
                launchers=self.launchers, live_probe=False,
            )

        self.assertEqual(held["worker_state"], "unknown")
        kill_group.assert_called_once_with(1234, 0)
        save.assert_not_called()

        with unittest.mock.patch.object(rd.os, "killpg", side_effect=ProcessLookupError):
            recovered = rd.dispatch_review_round(
                entry, repo="owner/repo", local_root=self.local, registry=self.registry,
                launchers=self.launchers, live_probe=False,
            )

        self.assertEqual(recovered["worker_state"], "exited")
        stored = rd.load_dispatch_state(state_path)[key]
        self.assertEqual(stored["worker_state"], "exited")
        self.assertIsNone(stored["worker_pgid"])

    def test_timed_out_cli_worker_is_reverified_and_retried(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        launches = 0

        def spawner(_argv, _prompt):
            nonlocal launches
            launches += 1
            if launches == 1:
                raise rd.ReviewerProcessTimeout(
                    "review-agent", 600, output=None, stderr=None, worker_state="exited",
                )
            return 0, "Review posted", ""

        timed_out = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=spawner,
            review_verifier=lambda _number, _head: None,
        )
        self.assertEqual(timed_out["status"], "verification_pending")
        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[key]
        self.assertEqual(stored["worker_state"], "exited")
        self.assertTrue(stored["next_verification_at"])

        stored["next_verification_at"] = "2026-01-01T00:00:00+00:00"
        rd.record_dispatch_state(rd.default_state_path(self.local), key, stored)
        verification_results = iter([None, {"state": "COMMENTED"}])
        retried = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=spawner,
            review_verifier=lambda _number, _head: next(verification_results),
        )
        self.assertEqual(retried["status"], "dispatched")
        self.assertEqual(launches, 2)

    def test_cli_verification_api_error_still_records_exited_worker_for_watchdog_retry(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        launches = 0

        def spawner(_argv, _prompt):
            nonlocal launches
            launches += 1
            return 0, "Review task complete", ""

        def unavailable(_number, _head):
            raise OSError("GitHub API unavailable")

        pending = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=spawner,
            review_verifier=unavailable,
        )
        self.assertEqual(pending["status"], "verification_pending")
        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[key]
        self.assertEqual(stored["worker_state"], "exited")

        stored["next_verification_at"] = "2026-01-01T00:00:00+00:00"
        rd.record_dispatch_state(rd.default_state_path(self.local), key, stored)
        verification_results = iter([None, {"state": "COMMENTED"}])
        recovered = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=spawner,
            review_verifier=lambda _number, _head: next(verification_results),
        )
        self.assertEqual(recovered["status"], "dispatched")
        self.assertEqual(launches, 2)

    def test_successful_retry_clears_stale_parked_round_fields(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        rd.record_dispatch_state(rd.default_state_path(self.local), key, {
            "pr": 560, "head": entry["head"], "ci": "passed", "status": "parked_awaiting_quota",
            "failure_stage": "provider_capacity", "resume_after": "2026-12-01T00:00:00+00:00",
            "exhausted_providers": ["claude"],
        })

        result = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, spawner=lambda _argv, _prompt: (0, "Review posted", ""),
            review_verifier=lambda _number, _head: True,
        )

        self.assertEqual(result["status"], "dispatched")
        self.assertEqual(result["review_outcome"], "posted")
        for stale_field in ("failure_stage", "resume_after", "exhausted_providers", "reconciliation"):
            self.assertNotIn(stale_field, result)
        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[key]
        self.assertEqual(stored["review_outcome"], "posted")
        self.assertNotIn("failure_stage", stored)
        self.assertNotIn("resume_after", stored)

    def test_rechecking_accepted_t3_payload_stays_blocked_while_worker_is_unknown(self) -> None:
        entry = {"number": 560, "head": "630ddac753b3", "ci": "passed", "reason": "new"}
        key = rd.round_key(entry)
        rd.record_dispatch_state(rd.default_state_path(self.local), key, {
            "pr": 560, "head": entry["head"], "ci": "passed", "status": "dispatched",
            "dispatch_state": "accepted", "worker_state": "unknown", "review_outcome": "pending",
            "transport": "t3_payload", "provider": "codex", "model": "gpt-6.3-astra",
            "payload_path": "/tmp/review-payload.json", "dispatched_at": "2026-11-30T12:00:00+00:00",
        })

        result = rd.dispatch_review_round(
            entry, repo="owner/repo", local_root=self.local, registry=self.registry,
            launchers=self.launchers, live_probe=False, review_verifier=lambda _number, _head: False,
        )

        self.assertEqual(result["status"], "dispatched")
        self.assertIn("worker may still be running", result["detail"])
        stored = rd.load_dispatch_state(rd.default_state_path(self.local))[key]
        self.assertEqual(stored["status"], "dispatched")
        self.assertEqual(stored["transport"], "t3_payload")
        self.assertEqual(stored["payload_path"], "/tmp/review-payload.json")
        with self.assertRaises(ValueError):
            rd.reconcile_review_round(self.local, key, pr_number=560)

    def test_reconcile_review_round_handles_failed_limit_status(self) -> None:
        key = "560@630ddac753b3:passed:new:"
        state_path = rd.default_state_path(self.local)
        rd.record_dispatch_state(state_path, key, {
            "pr": 560, "head": "630ddac753b3", "ci": "passed",
            "status": "failed", "failure_stage": "review_redispatch_limit",
            "stuck": True, "needs_attention": True, "redispatch_count": 1,
        })
        reconciled = rd.reconcile_review_round(self.local, key, pr_number=560)
        self.assertEqual(reconciled["status"], "reconciled_no_review")
        self.assertFalse(reconciled["stuck"])
        self.assertEqual(reconciled["redispatch_count"], 0)
        stored = rd.load_dispatch_state(state_path)[key]
        self.assertEqual(stored["status"], "reconciled_no_review")
        self.assertIsNone(stored["failure_stage"])

    def test_draft_and_pending_ci_rechecks_are_blocked_before_provider_selection(self) -> None:
        for is_draft, ci_status, expected in (
            (True, "COMPLETED", "ineligible"),
            (False, "IN_PROGRESS", "waiting_ci"),
        ):
            pr = {"number": 560, "title": "Example", "isDraft": is_draft,
                  "headRefOid": "630ddac753b30eec35c5d36f23d615e76e1bac88",
                  "updatedAt": "2026-11-29T00:00:00Z", "author": {"login": "author"},
                  "statusCheckRollup": [{"__typename": "CheckRun", "status": ci_status,
                                          "conclusion": "SUCCESS" if ci_status == "COMPLETED" else None}]}

            def gh(args):
                return json.dumps([pr]) if args[:2] == ["pr", "list"] else ""

            with self.subTest(expected=expected):
                res = rd.process_review_events(
                    repo="owner/repo", local_root=self.local, gh=gh, registry=self.registry,
                    launchers=self.launchers, live_probe=False, pr_number=560,
                )
                self.assertEqual(res["dispatched"][0]["status"], expected)
                self.assertEqual(res["dispatched"][0]["failure_stage"], "eligibility")

    def test_targeted_local_recheck_does_not_dispatch_other_ready_prs(self) -> None:
        prs = [
            {"number": number, "title": f"PR {number}", "isDraft": False,
             "headRefOid": f"{number:040d}", "updatedAt": "2026-11-30T00:00:00Z",
             "author": {"login": "author"},
             "statusCheckRollup": [{"__typename": "CheckRun", "status": "COMPLETED", "conclusion": "SUCCESS"}]}
            for number in (560, 561)
        ]

        def gh(args):
            if args[:2] == ["pr", "list"]:
                return json.dumps(prs)
            return ""

        rd.emit_local_review_event(rd.default_events_dir(self.local), pr=560, reason="cockpit_recheck")
        launched: list[int] = []
        result = rd.process_review_events(
            repo="owner/repo", local_root=self.local, gh=gh, registry=self.registry,
            launchers=self.launchers, live_probe=False,
            spawner=lambda _argv, prompt: (launched.append(560 if "#560" in prompt else 561) or 0, "Review posted", ""),
            review_verifier=lambda _number, _head: True,
        )
        self.assertEqual(result["ready_count"], 1)
        self.assertEqual(launched, [560])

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

    def test_review_serve_defaults_to_webhooks_with_short_safety_recheck(self) -> None:
        args = hc.build_parser().parse_args(["review-serve"])
        self.assertEqual(args.source, "webhook")
        self.assertEqual(args.recheck, 60.0)

    def test_review_serve_rejects_directory_as_repo(self) -> None:
        args = hc.build_parser().parse_args(["review-serve", "--repo", str(self.local), "--once"])
        with self.assertRaisesRegex(hc.coordinator.CoordinatorError, "OWNER/REPO"):
            hc.cmd_review_serve(args)

    def test_persistent_review_pass_dispatches_after_probe_idle_expiry(self) -> None:
        from scripts.token_tracker.probe import deactivate_probe

        activity_path = rd.default_activity_path(self.local)
        deactivate_probe(activity_path, reason="inactive_timeout")
        result = rd.process_review_events(
            repo="owner/repo", local_root=self.local, gh=_gh_ready(),
            registry=self.registry, launchers=self.launchers,
            base_health={"status": "HEALTHY", "providers": {}},
            idle_timeout_seconds=0, live_probe=False,
            spawner=lambda _argv, _prompt: (0, "review posted", ""),
            review_verifier=lambda _number, _head: True,
        )
        self.assertEqual(result["dispatched"][0]["status"], "dispatched")

    def test_persistent_activity_refresh_reports_rearmed_window(self) -> None:
        from scripts.token_tracker.probe import detection_window_state, touch_probe_activity

        activity_path = rd.default_activity_path(self.local)
        touch_probe_activity(activity_path, active=False, reason="inactive_timeout")
        window = detection_window_state(activity_path, idle_timeout_seconds=0)
        self.assertTrue(rd._refresh_persistent_review_activity(
            activity_path, window, idle_timeout_seconds=0
        ))
        self.assertFalse(detection_window_state(activity_path, idle_timeout_seconds=0)["dormant"])

    def test_managed_review_listener_ignores_token_probe_idle_expiry(self) -> None:
        self.assertFalse(rd.review_service_should_stop(
            {"dormant": True, "reason": "inactive_timeout"}, idle_timeout_seconds=0
        ))
        self.assertTrue(rd.review_service_should_stop(
            {"dormant": True, "reason": "cockpit_stop"}, idle_timeout_seconds=0
        ))
        self.assertTrue(rd.review_service_should_stop(
            {"dormant": True, "reason": "inactive_timeout"}, idle_timeout_seconds=60
        ))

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
            review_verifier=lambda _number, _head: True,
            emit=emitted.append,
        )
        self.assertEqual(rc2, 0)
        self.assertEqual(emitted[0]["ready_count"], 1)

    def _dispatch_after_slow_review(self, deactivate_reason: str | None) -> dict:
        from datetime import datetime, timedelta, timezone
        from scripts.token_tracker.probe import deactivate_probe, read_probe_activity, touch_probe_activity

        activity_path = rd.default_activity_path(self.local)
        touch_probe_activity(activity_path, active=True, reason="old",
                             now=datetime.now(timezone.utc) - timedelta(seconds=50))

        def spawner(_argv, _prompt):
            if deactivate_reason:
                deactivate_probe(activity_path, reason=deactivate_reason)
            return 0, "ok", ""

        rd.process_review_events(
            repo="owner/repo", local_root=self.local, gh=_gh_ready(), registry=self.registry,
            launchers=self.launchers, idle_timeout_seconds=60, live_probe=False,
            spawner=spawner, review_verifier=lambda _number, _head: True,
        )
        return read_probe_activity(activity_path)

    def test_new_review_dispatch_resets_idle_window(self) -> None:
        activity = self._dispatch_after_slow_review(None)
        self.assertEqual(activity["reason"], "review_dispatched")
        self.assertTrue(activity["active"])

    def test_dispatch_does_not_undo_manual_deactivation(self) -> None:
        activity = self._dispatch_after_slow_review("manual_deactivate")
        self.assertFalse(activity["active"])
        self.assertEqual(activity["reason"], "manual_deactivate")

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
            review_verifier=lambda _number, _head: True,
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
            review_verifier=lambda _number, _head: True,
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
            review_verifier=lambda _number, _head: True,
        )
        self.assertEqual(r2_dup["dispatched"][0]["status"], "dispatched")
        self.assertEqual(len(dispatched), 2)


class ReviewLauncherTests(unittest.TestCase):
    def setUp(self):
        self.launchers = json.loads(rd.DEFAULT_LAUNCHERS_PATH.read_text(encoding="utf-8"))

    def argv(self, provider):
        return rd._build_cli_argv(self.launchers, provider, "m", "do the review")

    def test_claude_reviewer_gets_scoped_tools_without_bypass(self):
        argv = self.argv("claude")
        allowed = next(tok for tok in argv if tok.startswith("--allowedTools="))
        self.assertIn("Bash(python3 scripts/review_bot.py:*)", allowed)
        self.assertIn("Bash(gh pr view:*)", allowed)
        self.assertNotIn("Bash(gh:*)", allowed)
        self.assertNotIn("--dangerously-skip-permissions", argv)
        self.assertEqual(argv[argv.index("--permission-mode") + 1], "dontAsk")
        self.assertEqual(argv[-1], "do the review")

    def test_codex_reviewer_is_sandboxed_with_network(self):
        argv = self.argv("codex")
        self.assertEqual(argv[argv.index("--sandbox") + 1], "workspace-write")
        self.assertIn("sandbox_workspace_write.network_access=true", argv)
        self.assertNotIn("--dangerously-bypass-approvals-and-sandbox", argv)

    def test_review_permissions_stay_out_of_shared_argv(self):
        for provider in ("claude", "codex"):
            shared = " ".join(self.launchers["launchers"][provider]["argv"])
            self.assertNotIn("--allowedTools", shared)
            self.assertNotIn("network_access", shared)

    def test_provider_without_review_argv_uses_argv(self):
        self.assertEqual(self.argv("opencode"), ["opencode", "run", "--model", "m", "do the review"])


if __name__ == "__main__":
    unittest.main()
