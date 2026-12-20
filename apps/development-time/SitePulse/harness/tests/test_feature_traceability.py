"""Self-tests for scripts/feature_traceability.py and the .specify/features catalogue."""
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().parents[2] / "scripts" / "feature_traceability.py"
spec = importlib.util.spec_from_file_location("feature_traceability", SCRIPT)
ft = importlib.util.module_from_spec(spec)
sys.modules["feature_traceability"] = ft
spec.loader.exec_module(ft)

EPIC = "# Epic: Demo\n\n### STORY-42-01: First story\n\n### STORY-42-02: Second story\n"
FEATURE = '''@EPIC-42 @STORY-42-01
Feature: First story

  @SC-42-01-01 @layer:gui @smoke
  Scenario: Works
    Given a thing
    When it is used:
      | a | b |
    Then it works

  # Pending: blocked on #7, still open.
  @SC-42-01-02 @pending
  Scenario: Later
    Given a thing
'''


IMPACT_MAP = '{"full_suite_patterns": ["^e2e/support/"], "smoke_only_patterns": ["^backend/tests/"], "epics": {"EPIC-42": {"keywords": ["widget"]}, "EPIC-43": {"keywords": ["gadget"]}}}'


def _workspace(tmp: str, feature: str = FEATURE, second_story: bool = True) -> Path:
    root = Path(tmp)
    (root / ".specify" / "requirements").mkdir(parents=True)
    (root / ".specify" / "requirements" / "EPIC-42-demo.md").write_text(EPIC, encoding="utf-8")
    features = root / ".specify" / "features" / "EPIC-42"
    features.mkdir(parents=True)
    (features / "STORY-42-01-first.feature").write_text(feature, encoding="utf-8")
    if second_story:
        (features / "STORY-42-02-second.feature").write_text(
            "@EPIC-42 @STORY-42-02\nFeature: Second\n\n  @SC-42-02-01 @layer:gui @linked\n"
            "  Scenario: Linked\n    Given a thing\n", encoding="utf-8")
    (root / "backend" / "tests").mkdir(parents=True)
    (root / "backend" / "tests" / "demo.rs").write_text(
        "#[test]\nfn unrelated_backend_test() {}\n", encoding="utf-8")
    (root / "e2e" / "tests").mkdir(parents=True)
    (root / "e2e" / "tests" / "test_demo.py").write_text(
        "# covers: SC-42-02-01\ndef test_when_linked_then_listed(page): assert 2 + 2 == 4\n", encoding="utf-8")
    return root


def _record(scenario: str, status: str, run: int, steps: list[dict] | None = None) -> dict:
    epic, story = ft.parents_of(scenario)
    return {"run_id": f"2026010{run}T000000Z-abc", "started_at": f"2026-01-0{run}T00:00:00Z", "commit": "abc1234",
            "branch": "master", "dirty": False, "epic": epic, "story": story, "scenario": scenario,
            "status": status, "duration_s": 1.5, "steps": steps or [], "test": "t", "error": ""}


