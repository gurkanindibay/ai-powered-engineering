"""Public archive migration, ordering, and artifact verification tests."""
import importlib.util
import json
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import subprocess
import tempfile
from threading import Thread
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "scripts" / "pages_site.py"
spec = importlib.util.spec_from_file_location("pages_site", SCRIPT)
pages = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pages)


class PagesSiteTests(unittest.TestCase):
    def test_public_snapshot_keeps_named_case_provenance_and_historical_status(self):
        commit = "a" * 40
        run_id = "20261126T103000Z-abcdef0"
        workflow_run = "https://github.com/owner/repo/actions/runs/12345"
        summary = pages.safe_summary({}, run_id, "2", commit=commit)
        raw = {
            "generated_at": "2026-11-26T10:30:00Z", "run_id": run_id, "commit": commit,
            "attempt": "2", "workflow_run": workflow_run,
            "scenarios": {"SC-01-01-01": {"state": "no_result", "name": "Named test",
                "epic": "EPIC-01", "story": "STORY-01-01", "evidence_cases": [{
                    "test_name": "test_example", "status": "historical", "test_status": "passing",
                    "workflow_run": workflow_run, "attempt": "1", "tested_commit": "b" * 40,
                    "failure": "must not be copied"}]}}
        }
        public = pages._safe_snapshot(raw, summary)

        self.assertEqual((public["attempt"], public["workflow_run"]), ("2", workflow_run))
        case = public["scenarios"]["SC-01-01-01"]["evidence_cases"][0]
        self.assertEqual((case["test_name"], case["status"], case["tested_commit"]),
                         ("test_example", "historical", "b" * 40))
        self.assertNotIn("failure", case)

    def test_public_snapshot_preserves_commas_unicode_and_punctuation_in_titles(self):
        commit = "a" * 40
        run_id = "20261126T103000Z-abcdef0"
        summary = pages.safe_summary({}, run_id, "1", commit=commit)
        epic_title = "Capital Expenditure, Persistence & Fixture Dues (Demirbaş & Yatırım Projeleri)"
        story_title = "Official Digital Payment Receipt (`#TAH-2026-XXXX`) & Unified Runner (`run-tests.sh`)"
        scenario_name = "One kuruş short, leaves one kuruş open"
        raw = {
            "generated_at": "2026-11-26T10:30:00Z", "run_id": run_id, "commit": commit,
            "epics": [{
                "id": "EPIC-10", "title": epic_title, "health": "verified",
                "story_details": [{
                    "id": "STORY-10-01", "title": story_title, "state": "passing",
                    "scenarios": [{"id": "SC-10-01-01", "name": scenario_name, "state": "passing"}],
                }],
            }, {
                "id": "EPIC-99", "title": "<script>alert(1)</script>", "health": "not_specified",
                "story_details": [],
            }],
            "scenarios": {
                "SC-10-01-01": {
                    "state": "passing", "name": scenario_name, "epic": "EPIC-10", "story": "STORY-10-01",
                    "evidence_cases": [{
                        "test_name": "DashboardController Unit & Integration Tests when login with Google, then authenticates as homeOwner with Google provider",
                        "status": "passing", "test_status": "passing",
                    }],
                },
            },
        }
        public = pages._safe_snapshot(raw, summary)
        self.assertEqual(public["epics"][0]["title"], epic_title)
        self.assertEqual(public["epics"][0]["story_details"][0]["title"], story_title)
        self.assertEqual(public["epics"][0]["story_details"][0]["scenarios"][0]["name"], scenario_name)
        self.assertEqual(public["scenarios"]["SC-10-01-01"]["name"], scenario_name)
        self.assertEqual(
            public["scenarios"]["SC-10-01-01"]["evidence_cases"][0]["test_name"],
            "DashboardController Unit & Integration Tests when login with Google, then authenticates as homeOwner with Google provider",
        )
        self.assertEqual(public["epics"][1]["title"], "EPIC-99")

    def test_build_keeps_git_pointer_of_gh_pages_worktree(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            repo = root / "repo"
            repo.mkdir()
            ident = ["-c", "user.name=Test", "-c", "user.email=test@example.com"]

            def git(cwd: Path, *args: str) -> str:
                return subprocess.run(["git", *ident, *args], cwd=cwd, check=True,
                                      capture_output=True, text=True).stdout

            git(repo, "init", "-q")
            git(repo, "commit", "-q", "--allow-empty", "-m", "init")
            git(repo, "branch", "gh-pages")
            site = root / "pages-state"
            git(repo, "worktree", "add", "-q", str(site), "gh-pages")
            (site / "stale.html").write_text("stale", encoding="utf-8")
            report = self._report(root)
            pages.build(site, report, "1", "1", 1, "a" * 40)
            self.assertTrue((site / ".git").exists())
            self.assertFalse((site / "stale.html").exists())
            git(site, "add", "-A")
            git(site, "commit", "-q", "-m", "publish")
            self.assertIn("publish", git(site, "log", "-1", "--format=%s"))

    def _report(self, root: Path, status: str = "PASS", sentinel: str = "UNSAFE_PAYLOAD_MARKER") -> Path:
        report = root / "report"
        report.mkdir(parents=True, exist_ok=True)
        (report / "summary.json").write_text(json.dumps({
            "run_id": "20261120T123456Z-aaaaaaa", "task": "master", "commit": "b" * 40,
            "status": status, "junit": {"tests": 3, "passed": 2, "failures": 1, "errors": 0,
                                          "skipped": 0, "seconds": 2.5, "unparseable": [sentinel]},
            "failure_message": sentinel, "scenario_counts": {"PASS": 2, "FAIL": 1},
        }), encoding="utf-8")
        snapshot = {
            "schema": 1, "generated_at": "2026-11-20T12:34:56Z", "run_id": "20261120T123456Z-aaaaaaa",
            "commit": "b" * 40, "status": status, "junit": {"tests": 3, "passed": 2, "failures": 1},
            "totals": {"stories": 1, "stories_with_scenarios": 1, "stories_passing": 0, "scenarios": 1,
                       "automated": 1, "passing": 0, "failing": 1, "no_result": 0, "planned": 0,
                       "epics": 1, "epics_verified": 0, "epics_failing": 1},
            "epics": [{"id": "EPIC-01", "title": "Safe title", "stories": 1, "stories_with_scenarios": 1,
                       "stories_passing": 0, "scenarios": 1, "automated": 1, "passing": 0, "failing": 1,
                       "no_result": 0, "planned": 0, "health": "failing", "ignored": sentinel,
                       "story_details": [{"id": "STORY-01-01", "title": "Safe story", "state": "failing",
                                          "scenarios": [{"id": "SC-01-01-01", "name": "Safe scenario",
                                                         "state": "failing", "failure": sentinel}]}]}],
            "scenarios": {"SC-01-01-01": {"state": "failing", "name": "Safe scenario", "epic": "EPIC-01",
                                          "story": "STORY-01-01", "error": sentinel}},
            "recent_changes": [{"samples": [sentinel]}],
        }
        (report / "product-status.json").write_text(json.dumps(snapshot), encoding="utf-8")
        (report / "feature-report.html").write_text(f"<html>{sentinel}</html>", encoding="utf-8")
        (report / "test-report.md").write_text(sentinel, encoding="utf-8")
        (report / "public-report.json").write_text(json.dumps({
            "schema": 1,
            "gates": [{"name": "E2E suite", "status": "PASS", "duration_seconds": 3.5,
                       "failure": sentinel}],
            "cases": [{"id": "test_safe", "name": "Safe case", "status": "PASS",
                       "duration_seconds": 1, "scenario_id": "SC-01-01-01", "failure": sentinel},
                      {"id": "bad", "name": "Bad case", "status": "FAIL", "failure": sentinel}],
            "raw_xml": sentinel,
        }), encoding="utf-8")
        return report

    def test_migration_rebuilds_existing_routes_without_legacy_html_or_raw_fields(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            site = root / "site"
            legacy = site / "reports" / "12345-2"
            legacy.mkdir(parents=True)
            (legacy / "index.html").write_text("PRIVATE_OLD_HTML", encoding="utf-8")
            (legacy / "test-report.md").write_text("PRIVATE_OLD_MARKDOWN", encoding="utf-8")
            (legacy / "summary.json").write_text(json.dumps({"status": "PASS", "task": "old", "run_id": "20261101T010101Z-abc",
                                                               "junit": {"tests": 4, "passed": 4, "errors": 0,
                                                                         "failure_body": "PRIVATE_OLD_SUMMARY"}}), encoding="utf-8")
            (site / "index.html").write_text("PRIVATE_OLD_DASHBOARD", encoding="utf-8")
            report = self._report(root)
            result = pages.build(site, report, "23456", "1", 83, "b" * 40, "33445566")

            self.assertTrue(result["is_latest"])
            self.assertTrue((site / "index.html").is_file())
            self.assertTrue((site / "latest.html").is_file())
            self.assertTrue((site / "history.html").is_file())
            dashboard = (site / "index.html").read_text(encoding="utf-8")
            self.assertIn("Show 1 stories", dashboard)
            self.assertIn("STORY-01-01", dashboard)
            self.assertIn("Safe story", dashboard)
            self.assertIn("SC-01-01-01", dashboard)
            self.assertTrue((site / "reports/12345-2/index.html").is_file())
            self.assertIn("reports/12345-2/", (site / "history.html").read_text(encoding="utf-8"))
            all_public = "\n".join(path.read_text(encoding="utf-8") for path in site.rglob("*") if path.is_file())
            for sentinel in ("PRIVATE_OLD_HTML", "PRIVATE_OLD_MARKDOWN", "PRIVATE_OLD_SUMMARY", "UNSAFE_PAYLOAD_MARKER"):
                self.assertNotIn(sentinel, all_public)
            self.assertNotIn("feature-report.html", [p.name for p in (site / "reports/23456-1").iterdir()])
            public = json.loads((site / "reports/23456-1/public-report.json").read_text(encoding="utf-8"))
            self.assertEqual(public["cases"], [
                {"id": "test_safe", "name": "Safe case", "status": "PASS", "duration_seconds": 1,
                 "scenario_id": "SC-01-01-01"},
                {"id": "bad", "name": "Bad case", "status": "FAIL"},
            ])
            self.assertEqual(result["latest"]["run_number"], 83)

    def test_task_evidence_route_is_linked_and_shows_same_run_artifact(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            site = root / "site"
            report = self._report(root)
            task_artifact = root / "task-evidence"
            spec = task_artifact / "tasks"
            spec.mkdir(parents=True)
            (spec / "task-dag.json").write_text(json.dumps({"tasks": [
                {"id": "task-01", "name": "Sample task", "status": "COMPLETED", "attempts": 0}
            ]}), encoding="utf-8")
            (task_artifact / "evidence").mkdir()
            (task_artifact / "evidence" / "task-01.json").write_text(json.dumps({
                "task_id": "task-01", "passed": True, "commit": "b" * 40, "dirty": False,
                "gates": [], "acceptance_tests": [], "diagnostics": ["PRIVATE_DIAGNOSTIC"],
            }), encoding="utf-8")

            pages.build(site, report, "23456", "1", 83, "b" * 40, "33445566",
                        task_evidence_dir=task_artifact, record_evidence_status="success")
            pages.verify_local(site, {"run_id": "23456", "run_number": 83, "run_attempt": 1,
                                      "commit": "b" * 40, "action_run_id": "33445566"})
            index = (site / "index.html").read_text(encoding="utf-8")
            evidence_page = (site / "task-evidence.html").read_text(encoding="utf-8")

            self.assertIn("task-evidence.html", index)
            self.assertIn("Sample task", evidence_page)
            self.assertIn("Passed</td><td>Current SHA", evidence_page)
            self.assertIn("evidence job: success", evidence_page)
            self.assertNotIn("PRIVATE_DIAGNOSTIC", evidence_page)

    def test_late_older_run_is_archived_but_cannot_replace_latest(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            site = root / "site"
            newer = self._report(root)
            pages.build(site, newer, "200", "2", 20, "b" * 40, "3000")
            newest_evidence_page = (site / "task-evidence.html").read_bytes()
            # Put the older run's report in a sibling location because report fixtures are isolated.
            old_root = root / "old"
            old_root.mkdir()
            older = self._report(old_root)
            result = pages.build(site, older, "100", "1", 19, "c" * 40, "2000")

            self.assertFalse(result["is_latest"])
            marker = json.loads((site / "sitepulse-pages.json").read_text(encoding="utf-8"))
            self.assertEqual(marker["run_id"], "200")
            self.assertIn("200", (site / "latest.html").read_text(encoding="utf-8"))
            self.assertEqual((site / "task-evidence.html").read_bytes(), newest_evidence_page)
            self.assertIn('<a href="harness/">Engineering harness status</a>',
                          (site / "index.html").read_text(encoding="utf-8"))
            self.assertTrue((site / "reports/100-1/index.html").is_file())
            pages.verify_local(site, marker)

    def test_late_older_run_creates_placeholder_when_legacy_latest_has_no_task_evidence_page(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            site = root / "site"
            newer = self._report(root)
            pages.build(site, newer, "200", "2", 20, "b" * 40, "3000")
            (site / "task-evidence.html").unlink()
            old_root = root / "old"
            old_root.mkdir()
            older = self._report(old_root)

            result = pages.build(site, older, "100", "1", 19, "c" * 40, "2000")
            evidence_page = (site / "task-evidence.html").read_text(encoding="utf-8")

        self.assertFalse(result["is_latest"])
        self.assertIn("artifact is missing or unavailable", evidence_page)
        self.assertIn("Actions run <a href=\"https://github.com/gurkanindibay/ai-powered-engineering/actions/runs/3000\">3000</a>",
                      evidence_page)

    def test_serenity_site_is_published_redacted_and_survives_later_builds(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            site = root / "site"
            serenity = root / "serenity"
            (serenity / "css").mkdir(parents=True)
            (serenity / "index.html").write_text("<html>ok password: ci-only-password</html>", encoding="utf-8")
            (serenity / "css" / "a.css").write_text("body{}", encoding="utf-8")
            (serenity / "run.sh").write_text("echo bad", encoding="utf-8")
            (serenity / "link.html").symlink_to(serenity / "index.html")

            result = pages.build(site, self._report(root / "first"), "400", "1", 40, "d" * 40, "5000",
                                 serenity=serenity)
            self.assertEqual(result["serenity"]["files"], 2)
            self.assertEqual(result["serenity"]["skipped"], 2)
            published = (site / "reports/400-1/serenity/index.html").read_text(encoding="utf-8")
            self.assertNotIn("ci-only-password", published)
            self.assertFalse((site / "reports/400-1/serenity/run.sh").exists())
            self.assertIn("reports/400-1/serenity/index.html", (site / "serenity/index.html").read_text(encoding="utf-8"))
            self.assertIn("serenity/index.html", (site / "latest.html").read_text(encoding="utf-8"))
            pages.verify_local(site, json.loads((site / "sitepulse-pages.json").read_text(encoding="utf-8")))

            # A later run without a Serenity report keeps the earlier archive and the root redirect.
            later = pages.build(site, self._report(root / "second"), "401", "1", 41, "e" * 40, "5001")
            self.assertIsNone(later["serenity"])
            self.assertTrue((site / "reports/400-1/serenity/css/a.css").is_file())
            self.assertIn("reports/400-1/serenity", (site / "serenity/index.html").read_text(encoding="utf-8"))
            pages.verify_local(site, json.loads((site / "sitepulse-pages.json").read_text(encoding="utf-8")))

    def test_serenity_retention_oversize_and_bundled_js(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            site = root / "site"
            serenity = root / "serenity"
            serenity.mkdir()
            (serenity / "index.html").write_text("<html>ok</html>", encoding="utf-8")
            (serenity / "app.js").write_text("x={authorization:e.headers,password:\"abcdef\"}", encoding="utf-8")
            (serenity / "data.json").write_text('{"password": "abcdef"}', encoding="utf-8")
            count = pages.SERENITY_RETAINED_RUNS + 1
            for number in range(1, count + 1):
                pages.build(site, self._report(root / f"r{number}"), str(500 + number), "1", 50 + number,
                            "f" * 40, str(6000 + number), serenity=serenity)
            self.assertEqual((site / "reports/501-1/serenity").exists(), False)
            self.assertNotIn("serenity/index.html", (site / "reports/501-1/index.html").read_text(encoding="utf-8"))
            self.assertTrue((site / "reports/502-1/serenity/index.html").is_file())
            self.assertIn("serenity/index.html", (site / f"reports/{500 + count}-1/index.html").read_text(encoding="utf-8"))
            current = site / f"reports/{500 + count}-1/serenity"
            self.assertIn("authorization:e.headers", (current / "app.js").read_text(encoding="utf-8"))
            self.assertNotIn("abcdef", (current / "data.json").read_text(encoding="utf-8"))

            original = pages.SERENITY_MAX_BYTES
            pages.SERENITY_MAX_BYTES = 10
            try:
                # The refusal names the real size, so the next person can set the cap from it.
                with self.assertRaisesRegex(ValueError, r"is \d+\.\d MB, over the"):
                    pages._copy_serenity(serenity, root / "out")
            finally:
                pages.SERENITY_MAX_BYTES = original

    def test_new_attempt_of_same_run_becomes_latest(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            site = root / "site"
            first = self._report(root / "first")
            pages.build(site, first, "300", "1", 30, "b" * 40, "4000")
            second = self._report(root / "second")
            result = pages.build(site, second, "300", "2", 30, "b" * 40, "4000")

            self.assertTrue(result["is_latest"])
            self.assertEqual(result["latest"]["run_attempt"], 2)
            self.assertTrue((site / "reports/300-1/index.html").is_file())
            self.assertTrue((site / "reports/300-2/index.html").is_file())

    def test_remote_verifier_fetches_served_identity_and_archive_url(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            site = root / "site"
            report = self._report(root)
            result = pages.build(site, report, "500", "1", 50, "b" * 40, "6000")
            handler = lambda *args, **kwargs: SimpleHTTPRequestHandler(*args, directory=str(site), **kwargs)
            server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                verified = pages.verify_remote(f"http://127.0.0.1:{server.server_port}/", result["latest"],
                                               attempts=1, delay=0)
            finally:
                server.shutdown()
                thread.join()
                server.server_close()

            self.assertIn("reports/500-1/", verified["routes"])
            self.assertEqual(verified["identity"]["commit"], "b" * 40)


if __name__ == "__main__":
    unittest.main()
