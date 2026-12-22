import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import pr_review_queue as q  # noqa: E402

DONE = [{"status": "COMPLETED", "conclusion": "SUCCESS"}]
RUNNING = [{"status": "IN_PROGRESS", "conclusion": ""}]
RED = [{"status": "COMPLETED", "conclusion": "FAILURE"}]


def pr(number, head="aaa", draft=False, rollup=DONE, author="dev"):
    return {"number": number, "title": f"PR {number}", "isDraft": draft, "headRefOid": head,
            "author": {"login": author}, "statusCheckRollup": rollup}


def review(state, commit, at="2026-01-01T00:00:00Z"):
    return {"state": state, "commit_id": commit, "submitted_at": at}


class FakeGh:
    def __init__(self, prs, reviews):
        self.prs, self.reviews, self.calls = prs, reviews, []
        self.submissions = {}

    def __call__(self, args):
        self.calls.append(args)
        if args[0] == "api" and args[1].endswith("/timeline"):
            return self.submissions.get(int(args[1].split("/issues/")[1].split("/")[0]), "")
        if args[0] == "pr":
            return json.dumps(self.prs)
        number = int(args[1].split("/pulls/")[1].split("/")[0])
        return "\n".join(json.dumps({"login": q.BOT_LOGIN, **r})
                           for r in self.reviews.get(number, []))


class CiState(unittest.TestCase):
    def test_states(self):
        self.assertEqual(q.ci_state(None), "none")
        self.assertEqual(q.ci_state(DONE), "passed")
        self.assertEqual(q.ci_state(RUNNING), "pending")
        self.assertEqual(q.ci_state(RED), "failed")
        self.assertEqual(q.ci_state(DONE + RUNNING), "pending")
        self.assertEqual(q.ci_state([{"state": "PENDING"}]), "pending")
        self.assertEqual(q.ci_state([{"state": "SUCCESS"}]), "passed")


class Rounds(unittest.TestCase):
    AT = "2026-01-01T00:00:00Z"
    LATER = "2026-01-02T00:00:00Z"

    def outcome(self, last, head="aaa", submitted=None, any_change=False):
        e = q.classify(pr(1, head=head), last, set(), submitted, any_change)
        return e["bucket"], e["reason"]

    def test_every_review_event_ends_the_round(self):
        for state in ("APPROVED", "CHANGES_REQUESTED", "COMMENTED"):
            last = review(state, "aaa", self.AT)
            reason = "approved" if state == "APPROVED" else "already_reviewed"
            self.assertEqual(self.outcome(last), ("skipped", reason), state)
            head_reason = "approved" if state == "APPROVED" else "not_submitted"
            self.assertEqual(self.outcome(last, head="bbb"), ("skipped", head_reason), state)

    def test_submission_after_the_review_opens_a_round(self):
        last = review("CHANGES_REQUESTED", "aaa", self.AT)
        self.assertEqual(self.outcome(last, submitted=self.LATER), ("ready", "requested"))
        self.assertEqual(self.outcome(last, head="bbb", submitted=self.LATER), ("ready", "new_head"))

    def test_submission_before_the_review_is_already_answered(self):
        last = review("APPROVED", "aaa", self.LATER)
        self.assertEqual(self.outcome(last, submitted=self.AT), ("skipped", "approved"))

    def test_dismissed_review_still_owes_a_verdict(self):
        self.assertEqual(self.outcome(review("DISMISSED", "aaa", self.AT)), ("ready", "unfinished"))

    def test_any_change_reviews_every_new_head(self):
        last = review("CHANGES_REQUESTED", "aaa", self.AT)
        self.assertEqual(self.outcome(last, head="bbb", any_change=True), ("ready", "new_head"))


