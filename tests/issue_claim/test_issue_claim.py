import io
import itertools
import json
import re
import subprocess
import sys
import tempfile
import unittest
import urllib.parse
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import agent_names  # noqa: E402
import claim_guards  # noqa: E402
import issue_claim as ic  # noqa: E402

TITLE = "Show the held advance"


class RosterModelResolutionTests(unittest.TestCase):
    def test_gpt6_family_does_not_shadow_other_model_families(self):
        roster = agent_names.load_roster()
        for model, family in (("gpt-6", "GPT-6"), ("gpt-6-luna", "GPT-6 Luna"),
                              ("gpt-6.2-sol", "GPT-6.2 Sol")):
            with self.subTest(model=model):
                self.assertEqual(agent_names.require_family(roster, model)["model"], family)

    def test_gemini_helium_resolves_to_its_family(self):
        roster = agent_names.load_roster()
        self.assertEqual(agent_names.require_family(roster, "gemini-helium")["model"], "Gemini Helium")


class FakeGh:
    """In-memory GitHub for one issue: labels plus the server's labeled-event log."""

    def __init__(self, labels=()):
        self.labels = []
        self.events = []
        self.repo_labels_deleted = []
        self.event_reads = 0
        self.other_open = []  # label lists of other open in-progress issues
        self.lag = []  # per-read count of newest events hidden (API lag)
        self.add(list(labels))

    def add(self, names):
        for name in names:
            if name not in self.labels:
                self.labels.append(name)
                self.events.append((len(self.events) + 1, name))

    def __call__(self, args):
        joined = " ".join(args)
        assert args[0] == "api", f"only REST calls are allowed: {args}"
        page = int(match.group(1)) if (match := re.search(r"[?&]page=(\d+)", joined)) else 1
        if "/pulls?" in joined:
            return "[]"
        if "issues?state=open" in joined:
            items = [{"labels": [{"name": n} for n in labels]} for labels in self.other_open]
            return json.dumps(items[(page - 1) * 100:page * 100])
        if args[-1] == ".title":
            return TITLE + "\n"
        if "issues?state=all" in joined:
            return "0"
        if "/events" in joined:
            self.event_reads += 1
            visible = self.events[: max(0, len(self.events) - self.lag.pop(0))] if self.lag else self.events
            events = [{"id": i, "event": "labeled", "label": {"name": n}} for i, n in visible]
            return json.dumps(events[(page - 1) * 100:page * 100])
        if "--jq" in args and "/issues/" in joined:
            return json.dumps(self.labels)
        if "-X" in args and args[args.index("-X") + 1] == "DELETE":
            if "/issues/" not in args[-1]:
                self.repo_labels_deleted.append(args[-1])
                return ""
            raw = args[-1].rsplit("/labels/", 1)[1]
            if "/" in raw or ":" in raw or " " in raw:
                raise ic.ClaimError("404")  # GitHub reads an unencoded `/` as a path separator
            name = urllib.parse.unquote(raw)
            if name not in self.labels:
                raise ic.ClaimError("404")
            self.labels.remove(name)
            return ""
        added = [a.split("=", 1)[1] for a in args if a.startswith("labels[]=")]
        if added:
            self.add(added)
        return ""  # label creation


class FakeRepo:
    """Routes calls to one FakeGh per issue/PR number (PRs share the issues API)."""

    def __init__(self, **items):
        self.items = {int(k[1:]): v for k, v in items.items()}  # i10=..., p20=...

    def __call__(self, args):
        match = re.search(r"/issues/(\d+)", " ".join(args))
        target = self.items[int(match.group(1))] if match else next(iter(self.items.values()))
        return target(args)


STATE_DIR = tempfile.TemporaryDirectory()
STATE_NUMBERS = itertools.count()


def run_cli(fake, *argv, model="claude-sonnet-5-5", state=None):
    if state is None:  # one throwaway reservation file per fake GitHub
        if not hasattr(fake, "state_path"):  # not id(fake): ids are reused after GC
            fake.state_path = Path(STATE_DIR.name) / f"{next(STATE_NUMBERS)}.json"
        state = fake.state_path
    env = {
        "AGENT_NAMES_STATE": str(state),
        "GH_REPO": "o/r",
        claim_guards.SKIP_GIT_ENV: "1",
        **({"AGENT_MODEL": model} if model else {}),
    }
    out = io.StringIO()
    with redirect_stdout(out), redirect_stderr(io.StringIO()):
        code = ic.main([*argv, "--json"], run=fake, env=env)
    return code, json.loads(out.getvalue())


