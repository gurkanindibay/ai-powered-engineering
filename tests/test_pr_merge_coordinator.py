import io
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import pr_merge_coordinator as coordinator  # noqa: E402


class MergeEligibilityTests(unittest.TestCase):
    def setUp(self):
        approver_env = patch.dict("os.environ", {"PR_MERGE_COORDINATOR_APPROVER_LOGINS": "local-reviewer-agent[bot]"})
        approver_env.start()
        self.addCleanup(approver_env.stop)
        self.pr = {
            "state": "OPEN", "isDraft": False, "headRefOid": "abc123",
            "author": {"login": "author"},
            "labels": [{"name": "claim:codex/session"}], "mergeable": "MERGEABLE",
            "reviewDecision": "APPROVED",
            "statusCheckRollup": [{"status": "COMPLETED", "conclusion": "SUCCESS"}],
        }
        self.reviews = [{"user": {"login": "local-reviewer-agent[bot]"}, "state": "APPROVED",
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
        self.reviews.append({"user": {"login": "local-reviewer-agent[bot]"}, "state": "CHANGES_REQUESTED",
                             "commit_id": "abc123", "submitted_at": "2026-01-02T00:00:00Z"})
        self.assertEqual(coordinator.eligible(self.pr, self.reviews), (False, "no approval for current head"))

    def test_only_configured_reviewer_approvals_qualify(self):
        self.reviews[0]["user"]["login"] = "untrusted-collaborator"
        self.assertEqual(coordinator.eligible(self.pr, self.reviews), (False, "no approval for current head"))
        with patch.dict("os.environ", {"PR_MERGE_COORDINATOR_APPROVER_LOGINS": "untrusted-collaborator"}):
            self.assertEqual(coordinator.eligible(self.pr, self.reviews), (True, "ready"))

    def test_minor_notes_none_is_not_actionable(self):
        review = {**self.reviews[0], "body": "Minor notes:\n- None"}
        self.assertFalse(coordinator.has_actionable_minor_notes([review], "abc123"))

    def test_minor_notes_section_stops_before_following_checklist(self):
        review = {
            **self.reviews[0],
            "body": "Minor notes:\n- None\n\nVerified:\n- tests pass",
        }
        self.assertFalse(coordinator.has_actionable_minor_notes([review], "abc123"))

    def test_minor_notes_bullet_is_actionable(self):
        review = {**self.reviews[0], "body": "Minor notes:\n- Rename this helper"}
        self.assertTrue(coordinator.has_actionable_minor_notes([review], "abc123"))

    def test_minor_notes_heading_variants_and_numbered_items_are_actionable(self):
        review = {
            **self.reviews[0],
            "body": "### **Minor notes (non-blocking):**\n1. Rename this helper",
        }
        self.assertTrue(coordinator.has_actionable_minor_notes([review], "abc123"))

    def test_minor_notes_on_older_head_do_not_gate_current_head(self):
        review = {
            **self.reviews[0], "commit_id": "old-head",
            "body": "Minor notes:\n- Rename this helper",
        }
        self.assertFalse(coordinator.has_actionable_minor_notes([review], "abc123"))

    def test_newer_non_approval_supersedes_minor_note_approval(self):
        approval = {
            **self.reviews[0], "body": "Minor notes:\n- Rename this helper",
        }
        later = {
            **self.reviews[0], "state": "CHANGES_REQUESTED",
            "submitted_at": "2026-01-02T00:00:00Z", "body": "Blocking issue",
        }
        self.assertFalse(coordinator.has_actionable_minor_notes([approval, later], "abc123"))

    def test_minor_notes_follow_up_requires_author_and_review_skip_label(self):
        comments = [
            {"user": {"login": "reviewer"}, "body": "Minor notes follow-up: #10"},
            {"user": {"login": "author"}, "body": "Minor notes follow-up: #10"},
        ]
        labels = {10: set()}
        self.assertFalse(coordinator.minor_notes_followed_up(comments[:1], "author", lambda n: labels[n]))
        self.assertFalse(coordinator.minor_notes_followed_up(comments, "author", lambda n: labels[n]))
        labels[10] = {"review:skip"}
        self.assertTrue(coordinator.minor_notes_followed_up(comments, "author", lambda n: labels[n]))

    def test_process_pr_skips_actionable_notes_without_follow_up(self):
        import json

        review = {**self.reviews[0], "body": "Minor notes:\n- Rename this helper"}

        def runner(args):
            if args[:2] == ["pr", "view"]:
                return json.dumps(self.pr)
            if args[0] == "api" and "/pulls/" in args[2]:
                return json.dumps(review)
            if args[0] == "api":
                return ""
            return ""

        result = coordinator.process_pr(7, runner, apply=False)
        self.assertEqual(result["status"], "skipped")
        self.assertIn("follow-up issue", result["reason"])

    def test_process_pr_merges_when_actionable_notes_have_labeled_follow_up(self):
        import json

        review = {**self.reviews[0], "body": "Minor notes:\n- Rename this helper"}
        comments = [{"user": {"login": "author"}, "body": "Minor notes follow-up: #42"}]
        calls = []

        def runner(args):
            calls.append(args)
            if args[:2] == ["pr", "view"]:
                return json.dumps(self.pr)
            if args[0] == "api" and "/pulls/" in args[2]:
                return json.dumps(review)
            if args[0] == "api":
                return json.dumps(comments[0])
            if args[:2] == ["issue", "view"]:
                return json.dumps({"labels": [{"name": "review:skip"}]})
            return ""

        with patch.dict("os.environ", {
            "PR_MERGE_COORDINATOR_CONFIRM": "I_UNDERSTAND_MERGE",
            "PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS": "7",
        }):
            result = coordinator.process_pr(7, runner, apply=True)
        self.assertEqual(result["status"], "merge_requested")
        self.assertTrue(any(call[:2] == ["pr", "merge"] for call in calls))

    def test_process_pr_reports_unverifiable_follow_up_issue_as_skipped(self):
        import json

        review = {**self.reviews[0], "body": "Minor notes:\n- Rename this helper"}
        comments = [{"user": {"login": "author"}, "body": "Minor notes follow-up: #42"}]

        def runner(args):
            if args[:2] == ["pr", "view"]:
                return json.dumps(self.pr)
            if args[0] == "api" and "/pulls/" in args[2]:
                return json.dumps(review)
            if args[0] == "api":
                return json.dumps(comments[0])
            if args[:2] == ["issue", "view"]:
                raise coordinator.MergeCoordinatorError("issue not found")
            return ""

        result = coordinator.process_pr(7, runner, apply=False)
        self.assertEqual(result["status"], "skipped")
        self.assertIn("follow-up issue #42 could not be verified", result["reason"])

    def test_apply_requires_runtime_confirmation_and_per_pr_allowlist(self):
        import json

        calls = []

        def runner(args):
            calls.append(args)
            if args[0] == "pr" and args[1] == "view":
                return json.dumps(self.pr)
            if args[0] == "api":
                return "\n".join(json.dumps(review) for review in self.reviews)
            return ""

        with patch.dict("os.environ", {}, clear=False):
            import os
            os.environ.pop("PR_MERGE_COORDINATOR_CONFIRM", None)
            result = coordinator.process_pr(7, runner, apply=True)
        self.assertEqual(result["status"], "skipped")
        self.assertIn("confirmation", result["reason"])
        self.assertFalse(any(call[:2] == ["pr", "merge"] for call in calls))

        with patch.dict("os.environ", {
            "PR_MERGE_COORDINATOR_CONFIRM": "I_UNDERSTAND_MERGE",
            "PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS": "8, 7, 9",
        }):
            result = coordinator.process_pr(7, runner, apply=True)
        self.assertEqual(result["status"], "merge_requested")
        merge_call = next(call for call in calls if call[:2] == ["pr", "merge"])
        self.assertIn("--match-head-commit", merge_call)
        self.assertEqual(merge_call[merge_call.index("--match-head-commit") + 1], self.pr["headRefOid"])

        calls.clear()
        with patch.dict("os.environ", {
            "PR_MERGE_COORDINATOR_CONFIRM": "I_UNDERSTAND_MERGE",
            "PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS": "8,9",
        }):
            result = coordinator.process_pr(7, runner, apply=True)
        self.assertEqual(result["status"], "skipped")
        self.assertIn("allowlist", result["reason"])
        self.assertFalse(any(call[:2] == ["pr", "merge"] for call in calls))

        calls.clear()
        with patch.dict("os.environ", {"PR_MERGE_COORDINATOR_CONFIRM": "I_UNDERSTAND_MERGE"}):
            result = coordinator.process_pr(7, runner, apply=True)
        self.assertEqual(result["status"], "skipped")
        self.assertIn("allowlist", result["reason"])
        self.assertFalse(any(call[:2] == ["pr", "merge"] for call in calls))

    def test_failure_for_one_pr_does_not_stop_other_prs(self):
        import json

        viewed = []

        def runner(args):
            if args[:2] == ["pr", "list"]:
                return '[{"number": 7}, {"number": 8}]'
            if args[:2] == ["pr", "view"]:
                number = int(args[2])
                viewed.append(number)
                if number == 7:
                    raise coordinator.MergeCoordinatorError("transient query failure")
                return json.dumps(self.pr)
            if args[0] == "api":
                return "\n".join(json.dumps(review) for review in self.reviews)
            return ""

        results = coordinator.run_once(runner)
        self.assertEqual([item["status"] for item in results], ["error", "would_merge"])
        self.assertEqual(viewed, [7, 8])

    def test_pr_list_failure_is_reported_without_raising(self):
        def runner(_args):
            raise coordinator.MergeCoordinatorError("GitHub API unavailable")

        result = coordinator.run_once(runner)
        self.assertEqual(result, [{
            "number": None,
            "status": "error",
            "reason": "failed to list open PRs: GitHub API unavailable",
        }])

    def test_once_returns_nonzero_when_pr_listing_fails(self):
        def runner(_args):
            raise coordinator.MergeCoordinatorError("GitHub API unavailable")

        with redirect_stdout(io.StringIO()):
            code = coordinator.main(["once", "--json"], run=runner)
        self.assertEqual(code, 1)


if __name__ == "__main__":
    unittest.main()