class LastSubmission(unittest.TestCase):
    def test_cache_rereads_only_when_the_pr_or_review_changes(self):
        calls, cache = [], {}

        def gh(args):
            calls.append(args)
            return "2026-01-02T00:00:00Z\n"

        def read(updated, reviewed):
            return q.cached_submission(gh, {"number": 5, "updatedAt": updated},
                                       {"submitted_at": reviewed}, "bot", cache)

        for updated, reviewed in [("a", "r1"), ("a", "r1"), ("b", "r1"), ("b", "r2")]:
            self.assertEqual(read(updated, reviewed), "2026-01-02T00:00:00Z")
        self.assertEqual(len(calls), 3)

    def test_newest_matching_timeline_event(self):
        calls = []

        def gh(args):
            calls.append(args)
            return "2026-01-02T00:00:00Z\n2026-01-01T00:00:00Z\n"

        self.assertEqual(q.last_submission(gh, 5, "bot"), "2026-01-02T00:00:00Z")
        self.assertIn("issues/5/timeline", calls[0][1])
        self.assertIn('requested_reviewer.login=="bot"', calls[0][-1])
        self.assertIsNone(q.last_submission(lambda _: "", 5, "bot"))


class Classify(unittest.TestCase):
    def bucket(self, p, last=None, skip=()):
        e = q.classify(p, last, set(skip), any_change=True)
        return e["bucket"], e["reason"]

    def test_new_pr_is_ready(self):
        self.assertEqual(self.bucket(pr(1)), ("ready", "new"))

    def test_new_commit_after_review_is_ready(self):
        self.assertEqual(self.bucket(pr(1, "bbb"), review("CHANGES_REQUESTED", "aaa")), ("ready", "new_head"))

    def test_final_verdict_on_head_is_skipped(self):
        self.assertEqual(self.bucket(pr(1), review("APPROVED", "aaa")), ("skipped", "approved"))
        self.assertEqual(self.bucket(pr(1), review("CHANGES_REQUESTED", "aaa")),
                         ("skipped", "already_reviewed"))

    def test_approval_is_terminal_even_after_a_new_submission_or_head(self):
        approved_pr = {**pr(1, "bbb"), "reviewDecision": "APPROVED"}
        last = {**review("CHANGES_REQUESTED", "aaa"), "approval_at": "2026-01-02T00:00:00Z"}
        entry = q.classify(approved_pr, last, set(),
                           submitted_at="2026-01-01T12:00:00Z")
        self.assertEqual((entry["bucket"], entry["reason"]), ("skipped", "approved"))
        entry = q.classify(approved_pr, last, set(),
                           submitted_at="2026-01-03T00:00:00Z")
        self.assertEqual((entry["bucket"], entry["reason"]), ("ready", "new_head"))
        approved_review = {**review("APPROVED", "aaa"), "approval_at": "2026-01-01T00:00:00Z"}
        entry = q.classify(pr(1, "bbb"), approved_review, set(),
                           submitted_at="2026-01-03T00:00:00Z")
        self.assertEqual((entry["bucket"], entry["reason"]), ("ready", "new_head"))
        entry = q.classify(pr(1), approved_review, set(),
                           submitted_at="2026-01-03T00:00:00Z")
        self.assertEqual((entry["bucket"], entry["reason"]), ("ready", "requested"))

    def test_comment_on_head_is_unfinished(self):
        self.assertEqual(self.bucket(pr(1), review("COMMENT", "aaa")), ("ready", "unfinished"))
        self.assertEqual(self.bucket(pr(1), review("DISMISSED", "aaa")), ("ready", "unfinished"))

    def test_pending_ci_waits(self):
        self.assertEqual(self.bucket(pr(1, rollup=RUNNING)), ("waiting_ci", "new"))

    def test_failed_ci_is_still_ready(self):
        self.assertEqual(self.bucket(pr(1, rollup=RED)), ("ready", "new"))

    def test_draft_and_own_pr_skipped(self):
        self.assertEqual(self.bucket(pr(1, draft=True)), ("skipped", "draft"))
        self.assertEqual(self.bucket(pr(1, author="me"), skip=["me"]), ("skipped", "own_pr"))

    def test_dependabot_pr_skipped(self):
        for author in ("app/dependabot", "dependabot[bot]", "dependabot", "App/Dependabot"):
            self.assertEqual(self.bucket(pr(1, author=author)), ("skipped", "dependabot"), author)

    def test_review_skip_label_skips_pr(self):
        item = {**pr(1), "labels": [{"name": q.SKIP_REVIEW_LABEL}]}
        self.assertEqual(self.bucket(item), ("skipped", "review_skipped_by_label"))


