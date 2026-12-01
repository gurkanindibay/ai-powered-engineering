from __future__ import annotations

import importlib.util
import json
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path
import importlib.util as import_util

ROOT = Path(__file__).resolve().parents[2]
MODULE_PATH = ROOT / "scripts/engineering_harness/harness_pages.py"
spec = importlib.util.spec_from_file_location("harness_pages", MODULE_PATH)
pages = importlib.util.module_from_spec(spec)
assert spec and spec.loader
spec.loader.exec_module(pages)
PRODUCT_SCRIPT = ROOT / "apps/development-time/SitePulse/scripts/pages_site.py"
product_spec = import_util.spec_from_file_location("pages_site_for_harness_test", PRODUCT_SCRIPT)
product_pages = import_util.module_from_spec(product_spec)
assert product_spec and product_spec.loader
product_spec.loader.exec_module(product_pages)


class HarnessPagesTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.site = self.root / "site"
        self.report_path = self.root / "report.json"
        self.catalogue_path = ROOT / "specs/engineering-harness/catalog.json"
        self.evidence_path = ROOT / "specs/engineering-harness/evidence.json"
        catalogue = json.loads(self.catalogue_path.read_text())
        evidence = json.loads(self.evidence_path.read_text())
        report = {
            "schema_version": 1, "status": "passed", "workflow": "Engineering harness",
            "run_id": "123456789", "run_attempt": 1, "tested_sha": "a" * 40,
            "catalogue_version": {"schema_version": catalogue["schema_version"],
                                  "evidence_schema_version": evidence["schema_version"],
                                  "catalog_sha256": "b" * 64, "evidence_sha256": "c" * 64},
            "gates": [{"name": "docker-fixture-build", "kind": "gate", "status": "passed",
                       "completion": "complete", "expected_count": 1, "observed_count": 1, "cases": []}],
            "suites": [{"name": "unit:tests/engineering_harness", "kind": "unittest", "status": "passed",
                        "completion": "complete", "expected_count": 1, "observed_count": 1,
                        "cases": [{"id": "test_engine.EngineTests.test_full_flow_integrates_and_verifies_without_touching_user_tree",
                                  "status": "passed", "duration_seconds": 0.2}]}],
            "scenarios": [{"id": "HSC-01-01-01", "status": "passing"}],
            "prompts": "private prompt must never be published", "token": "representative-secret",
        }
        self.report_path.write_text(json.dumps(report))

    def tearDown(self):
        self.temp.cleanup()

    def test_build_projects_safe_evidence_and_generates_routes(self):
        result = pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        self.assertTrue(result["latest"])
        for route in ("harness/index.html", "harness/history.html", "harness/runs/123456789-1/index.html"):
            self.assertTrue((self.site / route).is_file())
        for path in (self.site / "harness").rglob("*"):
            if path.is_file():
                body = path.read_text(encoding="utf-8")
                self.assertNotIn("private prompt", body)
                self.assertNotIn("representative-secret", body)
        detail = (self.site / "harness/index.html").read_text()
        self.assertIn("docker-fixture-build", detail)
        self.assertIn("HSC-01-01-01", detail)
        self.assertIn("test_full_flow_integrates_and_verifies_without_touching_user_tree", detail)

    def test_pages_share_the_product_report_style_and_filter_script(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        latest = (self.site / "harness/index.html").read_text()
        history = (self.site / "harness/history.html").read_text()
        for body in (latest, history):
            self.assertIn(pages.product.CSS, body)
        self.assertIn(pages.product.EVIDENCE_FILTER_JS, latest)
        for hook in ('id="named-evidence"', 'id="ne-filter"', 'id="ne-count"', 'id="ne-toggle-all"',
                     'class="evidence-epic"', 'class="evidence-story"', "data-ne-status=", "data-ne-epic-count",
                     "data-ne-story-count", "<tr data-status="):
            self.assertIn(hook, latest)
        snapshot = {"status": "PASS", "generated_at": "2026-01-01T00:00:00Z", "epics": [], "scenarios": {}, "catalogue_history": {},
                    "totals": {key: 0 for key in ("stories", "stories_with_scenarios", "scenarios", "automated",
                                                  "passing", "failing", "no_result", "planned",
                                                  "epics", "epics_verified")}}
        self.assertIn(pages.product.EVIDENCE_FILTER_JS, pages.product.render_html([snapshot]))

    def test_rerender_redraws_stale_archived_pages_from_stored_data(self):
        self.assertEqual(pages.rerender(self.site), {"rendered": 0})
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        routes = ("harness/index.html", "harness/history.html", "harness/runs/123456789-1/index.html")
        built = {route: (self.site / route).read_text() for route in routes}
        for route in routes:
            (self.site / route).write_text("<main>old template</main>")
        self.assertEqual(pages.rerender(self.site), {"rendered": 3})
        for route in routes:
            self.assertEqual((self.site / route).read_text(), built[route], route)
        pages.mark_master(self.site, "d" * 40)
        self.assertIn("Historical evidence", (self.site / "harness/index.html").read_text())

    def test_detail_navigation_and_inventory_columns_are_correct(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        detail = (self.site / "harness/runs/123456789-1/index.html").read_text()
        self.assertIn('href="../../../"', detail)
        self.assertIn('href="../../">Latest harness report', detail)
        self.assertIn('href="../../history.html"', detail)
        self.assertNotIn('href="history.html"', detail)
        latest = (self.site / "harness/index.html").read_text()
        self.assertIn("<th>Duration</th>", latest)
        inventory = latest.split("<h2>Suite and gate inventory</h2>", 1)[1].split("</table>", 1)[0]
        header_count = inventory.split("</thead>", 1)[0].count("<th>")
        for row in inventory.split("<tr>")[2:]:
            self.assertEqual(header_count, row.count("<td>"))

    def test_mark_master_is_idempotent_and_does_not_create_nested_paragraphs(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        pages.mark_master(self.site, "d" * 40)
        pages.mark_master(self.site, "e" * 40)
        body = (self.site / "harness/index.html").read_text()
        self.assertNotIn("<p class=\"master-freshness\"><p", body)
        self.assertEqual(body.count("class=\"master-freshness\""), 1)
        self.assertNotIn("</p></p>", body)

    def test_same_run_retry_supersedes_latest_even_when_master_advanced(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path, "a" * 40)
        report = json.loads(self.report_path.read_text())
        report["run_attempt"] = 2
        self.report_path.write_text(json.dumps(report))
        result = pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path, "c" * 40)
        latest = json.loads((self.site / "harness/data/latest.json").read_text())
        self.assertTrue(result["latest"])
        self.assertEqual(latest["attempt"], 2)
        self.assertEqual(latest["sha"], "a" * 40)

    def test_retry_remains_latest_when_history_contains_a_higher_run(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path, "a" * 40)
        history_path = self.site / "harness/data/history.json"
        history = json.loads(history_path.read_text())
        history.append({**history[0], "run_id": "999999999", "run_number": 999999999, "attempt": 1})
        history_path.write_text(json.dumps(history))
        report = json.loads(self.report_path.read_text())
        report["run_attempt"] = 2
        self.report_path.write_text(json.dumps(report))
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path, "d" * 40)
        latest = json.loads((self.site / "harness/data/latest.json").read_text())
        self.assertEqual((latest["run_id"], latest["attempt"]), ("123456789", 2))

    def test_history_marks_catalogue_and_evidence_hash_changes(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        report = json.loads(self.report_path.read_text())
        report.update(run_id="123456790", tested_sha="d" * 40)
        report["catalogue_version"]["catalog_sha256"] = "e" * 64
        report["catalogue_version"]["evidence_sha256"] = "f" * 64
        self.report_path.write_text(json.dumps(report))
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        history = (self.site / "harness/history.html").read_text()
        self.assertIn("<th>Catalogue hash</th>", history)
        self.assertIn("<th>Evidence hash</th>", history)
        self.assertGreaterEqual(history.count("<strong>changed</strong>"), 2)

    def test_legacy_product_home_gets_harness_navigation(self):
        self.site.mkdir()
        (self.site / "index.html").write_text("<!doctype html><html><body><h1>Legacy home</h1></body></html>")
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        self.assertIn('href="harness/">Engineering harness status', (self.site / "index.html").read_text())

    def test_both_pages_build_orders_preserve_harness_history(self):
        for order in (("product", "harness"), ("harness", "product")):
            with self.subTest(order=order):
                site = self.root / ("site-" + "-".join(order))
                product_report = self.root / ("product-" + "-".join(order))
                product_report.mkdir()
                (product_report / "summary.json").write_text(json.dumps({
                    "run_id": "20261120T123456Z-aaaaaaa", "task": "master", "commit": "b" * 40,
                    "status": "PASS", "junit": {"tests": 1, "passed": 1, "failures": 0,
                    "errors": 0, "skipped": 0, "seconds": 1}, "scenario_counts": {"PASS": 1},
                }))
                operations = {
                    "product": lambda: product_pages.build(site, product_report, "200", "1", 20, "b" * 40),
                    "harness": lambda: pages.build(site, self.report_path, self.catalogue_path, self.evidence_path),
                }
                for step in order:
                    operations[step]()
                for route in ("harness/index.html", "harness/history.html", "harness/runs/123456789-1/index.html",
                              "reports/200-1/index.html", "index.html"):
                    self.assertTrue((site / route).is_file(), route)
                self.assertEqual(len(json.loads((site / "harness/data/history.json").read_text())), 1)

    def test_out_of_order_run_is_archived_without_replacing_current_evidence(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path, "a" * 40)
        report = json.loads(self.report_path.read_text())
        report.update(run_id="123456788", tested_sha="d" * 40)
        self.report_path.write_text(json.dumps(report))
        result = pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path, "a" * 40)
        self.assertFalse(result["latest"])
        latest = json.loads((self.site / "harness/data/latest.json").read_text())
        self.assertEqual(latest["sha"], "a" * 40)
        history = json.loads((self.site / "harness/data/history.json").read_text())
        self.assertEqual(len(history), 2)
        freshness = pages.mark_master(self.site, "e" * 40)
        self.assertTrue(freshness["stale"])
        self.assertIn("earlier master revision", (self.site / "harness/index.html").read_text())

    def test_stale_first_arrival_is_archived_without_becoming_latest(self):
        result = pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path, "d" * 40)
        self.assertFalse(result["latest"])
        self.assertFalse((self.site / "harness/data/latest.json").exists())
        self.assertIn("No structured harness run has been published yet", (self.site / "harness/index.html").read_text())
        self.assertTrue((self.site / "harness/runs/123456789-1/index.html").is_file())

    def test_stale_missing_report_is_not_reported_as_latest(self):
        result = pages.record_missing(self.site, "123456789", 1, "a" * 40,
                                      self.catalogue_path, self.evidence_path, "d" * 40)
        self.assertFalse(result["latest"])

    def test_same_run_retry_replaces_attempt_and_history_sort_is_stable(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        report = json.loads(self.report_path.read_text())
        report["run_attempt"] = 2
        self.report_path.write_text(json.dumps(report))
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        history = json.loads((self.site / "harness/data/history.json").read_text())
        self.assertEqual([row["attempt"] for row in history], [2, 1])
        self.assertEqual(json.loads((self.site / "harness/data/latest.json").read_text())["attempt"], 2)

    def test_invalid_report_identity_is_rejected(self):
        report = json.loads(self.report_path.read_text())
        report["tested_sha"] = "not-a-sha"
        with self.assertRaises(ValueError):
            pages.safe_report(report, json.loads(self.catalogue_path.read_text()), json.loads(self.evidence_path.read_text()))

    def test_noninteger_report_schema_is_rejected(self):
        report = json.loads(self.report_path.read_text())
        report["schema_version"] = True
        with self.assertRaisesRegex(ValueError, "unsupported report schema"):
            pages.safe_report(report, json.loads(self.catalogue_path.read_text()), json.loads(self.evidence_path.read_text()))

    def test_public_fields_are_escaped_and_malformed_counts_are_dropped(self):
        report = json.loads(self.report_path.read_text())
        report["suites"][0]["name"] = "<script>alert(1)</script>"
        report["suites"][0]["expected_count"] = "<script>"
        catalogue = json.loads(self.catalogue_path.read_text())
        catalogue["epics"][0]["title"] = "<img src=x onerror=alert(1)>"
        clean = pages.safe_report(report, catalogue, json.loads(self.evidence_path.read_text()), self.catalogue_path)
        html = pages.render_page(clean, [clean], "latest")
        self.assertIn("&lt;script&gt;", html)
        self.assertIn("&lt;img src=x onerror=alert(1)&gt;", html)
        self.assertNotIn("<script>alert(1)</script>", html)
        self.assertEqual(clean["suites"][0]["expected_count"], 0)

    def test_missing_artifact_is_a_visible_historical_run(self):
        pages.placeholder(self.site)
        result = pages.record_missing(self.site, "123456790", 1, "d" * 40,
                                      self.catalogue_path, self.evidence_path, "d" * 40)
        self.assertTrue(result["latest"])
        detail = self.site / "harness/runs/123456790-1/index.html"
        self.assertIn("MISSING EVIDENCE", detail.read_text())
        self.assertIn("missing_result", detail.read_text())
        self.assertEqual(json.loads((self.site / "harness/data/latest.json").read_text())["status"], "missing evidence")

    def test_full_site_verifier_rejects_private_diagnostic_markers(self):
        pages.build(self.site, self.report_path, self.catalogue_path, self.evidence_path)
        (self.site / "index.html").write_text('<a href="harness/">Engineering harness status</a>')
        secret_file = self.site / "private.txt"
        secret_file.write_text("PRIVATE_CREDENTIAL_MARKER")
        (self.site / "private.log").write_text("PRIVATE_DIAGNOSTIC_LOG_MARKER")
        (self.site / "private.patch").write_text("PRIVATE_DIAGNOSTIC_PATCH_MARKER")
        (self.site / "private.data").write_text("PRIVATE_DIAGNOSTIC_PROMPT_MARKER PRIVATE_SESSION_TELEMETRY_MARKER")
        with patch("sys.argv", ["harness_pages.py", "verify", "--site", str(self.site),
                                 "--expected-run-id", "123456789", "--expected-attempt", "1",
                                 "--expected-sha", "a" * 40]):
            self.assertEqual(pages.main(), 1)

    def test_content_verifier_rejects_real_credential_patterns(self):
        self.site.mkdir()
        (self.site / "bundle.js").write_text("token=ghp_" + "A" * 25)
        with self.assertRaisesRegex(ValueError, "private credential"):
            pages.verify_content(self.site)


if __name__ == "__main__":
    unittest.main()
