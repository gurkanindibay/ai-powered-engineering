"""Lease and handover rules that the mutation catalogue showed were undefended.

See config/engineering-harness/mutation-scenarios.toml.
"""
from pathlib import Path
import tempfile
import unittest
from unittest import mock

from scripts.engineering_harness import coordinator, leases
from tests.harness_coordinator.test_coordinator import health, moment, signal


class LeaseSafetyTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.worktree = Path(temp.name).resolve()
        self.store = leases.LeaseStore(self.worktree / "sessions", now=moment)

    def lease(self, **overrides):
        data = {"harness": "codex", "session": "ses", "transport": "cli", "issue": 549,
                "worktree": str(self.worktree), "pid": 4242, "pid_start_ticks": 100,
                "ttl_seconds": 60, "updated_at": leases.isoformat(moment(-300))}
        data.update(overrides)
        return leases.Lease(**data).validate()

    def test_a_fenced_session_is_not_reported_expired_again(self):
        lease = self.lease()
        self.store.write(lease)
        self.assertEqual(len(self.store.expired()), 1)
        self.store.mark_handed_over(lease, "ho-549-001")
        self.assertEqual(self.store.expired(), [])

    def terminate(self, *, ticks, cwd):
        """Run termination with every process probe and signal faked."""
        with mock.patch.object(leases, "process_start_ticks", return_value=ticks), \
                mock.patch.object(leases, "process_cwd", return_value=cwd), \
                mock.patch.object(leases.os, "getpgid", return_value=1), \
                mock.patch.object(leases.os, "killpg") as killpg, \
                mock.patch.object(leases.os, "kill") as kill:
            stopped = self.store.terminate_verified_cli_worker(self.lease())
        return stopped, kill.call_count + killpg.call_count

    def test_a_verified_worker_is_terminated(self):
        self.assertEqual(self.terminate(ticks=100, cwd=self.worktree), (True, 1))

    def test_a_reused_process_id_is_never_signalled(self):
        self.assertEqual(self.terminate(ticks=101, cwd=self.worktree), (False, 0))

    def test_a_process_outside_the_leased_worktree_is_never_signalled(self):
        self.assertEqual(self.terminate(ticks=100, cwd=self.worktree.parent), (False, 0))


class ParkedResumeTests(unittest.TestCase):
    def test_a_parked_handover_resumes_at_the_earliest_quota_reset(self):
        targets = coordinator.targets_from_registry(coordinator.load_registry())
        # One provider per transport, so the two resets reach the cross-transport choice.
        chosen = []
        for transport, provider in (("t3", "codex"), ("cli", "gemini")):
            target = next((t for t in targets if t.get("transport") == transport
                           and coordinator.canonical_provider(t) == provider
                           and "developer" in t["roles"] and "medium" in t["tiers"]), None)
            self.assertIsNotNone(target, f"registry has no {provider}/{transport} developer/medium target")
            chosen.append(target)
        exhausted = health(
            codex={"status": "EXHAUSTED", "reset_at": "2026-12-03T00:00:00Z"},
            gemini={"status": "EXHAUSTED", "reset_at": "2026-12-02T00:00:00Z"})
        decision = coordinator.decide(signal(), targets=chosen, health=exhausted)
        self.assertEqual((decision.action, decision.resume_after),
                         ("park", "2026-12-02T00:00:00Z"))