class GuiBrowserRatchetTests(unittest.TestCase):
    """Issue #1368: @layer:gui scenarios need a browser-backed Playwright test or a shrink-only baseline entry."""

    def _problems(self, test_source: str, baseline: list[str] | None = None) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            root = _workspace(tmp)
            (root / "e2e" / "tests" / "test_demo.py").write_text(test_source, encoding="utf-8")
            if baseline is not None:
                (root / ".specify" / "features" / "gui-browser-baseline.json").write_text(
                    json.dumps({"scenarios": baseline}), encoding="utf-8")
            return [p for p in ft.check(ft.load_catalogue(root)) if "gui-browser-baseline" in p or "@layer:gui but" in p]

    def test_browser_backed_link_passes(self):
        self.assertEqual(self._problems("# covers: SC-42-02-01\ndef test_a(page): assert 1\n"), [])

    def test_transitive_browser_fixture_counts_as_browser_backed(self):
        source = ("import pytest\n@pytest.fixture\ndef ui(login_page):\n    return 1\n"
                  "# covers: SC-42-02-01\ndef test_a(ui): assert 1\n")
        self.assertEqual(self._problems(source), [])

    def test_new_gui_scenario_without_browser_test_fails(self):
        problems = self._problems("# covers: SC-42-02-01\ndef test_a(api): assert 1\n")
        self.assertEqual(len(problems), 1)
        self.assertIn("SC-42-02-01 is @layer:gui but no Playwright browser test", problems[0])

    def test_baseline_exempts_known_exception(self):
        self.assertEqual(self._problems("# covers: SC-42-02-01\ndef test_a(api): assert 1\n", ["SC-42-02-01"]), [])

    def test_baseline_entry_with_browser_evidence_must_be_removed(self):
        problems = self._problems("# covers: SC-42-02-01\ndef test_a(page): assert 1\n", ["SC-42-02-01"])
        self.assertEqual(len(problems), 1)
        self.assertIn("remove it from gui-browser-baseline.json", problems[0])

    def test_stale_baseline_entry_must_be_removed(self):
        problems = self._problems("# covers: SC-42-02-01\ndef test_a(page): assert 1\n", ["SC-99-01-01"])
        self.assertEqual(len(problems), 1)
        self.assertIn("SC-99-01-01 is no longer", problems[0])

    def test_pending_and_gherkin_gui_scenarios_are_not_flagged(self):
        # SC-42-01-01 is executed by pytest-bdd (gherkin), SC-42-01-02 is @pending.
        self.assertEqual(self._problems("# covers: SC-42-02-01\ndef test_a(page): assert 1\n"), [])

    def test_repository_baseline_is_empty_or_only_shrinks(self):
        self.assertEqual(ft.load_gui_baseline(), [], "the baseline may only shrink; it starts empty")
        catalogue = ft.load_catalogue()
        self.assertEqual([p for p in ft.check(catalogue) if "@layer:gui" in p or "baseline" in p], [])

    def test_declared_gui_layer_without_a_browser_fixture_is_not_browser_evidence(self):
        source = "import pytest\n# covers: SC-42-02-01\n@pytest.mark.layer('gui')\ndef test_a(api): assert 1\n"
        self.assertEqual(len(self._problems(source)), 1)


