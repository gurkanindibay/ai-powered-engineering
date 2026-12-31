"""Static self-tests for scripts/api_system_check.py (no backend or PostgreSQL needed)."""
import importlib.util
import sys
import tempfile
import unittest
from types import SimpleNamespace
from pathlib import Path
from unittest.mock import Mock, patch

SCRIPTS = Path(__file__).resolve().parents[2] / "scripts"


def _load(name: str):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


api_check = _load("api_system_check")


class BillingPeriodLifecycleTests(unittest.TestCase):
    def test_accrual_uses_a_due_date_within_the_seeded_period(self):
        for period in ("2026-11", "2026-12"):
            with self.subTest(period=period):
                context = SimpleNamespace(
                    backend=SimpleNamespace(db_name="test", base="http://example.test"),
                    accrual_check_period_id="12", accrual_check_period_key=period,
                    site_id="1", manager="manager", second_site_manager="second",
                    write_denied_user="resident",
                    psql=SimpleNamespace(run=Mock(side_effect=["CLOSED", "REOPENED"])),
                )

                def respond(method, url, *, token, body=None):
                    self.assertEqual(method, "POST")
                    if token == "resident":
                        return 403, ""
                    if url.endswith("/close"):
                        return 200, f'{{"period_key":"{period}"}}'
                    if url.endswith("/accrue-period"):
                        return 409, ""
                    if url.endswith("/reopen"):
                        return 201, '{"id":"1"}'
                    if url.endswith("/decide"):
                        return (200, '{"status":"APPROVED"}') if token == "second" else (403, "")
                    self.fail(f"Unexpected request: {method} {url}")

                with patch.object(api_check, "http", side_effect=respond) as http:
                    passed, _ = api_check.check_billing_period_lifecycle_http(context)
                self.assertTrue(passed)
                requests = [call.kwargs["body"] for call in http.call_args_list
                            if call.args[1].endswith("/accrue-period")]
                self.assertEqual([request["due_date"] for request in requests],
                                 [f"{period}-01", f"{period}-01"])


class BackendTargetDirTests(unittest.TestCase):
    def test_defaults_to_backend_target(self):
        self.assertEqual(api_check.backend_target_dir({}), api_check.BACKEND / "target")

    def test_honours_cargo_target_dir(self):
        self.assertEqual(
            api_check.backend_target_dir({"CARGO_TARGET_DIR": "/cache/slot-0"}), Path("/cache/slot-0")
        )

    def test_relative_value_resolves_against_backend(self):
        self.assertEqual(
            api_check.backend_target_dir({"CARGO_TARGET_DIR": "../slot"}), api_check.BACKEND / "../slot"
        )

    def test_honours_cargo_build_target_dir(self):
        self.assertEqual(
            api_check.backend_target_dir({"CARGO_BUILD_TARGET_DIR": "/cache/other"}), Path("/cache/other")
        )


class BackendNotificationSenderTests(unittest.TestCase):
    def test_inherited_gmail_settings_are_replaced_by_the_log_sender(self):
        inherited = {
            "SITEPULSE_NOTIFICATION_SENDER": "GMAIL",
            "SITEPULSE_GMAIL_ADDRESS": "sender@example.test",
            "SITEPULSE_GMAIL_APP_PASSWORD": "not-a-real-password",
        }
        with patch.dict(api_check.os.environ, inherited):
            env = api_check.Backend("db", 1234, Path(tempfile.gettempdir())).env()

        self.assertEqual(env["SITEPULSE_NOTIFICATION_SENDER"], "LOG")
        self.assertNotIn("SITEPULSE_GMAIL_ADDRESS", env)
        self.assertNotIn("SITEPULSE_GMAIL_APP_PASSWORD", env)

    def test_explicit_extra_env_still_selects_the_fake_gateway(self):
        backend = api_check.Backend(
            "db", 1234, Path(tempfile.gettempdir()),
            extra_env={"SITEPULSE_NOTIFICATION_SENDER": "WEBHOOK"},
        )

        self.assertEqual(backend.env()["SITEPULSE_NOTIFICATION_SENDER"], "WEBHOOK")


class PrebuiltBackendTests(unittest.TestCase):
    def test_reuses_executable_without_cargo(self):
        with tempfile.TemporaryDirectory() as directory:
            log_dir = Path(directory)
            binary = log_dir / "sitepulse-backend"
            binary.touch(mode=0o755)
            with patch.object(api_check.subprocess, "run") as run:
                backend = api_check.Backend("sitepulse_e2e_1", 8180, log_dir, prebuilt_binary=binary)
                self.assertEqual(backend.binary(), binary.resolve())
                run.assert_not_called()

    def test_rejects_missing_or_non_executable_binary(self):
        with tempfile.TemporaryDirectory() as directory:
            log_dir = Path(directory)
            binary = log_dir / "sitepulse-backend"
            with self.assertRaisesRegex(api_check.SetupError, "missing or not executable"):
                api_check.Backend("sitepulse_e2e_1", 8180, log_dir, prebuilt_binary=binary)
            binary.touch(mode=0o644)
            with self.assertRaisesRegex(api_check.SetupError, "missing or not executable"):
                api_check.Backend("sitepulse_e2e_1", 8180, log_dir, prebuilt_binary=binary)


class PublicRouteMirrorTests(unittest.TestCase):
    def test_public_routes_mirror_matches_app_rs(self):
        # Regression: the OpenAPI/Swagger/Scalar doc routes were declared Public in app.rs
        # without being mirrored, so unauthenticated_routes_rejected failed on a 200.
        unmirrored, stale = api_check.public_route_drift()
        self.assertEqual(unmirrored, [], "Public in app.rs but missing from PUBLIC_ROUTES")
        self.assertEqual(stale, [], "in PUBLIC_ROUTES but not Public in app.rs")

    def test_parser_reads_only_public_policy(self):
        source = (
            '    get "/health" => handlers::health_check, Public;\n'
            '    get "/scalar" => handlers::scalar_ui, Public;\n'
            '    post "/api/v1/system/sync-db" => handlers::sync_db, Development;\n'
            '    get "/api/v1/residents/:unit_id/dashboard" => handlers::get_resident_dashboard, Require(UnitRead);\n'
        )
        self.assertEqual(api_check.public_routes_from_app(source), {"/health", "/scalar"})

    def test_drift_reports_both_directions(self):
        source = '    get "/brand-new-public" => handlers::x, Public;\n'
        unmirrored, stale = api_check.public_route_drift(source)
        self.assertEqual(unmirrored, ["/brand-new-public"])
        self.assertIn("/health", stale)

    def test_dev_public_routes_parser_reads_dev_public_policy(self):
        source = (
            '    get "/health" => handlers::health_check, Public;\n'
            '    get "/api/v1/dev/users" => handlers::list_dev_users, DevPublic;\n'
            '    post "/api/v1/dev/login" => handlers::dev_login, DevPublic;\n'
        )
        self.assertEqual(
            api_check.dev_public_routes_from_app(source),
            {"/api/v1/dev/users", "/api/v1/dev/login"},
        )


if __name__ == "__main__":
    unittest.main()