class IssueClaimTests(unittest.TestCase):
    def stale_first_read(self, first=()):
        """Make the next claim's first read see `first` (the issue looked free)."""
        real, calls = ic.read_labels, {"n": 0}

        def racing(run, repo, number):
            calls["n"] += 1
            return list(first) if calls["n"] == 1 else real(run, repo, number)

        ic.read_labels = racing
        self.addCleanup(setattr, ic, "read_labels", real)

    def test_claim_adds_in_progress_and_one_owner_label(self):
        fake = FakeGh()
        code, out = run_cli(fake, "claim", "7", "--harness", "Claude", "--session", "abc 123")
        self.assertEqual(code, 0)
        self.assertEqual(sorted(fake.labels), ["agent:Alparslan", "claim:claude/abc-123", "in progress"])
        self.assertEqual(out["session"], "abc-123")

    def test_other_session_is_refused(self):
        fake = FakeGh(["in progress", "claim:codex/s1"])
        code, out = run_cli(fake, "claim", "7", "--harness", "claude", "--session", "s2")
        self.assertEqual(code, 1)
        self.assertIn("codex/s1", out["message"])
        self.assertIn("claim:codex/s1", fake.labels)

    def test_bare_in_progress_is_refused(self):
        code, _ = run_cli(FakeGh(["in progress"]), "claim", "7", "--harness", "claude", "--session", "s2")
        self.assertEqual(code, 1)

    def test_same_session_reclaim_ok_and_force_takes_over(self):
        fake = FakeGh(["in progress", "claim:claude/s1"])
        self.assertEqual(run_cli(fake, "claim", "7", "--harness", "claude", "--session", "s1")[0], 0)
        code, _ = run_cli(fake, "claim", "7", "--harness", "codex", "--session", "s9", "--force")
        self.assertEqual(code, 0)
        self.assertEqual(sorted(fake.labels), ["agent:Alparslan", "claim:codex/s9", "in progress"])

    def test_same_harness_race_loser_leaves_winner_intact(self):
        fake = FakeGh(["in progress", "claim:claude/a"])
        self.stale_first_read()
        code, out = run_cli(fake, "claim", "1", "--harness", "claude", "--session", "b")
        self.assertEqual(code, 1)
        self.assertIn("claude/a", out["message"])
        self.assertEqual(ic.parse_owner(fake.labels), ic.Owner(True, "claude", "a"))
        self.assertEqual(run_cli(fake, "release", "1", "--harness", "claude", "--session", "a")[0], 0)

    def test_cross_harness_race_leaves_no_stray_label(self):
        fake = FakeGh(["in progress", "claim:codex/a"])
        self.stale_first_read()
        self.assertEqual(run_cli(fake, "claim", "1", "--harness", "claude", "--session", "b")[0], 1)
        self.assertEqual(sorted(fake.labels), ["claim:codex/a", "in progress"])
        self.assertEqual(ic.parse_owner(fake.labels), ic.Owner(True, "codex", "a"))
        self.assertEqual(run_cli(fake, "release", "1", "--harness", "codex", "--session", "a")[0], 0)
        self.assertEqual(fake.labels, [])

    def test_earlier_claim_wins_even_with_larger_session_id(self):
        # b claimed first (server order); a, with the smaller id but a stale
        # first read, must back off instead of creating two owners.
        fake = FakeGh(["in progress", "claim:claude/b"])
        self.stale_first_read()
        code, out = run_cli(fake, "claim", "1", "--harness", "claude", "--session", "a")
        self.assertEqual(code, 1)
        self.assertIn("claude/b", out["message"])
        self.assertEqual(ic.parse_owner(fake.labels).session, "b")

    def test_release_only_by_owner_and_drops_repo_label(self):
        fake = FakeGh(["in progress", "claim:claude/s1"])
        self.assertEqual(run_cli(fake, "release", "7", "--harness", "codex", "--session", "x")[0], 1)
        self.assertEqual(run_cli(fake, "release", "7", "--harness", "claude", "--session", "s1")[0], 0)
        self.assertEqual(fake.labels, [])
        self.assertTrue(any("claim%3Aclaude%2Fs1" in d for d in fake.repo_labels_deleted))

    def test_status_and_generated_session(self):
        code, out = run_cli(FakeGh(["in progress", "claim:antigravity/z"]), "status", "7")
        self.assertEqual((code, out["harness"], out["session"], out["owned"]), (0, "antigravity", "z", True))
        self.assertEqual(len(ic.resolve_session("codex", None, {})), 12)
        self.assertEqual(ic.resolve_session("codex", None, {"CODEX_SESSION_ID": "Q 1"}), "q-1")
        self.assertLessEqual(len(ic.claim_label("antigravity", ic.resolve_session("antigravity", "x" * 80, {}))), 50)

    def test_events_api_lag_is_retried_until_own_event_shows(self):
        ic.EVENT_RETRY_SECONDS = 0
        self.addCleanup(setattr, ic, "EVENT_RETRY_SECONDS", 1.0)
        fake = FakeGh()
        fake.lag = [2, 1]  # our two new events are hidden on the first reads
        code, _ = run_cli(fake, "claim", "1", "--harness", "claude", "--session", "a")
        self.assertEqual(code, 0)
        self.assertEqual(fake.event_reads, 3)

    def test_missing_own_event_backs_off_when_another_claim_exists(self):
        ic.EVENT_RETRY_SECONDS = 0
        self.addCleanup(setattr, ic, "EVENT_RETRY_SECONDS", 1.0)
        fake = FakeGh(["in progress", "claim:codex/z"])
        self.stale_first_read()
        fake.lag = [9] * ic.EVENT_RETRIES
        code, _ = run_cli(fake, "claim", "1", "--harness", "claude", "--session", "a")
        self.assertEqual(code, 1)
        self.assertEqual(sorted(fake.labels), ["claim:codex/z", "in progress"])

    def test_ensure_label_only_ignores_already_exists(self):
        def bad(args):
            raise ic.ClaimError("gh api failed: 422 Validation Failed invalid color")
        with self.assertRaises(ic.ClaimError):
            ic.ensure_label(bad, "o/r", "claim:x/y")

