"""Unit tests for the PM Workbench Web UI (pm_workbench_web.py).

Covers the Workbench HTTP API a Product Manager drives from the browser:
  - GET  /api/presets  scenario gallery grouped into packs A-F
  - GET  /api/active   active-scenario cheat sheet (null when idle)
  - POST /api/seed     one-click scenario preparation plus clock pinning
  - POST /api/reset    re-provision the active preset
  - GET  /, /healthz   the single-page UI and a liveness probe

Error handling is covered too: unknown presets, malformed or oversized
bodies, method mismatches, unknown paths, seeding failures and clock failures.

Seeding and clock control are injected, so nothing here needs a backend,
PostgreSQL or a browser.
"""
from __future__ import annotations

import io
import json
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from decimal import Decimal
from pathlib import Path
from typing import Any
from unittest import mock

BASE_DIR = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = BASE_DIR / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import pm_ledger_health as health
import pm_workbench as wb
import pm_workbench_web as web
from pm_scenarios import EXPECTED_UNIT_BALANCES, REFERENCE_CLOCKS

F5_MANIFEST: dict[str, Any] = {
    "preset": "F5",
    "site_id": "4242",
    "site_name": "PM Workbench F5",
    "reference_clock": "2026-11-19",
    "expected_site_totals": {
        "units": 7,
        "overdue": Decimal("4567.50"),
        "advance": Decimal("0.00"),
        "total_overdue": "4567.50",
        "total_advance": "0.00",
        "sites": 1,
    },
    "unit_by_unit_expected_balances": [
        {
            "unit_number": 2,
            "unit": "A-2",
            "house_type": "Flat",
            "amount_due": "1522.50",
            "advance_balance": "0.00",
            "is_paid": False,
        }
    ],
    "personas": [
        {
            "role": "SITE_MANAGER",
            "name": "Journey Manager",
            "unit": None,
            "email": "manager@example.test",
            "password": "E2E-Manager-1",
        }
    ],
    "pm_checklist": ["Open the dues ledger", "Verify A-2 is overdue"],
}


class FakeSeedResult:
    """Minimal stand-in for ``pm_scenarios.seeder.SeedResult``."""

    def __init__(self, manifest: dict[str, Any]) -> None:
        outer = self

        class _Manifest:
            def to_dict(inner_self) -> dict[str, Any]:
                return dict(outer._manifest)

        self._manifest = manifest
        self.manifest = _Manifest()


class Harness:
    """Runs the UI server on an ephemeral port for one test."""

    def __init__(
        self,
        *,
        seed_manifests: dict[str, dict[str, Any]] | None = None,
        seed_error: Exception | None = None,
        reset_db_error: Exception | None = None,
        clock_error: Exception | None = None,
        clock_action_fn: Callable[[dict[str, Any]], Any] | None = None,
        health_error: Exception | None = None,
        health_report: Any = None,
        state_path: Path | None = None,
        web_url: str = web.DEFAULT_WEB_URL,
        backend_log_path: Path | None = None,
    ) -> None:
        self.seed_calls: list[str] = []
        self.reset_db_calls: int = 0
        self.clock_calls: list[str] = []
        self.clock_action_calls: list[dict[str, Any]] = []
        self.health_calls: list[str] = []
        self.bundle_calls: list[dict[str, Any]] = []
        self._health_error = health_error
        self._health_report = health_report
        self._seed_error = seed_error
        self._reset_db_error = reset_db_error
        self._clock_error = clock_error
        self._manifests = seed_manifests or {}

        def seed_fn(preset: str) -> FakeSeedResult:
            self.seed_calls.append(preset)
            if self._seed_error is not None:
                raise self._seed_error
            manifest = dict(F5_MANIFEST)
            manifest.update(self._manifests.get(preset, {}))
            manifest["preset"] = preset
            return FakeSeedResult(manifest)

        def clock_fn(reference_date: str) -> dict[str, Any]:
            self.clock_calls.append(reference_date)
            if self._clock_error is not None:
                raise self._clock_error
            return {"action": "set_date", "date": reference_date, "status": "ok"}

        def default_clock_action_fn(payload: dict[str, Any]) -> dict[str, Any]:
            self.clock_action_calls.append(payload)
            action = payload.get("action")
            if action == "get":
                return {
                    "action": "current",
                    "date": "2026-11-19",
                    "time": "00:00:00",
                    "iso": "2026-11-19T00:00:00+03:00",
                    "timezone": "Europe/Istanbul",
                }
            if action == "tick":
                return {
                    "action": "ticked",
                    "date": payload.get("date", "2026-11-19"),
                    "report": {
                        "date": payload.get("date", "2026-11-19"),
                        "accrued_sites": 1,
                        "accrued_liabilities": 7,
                        "late_fee_liabilities": 2,
                        "aging_rows": 1,
                        "reminders_sent": 0,
                    },
                }
            if action == "set_date":
                return {"action": "date_set", "date": payload["date"]}
            if action == "advance_to":
                return {"action": "advanced", "date": payload["date"]}
            return {"action": action, "status": "ok"}

        def health_fn(site_id: str) -> Any:
            self.health_calls.append(site_id)
            if self._health_error is not None:
                raise self._health_error
            if self._health_report is not None:
                return self._health_report
            return health.LedgerHealthChecker(sql_fn=lambda _sql: "").check(site_id)

        def bundle_fn(site_id: str, **kwargs: Any) -> str:
            self.bundle_calls.append({"site_id": site_id, **kwargs})
            if self._health_error is not None:
                raise self._health_error
            report = health.LedgerHealthChecker(sql_fn=lambda _sql: "").check(site_id)
            return health.render_bug_bundle(report, **kwargs)

        def reset_db_fn() -> dict[str, Any]:
            self.reset_db_calls += 1
            if self._reset_db_error is not None:
                raise self._reset_db_error
            return {"status": "SUCCESS", "sites_count": 0, "users_count": 1, "units_count": 0, "dues_count": 0}

        self._tmpdir = tempfile.TemporaryDirectory()
        self.backend_log_path = backend_log_path or Path(self._tmpdir.name) / "backend.log"
        self.service = web.WorkbenchService(
            seed_fn=seed_fn,
            reset_db_fn=reset_db_fn,
            clock_fn=clock_fn,
            clock_action_fn=clock_action_fn or default_clock_action_fn,
            health_fn=health_fn,
            bundle_fn=bundle_fn,
            state_path=state_path or Path(self._tmpdir.name) / "active.json",
            web_url=web_url,
            backend_log_path=self.backend_log_path,
        )
        self.server = web.create_server(self.service, host="127.0.0.1", port=0)
        self.port = self.server.server_address[1]
        self._thread = threading.Thread(
            target=self.server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True
        )

    def __enter__(self) -> "Harness":
        self._thread.start()
        return self

    def __exit__(self, *_exc: Any) -> None:
        self.server.shutdown()
        self.server.server_close()
        self._thread.join(timeout=5)
        self._tmpdir.cleanup()

    def url(self, path: str) -> str:
        return f"http://127.0.0.1:{self.port}{path}"

    def request(
        self,
        path: str,
        *,
        method: str = "GET",
        body: Any = None,
        raw_body: bytes | None = None,
        headers: dict[str, str] | None = None,
    ) -> tuple[int, dict[str, str], bytes]:
        payload = raw_body
        request_headers = dict(headers or {})
        if payload is None and body is not None:
            payload = json.dumps(body).encode("utf-8")
            request_headers.setdefault("Content-Type", "application/json")
        request = urllib.request.Request(
            self.url(path), data=payload, headers=request_headers, method=method
        )
        try:
            with urllib.request.urlopen(request, timeout=10) as response:
                return response.status, dict(response.headers), response.read()
        except urllib.error.HTTPError as err:
            try:
                return err.code, dict(err.headers), err.read()
            finally:
                err.close()

    def json(self, path: str, **kwargs: Any) -> tuple[int, dict[str, Any]]:
        status, _headers, raw = self.request(path, **kwargs)
        return status, json.loads(raw.decode("utf-8"))


