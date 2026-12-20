"""Self-tests for the e2e page guard's 4xx allow-list (e2e/support/client_errors.py, #1363)."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

E2E = Path(__file__).resolve().parents[2] / "e2e"
sys.path.insert(0, str(E2E))

from support.client_errors import body_excerpt, is_allowed, is_step_up_body, parse_allowances  # noqa: E402


def marker(*args, **kwargs):
    return SimpleNamespace(args=args, kwargs=kwargs)


URL = "http://127.0.0.1:8220/api/v1/units"


class ClientErrorAllowanceTests(unittest.TestCase):
    def test_nothing_allowed_by_default(self) -> None:
        self.assertFalse(is_allowed(parse_allowances([]), 404, "GET", URL))

    def test_global_app_probes_are_allowed_but_only_exactly(self) -> None:
        self.assertTrue(is_allowed([], 404, "GET", "http://localhost:8220/api/v1/dev/users"))
        self.assertFalse(is_allowed([], 401, "POST", "http://localhost:8220/api/v1/auth/refresh"))
        self.assertFalse(is_allowed([], 401, "GET", "http://localhost:8220/api/v1/saas/sites"))
        self.assertFalse(is_allowed([], 401, "GET", "http://localhost:8220/api/v1/saas/stats"))
        self.assertFalse(is_allowed([], 401, "GET", "http://localhost:8220/api/v1/site-admin/units"))
        self.assertFalse(is_allowed([], 404, "GET", "http://localhost:8220/api/v1/dev/users/7"))
        self.assertFalse(is_allowed([], 400, "GET", "http://localhost:8220/api/v1/dev/users"))

    def test_status_code_allows_any_url(self) -> None:
        allow = parse_allowances([marker(409)])
        self.assertTrue(is_allowed(allow, 409, "POST", URL))
        self.assertFalse(is_allowed(allow, 404, "POST", URL))

    def test_url_narrows_status_code(self) -> None:
        allow = parse_allowances([marker(409, url=r"/units$")])
        self.assertTrue(is_allowed(allow, 409, "POST", URL))
        self.assertFalse(is_allowed(allow, 409, "POST", URL + "/7/archive"))

    def test_pattern_matches_status_method_and_url(self) -> None:
        allow = parse_allowances([marker(r"^422 POST .*/units$")])
        self.assertTrue(is_allowed(allow, 422, "POST", URL))
        self.assertFalse(is_allowed(allow, 422, "PUT", URL))

    def test_multiple_markers_combine(self) -> None:
        allow = parse_allowances([marker(401), marker(409, 422)])
        self.assertTrue(all(is_allowed(allow, c, "GET", URL) for c in (401, 409, 422)))

    def test_invalid_markers_are_rejected(self) -> None:
        for bad in (marker(), marker(500), marker(True), marker(409.5), marker(r"^409", url="x"), marker(409, foo=1)):
            with self.assertRaises(ValueError, msg=str(bad)):
                parse_allowances([bad])


class ErrorBodyTests(unittest.TestCase):
    def test_step_up_matches_the_error_code_exactly(self) -> None:
        self.assertTrue(is_step_up_body('{"error":{"code":"STEP_UP_REQUIRED","message":"x"}}'))
        self.assertFalse(is_step_up_body('{"error":{"code":"NOT_STEP_UP_REQUIRED_AT_ALL"}}'))
        self.assertFalse(is_step_up_body('{"error":{"code":"CONFLICT","message":"STEP_UP_REQUIRED"}}'))
        self.assertFalse(is_step_up_body("STEP_UP_REQUIRED"))
        self.assertFalse(is_step_up_body('{"error":"STEP_UP_REQUIRED"}'))

    def test_excerpt_keeps_only_code_and_message(self) -> None:
        text = '{"error":{"code":"CONFLICT","message":"Too low","trace_id":"t","email":"a@b.c"},"x":"secret"}'
        self.assertEqual(body_excerpt(text), "CONFLICT: Too low")

    def test_excerpt_never_echoes_non_json_text(self) -> None:
        self.assertEqual(body_excerpt("owner a@b.c failed"), "<non-JSON error body>")
        self.assertEqual(body_excerpt('{"detail":"a@b.c"}'), "<non-JSON error body>")


if __name__ == "__main__":
    unittest.main()