class PullRequestLabelTests(unittest.TestCase):
    def test_mark_review_skip_creates_and_applies_label_before_claim(self):
        repo = self.repo()
        code, out = run_cli(repo, "mark-review-skip", "10")
        self.assertEqual(code, 0, out)
        self.assertIn(ic.REVIEW_SKIP_LABEL, repo.items[10].labels)

    def test_mark_review_skip_applies_label_to_issue_and_pr(self):
        repo = self.repo()
        code, out = run_cli(repo, "mark-review-skip", "10", "--pr", "20")
        self.assertEqual(code, 0, out)
        self.assertIn(ic.REVIEW_SKIP_LABEL, repo.items[10].labels)
        self.assertIn(ic.REVIEW_SKIP_LABEL, repo.items[20].labels)

    def repo(self, issue=(), pr=()):
        return FakeRepo(i10=FakeGh(issue), p20=FakeGh(pr))

    def test_sync_copies_both_labels_to_the_pr(self):
        repo = self.repo(["in progress", "claim:claude/abc"])
        code, out = run_cli(repo, "sync", "10", "--pr", "20")
        self.assertEqual(code, 0, out)
        self.assertEqual(sorted(repo.items[20].labels), ["claim:claude/abc", "in progress"])

    def test_sync_copies_review_skip_label_to_the_pr(self):
        repo = self.repo(["in progress", "claim:claude/abc", ic.REVIEW_SKIP_LABEL])
        code, out = run_cli(repo, "sync", "10", "--pr", "20")
        self.assertEqual(code, 0, out)
        self.assertIn(ic.REVIEW_SKIP_LABEL, repo.items[20].labels)

    def test_sync_is_idempotent(self):
        repo = self.repo(["in progress", "claim:claude/abc"], ["in progress", "claim:claude/abc"])
        self.assertEqual(run_cli(repo, "sync", "10", "--pr", "20")[0], 0)
        self.assertEqual(len(repo.items[20].labels), 2)

    def test_sync_needs_a_claimed_issue(self):
        repo = self.repo(["in progress"])
        code, out = run_cli(repo, "sync", "10", "--pr", "20")
        self.assertEqual(code, 1, out)
        self.assertEqual(repo.items[20].labels, [])

    def test_sync_refuses_a_pr_owned_by_someone_else(self):
        repo = self.repo(["in progress", "claim:claude/abc"], ["in progress", "claim:codex/zzz"])
        code, _ = run_cli(repo, "sync", "10", "--pr", "20")
        self.assertEqual(code, 1)
        self.assertIn("claim:codex/zzz", repo.items[20].labels)
        self.assertNotIn("claim:claude/abc", repo.items[20].labels)

    def test_sync_requires_pr_argument(self):
        with redirect_stderr(io.StringIO()):
            code = ic.main(["sync", "10"], run=self.repo(["in progress", "claim:claude/abc"]), env={})
        self.assertEqual(code, 2)

    def test_claim_with_pr_labels_both(self):
        repo = self.repo()
        code, out = run_cli(repo, "claim", "10", "--harness", "claude", "--session", "abc", "--pr", "20")
        self.assertEqual(code, 0, out)
        for number in (10, 20):
            self.assertEqual(sorted(repo.items[number].labels), ["agent:Alparslan", "claim:claude/abc", "in progress"])

    def test_release_with_pr_clears_both(self):
        both = ["in progress", "claim:claude/abc"]
        repo = self.repo(both, both)
        code, out = run_cli(repo, "release", "10", "--harness", "claude", "--session", "abc", "--pr", "20")
        self.assertEqual(code, 0, out)
        self.assertEqual(repo.items[10].labels, [])
        self.assertEqual(repo.items[20].labels, [])

    def test_release_with_pr_by_non_owner_changes_nothing(self):
        both = ["in progress", "claim:codex/zzz"]
        repo = self.repo(both, both)
        code, _ = run_cli(repo, "release", "10", "--harness", "claude", "--session", "abc", "--pr", "20")
        self.assertEqual(code, 1)
        self.assertEqual(len(repo.items[20].labels), 2)


class AgentNameTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.state = Path(tmp.name) / "names.json"
        self.roster = agent_names.load_roster()

    def reserve(self, session, model="claude-sonnet-5-5", **kwargs):
        return agent_names.reserve(self.state, "claude", session, model, **kwargs)["name"]

    def first_name(self, model):
        return agent_names.family_of(self.roster, model)["names"][0]

    def test_each_model_has_its_bound_names(self):
        expected = {
            "claude-fable-5-2": "Fatih Sultan Mehmet", "claude-opus-5-5[1m]": "Yavuz Sultan Selim",
            "Sonnet 5.5": "Alparslan", "claude-haiku-5-5": "Ulubatlı Hasan",
            "gpt-6.2-astra": "Metehan", "gpt-6.1-terra": "Ali Kuşçu",
            "GPT-6.2 Sol": "Melikşah", "gpt-6.1-sol": "Tuğrul Bey",
            "gemini-ultra": "Gazneli Mahmud", "gemini-4-neon": "Çelebi Mehmet",
            "gemini-4-carbon": "Danişmend Gazi", "gemini-4-argon": "Cezzar Ahmed Paşa",
            "gemini-4-hydrogen": "Mihaloğlu Ali Bey", "gemini-nano": "Çete Emir Ayşe",
            "gemini-3.1-pro": "Baybars", "Gemini 3.8 Flash": "Kuşçubaşı Eşref",
            "deepseek/deepseek-chat": "Piri Reis",
        }
        self.assertEqual({m: self.first_name(m) for m in expected}, expected)

    def test_later_gpt_version_does_not_inherit_the_6_2_names(self):
        self.assertEqual(self.first_name("gpt-6.20-sol"), "Tuğrul Bey")

    def test_model_spellings_share_one_name(self):
        self.assertEqual([self.reserve("a", "sonnet"), self.reserve("a")], ["Alparslan", "Alparslan"])
        self.assertEqual([e["model"] for e in agent_names.read_state(self.state)], ["claude-sonnet-5-5"])

    def test_model_switch_moves_the_issue_to_the_new_name(self):
        self.reserve("a", issue=1)
        self.assertEqual(self.reserve("a", "opus", issue=1), "Yavuz Sultan Selim")
        self.assertEqual([(e["name"], e["issues"]) for e in agent_names.read_state(self.state)],
                         [("Yavuz Sultan Selim", [1])])

    def test_lock_excludes_a_second_holder(self):
        self.addCleanup(setattr, agent_names, "LOCK_TIMEOUT_SECONDS", agent_names.LOCK_TIMEOUT_SECONDS)
        agent_names.LOCK_TIMEOUT_SECONDS = 0.1
        with agent_names.locked(self.state):
            with self.assertRaises(agent_names.RosterError):
                self.reserve("a")
        self.assertEqual(self.reserve("a"), "Alparslan")

    def test_every_model_has_five_names_that_no_other_model_uses(self):
        self.assertNotIn("pool", self.roster)
        self.assertTrue(all(len(m["names"]) >= 5 for m in self.roster["models"]))
        names = [n for m in self.roster["models"] for n in m["names"]]
        self.assertEqual(len(names), len(set(names)))
        self.assertTrue(all(len(agent_names.label_for(f"{n} 99")) <= ic.MAX_LABEL for n in names))

    def test_concurrent_agents_use_all_family_names_before_numbering(self):
        got = [self.reserve(str(i)) for i in range(6)]
        self.assertEqual(got, [*agent_names.family_of(self.roster, "sonnet")["names"], "Alparslan 2"])
        self.assertEqual(self.reserve("0"), "Alparslan")

    def test_unlisted_model_is_refused_before_github_is_touched(self):
        fake = FakeGh()
        with redirect_stderr(io.StringIO()), redirect_stdout(io.StringIO()):
            code = ic.main(["claim", "7", "--harness", "claude", "--session", "a", "--model", "mystery-1"],
                           run=fake, env={"AGENT_NAMES_STATE": str(self.state)})
        self.assertEqual((code, fake.labels, agent_names.read_state(self.state)), (2, [], []))

    def test_name_used_elsewhere_is_skipped(self):
        self.assertEqual(self.reserve("b", taken_elsewhere={"Alparslan"}), "Kılıç Arslan")

    def test_release_frees_name_only_after_last_issue(self):
        self.reserve("a", issue=1)
        self.reserve("a", issue=2)
        self.assertEqual(agent_names.release(self.state, "claude", "a", issue=1), [])
        self.assertEqual(agent_names.release(self.state, "claude", "a", issue=2), ["Alparslan"])
        self.assertEqual(self.reserve("b"), "Alparslan")

    def test_idle_reservation_expires_but_issue_holder_stays(self):
        later = agent_names.now_utc() + agent_names.IDLE_TTL
        self.reserve("idle")
        self.reserve("busy", issue=1)
        self.assertEqual(self.reserve("new", now=later), "Alparslan")

    def test_corrupt_state_is_not_overwritten_and_github_is_untouched(self):
        self.state.write_text("{broken")
        fake = FakeGh()
        out = io.StringIO()
        with redirect_stderr(out), redirect_stdout(io.StringIO()):
            code = ic.main(["claim", "7", "--harness", "claude", "--session", "a", "--model", "opus"],
                           run=fake, env={"AGENT_NAMES_STATE": str(self.state)})
        self.assertEqual((code, fake.labels, self.state.read_text()), (2, [], "{broken"))

    def test_claim_requires_a_model(self):
        fake = FakeGh()
        with redirect_stderr(io.StringIO()):
            code = ic.main(["claim", "7", "--harness", "claude", "--session", "a"],
                           run=fake, env={"AGENT_NAMES_STATE": str(self.state)})
        self.assertEqual((code, fake.labels), (2, []))

    def test_claim_reports_title_and_avoids_names_on_other_open_issues(self):
        fake = FakeGh()
        fake.other_open = [["in progress", "claim:claude/other-machine", "agent:Alparslan"]]
        code, out = run_cli(fake, "claim", "7", "--harness", "claude", "--session", "a", state=self.state)
        self.assertEqual((code, out["agent"], out["session_title"]),
                         (0, "Kılıç Arslan", f"[Kılıç Arslan] #7 {TITLE}"))
        self.assertIn("agent:Kılıç Arslan", fake.labels)
        run_cli(fake, "release", "7", "--harness", "claude", "--session", "a", state=self.state)
        self.assertEqual((fake.labels, agent_names.read_state(self.state)), ([], []))

    def test_refused_claim_reserves_nothing(self):
        fake = FakeGh(["in progress", "claim:codex/x", "agent:Melikşah"])
        code, _ = run_cli(fake, "claim", "7", "--harness", "claude", "--session", "a", state=self.state)
        self.assertEqual((code, agent_names.read_state(self.state)), (1, []))

    def test_force_takeover_replaces_label_and_frees_previous_name(self):
        fake = FakeGh()
        run_cli(fake, "claim", "7", "--harness", "claude", "--session", "a", state=self.state)
        run_cli(fake, "claim", "7", "--harness", "codex", "--session", "b", "--force",
                model="gpt-6.2-sol", state=self.state)
        self.assertEqual(sorted(fake.labels), ["agent:Melikşah", "claim:codex/b", "in progress"])
        self.assertEqual([e["name"] for e in agent_names.read_state(self.state)], ["Melikşah"])

    def test_state_directory_ignores_itself(self):
        state = self.state.parent / agent_names.STATE_RELATIVE
        agent_names.reserve(state, "claude", "a", "opus")
        self.assertEqual((state.parent / ".gitignore").read_text(), "*\n")

    def test_long_session_title_is_truncated(self):
        title = agent_names.session_title("Alparslan", 1, "x" * 200)
        self.assertEqual(len(title), agent_names.TITLE_MAX)


