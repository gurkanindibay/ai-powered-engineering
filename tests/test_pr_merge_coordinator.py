import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import pr_merge_coordinator as coordinator  # noqa: E402


class MergeEligibilityTests(unittest.TestCase):
    def setUp(self):
        self.pr = {
            "state": "OPEN", "isDraft": False, "headRefOid": "abc123",
            "labels": [{"name": "claim:codex/session"}], "mergeable": "MERGEABLE",
            "reviewDecision": "APPROVED",
            "statusCheckRollup": [{"status": "COMPLETED", "conclusion": "SUCCESS"}],
        }
        self.reviews = [{"user": {"login": "reviewer"}, "state": "APPROVED",
                         "commit_id": "abc123", "submitted_at": "2026-01-01T00:00:00Z"}]

    def test_eligible_pr_requires_claim_current_head_approval_and_green_checks(self):
        self.assertEqual(coordinator.eligible(self.pr, self.reviews), (True, "ready"))

    def test_stale_approval_is_not_enough(self):
        self.reviews[0]["commit_id"] = "old-head"
        self.assertEqual(coordinator.eligible(self.pr, self.reviews), (False, "no approval for current head"))

    def test_unclaimed_pr_is_never_merged(self):
        self.pr["labels"] = []
        self.assertEqual(coordinator.eligible(self.pr, self.reviews), (False, "unclaimed"))

    def test_missing_or_failed_checks_block_merge(self):
        self.assertTrue(coordinator.ci_passed([{"state": "SUCCESS"}]))
        self.pr["statusCheckRollup"] = []
        self.assertEqual(coordinator.eligible(self.pr, self.reviews), (False, "checks are not all green"))
        self.pr["statusCheckRollup"] = [{"status": "COMPLETED", "conclusion": "FAILURE"}]
        self.assertEqual(coordinator.eligible(self.pr, self.reviews), (False, "checks are not all green"))

    def test_later_request_changes_supersedes_approval_by_same_reviewer(self):
        self.reviews.append({"user": {"login": "reviewer"}, "state": "CHANGES_REQUESTED",
                             "commit_id": "abc123", "submitted_at": "2026-01-02T00:00:00Z"})
        self.assertEqual(coordinator.eligible(self.pr, self.reviews), (False, "no approval for current head"))


if __name__ == "__main__":
    unittest.main()