class BuildQueue(unittest.TestCase):
    def test_uses_latest_bot_review_and_skips_draft_lookup(self):
        reviews = {
            2: [review("CHANGES_REQUESTED", "old", "2026-01-01T00:00:00Z"),
                review("APPROVED", "bbb", "2026-01-02T00:00:00Z")],
            3: [review("COMMENT", "ccc")],
        }
        gh = FakeGh([pr(1), pr(2, "bbb"), pr(3, "ccc"), pr(4, draft=True), pr(5, rollup=RUNNING),
                     pr(6, author="app/dependabot")], reviews)
        queue = q.build_queue(gh, any_change=True)
        self.assertEqual([e["number"] for e in queue["ready"]], [1, 3])
        self.assertEqual([e["number"] for e in queue["waiting_ci"]], [5])
        self.assertEqual({e["number"]: e["reason"] for e in queue["skipped"]},
                         {2: "approved", 4: "draft", 6: "dependabot"})
        looked_up = [c[1] for c in gh.calls if c[0] == "api"]
        self.assertFalse(any("/pulls/4/" in c for c in looked_up))
        self.assertFalse(any("/pulls/6/" in c for c in looked_up))
        list_call = next(c for c in gh.calls if c[:2] == ["pr", "list"])
        self.assertIn("labels", list_call[list_call.index("--json") + 1].split(","))

    def test_rounds_read_the_timeline_only_after_an_earlier_review(self):
        gh = FakeGh([pr(1), pr(2, "bbb"), pr(3, "ccc")],
                    {2: [review("CHANGES_REQUESTED", "old")], 3: [review("CHANGES_REQUESTED", "old")]})
        gh.submissions = {2: "2026-01-03T00:00:00Z\n"}
        queue = q.build_queue(gh)
        self.assertEqual([(e["number"], e["reason"]) for e in queue["ready"]], [(1, "new"), (2, "new_head")])
        self.assertEqual([(e["number"], e["reason"]) for e in queue["skipped"]], [(3, "not_submitted")])
        self.assertFalse(any("/issues/1/" in c[1] for c in gh.calls if c[0] == "api"))

    def test_explicit_submission_after_approval_reopens_even_in_any_change_mode(self):
        approved = {**review("APPROVED", "aaa"), "submitted_at": "2026-01-01T00:00:00Z"}
        gh = FakeGh([pr(1, "bbb")], {1: [approved]})
        gh.submissions = {1: "2026-01-02T00:00:00Z\n"}
        queue = q.build_queue(gh, any_change=True)
        self.assertEqual([(item["number"], item["reason"]) for item in queue["ready"]],
                         [(1, "new_head")])

    def test_explicit_same_head_submission_after_approval_reopens_in_any_change_mode(self):
        approved = {**review("APPROVED", "aaa"), "submitted_at": "2026-01-01T00:00:00Z"}
        gh = FakeGh([pr(1, "aaa")], {1: [approved]})
        gh.submissions = {1: "2026-01-02T00:00:00Z\n"}
        queue = q.build_queue(gh, any_change=True)
        self.assertEqual([(item["number"], item["reason"]) for item in queue["ready"]],
                         [(1, "requested")])

    def test_incidental_push_after_approval_stays_skipped(self):
        approved = {**review("APPROVED", "aaa"), "submitted_at": "2026-01-01T00:00:00Z"}
        gh = FakeGh([pr(1, "bbb")], {1: [approved]})
        queue = q.build_queue(gh, any_change=True)
        self.assertEqual([(item["number"], item["reason"]) for item in queue["skipped"]],
                         [(1, "approved")])

    def test_main_ok_and_error(self):
        self.assertEqual(q.main(["--json"], gh=FakeGh([pr(1)], {})), 0)

        def broken(args):
            raise q.GhError("boom")
        self.assertEqual(q.main([], gh=broken), 2)

    def test_empty_text_output(self):
        queue = q.build_queue(FakeGh([], {}))
        self.assertEqual(q.format_text(queue, False), "nothing to review")


if __name__ == "__main__":
    unittest.main()