class HandoverTransferTests(unittest.TestCase):
    def owned(self, *extra, session="s1", harness="claude"):
        return FakeGh(["in progress", f"claim:{harness}/{session}", "agent:Alparslan", *extra])

    def transfer(self, fake, *extra, model="gpt-6.2-sol", **kw):
        return run_cli(fake, "transfer", "7", "--harness", "claude", "--session", "s1",
                       "--to-harness", "codex", "--to-session", "c9", "--to-model", model, *extra, **kw)

    def test_transfer_swaps_claim_and_agent_and_records_count(self):
        fake = self.owned()
        code, out = self.transfer(fake)
        self.assertEqual(code, 0, out)
        self.assertIn("claim:codex/c9", fake.labels)
        self.assertNotIn("claim:claude/s1", fake.labels)
        self.assertNotIn("agent:Alparslan", fake.labels)
        self.assertTrue(any(l.startswith("agent:") for l in fake.labels))
        self.assertIn("in progress", fake.labels)
        self.assertIn("handover:count-1", fake.labels)
        self.assertIn("handover:pending", fake.labels)
        self.assertEqual(out["handover_count"], 1)

    def test_new_claim_lands_before_old_is_removed(self):
        fake = self.owned()
        order = []
        real_add, real_remove = ic.add_labels, ic.remove_label
        ic.add_labels = lambda run, repo, n, names: (order.append(("add", list(names))), real_add(run, repo, n, names))[1]
        ic.remove_label = lambda run, repo, n, name: (order.append(("remove", name)), real_remove(run, repo, n, name))[1]
        self.addCleanup(setattr, ic, "add_labels", real_add)
        self.addCleanup(setattr, ic, "remove_label", real_remove)
        self.assertEqual(self.transfer(fake)[0], 0)
        first_add = next(i for i, (k, v) in enumerate(order) if k == "add" and "claim:codex/c9" in v)
        old_removed = next(i for i, (k, v) in enumerate(order) if k == "remove" and v == "claim:claude/s1")
        self.assertLess(first_add, old_removed)

    def test_non_owner_cannot_transfer_without_force(self):
        fake = self.owned(session="other")
        code, out = self.transfer(fake)
        self.assertEqual(code, 1)
        self.assertIn("claim:claude/other", fake.labels)
        self.assertNotIn("claim:codex/c9", fake.labels)

    def test_forced_transfer_reports_the_displaced_owner(self):
        fake = self.owned(session="other")
        code, out = self.transfer(fake, "--force")
        self.assertEqual(code, 0, out)
        self.assertIn("transferred claude/other -> codex/c9", out["message"])
        self.assertIn("claim:codex/c9", fake.labels)
        self.assertNotIn("claim:claude/other", fake.labels)

    def test_unclaimed_issue_cannot_be_transferred(self):
        self.assertEqual(self.transfer(FakeGh())[0], 1)

    def test_max_handovers_is_enforced(self):
        fake = self.owned("handover:count-3")
        code, out = self.transfer(fake)
        self.assertEqual(code, 1)
        self.assertIn("MAX_HANDOVERS", out["message"])
        self.assertIn("claim:claude/s1", fake.labels)
        self.assertEqual(out["handover_count"], 3)

    def test_count_increments_and_old_count_label_is_replaced(self):
        fake = self.owned("handover:count-1")
        self.assertEqual(self.transfer(fake)[0], 0)
        self.assertIn("handover:count-2", fake.labels)
        self.assertNotIn("handover:count-1", fake.labels)

    def test_unlisted_model_fails_before_touching_github(self):
        fake = self.owned()
        err = io.StringIO()
        with redirect_stderr(err), redirect_stdout(io.StringIO()):
            code = ic.main(["transfer", "7", "--harness", "claude", "--session", "s1", "--to-harness", "codex",
                            "--to-session", "c9", "--to-model", "mystery-model", "--json"],
                           run=fake, env={"AGENT_NAMES_STATE": str(Path(STATE_DIR.name) / "unlisted.json")})
        self.assertEqual(code, 2)
        self.assertEqual(sorted(fake.labels), ["agent:Alparslan", "claim:claude/s1", "in progress"])

    def test_pr_is_transferred_too(self):
        issue = self.owned()
        pr = self.owned()
        fake = FakeRepo(i7=issue, p8=pr)
        fake.state_path = Path(STATE_DIR.name) / "transfer-pr.json"
        code, _ = run_cli(fake, "transfer", "7", "--harness", "claude", "--session", "s1", "--to-harness", "codex",
                          "--to-session", "c9", "--to-model", "gpt-6.2-sol", "--pr", "8", state=fake.state_path)
        self.assertEqual(code, 0)
        for target in (issue, pr):
            self.assertIn("claim:codex/c9", target.labels)
            self.assertNotIn("claim:claude/s1", target.labels)
            self.assertIn("handover:count-1", target.labels)

    def test_accept_clears_pending_for_new_owner_only(self):
        fake = FakeGh(["in progress", "claim:codex/c9", "handover:pending", "handover:count-1"])
        code, _ = run_cli(fake, "accept", "7", "--harness", "claude", "--session", "s1")
        self.assertEqual(code, 1)
        self.assertIn("handover:pending", fake.labels)
        code, _ = run_cli(fake, "accept", "7", "--harness", "codex", "--session", "c9")
        self.assertEqual(code, 0)
        self.assertNotIn("handover:pending", fake.labels)
        self.assertIn("handover:count-1", fake.labels)

    def test_release_clears_handover_labels(self):
        fake = FakeGh(["in progress", "claim:codex/c9", "agent:Melikşah", "handover:pending", "handover:count-2"])
        code, _ = run_cli(fake, "release", "7", "--harness", "codex", "--session", "c9")
        self.assertEqual(code, 0)
        self.assertEqual(fake.labels, [])


