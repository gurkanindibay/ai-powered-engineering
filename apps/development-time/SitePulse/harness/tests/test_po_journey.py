from decimal import Decimal
from pathlib import Path
import sys
import unittest
from unittest.mock import MagicMock


SITEPULSE = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(SITEPULSE / "scripts"))

from po_journey.browser import Browser, local_origin
from po_journey.charter import load_rubric, parse_charter, read_yaml
from po_journey.report import execution, judgments, render_report


class PoJourneyTests(unittest.TestCase):
    def setUp(self):
        self.data = read_yaml(SITEPULSE / "e2e" / "agentic" / "journeys" / "J-MGR-01.yaml")
        self.scenarios = {"SC-06-05-03"}

    def test_charter_checks_scenario_and_money_format(self):
        charter = parse_charter(self.data, self.scenarios)
        self.assertEqual(charter.role, "manager")
        self.data["success"] = [{"screen": "Panel", "text": "Debt", "amount": "12.03"}]
        self.assertEqual(parse_charter(self.data, self.scenarios).success[0].amount, Decimal("12.03"))
        self.data["success"][0]["amount"] = 12.03
        with self.assertRaisesRegex(ValueError, "Decimal string"):
            parse_charter(self.data, self.scenarios)
        with self.assertRaisesRegex(ValueError, "Unknown covers"):
            self.data["success"][0]["amount"] = "12.03"
            parse_charter(self.data, set())

    def test_rejects_unknown_preset_persona_or_viewport(self):
        for field, value in [("preset", "F99"), ("persona", "unknown"), ("viewports", ["TV"])]:
            with self.subTest(field=field):
                with self.assertRaisesRegex(ValueError, "Unknown"):
                    parse_charter(dict(self.data, **{field: value}), self.scenarios)

    def test_rubric_anchors_each_supported_standard(self):
        rubric = load_rubric(SITEPULSE / "e2e" / "agentic" / "rubric.yaml")
        self.assertIn("UX-08", rubric["money_readability"]["standards"])

    def test_execution_requires_associated_amount_on_each_result_screen(self):
        self.data["success"] = [
            {"screen": "Overview", "text": "Debt", "total": "total_overdue"},
            {"screen": "Finance", "text": "Debt", "total": "total_overdue"},
        ]
        charter = parse_charter(self.data, self.scenarios)
        manifest = {"expected_site_totals": {"total_overdue": "1234.56"}}
        ledger = {"status": "GREEN"}
        steps = [
            {"tree": "Overview\nDebt ₺1.234,56", "console": [], "network": []},
            {"tree": "Finance\nDebt ₺12,32\nReceipts ₺1.234,56", "console": [], "network": []},
        ]
        self.assertEqual(execution(charter, steps, manifest, ledger)["score"], 70)
        steps[1]["tree"] = "Finance\nDebt ₺1,234.56"
        self.assertEqual(execution(charter, steps, manifest, ledger)["score"], 100)

    def test_judgments_drop_bad_evidence_and_flag_instability(self):
        first = {"clarity": {"score": 2, "step": 1, "reason": "Unclear"}, "copy": {"score": 1, "step": 9}}
        second = {"clarity": {"score": 4, "step": 1, "reason": "Clear"}}
        result = judgments([first, second], {"clarity", "copy"}, {1})
        self.assertEqual(result["score"], 25)
        self.assertEqual(result["unstable"], ["clarity"])
        self.assertEqual(result["unscored"], ["copy"])

    def test_report_escapes_narration_and_links_each_step(self):
        step = {"number": 1, "narration": "<script>alert(1)</script>", "screenshot": "J-MGR-01/step-001.png",
                "elapsed": 0.2, "clicks": 0}
        html = render_report({"id": "run", "journeys": [
            {"id": "J-MGR-01", "viewport": "desktop", "verdict": "COMPLETE", "steps": [step]}
        ]})
        self.assertIn("J-MGR-01/step-001.png", html)
        self.assertIn("&lt;script&gt;", html)
        self.assertNotIn("<script>", html)

    def test_runner_blocked_requests_are_not_app_defects(self):
        browser = Browser(MagicMock(), "http://localhost:9090", "http://localhost:8080", None, 1)

        def route(url, method="GET"):
            entry = MagicMock()
            entry.request.url, entry.request.method = url, method
            browser.route(entry)
            return entry

        route("https://fonts.gstatic.com/s/roboto.woff2").continue_.assert_called_once()
        route("https://fonts.gstatic.com/s/roboto.woff2", "POST").abort.assert_called_once()
        blocked = "https://accounts.google.com/gsi/client"
        route(blocked).abort.assert_called_once()
        browser.request_failed(MagicMock(url=blocked, failure="net::ERR_FAILED"))
        for url in (blocked, "http://localhost:8080/api"):
            browser.console_message(MagicMock(type="error", text=url, location={"url": url}))
        self.assertEqual(browser.network, [])
        self.assertEqual(browser.console, ["http://localhost:8080/api"])

    def test_host_guards_reject_remote_origins(self):
        self.assertEqual(local_origin("http://127.0.0.1:9090"), ("http", "127.0.0.1", 9090))
        for url in ("http://localhost.example.com", "http://localhost@example.com", "file:///tmp/file", "https://example.com"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                local_origin(url)
