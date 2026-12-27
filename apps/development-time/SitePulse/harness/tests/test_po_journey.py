from decimal import Decimal
import json
from types import SimpleNamespace
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import MagicMock, patch


SITEPULSE = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(SITEPULSE / "scripts"))

import po_journey_run
from po_journey.browser import Browser, local_origin
from po_journey.claude import BudgetExceeded, Claude, RunBudget
from po_journey.charter import load_rubric, parse_charter, read_yaml
from po_journey.report import amounts, execution, judgments, render_report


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

    def test_execution_needs_a_line_holding_the_expected_amount(self):
        self.data["success"] = [{"screen": "Overview", "text": "Total\nDebt", "amount": "12.30"}]
        charter = parse_charter(self.data, self.scenarios)
        steps = [{"tree": "Overview\nTotal\nDebt ₺12,30", "console": [], "network": []}]
        result = execution(charter, steps, {}, {"status": "GREEN"})
        self.assertTrue(result["checks"][0]["reached"])
        self.assertFalse(result["checks"][0]["matched"])

    def test_amounts_read_a_sign_before_the_currency_symbol(self):
        self.assertEqual(amounts("Balance -₺12,30"), {Decimal("-12.30")})
        self.assertEqual(amounts("Balance -₺12"), {Decimal("-12")})
        self.assertEqual(amounts("Balance - ₺12,30"), {Decimal("12.30")})

    def test_failed_ledger_check_stays_with_its_journey(self):
        charter = parse_charter(self.data, self.scenarios)
        args = MagicMock(api_url="http://localhost:8080", db_name="sitepulse")
        manifest = {"site_id": 1, "reference_clock": "2026-01-01"}
        with tempfile.TemporaryDirectory() as run_dir, \
                patch.object(po_journey_run, "Claude") as claude, \
                patch.object(po_journey_run, "workbench", side_effect=[manifest, {"date": "2026-01-01"}]), \
                patch.object(po_journey_run, "persona_account"), \
                patch.object(po_journey_run, "Browser"), \
                patch.object(po_journey_run, "walk"), \
                patch.object(po_journey_run, "score", return_value={}), \
                patch.object(po_journey_run, "LedgerHealthChecker") as checker:
            claude.return_value.tokens = 0
            checker.return_value.check.side_effect = RuntimeError("database gone")
            result = po_journey_run.run_journey(MagicMock(), args, charter, "desktop", Path(run_dir), {})
        self.assertEqual(result["verdict"], "ERROR")
        self.assertIn("database gone", result["detail"])

    def test_judgments_drop_bad_evidence_and_flag_instability(self):
        first = {"clarity": {"score": 2, "step": 1, "reason": "Unclear"}, "copy": {"score": 1, "step": 9}}
        second = {"clarity": {"score": 4, "step": 1, "reason": "Clear"}}
        result = judgments([first, second], {"clarity", "copy"}, {1})
        self.assertEqual(result["score"], 50)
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

    def test_run_budget_is_shared_across_journeys(self):
        budget = RunBudget(10)
        first = Claude(None, None, 100, 60, budget)
        second = Claude(None, None, 100, 60, budget)
        response = SimpleNamespace(returncode=0, stdout=json.dumps({
            "usage": {"input_tokens": 3, "output_tokens": 2},
            "structured_output": {"action": "finish"},
        }))
        with patch("po_journey.claude.subprocess.run", return_value=response) as run:
            first.call("sonnet", "", {})
            second.call("sonnet", "", {})
            with self.assertRaises(BudgetExceeded):
                first.call("sonnet", "", {})
            self.assertEqual(run.call_count, 2)
        self.assertEqual(budget.used, 10)
        self.assertEqual(first.tokens, 5)
        self.assertEqual(second.tokens, 5)

    def test_run_budget_overrun_is_recorded(self):
        budget = RunBudget(4)
        with self.assertRaises(BudgetExceeded):
            budget.charge(5)
        self.assertEqual(budget.used, 5)
        with self.assertRaises(BudgetExceeded):
            budget.check()

    def test_interactive_takeover_and_return(self):
        browser = Browser(MagicMock(), "http://localhost:9090", "http://localhost:8080", None, 2, interactive=True)
        replies = iter(["t", ""])
        def read(_prompt):
            response = next(replies)
            if browser.taking_over:
                browser.manual_click(None)
            return response
        self.assertEqual(po_journey_run.interactive_checkpoint(browser, read), "observe")
        self.assertFalse(browser.taking_over)
        self.assertEqual(browser.clicks, 1)
        browser.manual_click(None)
        self.assertEqual(browser.clicks, 1)
        self.assertEqual(po_journey_run.interactive_checkpoint(browser, lambda _: "f"), "finish")

    def test_takeover_drains_queued_agent_clicks_before_counting(self):
        browser = Browser(MagicMock(), "http://localhost:9090", "http://localhost:8080", None, 2, interactive=True)
        browser.page.wait_for_timeout.side_effect = lambda _: browser.manual_click(None)
        browser.begin_takeover()
        self.assertEqual(browser.clicks, 0)
        browser.end_takeover()
        self.assertEqual(browser.clicks, 1)

    def test_takeovers_do_not_consume_agent_action_attempts(self):
        from time import monotonic

        browser = MagicMock()
        browser.capture.return_value = {"tabs": [], "tree": ""}
        claude = MagicMock(deadline=monotonic() + 60)
        claude.call.return_value = {"action": "finish"}
        charter = MagicMock(clicks=1)
        with patch.object(po_journey_run, "interactive_checkpoint", side_effect=["observe"] * 12 + ["continue"]):
            po_journey_run.walk(claude, browser, charter, interactive=True)
        self.assertEqual(claude.call.call_count, 1)

    def test_interactive_takeover_enforces_click_budget_on_return(self):
        browser = Browser(MagicMock(), "http://localhost:9090", "http://localhost:8080", None, 1, interactive=True)
        browser.begin_takeover()
        browser.manual_click(None)
        browser.manual_click(None)
        with self.assertRaises(BudgetExceeded):
            browser.end_takeover()
        self.assertFalse(browser.taking_over)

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