class ClaimWorktreeGuardsTests(unittest.TestCase):
    def setUp(self) -> None:
        import shutil
        import subprocess
        self.tmp = Path(tempfile.mkdtemp()).resolve()
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.origin = self.tmp / "origin.git"
        subprocess.run(["git", "init", "-q", "--bare", "-b", "master", str(self.origin)], check=True)
        self.repo = self.tmp / "repo"
        subprocess.run(["git", "clone", "-q", str(self.origin), str(self.repo)], check=True, capture_output=True)
        self._git(self.repo, "checkout", "-q", "-B", "master")
        self._git(self.repo, "commit", "-q", "--allow-empty", "-m", "base")
        self._git(self.repo, "push", "-q", "-u", "origin", "master")
        self.wt = self.tmp / "wt-101"
        self._git(self.repo, "worktree", "add", "-q", "-b", "feat/issue-101", str(self.wt), "origin/master")
        self.state = self.tmp / "local" / "agent-names.json"

    def _git(self, cwd: Path, *args: str) -> str:
        import subprocess
        return subprocess.run(
            ["git", "-C", str(cwd), "-c", "user.name=t", "-c", "user.email=t@example.test", *args],
            capture_output=True, text=True, check=True,
        ).stdout.strip()

    def _run_guarded(self, fake, *argv, worktree: Path | None = None):
        env = {"AGENT_NAMES_STATE": str(self.state), "AGENT_MODEL": "claude-sonnet-5-5", "GH_REPO": "o/r"}
        out = io.StringIO()
        with redirect_stdout(out), redirect_stderr(io.StringIO()):
            code = ic.main([*argv, "--json"], run=fake, env=env, cwd=worktree or self.wt)
        return code, json.loads(out.getvalue())

    def test_claim_records_worktree_binding_lease_and_blocks_multi_issue_session(self):
        fake = FakeGh()
        code, _ = self._run_guarded(fake, "claim", "101", "--harness", "claude", "--session", "s1")
        self.assertEqual(code, 0)
        meta = claim_guards.read_claim(self.state, 101)
        self.assertEqual(meta["worktree"], str(self.wt))
        self.assertEqual(meta["branch"], "feat/issue-101")
        self.assertTrue((self.state.parent / "sessions" / "claude-s1.json").is_file())

        wt2 = self.tmp / "wt-102"
        self._git(self.repo, "worktree", "add", "-q", "-b", "feat/issue-102", str(wt2), "origin/master")
        code2, out2 = self._run_guarded(FakeGh(), "claim", "102", "--harness", "claude", "--session", "s1", worktree=wt2)
        self.assertEqual(code2, 1)
        self.assertIn("one task per session", out2["message"].lower())

        code3, _ = self._run_guarded(
            FakeGh(), "claim", "102", "--harness", "claude", "--session", "s1", "--allow-multi", worktree=wt2
        )
        self.assertEqual(code3, 0)

    def test_allow_multi_binds_own_issues_to_one_worktree_and_releases_them_separately(self):
        fake = FakeRepo(i101=FakeGh(), i102=FakeGh())
        owner = ("--harness", "claude", "--session", "s1")
        self.assertEqual(self._run_guarded(fake, "claim", "101", *owner)[0], 0)
        self.assertEqual(self._run_guarded(fake, "claim", "102", *owner)[0], 1)
        self.assertEqual(self._run_guarded(fake, "claim", "102", *owner, "--allow-multi")[0], 0)
        for harness, session in (("claude", "s2"), ("codex", "s1")):
            code, out = self._run_guarded(
                FakeGh(), "claim", "103", "--harness", harness, "--session", session, "--allow-multi"
            )
            self.assertEqual(code, 1)
            self.assertIn("already bound", out["message"])
        self.assertTrue(self._run_guarded(fake, "doctor")[1]["ok"])

        self.assertEqual(self._run_guarded(fake, "release", "101", *owner)[0], 0)
        self.assertIsNone(claim_guards.read_claim(self.state, 101))
        self.assertEqual(claim_guards.read_claim(self.state, 102)["worktree"], str(self.wt))
        self.assertTrue((self.state.parent / "sessions" / "claude-s1.json").is_file())
        self.assertTrue(self._run_guarded(fake, "doctor")[1]["ok"])
        self.assertEqual(self._run_guarded(fake, "release", "102", *owner)[0], 0)
        self.assertFalse((self.state.parent / "sessions" / "claude-s1.json").exists())

    def test_claim_refuses_dirty_worktree_and_worktree_bound_to_other_issue(self):
        self._run_guarded(FakeGh(), "claim", "101", "--harness", "claude", "--session", "s1")
        code, out = self._run_guarded(FakeGh(), "claim", "105", "--harness", "codex", "--session", "c2")
        self.assertEqual(code, 1)
        self.assertIn("#101", out["message"])

        wt_dirty = self.tmp / "wt-dirty"
        self._git(self.repo, "worktree", "add", "-q", "-b", "feat/other", str(wt_dirty), "origin/master")
        (wt_dirty / "wip.txt").write_text("partial", encoding="utf-8")
        code2, out2 = self._run_guarded(FakeGh(), "claim", "106", "--harness", "codex", "--session", "c3", worktree=wt_dirty)
        self.assertEqual(code2, 1)
        self.assertIn("uncommitted", out2["message"])

    def test_claim_from_main_checkout_succeeds_even_when_dirty_and_allows_concurrent_claims(self):
        (self.repo / "local-scratch.txt").write_text("unrelated", encoding="utf-8")
        c1, _ = self._run_guarded(FakeGh(), "claim", "103", "--harness", "claude", "--session", "s-main-1", worktree=self.repo)
        c2, _ = self._run_guarded(FakeGh(), "claim", "104", "--harness", "codex", "--session", "s-main-2", worktree=self.repo)
        self.assertEqual((c1, c2), (0, 0))
        self.assertIsNone(claim_guards.read_claim(self.state, 103)["worktree"])
        self.assertIsNone(claim_guards.read_claim(self.state, 104)["worktree"])

        # Subsequent sync from main checkout never overwrites a linked worktree binding.
        wt_link = self.tmp / "wt-103"
        self._git(self.repo, "worktree", "add", "-q", "-b", "feat/issue-103", str(wt_link), "origin/master")
        fake_repo = FakeRepo(i103=FakeGh(["in progress", "claim:claude/s-main-1"]), p90=FakeGh())
        self.assertEqual(self._run_guarded(fake_repo, "claim", "103", "--harness", "claude", "--session", "s-main-1", worktree=wt_link)[0], 0)
        self.assertEqual(claim_guards.read_claim(self.state, 103)["worktree"], str(wt_link))
        self.assertEqual(self._run_guarded(fake_repo, "sync", "103", "--pr", "90", worktree=self.repo)[0], 0)
        self.assertEqual(claim_guards.read_claim(self.state, 103)["worktree"], str(wt_link))

    def test_release_after_squash_merge_with_pruned_upstream_succeeds(self):
        class MergedFake(FakeGh):
            def __call__(self, args):
                if "/pulls?" in args[-1]:
                    return json.dumps([{"number": 91, "state": "closed", "merged_at": "2026-01-01T00:00:00Z"}])
                return super().__call__(args)

        fake = MergedFake()
        self.assertEqual(self._run_guarded(fake, "claim", "101", "--harness", "claude", "--session", "s1")[0], 0)
        (self.wt / "feature.txt").write_text("done", encoding="utf-8")
        self._git(self.wt, "add", "feature.txt")
        self._git(self.wt, "commit", "-q", "-m", "feat 101")
        self._git(self.wt, "push", "-q", "-u", "origin", "feat/issue-101")

        # Simulate GitHub squash merge on origin/master + branch deletion + fetch --prune.
        self._git(self.repo, "checkout", "-q", "master")
        self._git(self.repo, "commit", "-q", "--allow-empty", "-m", "Squash merge (#91)")
        self._git(self.repo, "push", "-q", "origin", "master")
        self._git(self.repo, "push", "-q", "origin", "--delete", "feat/issue-101")
        self._git(self.repo, "fetch", "-q", "--prune", "origin")

        c_rel, out_rel = self._run_guarded(fake, "release", "101", "--harness", "claude", "--session", "s1")
        self.assertEqual(c_rel, 0, out_rel)
        self.assertIsNone(claim_guards.read_claim(self.state, 101))

    def test_branch_mentions_issue_ignores_unrelated_trailing_digits(self):
        cases = [
            ("task-751", 751, True),
            ("feat/task-751-x", 751, True),
            ("issue_751", 751, True),
            ("fix/751-slug", 751, True),
            ("task-7510", 751, False),
            ("issue-17510", 751, False),
            ("feat/7510-x", 751, False),
            ("task-08", 8, False),
            ("feat/task-08-followup", 8, False),
            ("feat/issue-7", 751, False),
            ("refactor/issue-7-data", 751, False),
            ("fix/7-slug", 751, False),
            ("feat/epic-08-step-7", 751, False),
        ]
        for branch, issue, expected in cases:
            with self.subTest(branch=branch, issue=issue):
                self.assertEqual(claim_guards._branch_mentions_issue(branch, issue), expected)

    def test_branch_mentions_other_issue_treats_leading_zero_as_distinct(self):
        self.assertTrue(claim_guards._branch_mentions_other_issue("task-08", 8))

    def test_release_candidate_falls_back_to_linked_task_cwd_without_other_issue_number(self):
        self.assertEqual(
            self._run_guarded(FakeGh(), "claim", "105", "--harness", "claude", "--session", "s105", worktree=self.repo)[0],
            0,
        )
        freeform = self.tmp / "wt-freeform"
        self._git(self.repo, "worktree", "add", "-q", "-b", "fix/claim-guard-cleanup", str(freeform), "origin/master")
        self.assertEqual(
            claim_guards.candidate_worktrees_for_release(self.state, 105, freeform, None),
            [(str(freeform), "fix/claim-guard-cleanup")],
        )

        other_issue = self.tmp / "wt-other-issue"
        self._git(self.repo, "worktree", "add", "-q", "-b", "feat/task-106-followup", str(other_issue), "origin/master")
        self.assertEqual(claim_guards.candidate_worktrees_for_release(self.state, 105, other_issue, None), [])

        issue_matched = self.tmp / "wt-issue-matched"
        self._git(self.repo, "worktree", "add", "-q", "-b", "feat/issue-105-followup", str(issue_matched), "origin/master")
        self.assertEqual(
            claim_guards.candidate_worktrees_for_release(self.state, 105, freeform, None),
            [(str(issue_matched), "feat/issue-105-followup")],
        )

    def test_release_blocks_dirty_unpushed_and_unprd_branches_and_allows_discard_or_pr(self):
        fake_gh_calls: list[list[str]] = []

        class PrAwareFake(FakeGh):
            def __init__(self, labels=(), has_pr=False):
                super().__init__(labels)
                self.has_pr = has_pr

            def __call__(self, args):
                fake_gh_calls.append(list(args))
                if "/pulls?" in args[-1]:
                    return json.dumps([{"number": 99, "state": "open"}] if self.has_pr else [])
                return super().__call__(args)

        fake = PrAwareFake(has_pr=False)
        self.assertEqual(self._run_guarded(fake, "claim", "101", "--harness", "claude", "--session", "s1")[0], 0)

        # 1) Dirty file blocks release
        (self.wt / "half.txt").write_text("wip", encoding="utf-8")
        c1, o1 = self._run_guarded(fake, "release", "101", "--harness", "claude", "--session", "s1")
        self.assertEqual(c1, 1)
        self.assertIn("uncommitted/untracked", o1["message"])
        self.assertIn("claim:claude/s1", fake.labels)

        # 2) Committed but unpushed blocks release
        self._git(self.wt, "add", "half.txt")
        self._git(self.wt, "commit", "-q", "-m", "wip commit")
        c2, o2 = self._run_guarded(fake, "release", "101", "--harness", "claude", "--session", "s1")
        self.assertEqual(c2, 1)
        self.assertIn("unpushed", o2["message"])

        # 3) Pushed with no PR blocks release
        self._git(self.wt, "push", "-q", "-u", "origin", "feat/issue-101")
        c3, o3 = self._run_guarded(fake, "release", "101", "--harness", "claude", "--session", "s1")
        self.assertEqual(c3, 1)
        self.assertIn("no GitHub PR", o3["message"])

        # 4) Doctor flags nothing orphaned while claimed, OR flags orphaned dirty worktree after discard
        wt_orphan = self.tmp / "wt-orphan"
        self._git(self.repo, "worktree", "add", "-q", "-b", "feat/orphan", str(wt_orphan), "origin/master")
        (wt_orphan / "stray.txt").write_text("orphan", encoding="utf-8")
        cdoc, doc = self._run_guarded(fake, "doctor")
        self.assertEqual(cdoc, 1)
        self.assertEqual(len(doc["orphaned_dirty_worktrees"]), 1)

        # 5) Once PR exists and branch is clean/pushed, release succeeds and clears local claim + lease
        fake.has_pr = True
        c4, _ = self._run_guarded(fake, "release", "101", "--harness", "claude", "--session", "s1")
        self.assertEqual(c4, 0)
        self.assertIsNone(claim_guards.read_claim(self.state, 101))
        self.assertFalse((self.state.parent / "sessions" / "claude-s1.json").exists())

        # 6) --discard-wip permits releasing an intentionally abandoned dirty worktree
        fake2 = PrAwareFake(has_pr=False)
        self.assertEqual(
            self._run_guarded(fake2, "claim", "202", "--harness", "claude", "--session", "s2", "--allow-dirty", worktree=wt_orphan)[0],
            0,
        )
        c5, _ = self._run_guarded(
            fake2, "release", "202", "--harness", "claude", "--session", "s2", "--discard-wip", worktree=wt_orphan
        )
        self.assertEqual(c5, 0)

    def test_release_from_unrelated_dirty_worktree_or_explicit_main_checkout_succeeds(self):
        fake = FakeGh(["in progress", "claim:claude/s1"])
        wt_other = self.tmp / "wt-760"
        self._git(self.repo, "worktree", "add", "-q", "-b", "fix/issue-760-other", str(wt_other), "origin/master")
        (wt_other / "dirty.txt").write_text("other work", encoding="utf-8")
        c1, out1 = self._run_guarded(fake, "release", "101", "--harness", "claude", "--session", "s1", worktree=wt_other)
        self.assertEqual(c1, 0, out1)

        fake2 = FakeGh(["in progress", "claim:claude/s2"])
        (self.repo / "main-dirty.txt").write_text("scratch", encoding="utf-8")
        c2, out2 = self._run_guarded(
            fake2, "release", "102", "--harness", "claude", "--session", "s2", "--worktree", str(self.repo), worktree=self.repo
        )
        self.assertEqual(c2, 0, out2)

    def test_release_pushed_without_upstream_uses_origin_ref_and_fails_safe_on_gh_error(self):
        class FlakyPrGh(FakeGh):
            def __init__(self, fail_pr_list=False):
                super().__init__()
                self.fail_pr_list = fail_pr_list

            def __call__(self, args):
                if "/pulls?" in args[-1]:
                    if self.fail_pr_list:
                        raise RuntimeError("gh unavailable")
                    return json.dumps([{"number": 92, "state": "open"}])
                return super().__call__(args)

        gh_ok = FlakyPrGh(fail_pr_list=False)
        self.assertEqual(self._run_guarded(gh_ok, "claim", "101", "--harness", "claude", "--session", "s1")[0], 0)
        (self.wt / "feature.txt").write_text("pushed without -u", encoding="utf-8")
        self._git(self.wt, "add", "feature.txt")
        self._git(self.wt, "commit", "-q", "-m", "feat 101")
        self._git(self.wt, "push", "-q", "origin", "feat/issue-101")  # no -u upstream tracking

        # When gh pr list fails, even with origin/feat/issue-101 present, fail safe instead of passing.
        gh_broken = FlakyPrGh(fail_pr_list=True)
        c_fail, out_fail = self._run_guarded(gh_broken, "release", "101", "--harness", "claude", "--session", "s1")
        self.assertEqual(c_fail, 1)
        self.assertIn("could not be verified", out_fail["message"])

        # When gh pr list confirms the OPEN PR, origin/feat/issue-101 avoids a false unpushed refusal.
        c_ok, out_ok = self._run_guarded(gh_ok, "release", "101", "--harness", "claude", "--session", "s1")
        self.assertEqual(c_ok, 0, out_ok)