class CatalogueTests(unittest.TestCase):
    def test_repository_catalogue_is_consistent(self):
        catalogue = ft.load_catalogue()
        self.assertEqual(ft.check(catalogue), [])
        self.assertIn("EPIC-10", catalogue.migrated_epics)

    def test_duplicate_story_headings_report_both_file_lines(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = _workspace(tmp)
            requirements = root / ".specify" / "requirements" / "EPIC-42-demo.md"
            requirements.write_text(requirements.read_text(encoding="utf-8") +
                                    "\n### STORY-42-01: Duplicate\n", encoding="utf-8")
            problems = ft.check(ft.load_catalogue(root))
        duplicate = next(problem for problem in problems if "duplicate story headings" in problem)
        self.assertIn("EPIC-42-demo.md:3", duplicate)
        self.assertIn("EPIC-42-demo.md:7", duplicate)

    def test_epic_13_story_catalogue_separates_start_states_and_late_fees(self):
        catalogue = ft.load_catalogue()
        self.assertIn("STORY-13-01", catalogue.stories)
        self.assertIn("STORY-13-27", catalogue.stories)
        by_story = catalogue.by_story()
        self.assertTrue(any(s.id == "SC-13-01-01" for s in by_story["STORY-13-01"]))
        self.assertEqual([s.id for s in by_story["STORY-13-27"]], ["SC-13-27-01"])

    def test_parses_tags_steps_and_modes(self):
        _, scenarios, problems = ft.parse_feature(FEATURE, "f.feature")
        self.assertEqual(problems, [])
        self.assertEqual([s.id for s in scenarios], ["SC-42-01-01", "SC-42-01-02"])
        self.assertEqual(scenarios[0].steps, ["Given a thing", "When it is used:", "Then it works"])
        self.assertEqual((scenarios[0].mode, scenarios[0].layer), ("gherkin", "gui"))
        self.assertEqual(scenarios[1].mode, "pending")
        self.assertEqual(scenarios[1].pending_note, "blocked on #7, still open.")
        self.assertEqual(scenarios[0].pending_note, "")

    def test_pending_note_joins_continuation_lines_and_ignores_other_comments(self):
        text = FEATURE.replace("  # Pending: blocked on #7, still open.\n",
                               "  # Pending: needs the clock\n  # and the fixture (#8).\n")
        text = text.replace("  Scenario: Later\n", "  # Backend coverage: elsewhere.\n  Scenario: Later\n")
        _, scenarios, _ = ft.parse_feature(text, "f.feature")
        self.assertEqual(scenarios[1].pending_note, "needs the clock and the fixture (#8).")

    def test_pending_scenario_without_a_reason_is_reported(self):
        for text in (FEATURE.replace("  # Pending: blocked on #7, still open.\n", ""),
                     FEATURE.replace("# Pending:", "# Note:")):
            with tempfile.TemporaryDirectory() as tmp:
                problems = ft.check(ft.load_catalogue(_workspace(tmp, text)))
            self.assertTrue(any("SC-42-01-02 is @pending but has no `# Pending:" in p for p in problems), problems)

    def test_pending_note_citing_a_closed_issue_is_a_warning_not_a_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            catalogue = ft.load_catalogue(_workspace(tmp))
            self.assertEqual(ft.check(catalogue), [])
        self.assertEqual(ft.closed_issue_warnings(catalogue, {8, 9}), [])
        warnings = ft.closed_issue_warnings(catalogue, {7, 9})
        self.assertEqual(len(warnings), 1)
        self.assertIn("SC-42-01-02 is @pending on closed issue #7", warnings[0])

    def test_closed_issue_lookup_is_best_effort(self):
        with mock.patch.object(ft.subprocess, "run", side_effect=OSError("no gh")):
            self.assertIsNone(ft.fetch_closed_issues())
        done = subprocess.CompletedProcess([], 0, stdout='[{"number": 3}, {"number": 9}]', stderr="")
        with mock.patch.object(ft.subprocess, "run", return_value=done):
            self.assertEqual(ft.fetch_closed_issues(), {3, 9})

    def test_valid_workspace_has_no_problems(self):
        with tempfile.TemporaryDirectory() as tmp:
            catalogue = ft.load_catalogue(_workspace(tmp))
            self.assertEqual(ft.check(catalogue), [])
            self.assertEqual(catalogue.links["SC-42-02-01"][0]["test"], "test_when_linked_then_listed")

    def test_story_without_scenario_is_reported(self):
        with tempfile.TemporaryDirectory() as tmp:
            problems = ft.check(ft.load_catalogue(_workspace(tmp, second_story=False)))
            self.assertTrue(any(p.startswith("STORY-42-02: no scenario") for p in problems), problems)
            self.assertTrue(any("covers unknown scenario SC-42-02-01" in p for p in problems), problems)

    def test_duplicate_foreign_and_untagged_scenarios_are_reported(self):
        broken = (FEATURE.replace("@SC-42-01-02 @pending", "@SC-42-01-01 @layer:gui")
                  + "\n  @SC-42-09-01 @layer:gui\n  Scenario: Foreign\n    Given a thing\n"
                  + "\n  Scenario: No id\n    Given a thing\n"
                  + "\n  @SC-42-01-05\n  Scenario: No layer\n    Given a thing\n")
        with tempfile.TemporaryDirectory() as tmp:
            problems = "\n".join(ft.check(ft.load_catalogue(_workspace(tmp, broken))))
        self.assertIn("SC-42-01-01: used by 2 scenarios", problems)
        self.assertIn("SC-42-09-01 does not belong to STORY-42-01", problems)
        self.assertIn("needs exactly one @SC-xx-yy-nn tag", problems)
        self.assertIn("SC-42-01-05 needs a @layer:<name> tag", problems)

    def test_linked_scenario_without_a_covering_test_is_reported(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = _workspace(tmp)
            (root / "e2e" / "tests" / "test_demo.py").write_text("def test_nothing(): pass\n", encoding="utf-8")
            problems = ft.check(ft.load_catalogue(root))
        self.assertTrue(any("is @linked but no test declares" in p for p in problems), problems)


    def test_cover_declarations_resolve_to_enclosing_and_next_tests(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = _workspace(tmp)
            (root / "e2e" / "tests" / "test_demo.py").write_text(
                "def test_enclosing(page):\n"
                "    # covers: SC-42-02-01\n"
                "    assert 2 + 2 == 4\n"
                "\n"
                '@pytest.mark.covers(\n'
                '    "SC-42-02-01",\n'
                ')\n'
                "def test_decorated(page):\n"
                "    assert 2 + 2 == 4\n"
            )
            (root / "backend" / "tests" / "demo.rs").write_text(
                "// covers: SC-42-02-01\n"
                "#[test]\n"
                "fn next_test() { assert_eq!(2 + 2, 4); }\n"
            )
            catalogue = ft.load_catalogue(root)
            evidence = ft.scenario_evidence(catalogue)
            self.assertEqual(ft.check(catalogue, evidence), [])
            self.assertEqual({link["test"]["name"] for link in evidence[0]["SC-42-02-01"]},
                             {"next_test", "test_enclosing", "test_decorated"})

    def test_report_links_carry_the_name_the_evidence_resolver_finds(self):
        """The HTML report must not show a link as unnamed when the gate resolver names it."""
        with tempfile.TemporaryDirectory() as tmp:
            root = _workspace(tmp)
            (root / "e2e" / "tests" / "test_demo.py").write_text(
                '@pytest.mark.covers("SC-42-02-01")\n'
                "@pytest.mark.parametrize(\n"
                '    ("a", "b"),\n'
                "    [(1, 2)],\n"
                ")\n"
                "def test_parametrised(a, b):\n"
                "    assert a != b\n"
                "\n"
                "def helper():\n"
                "    # covers: SC-42-02-01\n"
                "    pass\n"
                "\n"
                "def test_unrelated():\n"
                "    assert 2 + 2 == 4\n",
                encoding="utf-8")
            (root / "flutter" / "test").mkdir(parents=True)
            (root / "flutter" / "test" / "demo_test.dart").write_text(
                "// covers: SC-42-02-01\n"
                "testWidgets(\n"
                "  'when the page advances then it shows the next range',\n"
                "  (tester) async {\n"
                "    expect(1, 1);\n"
                "  },\n"
                ");\n",
                encoding="utf-8")
            catalogue = ft.load_catalogue(root)
            names = {link["test"] for link in catalogue.resolved_links()["SC-42-02-01"]}
        self.assertEqual(len(catalogue.links["SC-42-02-01"]), 3)
        self.assertIn("test_parametrised", names, "a stacked decorator block names its test")
        self.assertIn("when the page advances then it shows the next range", names,
                      "a Dart testWidgets name is on the line after the marker")
        self.assertIn("", names, "a declaration with no test attached stays unnamed")

    def test_bad_declarations_fail_even_with_other_valid_evidence(self):
        cases = {
            "backend/tests/ignored.rs": (
                '#[ignore = "requires a database"]\n#[test]\n// covers: SC-42-02-01\n'
                "fn ignored() { assert_eq!(1, 1); }\n", "rust-db-test --test list"),
            "backend/tests/feature.rs": (
                '#![cfg(feature = "experimental-api")]\n\n// covers: SC-42-02-01\n'
                "#[test]\nfn gated() { assert_eq!(1, 1); }\n", "no CI gate passes it"),
            "backend/tests/env.rs": (
                '// covers: SC-42-02-01\n#[test]\nfn opt_in() {\n'
                '    if std::env::var("SITEPULSE_TEST_OPT_IN").is_err() { return; }\n'
                "    assert_eq!(1, 1);\n}\n", "reports PASS without running"),
            "e2e/tests/test_env.py": (
                '@pytest.mark.covers("SC-42-02-01")\ndef test_opt_in():\n'
                '    if not os.getenv("TEST_OPT_IN"):\n        pytest.skip("opt in")\n'
                "    assert 2 + 2 == 4\n", "TEST_OPT_IN"),
            "e2e/tests/test_skipped.py": (
                '@pytest.mark.skip(reason="later")\n@pytest.mark.covers("SC-42-02-01")\n'
                "def test_skipped():\n    assert 2 + 2 == 4\n", "does not execute in CI"),
            "e2e/tests/test_linked_backend_suites.py": (
                '@pytest.mark.covers("SC-42-02-01")\ndef test_wrapper():\n    run_suite([])\n',
                "whole-suite wrapper"),
            "e2e/tests/test_file_level.py": (
                "# covers: SC-42-02-01\n\nimport sys\n\n"
                "def test_unrelated():\n    assert 2 + 2 == 4\n", "unattached declaration"),
            "e2e/tests/test_helper.py": (
                "def helper():\n    # covers: SC-42-02-01\n    pass\n\n"
                "def test_unrelated():\n    assert 2 + 2 == 4\n", "unattached declaration"),
            "scripts/demo.py": (
                "# covers: SC-42-02-01\ndef check():\n    return True\n", "not a registered CI test case"),
        }
        for filename, (source, diagnostic) in cases.items():
            with self.subTest(filename=filename), tempfile.TemporaryDirectory() as tmp:
                root = _workspace(tmp)
                path = root / filename
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(source)
                catalogue = ft.load_catalogue(root)
                problems = ft.check(catalogue)
                self.assertEqual(len(problems), 1, problems)
                self.assertIn(filename, problems[0])
                self.assertIn(diagnostic, problems[0])

    def test_ignored_test_in_postgres_gate_supplies_evidence(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = _workspace(tmp)
            (root / "e2e" / "tests" / "test_demo.py").unlink()
            (root / "backend" / "tests" / "demo.rs").write_text(
                '// covers: SC-42-02-01\n#[ignore]\n#[test]\nfn database() { assert_eq!(1, 1); }\n'
            )
            gates = root / "harness/loop/verification_gates.py"
            gates.parent.mkdir(parents=True)
            gates.write_text(
                '{"rust-db-test": [CommandSpec(["cargo", "test", "--test", "demo", "--", "--ignored"], "backend")]}'
            )
            catalogue = ft.load_catalogue(root)
            evidence = ft.scenario_evidence(catalogue)
            self.assertEqual(ft.check(catalogue, evidence, gui_baseline=["SC-42-02-01"]), [])
            self.assertEqual(evidence[0]["SC-42-02-01"][0]["test"]["run"], "ci-db-gate")

    def test_gate_and_scanner_agree_on_verified_count(self):
        from test_strategy_scan import scan, summarize

        catalogue = ft.load_catalogue()
        evidence = ft.scenario_evidence(catalogue)
        scanned = summarize(scan(ft.ROOT.parents[2]))
        self.assertEqual(scanned["verified_scenarios"], evidence[2])
        self.assertFalse(scanned["mis_covered"])


class ReportTests(unittest.TestCase):
    def test_run_inventory_deltas_and_dashboard_limit(self):
        catalogue = ft.Catalogue({}, {}, [], {}, [])
        history = []
        for run_number in range(1, 8):
            scenarios = ["SC-42-01-01", "SC-42-01-02"] if run_number < 7 else ["SC-42-01-01"]
            for scenario in scenarios:
                history.append({"run_id": f"run-{run_number}", "started_at": f"2026-01-{run_number:02}T00:00:00Z",
                                "commit": "abcdef123", "branch": "master", "dirty": False, "trigger": "ci",
                                "task": f"task {run_number}", "epic": "EPIC-42", "story": "STORY-42-01",
                                "scenario": scenario, "gui_ids": [], "status": "PASS", "name": scenario,
                                "duration_s": 1.0, "steps": [], "test": f"tests/test_{scenario}.py::test_case",
                                "error": ""})
        runs = ft.build_runs(history, catalogue, limit=20)
        self.assertEqual(runs[0]["inventory_changes"], {
            "scenarios_added": 0, "scenarios_removed": 1, "tests_added": 0, "tests_removed": 1})
        self.assertEqual(runs[-1]["inventory_changes"]["scenarios_added"], 2)
        page = ft.render_html({"epics": [], "story_status_counts": {}}, "now", "store", runs)
        self.assertIn("-1 scenarios", page)
        self.assertIn("-1 tests", page)
        self.assertEqual(page.count('<details class="run"'), 5)
        self.assertIn("Showing the latest five runs", page)

    def test_latest_linked_record_supersedes_unlinked_gui_failure(self):
        old = {"key": "tests/test_p2_edge.py::test_residents", "scenario": "", "gui_ids": ["GUI-08-07"],
               "status": "FAIL", "id": "GUI-08-07"}
        new = {"key": "SC-12-02-07", "scenario": "SC-12-02-07", "gui_ids": ["GUI-08-07"],
               "status": "PASS", "id": "SC-12-02-07"}
        latest = ft.latest_execution_rows([{"scenarios": [new]}, {"scenarios": [old]}])
        self.assertEqual(latest["gui:GUI-08-07"]["status"], "PASS")
        self.assertEqual(latest["SC-12-02-07"]["status"], "PASS")
        self.assertFalse(any(row["status"] == "FAIL" for row in latest.values()))

    def test_latest_run_wins_and_story_takes_the_worst_status(self):
        failed_steps = [{"keyword": "Given", "text": "a thing", "status": "PASS", "duration_s": 0.1},
                        {"keyword": "Then", "text": "it works", "status": "FAIL", "duration_s": 0.2}]
        history = [_record("SC-42-01-01", "PASS", 1), _record("SC-42-01-01", "FAIL", 2, failed_steps),
                   _record("SC-42-02-01", "PASS", 2)]
        with tempfile.TemporaryDirectory() as tmp:
            report = ft.build_report(ft.load_catalogue(_workspace(tmp)), history)
        stories = {s["id"]: s for s in report["epics"][0]["stories"]}
        first = {r["id"]: r for r in stories["STORY-42-01"]["scenarios"]}
        self.assertEqual(first["SC-42-01-01"]["status"], "FAIL")
        self.assertEqual(first["SC-42-01-01"]["failing_step"], "Then it works")
        self.assertEqual((first["SC-42-01-01"]["runs"], first["SC-42-01-01"]["passed_runs"]), (2, 1))
        self.assertEqual(first["SC-42-01-02"]["status"], "PENDING")
        self.assertEqual(stories["STORY-42-01"]["status"], "FAIL")
        self.assertEqual(stories["STORY-42-02"]["status"], "PASS")
        self.assertEqual(report["epics"][0]["status"], "FAIL")

    def test_html_report_shows_scenarios_steps_and_escapes_text(self):
        steps = [{"keyword": "Then", "text": "a <b> & c", "status": "FAIL", "duration_s": 0.2, "error": "boom <x>"}]
        history = [_record("SC-42-01-01", "PASS", 1), _record("SC-42-01-01", "FAIL", 2, steps)]
        with tempfile.TemporaryDirectory() as tmp:
            report = ft.build_report(ft.load_catalogue(_workspace(tmp)), history)
        page = ft.render_html(report, "2026-01-02 00:00 UTC", "store")
        self.assertIn("SC-42-01-01", page)
        self.assertIn("a &lt;b&gt; &amp; c", page)
        self.assertIn("boom &lt;x&gt;", page)
        self.assertNotIn("<script", page)
        self.assertEqual(page.count('<i class="'), 2)  # one bar per recorded run
        self.assertIn('class="badge NOT-RUN"', page)

    def test_runs_report_what_executed_and_what_changed(self):
        history = [_record("SC-42-01-01", "PASS", 1), _record("SC-42-02-01", "FAIL", 1),
                   _record("SC-42-01-01", "FAIL", 2), _record("SC-42-02-01", "PASS", 2),
                   _record("SC-42-01-01", "FAIL", 3)]
        with tempfile.TemporaryDirectory() as tmp:
            catalogue = ft.load_catalogue(_workspace(tmp))
            runs = ft.build_runs(history, catalogue)
            page = ft.render_html(ft.build_report(catalogue, history), "now", "store", runs)
        self.assertEqual([r["run_id"][:8] for r in runs], ["20260103", "20260102", "20260101"])
        latest, second, first = runs
        self.assertEqual((latest["executed"], latest["automated"], latest["not_executed"]), (1, 2, ["SC-42-02-01"]))
        self.assertEqual(latest["tests"], 1)
        skipped = ft.build_runs([_record("SC-42-01-01", "PASS", 1), _record("SC-42-02-01", "SKIPPED", 1)], catalogue)
        self.assertEqual(skipped[0]["status"], "PASS")
        self.assertEqual(latest["changes"], {})  # still failing: neither regressed nor fixed
        self.assertEqual(second["changes"], {"regressed": 1, "fixed": 1})
        self.assertEqual(first["changes"], {"new": 2})
        self.assertEqual((second["status"], second["task"]), ("FAIL", "master"))
        self.assertIn("1/2</b><span>executed in the latest run", page)
        self.assertIn('<span class="chg regressed">1 regressed</span>', page)
        self.assertIn("Not executed in this run (1)", page)

    def test_run_markdown_lists_result_changes_and_gaps(self):
        history = [_record("SC-42-01-01", "PASS", 1), _record("SC-42-01-01", "FAIL", 2)]
        with tempfile.TemporaryDirectory() as tmp:
            runs = ft.build_runs(history, ft.load_catalogue(_workspace(tmp)))
        text = ft.run_markdown(runs[0])
        self.assertIn("- **Result:** FAIL (1 FAIL)", text)
        self.assertIn("- **regressed**: `SC-42-01-01` Works", text)
        self.assertIn("| `SC-42-01-01` | FAIL | regressed |", text)
        self.assertIn("`SC-42-02-01`", text.split("## Automated scenarios not executed in this run")[1])
        self.assertEqual(ft.runs_of_task(runs, None, "master"), runs)
        self.assertEqual(ft.runs_of_task(runs, "other-task", "master"), [])

    def test_unexecuted_scenario_is_not_run(self):
        with tempfile.TemporaryDirectory() as tmp:
            report = ft.build_report(ft.load_catalogue(_workspace(tmp)), [])
        self.assertEqual(report["story_status_counts"], {"NOT RUN": 2})

    def test_history_is_newest_first_per_scenario_and_aggregated_per_story(self):
        history = [_record("SC-42-01-01", "PASS", 1), _record("SC-42-01-03", "FAIL", 1),
                   _record("SC-42-01-01", "PASS", 2), _record("SC-42-01-03", "PASS", 2)]
        scenario = ft.build_history(history, "SC-42-01-03", 10)
        self.assertEqual([e["status"] for e in scenario["entries"]], ["PASS", "FAIL"])
        story = ft.build_history(history, "STORY-42-01", 10)
        self.assertEqual([e["status"] for e in story["entries"]], ["PASS", "FAIL"])
        self.assertEqual(story["entries"][1]["counts"], {"PASS": 1, "FAIL": 1})
        self.assertEqual((story["runs"], story["passed"]), (2, 1))


class StoreTests(unittest.TestCase):
    META = {"run_id": "20260102T030405Z-abc1234", "started_at": "2026-01-02T03:04:05Z", "commit": "abc1234",
            "branch": "master", "dirty": False, "trigger": "local"}

    def _executions(self, tmp: str) -> Path:
        path = Path(tmp) / "executions.jsonl"
        path.write_text(json.dumps({"epic": "EPIC-42", "story": "STORY-42-01", "scenario": "SC-42-01-01",
                                    "status": "PASS", "duration_s": 1.0, "steps": []}) + "\n", encoding="utf-8")
        return path

    def test_directory_store_round_trip(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = ft.DirStore(Path(tmp) / "history")
            self.assertEqual(ft.record_run(self._executions(tmp), store, self.META), 1)
            self.assertTrue((Path(tmp) / "history" / "runs" / "2026" / "20260102T030405Z-abc1234.jsonl").exists())
            history = ft.load_history(store)
        self.assertEqual((history[0]["scenario"], history[0]["commit"]), ("SC-42-01-01", "abc1234"))

    def test_empty_run_is_not_recorded(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = ft.DirStore(Path(tmp) / "history")
            self.assertEqual(ft.record_run(Path(tmp) / "missing.jsonl", store, self.META), 0)
            self.assertEqual(ft.load_history(store), [])

    def test_legacy_epic_13_late_fee_history_maps_to_new_scenario_id(self):
        class LegacyStore:
            def read_runs(self, limit):
                return [json.dumps({"scenario": "SC-13-01-14", "story": "STORY-13-01",
                                    "started_at": "2026-01-02T03:04:05Z",
                                    "run_id": "20260102T030405Z-abc1234"})]

        record = ft.load_history(LegacyStore())[0]
        self.assertEqual((record["story"], record["scenario"]), ("STORY-13-27", "SC-13-27-01"))

    def test_git_store_appends_commits_without_touching_the_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "repo"
            repo.mkdir()
            subprocess.run(["git", "init", "-q", "-b", "main"], cwd=repo, check=True)
            (repo / "nested").mkdir()
            store = ft.GitStore(repo / "nested", "test-history")  # a subdirectory, like SitePulse in the workspace
            self.assertEqual(ft.load_history(store), [])
            ft.record_run(self._executions(tmp), store, self.META)
            ft.record_run(self._executions(tmp), store, {**self.META, "run_id": "20260103T000000Z-def5678",
                                                         "started_at": "2026-01-03T00:00:00Z"})
            log = subprocess.run(["git", "log", "--format=%s", "test-history"], cwd=repo, capture_output=True, text=True)
            self.assertEqual(len(log.stdout.splitlines()), 2)
            self.assertEqual([r["run_id"][:8] for r in ft.load_history(store)], ["20260102", "20260103"])
            self.assertEqual(list(repo.glob("runs")), [])
            self.assertEqual([r["run_id"][:8] for r in ft.load_history(store, limit=1)], ["20260103"])

    def test_require_run_applies_to_task_branches_that_change_behaviour(self):
        def git(repo, *args):
            subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args],
                           cwd=repo, check=True, capture_output=True)

        def run(status, n):
            return {**_record("SC-42-01-01", status, n), "branch": "task-1"}

        with tempfile.TemporaryDirectory() as tmp:
            repo = _workspace(tmp)
            git(repo, "init", "-q", "-b", "master")
            git(repo, "add", "-A")
            git(repo, "commit", "-q", "-m", "base")
            rules = repo / "impact-map.json"
            rules.write_text(IMPACT_MAP, encoding="utf-8")
            catalogue, store = ft.load_catalogue(repo), ft.DirStore(repo / "history")
            check = lambda: ft.require_run(catalogue, store, repo, rules, required=True)  # noqa: E731
            self.assertEqual(check()[0], [])  # main branch
            git(repo, "checkout", "-q", "-b", "task-1")
            (repo / "notes.md").write_text("docs only\n", encoding="utf-8")
            self.assertIn("changes no backend", check()[1])
            self.assertEqual(ft.affected(catalogue, repo, rules)["mode"], "none")

            # A change that maps to one epic needs that epic's scenarios, not the whole suite.
            (repo / "backend" / "src").mkdir()
            (repo / "backend" / "src" / "widget_service.rs").write_text("fn changed() {}\n", encoding="utf-8")
            selection = ft.affected(catalogue, repo, rules)
            self.assertEqual((selection["mode"], selection["epics"], selection["marker"]),
                             ("targeted", ["EPIC-42"], "smoke or epic_42"))
            self.assertEqual(selection["scenarios"], ["SC-42-01-01", "SC-42-02-01"])
            self.assertIn("no test run is recorded for branch task-1", check()[0][0])
            store.write("runs/2026/a.jsonl", json.dumps(run("FAIL", 1)) + "\n", "")
            legacy = {**run("FAIL", 1), "scenario": "", "gui_ids": ["GUI-42-01"], "test": "old-node-id"}
            store.write("runs/2026/a2.jsonl", json.dumps(legacy) + "\n", "")
            problems = check()[0]
            self.assertIn("SC-42-01-01", problems[0])
            self.assertIn("never executed on it: SC-42-02-01", problems[1])
            # Two targeted runs together satisfy the rule: the newest execution of each test counts.
            linked_pass = {**run("PASS", 2), "gui_ids": ["GUI-42-01"], "test": "new-node-id"}
            store.write("runs/2026/b.jsonl", json.dumps(linked_pass) + "\n", "")
            store.write("runs/2026/c.jsonl", json.dumps({**run("PASS", 3), "scenario": "SC-42-02-01", "story": "STORY-42-02"}) + "\n", "")
            problems, note = check()
            self.assertEqual(problems, [])
            self.assertIn("required scope: smoke + EPIC-42", note)

            # Test-only and shared-code changes: smoke set only, then the full suite.
            (repo / "backend" / "src" / "widget_service.rs").unlink()
            (repo / "backend" / "tests" / "demo.rs").write_text("// covers: SC-42-02-01\nfn changed() {}\n", encoding="utf-8")
            selection = ft.affected(catalogue, repo, rules)
            self.assertEqual((selection["mode"], selection["marker"], selection["scenarios"]), ("targeted", "smoke", []))
            (repo / "e2e" / "support").mkdir(parents=True)
            (repo / "e2e" / "support" / "api.py").write_text("x = 1\n", encoding="utf-8")
            self.assertEqual(ft.affected(catalogue, repo, rules)["mode"], "full")
            (repo / "e2e" / "support" / "api.py").unlink()
            (repo / "backend" / "src" / "unmapped.rs").write_text("fn x() {}\n", encoding="utf-8")
            selection = ft.affected(catalogue, repo, rules)
            self.assertEqual(selection["mode"], "full")
            self.assertTrue(any("maps to no epic" in reason for reason in selection["reasons"]))

    def test_recorded_run_switch_reads_env_then_settings(self):
        with tempfile.TemporaryDirectory() as tmp:
            settings = Path(tmp) / "settings.json"
            with mock.patch.dict(os.environ, {ft.REQUIRE_RUN_ENV: ""}):
                self.assertTrue(ft.recorded_run_required(settings))  # no file: on
                settings.write_text('{"require_recorded_run": false}', encoding="utf-8")
                self.assertFalse(ft.recorded_run_required(settings))
            with mock.patch.dict(os.environ, {ft.REQUIRE_RUN_ENV: "1"}):
                self.assertTrue(ft.recorded_run_required(settings))
            with mock.patch.dict(os.environ, {ft.REQUIRE_RUN_ENV: "false"}):
                settings.write_text('{"require_recorded_run": true}', encoding="utf-8")
                self.assertFalse(ft.recorded_run_required(settings))
                problems, note = ft.require_run(ft.load_catalogue(), ft.DirStore(Path(tmp) / "none"))
                self.assertEqual(problems, [])
                self.assertIn("switched off", note)

    def test_run_metadata_shape(self):
        meta = ft.run_metadata(now=datetime(2026, 1, 2, 3, 4, 5, tzinfo=timezone.utc), trigger="ci")
        self.assertTrue(meta["run_id"].startswith("20260102T030405Z-"))
        self.assertEqual((meta["started_at"], meta["trigger"]), ("2026-01-02T03:04:05Z", "ci"))
        self.assertEqual(ft.run_metadata(task="issue-7")["task"], "issue-7")


if __name__ == "__main__":
    unittest.main()