class PresetGalleryTests(unittest.TestCase):
    """GET /api/presets exposes the full scenario catalogue."""

    def test_gallery_groups_presets_into_six_packs(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/presets")
        self.assertEqual(status, 200)
        self.assertEqual([pack["id"] for pack in payload["packs"]], ["A", "B", "C", "D", "E", "F"])

    def test_gallery_lists_every_seedable_preset_once(self) -> None:
        with Harness() as harness:
            _status, payload = harness.json("/api/presets")
        listed = [entry["preset"] for pack in payload["packs"] for entry in pack["presets"]]
        self.assertEqual(len(listed), len(set(listed)))
        self.assertEqual(
            sorted(listed),
            sorted(
                [
                    "F0",
                    "F1",
                    "F2",
                    "F3",
                    "F4",
                    "F5",
                    "F6",
                    "F7",
                    "F8_CAPITAL",
                    "F9_RECON",
                    "F10_GOVERNANCE",
                ]
            ),
        )

    def test_gallery_entries_carry_clock_units_and_checklist(self) -> None:
        with Harness() as harness:
            _status, payload = harness.json("/api/presets")
        entries = {entry["preset"]: entry for pack in payload["packs"] for entry in pack["presets"]}
        f5 = entries["F5"]
        self.assertEqual(f5["reference_clock"], REFERENCE_CLOCKS["F5"])
        self.assertEqual(f5["unit_count"], len(EXPECTED_UNIT_BALANCES["F5"]))
        self.assertTrue(f5["checklist"])
        self.assertTrue(f5["label"])
        self.assertTrue(f5["summary"])

    def test_gallery_money_values_are_exact_strings(self) -> None:
        with Harness() as harness:
            _status, payload = harness.json("/api/presets")
        for pack in payload["packs"]:
            for entry in pack["presets"]:
                for key, value in entry["expected_site_totals"].items():
                    self.assertNotIsInstance(
                        value, float, f"{entry['preset']}.{key} must not be a float"
                    )
                for unit in EXPECTED_UNIT_BALANCES[entry["preset"]]:
                    self.assertIsInstance(unit["amount_due"], str)

    def test_gallery_advertises_aliases(self) -> None:
        with Harness() as harness:
            _status, payload = harness.json("/api/presets")
        entries = {entry["preset"]: entry for pack in payload["packs"] for entry in pack["presets"]}
        self.assertIn("F8", entries["F8_CAPITAL"]["aliases"])
        self.assertIn("F9", entries["F9_RECON"]["aliases"])
        self.assertIn("F10", entries["F10_GOVERNANCE"]["aliases"])


class ActiveScenarioTests(unittest.TestCase):
    """GET /api/active reports the cheat sheet, or null when idle."""

    def test_idle_workbench_reports_no_active_scenario(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/active")
        self.assertEqual(status, 200)
        self.assertIsNone(payload["active"])

    def test_seeded_scenario_is_reported_with_cheat_sheet_fields(self) -> None:
        with Harness() as harness:
            harness.json("/api/seed", method="POST", body={"preset": "F5"})
            status, payload = harness.json("/api/active")
        self.assertEqual(status, 200)
        active = payload["active"]
        self.assertEqual(active["preset"], "F5")
        self.assertEqual(active["site_id"], "4242")
        self.assertEqual(active["site_name"], "PM Workbench F5")
        self.assertEqual(active["clock"]["status"], "SET")
        self.assertEqual(active["clock"]["reference_date"], "2026-11-19")
        self.assertEqual(active["expected_site_totals"]["overdue"], "4567.50")
        self.assertEqual(active["unit_by_unit_expected_balances"][0]["unit"], "A-2")
        self.assertEqual(active["personas"][0]["email"], "manager@example.test")
        self.assertEqual(active["pm_checklist"][0], "Open the dues ledger")


class SeedEndpointTests(unittest.TestCase):
    """POST /api/seed prepares a preset and pins the simulated clock."""

    def test_seed_returns_the_new_cheat_sheet(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/seed", method="POST", body={"preset": "F5"})
        self.assertEqual(status, 200)
        self.assertEqual(payload["preset"], "F5")
        self.assertEqual(payload["expected_site_totals"]["overdue"], "4567.50")

    def test_seed_pins_the_reference_clock_exactly_once(self) -> None:
        with Harness() as harness:
            harness.json("/api/seed", method="POST", body={"preset": "F5"})
            self.assertEqual(harness.seed_calls, ["F5"])
            self.assertEqual(harness.clock_calls, [REFERENCE_CLOCKS["F5"]])

    def test_seed_accepts_lowercase_and_aliases(self) -> None:
        with Harness() as harness:
            status, lowercase = harness.json("/api/seed", method="POST", body={"preset": " f6 "})
            status_alias, alias = harness.json("/api/seed", method="POST", body={"preset": "F8"})
        self.assertEqual(status, 200)
        self.assertEqual(lowercase["preset"], "F6")
        self.assertEqual(status_alias, 200)
        self.assertEqual(alias["preset"], "F8_CAPITAL")
        self.assertEqual(harness.clock_calls, [REFERENCE_CLOCKS["F6"], REFERENCE_CLOCKS["F8_CAPITAL"]])

    def test_seed_rejects_unknown_preset(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/seed", method="POST", body={"preset": "F99"})
            self.assertEqual(status, 400)
            self.assertIn("Unknown preset", payload["error"])
            self.assertEqual(harness.seed_calls, [])

    def test_seed_rejects_missing_preset(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/seed", method="POST", body={})
        self.assertEqual(status, 400)
        self.assertIn("preset name is required", payload["error"])

    def test_seed_rejects_non_string_preset(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/seed", method="POST", body={"preset": 5})
        self.assertEqual(status, 400)
        self.assertIn("preset name is required", payload["error"])

    def test_seed_rejects_malformed_json(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/seed",
                method="POST",
                raw_body=b"{not json",
                headers={"Content-Type": "application/json"},
            )
        self.assertEqual(status, 400)
        self.assertIn("valid JSON", payload["error"])

    def test_seed_rejects_non_object_json(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/seed",
                method="POST",
                raw_body=b'["F5"]',
                headers={"Content-Type": "application/json"},
            )
        self.assertEqual(status, 400)
        self.assertIn("JSON object", payload["error"])

    def test_seed_rejects_oversized_body(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/seed",
                method="POST",
                raw_body=b"{}",
                headers={
                    "Content-Type": "application/json",
                    "Content-Length": str(web.MAX_REQUEST_BYTES + 1),
                },
            )
        self.assertEqual(status, 413)
        self.assertIn("exceeds", payload["error"])

    def test_seed_reports_seeding_failure_as_bad_gateway(self) -> None:
        with Harness(seed_error=RuntimeError("database is down")) as harness:
            status, payload = harness.json("/api/seed", method="POST", body={"preset": "F5"})
        self.assertEqual(status, 502)
        self.assertIn("Seeding F5 failed", payload["error"])

    def test_clock_failure_still_returns_the_scenario_with_a_warning(self) -> None:
        with Harness(clock_error=RuntimeError("clock route missing")) as harness:
            status, payload = harness.json("/api/seed", method="POST", body={"preset": "F5"})
        self.assertEqual(status, 200)
        self.assertEqual(payload["preset"], "F5")
        self.assertEqual(payload["clock"]["status"], "FAILED")
        self.assertIn("clock route missing", payload["clock"]["error"])

    def test_seed_without_content_length_defaults_to_empty_body(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/seed",
                method="POST",
                raw_body=b"",
                headers={"Content-Type": "application/json"},
            )
        self.assertEqual(status, 400)
        self.assertIn("preset name is required", payload["error"])


class ResetEndpointTests(unittest.TestCase):
    """POST /api/reset re-provisions the active preset."""

    def test_reset_without_active_scenario_conflicts(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/reset", method="POST", body={})
        self.assertEqual(status, 409)
        self.assertIn("nothing to reset", payload["error"])

    def test_reset_reseeds_the_active_preset(self) -> None:
        with Harness(seed_manifests={"F6": {"site_name": "Reset F6"}}) as harness:
            harness.json("/api/seed", method="POST", body={"preset": "F6"})
            status, payload = harness.json("/api/reset", method="POST", body={})
            self.assertEqual(status, 200)
            self.assertEqual(payload["preset"], "F6")
            self.assertEqual(payload["site_name"], "Reset F6")
            self.assertEqual(harness.seed_calls, ["F6", "F6"])
            self.assertEqual(harness.clock_calls, [REFERENCE_CLOCKS["F6"], REFERENCE_CLOCKS["F6"]])


class ResetDbEndpointTests(unittest.TestCase):
    """POST /api/reset-db clears the database to initial SaaS-admin-only state."""

    def test_reset_db_works_when_no_scenario_is_active(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/reset-db", method="POST", body={})
            self.assertEqual(status, 200)
            self.assertEqual(payload["status"], "SUCCESS")
            self.assertIsNone(payload["active"])
            self.assertEqual(harness.reset_db_calls, 1)

    def test_reset_db_clears_active_scenario_and_state_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            state_path = Path(tmpdir) / "active.json"
            with Harness(state_path=state_path) as harness:
                harness.json("/api/seed", method="POST", body={"preset": "F5"})
                self.assertTrue(state_path.is_file())
                status, payload = harness.json("/api/reset-db", method="POST", body={})
                self.assertEqual(status, 200)
                self.assertIsNone(payload["active"])
                self.assertFalse(state_path.exists())
                _, active_payload = harness.json("/api/active")
                self.assertIsNone(active_payload["active"])

    def test_reset_db_reports_failure_as_bad_gateway(self) -> None:
        with Harness(reset_db_error=RuntimeError("backend down")) as harness:
            status, payload = harness.json("/api/reset-db", method="POST", body={})
            self.assertEqual(status, 502)
            self.assertIn("backend down", payload["error"])

    def test_get_on_reset_db_reports_method_not_allowed(self) -> None:
        with Harness() as harness:
            status, headers, _ = harness.request("/api/reset-db")
            self.assertEqual(status, 405)
            self.assertEqual(headers["Allow"], "POST")


class ResetDbBackendTests(unittest.TestCase):
    """Exercise the backend adapter using a fake HTTP transport."""

    def test_reset_reauthenticates_after_401_and_after_bootstrap(self) -> None:
        from pm_scenarios import seeder

        class Response:
            def __enter__(self) -> "Response":
                return self

            def __exit__(self, *_args: Any) -> None:
                return None

            def read(self) -> bytes:
                return b'{"status":"SUCCESS"}'

        test_case = self

        class FakeApiClient:
            login_count = 0

            def __init__(self, base_url: str) -> None:
                self.base_url = base_url

            def login(self, _email: str, _password: str) -> dict[str, Any]:
                FakeApiClient.login_count += 1
                requires_password_change = FakeApiClient.login_count == 3
                tokens = ("old-token", "retry-token", "fresh-admin-token", "fixed-admin-token")
                test_case.assertLessEqual(
                    FakeApiClient.login_count,
                    len(tokens),
                    "unexpected additional SaaS admin login during reset",
                )
                return {
                    "token": tokens[FakeApiClient.login_count - 1],
                    "user": {"must_change_password": requires_password_change},
                }

        class FakePsqlRunner:
            sql_calls: list[str] = []

            def __init__(self, db_name: str) -> None:
                self.db_name = db_name

            def run(self, sql: str) -> str:
                FakePsqlRunner.sql_calls.append(sql)
                return ""

        FakeApiClient.login_count = 0
        FakePsqlRunner.sql_calls.clear()

        requests: list[urllib.request.Request] = []

        def urlopen(request: urllib.request.Request, *, timeout: int) -> Response:
            self.assertEqual(timeout, 60)
            requests.append(request)
            if len(requests) == 1:
                raise urllib.error.HTTPError(
                    request.full_url, 401, "unauthorized", {}, io.BytesIO(b"expired")
                )
            return Response()

        service = web.WorkbenchService(skip_reload=True)
        with mock.patch.object(seeder, "ApiClient", FakeApiClient), mock.patch.object(
            seeder, "PsqlRunner", FakePsqlRunner
        ), mock.patch.object(web.urllib.request, "urlopen", side_effect=urlopen):
            result = service._reset_db_with_backend()

        self.assertEqual(result, {"status": "SUCCESS"})
        self.assertEqual(FakeApiClient.login_count, 4)
        self.assertEqual(len(FakePsqlRunner.sql_calls), 1)
        self.assertIn("must_change_password = FALSE", FakePsqlRunner.sql_calls[0])
        self.assertEqual(service._cached_saas["user"]["must_change_password"], False)
        self.assertEqual(service._cached_saas["token"], "fixed-admin-token")
        self.assertEqual(len(requests), 2)
        self.assertEqual(requests[0].get_header("Authorization"), "Bearer old-token")
        self.assertEqual(requests[1].get_header("Authorization"), "Bearer retry-token")

    def test_reset_maps_http_and_network_errors(self) -> None:
        service = web.WorkbenchService(skip_reload=True)
        with mock.patch.object(service, "_ensure_saas_session", return_value={"token": "token"}):
            http_error = urllib.error.HTTPError(
                "http://backend/api/v1/system/fresh-start", 503, "unavailable", {}, io.BytesIO(b"offline")
            )
            with mock.patch.object(web.urllib.request, "urlopen", side_effect=http_error):
                with self.assertRaisesRegex(web.ResetDbFailedError, "HTTP 503: offline"):
                    service._reset_db_with_backend()

            with mock.patch.object(
                web.urllib.request, "urlopen", side_effect=urllib.error.URLError("connection refused")
            ):
                with self.assertRaisesRegex(web.ResetDbFailedError, "Could not reach backend"):
                    service._reset_db_with_backend()


class StatePersistenceTests(unittest.TestCase):
    """The active scenario survives a Workbench restart."""

    def test_active_scenario_is_restored_from_the_state_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            state_path = Path(tmpdir) / "active.json"
            with Harness(state_path=state_path) as harness:
                harness.json("/api/seed", method="POST", body={"preset": "F5"})
            self.assertTrue(state_path.is_file())

            restored = web.WorkbenchService(
                seed_fn=lambda preset: FakeSeedResult(F5_MANIFEST),
                clock_fn=lambda date: {},
                state_path=state_path,
            )
            active = restored.active()
            self.assertIsNotNone(active)
            assert active is not None
            self.assertEqual(active.preset, "F5")
            self.assertEqual(active.manifest["site_name"], "PM Workbench F5")

    def test_corrupt_state_file_is_ignored(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            state_path = Path(tmpdir) / "active.json"
            state_path.write_text("{corrupt", encoding="utf-8")
            service = web.WorkbenchService(
                seed_fn=lambda preset: FakeSeedResult(F5_MANIFEST),
                clock_fn=lambda date: {},
                state_path=state_path,
            )
            with self.assertLogs(web.LOGGER, level="WARNING") as records:
                self.assertIsNone(service.active())
            self.assertIn("unreadable workbench state file", records.output[0])

    def test_malformed_state_payload_is_ignored(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            state_path = Path(tmpdir) / "active.json"
            state_path.write_text(json.dumps({"unexpected": True}), encoding="utf-8")
            service = web.WorkbenchService(
                seed_fn=lambda preset: FakeSeedResult(F5_MANIFEST),
                clock_fn=lambda date: {},
                state_path=state_path,
            )
            with self.assertLogs(web.LOGGER, level="WARNING") as records:
                self.assertIsNone(service.active())
            self.assertIn("malformed workbench state file", records.output[0])


class RoutingTests(unittest.TestCase):
    """Paths, methods and the served HTML."""

    def test_root_serves_the_single_page_ui(self) -> None:
        with Harness() as harness:
            status, headers, raw = harness.request("/")
        body = raw.decode("utf-8")
        self.assertEqual(status, 200)
        self.assertIn("text/html", headers["Content-Type"])
        self.assertIn("SitePulse PM Workbench", body)
        self.assertIn("/api/presets", body)
        self.assertIn("/api/seed", body)
        self.assertIn("/api/reset", body)
        self.assertIn("/api/reset-db", body)
        self.assertIn("Reset Current Scenario", body)
        self.assertIn("Reset DB (SaaS Admin Only)", body)
        self.assertIn("window.confirm(\"This permanently deletes all sites, units, residents, and dues. Continue?\")", body)
        self.assertIn("Scenario gallery", body)
        self.assertIn("/api/ledger-health", body)
        self.assertIn("/api/bug-bundle", body)
        self.assertIn("Verify Ledger Health", body)
        self.assertIn("Export Bug Bundle", body)

    def test_healthz_reports_ok(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/healthz")
        self.assertEqual(status, 200)
        self.assertEqual(payload["status"], "ok")

    def test_unknown_path_returns_not_found(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/nope")
        self.assertEqual(status, 404)
        self.assertIn("Unknown path", payload["error"])

    def test_get_on_post_route_reports_method_not_allowed(self) -> None:
        with Harness() as harness:
            status, headers, raw = harness.request("/api/seed")
        self.assertEqual(status, 405)
        self.assertEqual(headers["Allow"], "POST")
        self.assertIn("not supported", json.loads(raw.decode("utf-8"))["error"])

    def test_post_on_get_route_reports_method_not_allowed(self) -> None:
        with Harness() as harness:
            status, headers, raw = harness.request("/api/presets", method="POST", body={})
        self.assertEqual(status, 405)
        self.assertEqual(headers["Allow"], "GET")

    def test_trailing_slash_is_tolerated(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/presets/")
        self.assertEqual(status, 200)
        self.assertIn("packs", payload)


class SameOriginGuardrailTests(unittest.TestCase):
    """A browser page from another origin or a rebinding host cannot drive the UI."""

    def test_seed_rejects_text_plain_post(self) -> None:
        # A CORS "simple request" can send text/plain without a preflight; the
        # UI only ever sends application/json, so this must not seed.
        with Harness() as harness:
            status, headers, raw = harness.request(
                "/api/seed",
                method="POST",
                raw_body=b'{"preset": "F5"}',
                headers={"Content-Type": "text/plain"},
            )
            seeded = list(harness.seed_calls)
        self.assertEqual(status, 415)
        self.assertIn("application/json", json.loads(raw.decode("utf-8"))["error"])
        self.assertEqual(seeded, [])

    def test_reset_rejects_missing_content_type(self) -> None:
        with Harness() as harness:
            status, _headers, _raw = harness.request("/api/reset", method="POST", raw_body=b"")
        self.assertEqual(status, 415)

    def test_seed_rejects_a_foreign_origin(self) -> None:
        with Harness() as harness:
            status, _headers, raw = harness.request(
                "/api/seed",
                method="POST",
                body={"preset": "F5"},
                headers={"Origin": "https://evil.example"},
            )
            seeded = list(harness.seed_calls)
        self.assertEqual(status, 403)
        self.assertIn("Cross-origin", json.loads(raw.decode("utf-8"))["error"])
        self.assertEqual(seeded, [])

    def test_seed_rejects_another_local_port_as_origin(self) -> None:
        # Another loopback dev server is not this workbench's origin.
        with Harness() as harness:
            status, _headers, _raw = harness.request(
                "/api/seed",
                method="POST",
                body={"preset": "F5"},
                headers={"Origin": "http://localhost:3000"},
            )
            seeded = list(harness.seed_calls)
        self.assertEqual(status, 403)
        self.assertEqual(seeded, [])

    def test_seed_rejects_an_origin_without_a_port(self) -> None:
        with Harness() as harness:
            status, _headers, _raw = harness.request(
                "/api/seed",
                method="POST",
                body={"preset": "F5"},
                headers={"Origin": "http://localhost"},
            )
            seeded = list(harness.seed_calls)
        self.assertEqual(status, 403)
        self.assertEqual(seeded, [])

    def test_get_rejects_a_foreign_host_header(self) -> None:
        # DNS rebinding: the page's own hostname resolves to 127.0.0.1, so a
        # non-loopback Host header must not be trusted.
        with Harness() as harness:
            status, _headers, raw = harness.request(
                "/api/active", headers={"Host": "rebind.evil.example"}
            )
        self.assertEqual(status, 403)
        self.assertIn("loopback Host", json.loads(raw.decode("utf-8"))["error"])

    def test_own_origin_and_json_content_type_still_work(self) -> None:
        # Exactly what pm_workbench_ui.html sends from the served page.
        with Harness() as harness:
            status, payload = harness.json(
                "/api/seed",
                method="POST",
                body={"preset": "F5"},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 200)
        self.assertEqual(payload["preset"], "F5")

    def test_ui_sends_json_content_type_on_every_post(self) -> None:
        markup = (SCRIPTS_DIR / "pm_workbench_ui.html").read_text(encoding="utf-8")
        self.assertIn('"Content-Type": "application/json"', markup)
        self.assertNotIn("text/plain", markup)


class GuardrailTests(unittest.TestCase):
    """The UI refuses to run in production and binds to loopback."""

    def test_create_server_enforces_the_production_guardrail(self) -> None:
        service = web.WorkbenchService(
            seed_fn=lambda preset: FakeSeedResult(F5_MANIFEST),
            clock_fn=lambda date: {},
            state_path=Path(tempfile.gettempdir()) / "unused-workbench-state.json",
        )
        sentinel = wb.ProductionGuardrailError("refusing to run in production")
        with mock.patch.object(wb, "check_production_guardrail", side_effect=sentinel) as guard:
            with self.assertRaises(wb.ProductionGuardrailError):
                web.create_server(service, host="127.0.0.1", port=0)
        guard.assert_called_once()

    def test_default_host_is_loopback(self) -> None:
        self.assertEqual(web.DEFAULT_UI_HOST, "127.0.0.1")
        self.assertEqual(web.DEFAULT_UI_PORT, 9095)

    def test_non_loopback_bind_requires_explicit_opt_in(self) -> None:
        service = web.WorkbenchService(
            seed_fn=lambda preset: FakeSeedResult(F5_MANIFEST),
            clock_fn=lambda date: {},
            state_path=Path(tempfile.gettempdir()) / "unused-workbench-state.json",
        )
        with mock.patch.object(wb, "check_production_guardrail"):
            with self.assertRaises(OSError):
                web.create_server(service, host="0.0.0.0", port=0)

    def test_internal_error_does_not_leak_details(self) -> None:
        with Harness() as harness:
            with mock.patch.object(
                harness.service, "presets", side_effect=RuntimeError("postgres://secret@db")
            ):
                status, payload = harness.json("/api/presets")
        self.assertEqual(status, 500)
        self.assertNotIn("secret", payload["error"])
        self.assertIn("request_id", payload)


class TimeMachineEndpointTests(unittest.TestCase):
    """GET and POST /api/clock power the Workbench Time Machine."""

    def test_get_clock_returns_current_simulated_time(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/clock")
        self.assertEqual(status, 200)
        self.assertEqual(payload["action"], "current")
        self.assertEqual(payload["date"], "2026-11-19")
        self.assertEqual(payload["timezone"], "Europe/Istanbul")

    def test_advance_clock_one_day(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={"action": "advance", "days": 1},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 200)
        self.assertEqual(payload["action"], "advanced")
        self.assertEqual(payload["date"], "2026-11-20")
        self.assertEqual(harness.clock_action_calls[-1], {"action": "advance_to", "date": "2026-11-20"})

    def test_advance_clock_ten_days(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={"action": "advance", "days": 10},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 200)
        self.assertEqual(payload["action"], "advanced")
        self.assertEqual(payload["date"], "2026-11-29")
        self.assertEqual(harness.clock_action_calls[-1], {"action": "advance_to", "date": "2026-11-29"})

    def test_advance_clock_rejects_a_non_numeric_step(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={"action": "advance", "days": "x"},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
            self.assertEqual(
                [c for c in harness.clock_action_calls if c["action"] == "advance_to"], []
            )
        self.assertEqual(status, 400)
        self.assertIn("days", payload["error"])

    def test_advance_clock_rejects_an_out_of_range_step(self) -> None:
        for days in (0, -1, 367):
            with self.subTest(days=days):
                with Harness() as harness:
                    status, payload = harness.json(
                        "/api/clock",
                        method="POST",
                        body={"action": "advance", "days": days},
                        headers={"Origin": harness.url(""), "Accept": "application/json"},
                    )
                    self.assertEqual(
                        [c for c in harness.clock_action_calls if c["action"] == "advance_to"],
                        [],
                    )
                self.assertEqual(status, 400)
                self.assertIn("between 1 and", payload["error"])

    def test_jump_to_due_day(self) -> None:
        # Current simulated clock is 2026-11-19 (past the 10th), so jump_due_day jumps to 2026-12-10
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={"action": "jump_due_day"},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 200)
        self.assertEqual(payload["date"], "2026-12-10")
        self.assertEqual(harness.clock_action_calls[-1], {"action": "set_date", "date": "2026-12-10"})

    def test_jump_to_month_end(self) -> None:
        # Current simulated clock is 2026-11-19, so jump_month_end jumps to 2026-11-30
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={"action": "jump_month_end"},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 200)
        self.assertEqual(payload["date"], "2026-11-30")
        self.assertEqual(harness.clock_action_calls[-1], {"action": "set_date", "date": "2026-11-30"})

    def test_set_custom_date(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={"action": "set_date", "date": "2026-12-25"},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 200)
        self.assertEqual(payload["action"], "date_set")
        self.assertEqual(payload["date"], "2026-12-25")
        self.assertEqual(harness.clock_action_calls[-1], {"action": "set_date", "date": "2026-12-25"})

    def test_set_date_rejects_invalid_date_format(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={"action": "set_date", "date": "not-a-date"},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 400)
        self.assertIn("Invalid date format", payload["error"])

    def test_run_scheduler_tick(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={"action": "tick"},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 200)
        self.assertEqual(payload["action"], "ticked")
        self.assertIn("report", payload)
        self.assertEqual(payload["report"]["accrued_sites"], 1)
        self.assertEqual(payload["report"]["accrued_liabilities"], 7)
        self.assertEqual(payload["report"]["late_fee_liabilities"], 2)

    def test_clock_post_requires_action(self) -> None:
        with Harness() as harness:
            status, payload = harness.json(
                "/api/clock",
                method="POST",
                body={},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
        self.assertEqual(status, 400)
        self.assertIn("A clock action is required", payload["error"])

    def test_clock_post_rejects_foreign_origin(self) -> None:
        with Harness() as harness:
            status, _headers, raw = harness.request(
                "/api/clock",
                method="POST",
                body={"action": "tick"},
                headers={"Origin": "https://malicious.example"},
            )
        self.assertEqual(status, 403)
        self.assertIn("Cross-origin", json.loads(raw.decode("utf-8"))["error"])

    def test_get_clock_falls_back_when_the_clock_backend_is_unavailable(self) -> None:
        """The Time Machine bar still renders a usable date when the clock cannot be read."""
        with tempfile.TemporaryDirectory() as tmp:

            def broken_clock(_payload: dict[str, Any]) -> Any:
                raise RuntimeError("clock backend is down")

            service = web.WorkbenchService(
                clock_action_fn=broken_clock,
                state_path=Path(tmp) / "active.json",
            )
            payload = service.get_clock()

        self.assertEqual(payload["action"], "current")
        self.assertRegex(payload["date"], r"^\d{4}-\d{2}-\d{2}$")
        self.assertEqual(payload["timezone"], "Europe/Istanbul")
        self.assertEqual(payload["status"], "FALLBACK")


class PersonaQuickLaunchTests(unittest.TestCase):
    """The Persona Quick-Launch Panel and pre-authenticated Flutter handoff."""

    def test_active_payload_includes_web_url_and_personas(self) -> None:
        with Harness(web_url="http://localhost:9090") as harness:
            harness.json(
                "/api/seed",
                method="POST",
                body={"preset": "F5"},
                headers={"Origin": harness.url(""), "Accept": "application/json"},
            )
            status, payload = harness.json("/api/active")
        self.assertEqual(status, 200)
        active = payload["active"]
        self.assertIsNotNone(active)
        self.assertEqual(active["web_url"], "http://localhost:9090")
        personas = active["personas"]
        self.assertTrue(len(personas) > 0)
        self.assertTrue(any(p["role"] == "SITE_MANAGER" for p in personas))

    def test_ui_html_contains_time_machine_controls_and_persona_switcher(self) -> None:
        markup = (SCRIPTS_DIR / "pm_workbench_ui.html").read_text(encoding="utf-8")
        # Time machine controls
        self.assertIn("Time Machine", markup)
        self.assertIn("clock-display", markup)
        self.assertIn("clock-plus-1", markup)
        self.assertIn("clock-plus-10", markup)
        self.assertIn("clock-due-day", markup)
        self.assertIn("clock-month-end", markup)
        self.assertIn("custom-date-input", markup)
        self.assertIn("clock-tick", markup)
        # Persona switcher and quick-login handoff
        self.assertIn("Persona Quick-Launch Panel", markup)
        self.assertIn("open-persona", markup)
        self.assertIn("copy-btn", markup)
        self.assertIn("quick_login", markup)

    def test_quick_login_handoff_keeps_credentials_out_of_the_query_string(self) -> None:
        """Persona passwords travel in the URL fragment only, never the query string."""
        markup = (SCRIPTS_DIR / "pm_workbench_ui.html").read_text(encoding="utf-8")
        self.assertIn("/#/quick-login?", markup)
        self.assertNotIn("/?quick_login=", markup)
        # Cross-window handles must not leak the app window either.
        self.assertIn('"noopener,noreferrer"', markup)

class LedgerHealthEndpointTests(unittest.TestCase):
    """POST /api/ledger-health scores the active scenario's ledger."""

    def _prepare(self, harness: Harness) -> None:
        status, payload = harness.json("/api/seed", method="POST", body={"preset": "F5"})
        self.assertEqual(status, 200, payload)

    def test_requires_an_active_scenario(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/ledger-health", method="POST", body={})
        self.assertEqual(status, 409)
        self.assertIn("No scenario is active", payload["error"])

    def test_clean_preset_reports_green_with_manual_journeys_named(self) -> None:
        with Harness() as harness:
            self._prepare(harness)
            status, payload = harness.json("/api/ledger-health", method="POST", body={})
        self.assertEqual(status, 200, payload)
        score = payload["health"]
        self.assertEqual(score["status"], "GREEN")
        self.assertEqual(score["site_id"], "4242")
        self.assertEqual(score["passed_count"] + score["manual_count"], len(score["invariants"]))
        manual = [item for item in score["invariants"] if item["status"] == "MANUAL"]
        self.assertTrue(manual, "journey-only invariants must be reported, never silently passed")
        for item in manual:
            self.assertTrue(item["manual_suite"], item["invariant_id"])
            self.assertFalse(item["automated"])

    def test_injected_discrepancy_turns_the_scorecard_red(self) -> None:
        report = health.LedgerHealthChecker(
            sql_fn=lambda sql: (
                "allocations_vs_dues_paid|77|recorded=1500.00, allocated=1400.00"
                if "allocations_vs_dues_paid" in sql and "HAVING" in sql
                else ""
            )
        ).check("4242")
        with Harness(health_report=report) as harness:
            self._prepare(harness)
            status, payload = harness.json("/api/ledger-health", method="POST", body={})
        self.assertEqual(status, 200, payload)
        score = payload["health"]
        self.assertEqual(score["status"], "RED")
        self.assertEqual(score["failed_count"], 1)
        failing = [item for item in score["invariants"] if item["status"] == "FAIL"]
        self.assertEqual(failing[0]["invariant_id"], "I1")
        self.assertEqual(failing[0]["violations"][0]["subject"], "77")

    def test_unreachable_database_is_reported_as_a_502(self) -> None:
        with Harness(health_error=RuntimeError("connection refused")) as harness:
            self._prepare(harness)
            status, payload = harness.json("/api/ledger-health", method="POST", body={})
        self.assertEqual(status, 502)
        self.assertIn("could not run", payload["error"])

    def test_invalid_site_id_is_a_400(self) -> None:
        with Harness(
            health_error=health.LedgerHealthError("Site id is not a positive integer id")
        ) as harness:
            status, _payload = harness.json("/api/seed", method="POST", body={"preset": "F5"})
            self.assertEqual(status, 200)
            status, payload = harness.json("/api/ledger-health", method="POST", body={})
        self.assertEqual(status, 400)
        self.assertIn("not a positive integer", payload["error"])


class BugBundleEndpointTests(unittest.TestCase):
    """POST /api/bug-bundle renders a redacted Markdown bundle."""

    def _prepare(self, harness: Harness) -> None:
        status, payload = harness.json("/api/seed", method="POST", body={"preset": "F5"})
        self.assertEqual(status, 200, payload)

    def test_requires_an_active_scenario(self) -> None:
        with Harness() as harness:
            status, payload = harness.json("/api/bug-bundle", method="POST", body={})
        self.assertEqual(status, 409)

    def test_bundle_names_the_preset_clock_and_site(self) -> None:
        with Harness() as harness:
            self._prepare(harness)
            status, payload = harness.json("/api/bug-bundle", method="POST", body={"notes": "A-2 shows the wrong fee"})
        self.assertEqual(status, 200, payload)
        markdown = payload["markdown"]
        self.assertEqual(payload["preset"], "F5")
        self.assertIn("`F5`", markdown)
        self.assertIn("2026-11-19", markdown)
        self.assertIn("4242", markdown)
        self.assertIn("A-2 shows the wrong fee", markdown)
        self.assertIn("Ledger health scorecard", markdown)
        self.assertIn("Backend error responses", markdown)

    def test_bundle_never_exports_persona_passwords(self) -> None:
        with Harness() as harness:
            self._prepare(harness)
            status, payload = harness.json("/api/bug-bundle", method="POST", body={})
        self.assertEqual(status, 200, payload)
        self.assertNotIn("E2E-Manager-1", payload["markdown"])
        self.assertNotIn("manager@example.test", payload["markdown"])
        self.assertIn("m***r@example.test", payload["markdown"])

    def test_bundle_carries_correlated_backend_errors_without_free_text(self) -> None:
        log = (
            '2026-11-25T10:00:00Z WARN request: request_id=req-9 method=GET '
            'path=/api/units status=500 latency_ms=42 payer=Mehmet Yilmaz '
            '"<-- HTTP request completed with server error"\n'
        )
        with Harness() as harness:
            harness.backend_log_path.write_text(log, encoding="utf-8")
            self._prepare(harness)
            status, payload = harness.json("/api/bug-bundle", method="POST", body={})
        self.assertEqual(status, 200, payload)
        markdown = payload["markdown"]
        self.assertIn("req-9", markdown)
        self.assertIn("/api/units", markdown)
        self.assertIn("500", markdown)
        self.assertNotIn("Mehmet", markdown)


class SaasSessionCachingTests(unittest.TestCase):
    """WorkbenchService caches SaaS login tokens and re-authenticates once on 401."""

    def test_ensure_saas_session_caches_and_retries_after_401(self) -> None:
        login_calls: list[tuple[str, str]] = []
        seed_tokens: list[str | None] = []
        seed_clock_flags: list[bool | None] = []

        class FakeApiClient:
            def __init__(self, base_url: str = "") -> None:
                self.base_url = base_url

            def login(self, email: str, password: str) -> dict[str, Any]:
                login_calls.append((email, password))
                return {"token": f"tok-{len(login_calls)}", "user": {"must_change_password": False}}

            def reload_state(self) -> dict[str, Any]:
                return {}

        class FakePsqlRunner:
            def __init__(self, db_name: str = "sitepulse") -> None:
                self.db_name = db_name

            def run(self, sql: str) -> str:
                return ""

        def fake_seed_preset(preset: str, **kwargs: Any) -> dict[str, Any]:
            tok = kwargs["saas"]["token"]
            seed_tokens.append(tok)
            seed_clock_flags.append(kwargs.get("set_clock"))
            if len(seed_tokens) == 2:
                raise RuntimeError("HTTP 401 on POST /api/v1/saas/sites: expired")
            return {"preset": preset, "site_id": "10", "manifest": {}}

        with tempfile.TemporaryDirectory() as tmpdir:
            svc = web.WorkbenchService(
                state_path=Path(tmpdir) / "state.json",
                skip_reload=True,
            )
            with mock.patch("pm_scenarios.seeder.ApiClient", FakeApiClient), \
                 mock.patch("pm_scenarios.seeder.PsqlRunner", FakePsqlRunner), \
                 mock.patch("pm_scenarios.seed_preset", side_effect=fake_seed_preset):
                svc._seed_with_shared_seeder("F0")
                svc._seed_with_shared_seeder("F1")

        self.assertEqual(len(login_calls), 2)
        self.assertEqual(seed_tokens, ["tok-1", "tok-1", "tok-2"])
        self.assertEqual(seed_clock_flags, [False, False, False])


if __name__ == "__main__":
    unittest.main()