class RestApiTests(unittest.TestCase):
    def test_repo_comes_from_gh_repo_or_the_last_two_remote_segments(self):
        for value in ("o/r", "github.com/o/r", "https://github.com/o/r.git", "git@github.com:o/r.git",
                      "http://local_proxy@127.0.0.1:1234/git/o/r/"):
            with self.subTest(value=value):
                self.assertEqual(claim_guards.repo_from_remote({"GH_REPO": value}), "o/r")
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIsNone(claim_guards.repo_from_remote({}, tmp))
            subprocess.run(["git", "init", "-q", tmp], check=True)
            subprocess.run(["git", "-C", tmp, "remote", "add", "origin", "http://proxy/git/a/b.git"], check=True)
            self.assertEqual(claim_guards.repo_from_remote({}, tmp), "a/b")

    def test_lists_are_paged_past_100_items(self):
        fake = FakeGh()
        fake.other_open = [["in progress"]] * 100 + [["in progress", "agent:Alparslan"]]
        self.assertEqual(ic.names_used_by_others(fake, "o/r", "claim:claude/me"), {"Alparslan"})

    def test_pr_states_use_owner_qualified_head_and_report_merged(self):
        calls = []

        def run(args):
            calls.append(args)
            return json.dumps([{"state": "closed", "merged_at": "x"}, {"state": "closed", "merged_at": None},
                               {"state": "open"}])

        self.assertEqual(claim_guards.pr_states_for_branch(run, "feat/a b", "o/r"), ["MERGED", "CLOSED", "OPEN"])
        self.assertEqual(calls, [["api", "repos/o/r/pulls?state=all&head=o%3Afeat%2Fa%20b&per_page=100&page=1"]])


if __name__ == "__main__":
    unittest.main()
