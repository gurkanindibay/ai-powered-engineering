"""Unit tests for SitePulse full-stack architecture fitness lint."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))

import architecture_fitness_lint as afl  # noqa: E402


def _write(base: Path, rel: str, content: str) -> Path:
    path = base / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    return path


class ArchitectureFitnessLintTest(unittest.TestCase):
    def _write_workspace_fixture(self, root: Path) -> None:
        _write(
            root,
            "backend/Cargo.toml",
            '[package]\nname = "sitepulse-backend"\n'
            '[workspace]\nmembers = [".", "crates/sitepulse-domain", "crates/sitepulse-app", '
            '"crates/sitepulse-db", "crates/sitepulse-http"]\n',
        )
        manifests = {
            "sitepulse-domain": '[package]\nname = "sitepulse-domain"\n',
            "sitepulse-app": '[package]\nname = "sitepulse-app"\n[dependencies]\nsitepulse-domain = "*"\n',
            "sitepulse-db": '[package]\nname = "sitepulse-db"\n[dependencies]\nsitepulse-app = "*"\n',
            "sitepulse-http": '[package]\nname = "sitepulse-http"\n[dependencies]\nsitepulse-app = "*"\nsitepulse-domain = "*"\n',
        }
        for name, content in manifests.items():
            _write(root, f"backend/crates/{name}/Cargo.toml", content)

        _write(
            root,
            "flutter/pubspec.yaml",
            "name: sitepulse\nworkspace:\n"
            "  - packages/sitepulse_domain\n"
            "  - packages/sitepulse_data\n"
            "  - packages/sitepulse_design_system\n"
            "description: SitePulse\ndependencies:\n  flutter:\n    sdk: flutter\n",
        )
        package_specs = {
            "sitepulse_domain": "dependencies:\n  decimal: ^3.0.0\n",
            "sitepulse_data": "dependencies:\n  http: ^1.0.0\n  sitepulse_domain:\n    path: ../sitepulse_domain\n",
            "sitepulse_design_system": "dependencies:\n  flutter:\n    sdk: flutter\n  sitepulse_domain:\n    path: ../sitepulse_domain\n",
        }
        for name, dependencies in package_specs.items():
            _write(
                root,
                f"flutter/packages/{name}/pubspec.yaml",
                f"name: {name}\nresolution: workspace\n{dependencies}",
            )

    def test_workspace_dependency_reversal_fails_architecture_gate(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "backend/Cargo.toml", '[package]\nname = "sitepulse-backend"\n')
            _write(root, "backend/crates/sitepulse-domain/Cargo.toml", '[package]\nname = "sitepulse-domain"\n[dependencies]\nsitepulse-http = { path = "../sitepulse-http" }\n')
            _write(root, "backend/crates/sitepulse-app/Cargo.toml", '[package]\nname = "sitepulse-app"\n[dependencies]\nsitepulse-domain = { path = "../sitepulse-domain" }\n')
            _write(root, "backend/crates/sitepulse-db/Cargo.toml", '[package]\nname = "sitepulse-db"\n[dependencies]\nsitepulse-app = { path = "../sitepulse-app" }\n')
            _write(root, "backend/crates/sitepulse-http/Cargo.toml", '[package]\nname = "sitepulse-http"\n[dependencies]\nsitepulse-app = { path = "../sitepulse-app" }\n')

            findings = afl.analyze_workspace_boundaries(root)

        self.assertTrue(any("sitepulse-domain has forbidden dependency edges" in item.message for item in findings))

    def test_missing_cargo_workspace_member_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_workspace_fixture(root)
            cargo = root / "backend/Cargo.toml"
            cargo.write_text(cargo.read_text().replace(', "crates/sitepulse-db"', ""), encoding="utf-8")

            findings = afl.analyze_workspace_boundaries(root)

        self.assertTrue(any("Cargo workspace is missing member crates/sitepulse-db" in item.message for item in findings))

    def test_missing_required_cargo_manifest_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_workspace_fixture(root)
            (root / "backend/crates/sitepulse-db/Cargo.toml").unlink()

            findings = afl.analyze_workspace_boundaries(root)

        self.assertTrue(any(item.file == "backend/crates/sitepulse-db/Cargo.toml" for item in findings))

    def test_forbidden_pub_dependency_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_workspace_fixture(root)
            path = root / "flutter/packages/sitepulse_domain/pubspec.yaml"
            path.write_text(path.read_text() + "  http: ^1.0.0\n", encoding="utf-8")

            findings = afl.analyze_workspace_boundaries(root)

        self.assertTrue(any("sitepulse_domain has forbidden dependencies: http" in item.message for item in findings))

    def test_missing_pub_workspace_resolution_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_workspace_fixture(root)
            path = root / "flutter/packages/sitepulse_domain/pubspec.yaml"
            path.write_text(path.read_text().replace("resolution: workspace\n", ""), encoding="utf-8")

            findings = afl.analyze_workspace_boundaries(root)

        self.assertTrue(any("resolution: workspace" in item.message for item in findings))

    def test_feature_controller_files_are_checked_by_direct_api_import_rule(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            flutter_lib = Path(tmp) / "flutter/lib"
            controller = "ui/features/payments/view_models/payments_controller.dart"
            view = "ui/features/payments/views/payment_tracking_page.dart"
            _write(
                flutter_lib,
                controller,
                "import 'package:sitepulse/api_client.dart';\n"
                "class PaymentsController {}\n",
            )
            _write(
                flutter_lib,
                view,
                "import 'package:sitepulse/api_client.dart';\n"
                "class PaymentTrackingPage {}\n",
            )

            findings, counts, details = afl.analyze_frontend(flutter_lib)

        api_findings = [finding for finding in findings if finding.rule == "fe-ui-direct-api-imports"]
        expected = [f"flutter/{controller}", f"flutter/{view}"]
        self.assertEqual(counts["fe-ui-direct-api-imports"], 2)
        self.assertEqual(details["fe-ui-direct-api-imports"], expected)
        self.assertEqual([finding.file for finding in api_findings], expected)

    def test_dashboard_controller_part_files_share_one_dependent_library(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            flutter_lib = Path(tmp) / "flutter/lib"
            library = "ui/features/payments/views/payment_tracking_page.dart"
            part = "ui/features/payments/views/payment_tracking_page_state.dart"
            _write(
                flutter_lib,
                library,
                "part 'payment_tracking_page_state.dart';\n"
                "class PaymentTrackingPage { DashboardController? controller; }\n",
            )
            _write(
                flutter_lib,
                part,
                "part of 'payment_tracking_page.dart';\n"
                "class PaymentTrackingPageState { DashboardController? controller; }\n",
            )

            _, counts, details = afl.analyze_frontend(flutter_lib)

            self.assertEqual(counts["fe-dashboard-controller-dependents"], 1)
            self.assertEqual(
                details["fe-dashboard-controller-dependents"],
                [f"flutter/{library}"],
            )

    def test_clean_repo_passes_all_hard_rules(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "backend/src/lib.rs", "pub mod compatibility;\n")
            _write(root, "backend/crates/sitepulse-domain/src/lib.rs", "pub mod domain;\n")
            _write(root, "backend/crates/sitepulse-domain/src/domain/mod.rs", "pub mod money;\n")
            _write(root, "backend/crates/sitepulse-domain/src/domain/money.rs", "pub fn add(a: i64, b: i64) -> i64 { a + b }\n")
            _write(root, "backend/src/services/dues.rs", "use crate::domain::money;\npub fn run() {}\n")
            _write(root, "backend/src/handlers/dues.rs", "use crate::services::dues;\npub fn get() {}\n")
            _write(root, "flutter/lib/domain/models/due.dart", "class Due {}\n")
            _write(root, "flutter/lib/ui/design_system/sp_badge.dart", "import '../theme/app_theme.dart';\n")
            _write(root, "flutter/lib/ui/features/dues_view.dart", "import '../../domain/models/due.dart';\n")

            report = afl.run_fitness_check(root, None)
            self.assertTrue(report["passed"])
            self.assertEqual(report["hard_findings"], [])
            self.assertEqual(report["counts"]["be-module-cycles"], 0)
            self.assertEqual(report["counts"]["fe-ui-direct-api-imports"], 0)

    def test_backend_domain_purity_and_service_transport_violations_fail(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "backend/src/domain/bad.rs", "use crate::db::pool;\npub fn leak() {}\n")
            _write(root, "backend/src/services/bad_svc.rs", "use crate::handlers::dues;\n")
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            rules = {f["rule"] for f in report["hard_findings"]}
            self.assertIn("be-domain-purity", rules)
            self.assertIn("be-service-no-transport", rules)

    def test_unmounted_backend_domain_source_fails_package_boundary(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "backend/src/lib.rs", "pub mod compatibility;\n")
            _write(root, "backend/crates/sitepulse-domain/src/lib.rs", "pub mod domain;\n")
            _write(root, "backend/crates/sitepulse-domain/src/domain/mod.rs", "pub mod mounted;\n")
            _write(root, "backend/crates/sitepulse-domain/src/domain/mounted.rs", "pub fn rule() {}\n")
            _write(root, "backend/crates/sitepulse-domain/src/domain/unmounted.rs", "pub fn misplaced() {}\n")

            report = afl.run_fitness_check(root, None)

        findings = [
            finding for finding in report["hard_findings"]
            if finding["rule"] == "be-domain-package-source"
        ]
        self.assertEqual(
            [finding["file"] for finding in findings],
            ["backend/crates/sitepulse-domain/src/domain/unmounted.rs"],
        )

    def test_package_domain_sources_remain_pure(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "backend/src/lib.rs", "pub mod compatibility;\n")
            _write(root, "backend/crates/sitepulse-domain/src/lib.rs", "pub mod domain;\n")
            _write(root, "backend/crates/sitepulse-domain/src/domain/mod.rs", "pub mod bad;\n")
            _write(root, "backend/crates/sitepulse-domain/src/domain/bad.rs", "use crate::db::pool;\n")

            report = afl.run_fitness_check(root, None)

        findings = [finding for finding in report["hard_findings"] if finding["rule"] == "be-domain-purity"]
        self.assertEqual(len(findings), 1)
        self.assertEqual(findings[0]["file"], "backend/crates/sitepulse-domain/src/domain/bad.rs")

    def test_workspace_domain_and_design_system_package_edges_fail(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "flutter/lib/app.dart", "void main() {}\n")
            _write(
                root,
                "flutter/packages/sitepulse_domain/lib/domain/models/bad.dart",
                "import 'package:flutter/foundation.dart';\n",
            )
            _write(
                root,
                "flutter/packages/sitepulse_design_system/lib/ui/design_system/bad.dart",
                "import 'package:sitepulse_data/data/services/api_client.dart';\n",
            )

            report = afl.run_fitness_check(root, None)

        rules = {finding["rule"] for finding in report["hard_findings"]}
        self.assertIn("fe-domain-purity", rules)
        self.assertIn("fe-design-system-purity", rules)

    def test_grouped_crate_imports_caught_by_hard_rules_and_ratchets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(
                root,
                "backend/src/domain/grouped_bad.rs",
                "use crate::{\n    db::pool,\n    services::dues,\n};\n",
            )
            _write(
                root,
                "backend/src/services/grouped_transport.rs",
                "pub use crate::{handlers::dues, db::repo};\n",
            )
            _write(
                root,
                "backend/src/db/grouped_reverse.rs",
                (
                    "use crate::{\n"
                    "    db::{base::require_id, tenant_guard::tx_bind_tenant},\n"
                    "    services::finance_common::{conflict, Caller},\n"
                    "    state::AppState,\n"
                    "};\n"
                ),
            )
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            domain_findings = [f for f in report["hard_findings"] if f["rule"] == "be-domain-purity"]
            self.assertEqual(len(domain_findings), 2)
            transport_findings = [f for f in report["hard_findings"] if f["rule"] == "be-service-no-transport"]
            self.assertEqual(len(transport_findings), 1)
            self.assertEqual(report["counts"]["be-reverse-layer-import"], 2)
            # db <-> services cycle captured through grouped imports on both sides
            self.assertEqual(report["counts"]["be-module-cycles"], 1)

    def test_multiline_sql_in_raw_strings_counted_and_comments_ignored(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(
                root,
                "backend/src/services/sql_svc.rs",
                (
                    "// Note: we update ledger set status in a comment, not SQL.\n"
                    "pub fn q() -> &'static str {\n"
                    "    r#\"\n"
                    "    SELECT id,\n"
                    "           amount\n"
                    "      FROM dues\n"
                    "     WHERE site_id = $1\n"
                    "    \"#\n"
                    "}\n"
                ),
            )
            report = afl.run_fitness_check(root, None)
            self.assertEqual(report["counts"]["be-service-raw-sql"], 1)

    def test_unicode_char_escape_and_loop_label_do_not_confuse_rust_scanner(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(
                root,
                "backend/src/domain/lexer_edge.rs",
                (
                    "pub fn scan_me<'a>(s: &'a str) -> &'static str {\n"
                    "    let _ch = '\\u{1F600}';\n"
                    "    'outer: loop {\n"
                    "        break 'outer;\n"
                    "    }\n"
                    "    let _leak = crate::db::leak();\n"
                    "    \"clean\"\n"
                    "}\n"
                ),
            )
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            domain_findings = [f for f in report["hard_findings"] if f["rule"] == "be-domain-purity"]
            self.assertEqual(len(domain_findings), 1)
            self.assertIn("crate::db", domain_findings[0]["message"])

    def test_midfile_cfg_test_helper_and_url_string_do_not_hide_prod_violations(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(
                root,
                "backend/src/domain/tricky.rs",
                (
                    "#[cfg(test)]\n"
                    "fn test_only_helper() {}\n\n"
                    "pub fn prod_after_helper() {\n"
                    '    let _u = "https://example.com"; let _x = crate::db::leak();\n'
                    "}\n\n"
                    "#[cfg(test)]\n"
                    "mod tests {\n"
                    "    use crate::services::ok_in_test_mod;\n"
                    "}\n"
                ),
            )
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            domain_findings = [f for f in report["hard_findings"] if f["rule"] == "be-domain-purity"]
            self.assertEqual(len(domain_findings), 1)
            self.assertIn("crate::db", domain_findings[0]["message"])

    def test_rust_char_and_byte_char_quote_literals_do_not_flip_lexer_state(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(
                root,
                "backend/src/domain/char_quotes.rs",
                (
                    "pub fn escape<'a>(s: &'a str) -> String {\n"
                    "    let _q = '\"';\n"
                    "    let _bq = b'\"';\n"
                    "    let _sq = '\\'';\n"
                    "    let _bs = '\\\\';\n"
                    "    let _u = '\\u{0022}';\n"
                    "    crate::db::leak(s)\n"
                    "}\n"
                ),
            )
            _write(
                root,
                "backend/src/services/csv_sql.rs",
                (
                    "pub fn clean<'a>(s: &'a str) -> &'static str {\n"
                    '    let _ = s.replace(\'"\', "&quot;");\n'
                    '    "SELECT x FROM y"\n'
                    "}\n"
                ),
            )
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            domain_findings = [f for f in report["hard_findings"] if f["rule"] == "be-domain-purity"]
            self.assertEqual(len(domain_findings), 1)
            self.assertIn("crate::db", domain_findings[0]["message"])
            self.assertEqual(report["counts"]["be-service-raw-sql"], 1)

    def test_frontend_design_system_domain_and_http_violations_fail(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(
                root,
                "flutter/lib/ui/design_system/sp_bad.dart",
                "import '../dashboard/dashboard_controller.dart';\n",
            )
            _write(
                root,
                "flutter/lib/domain/models/bad_model.dart",
                "import '../../ui/theme/app_theme.dart';\n",
            )
            _write(
                root,
                "flutter/lib/domain/repositories/bad_repo.dart",
                "import '../../data/datasources/sitepulse_api_client.dart';\n",
            )
            _write(
                root,
                "flutter/lib/domain/repositories/bad_flutter_repo.dart",
                "import 'package:flutter/foundation.dart';\n",
            )
            _write(
                root,
                "flutter/lib/ui/payments/bad_http.dart",
                "import 'package:http/http.dart' as http;\n",
            )
            _write(
                root,
                "flutter/lib/ui/payments/bad_api.dart",
                "import '../../domain/services/payments_phase2_api.dart';\n",
            )
            _write(
                root,
                "flutter/lib/ui/payments/bad_data.dart",
                "import '../../data/repositories/api_payments_phase2_repository.dart';\n",
            )
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            rules = {f["rule"] for f in report["hard_findings"]}
            self.assertIn("fe-design-system-purity", rules)
            self.assertIn("fe-domain-no-ui", rules)
            self.assertIn("fe-domain-purity", rules)
            self.assertIn("fe-domain-repo-purity", rules)
            self.assertIn("fe-ui-no-raw-http", rules)
            self.assertIn("fe-ui-direct-api-imports", rules)

    def test_dart_import_cycle_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "flutter/lib/ui/a.dart", "import 'b.dart';\n")
            _write(root, "flutter/lib/ui/b.dart", "import 'a.dart';\n")
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            rules = {f["rule"] for f in report["hard_findings"]}
            self.assertIn("fe-no-dart-import-cycles", rules)

    def test_ratchet_enforces_no_increase_allows_lowering_and_rejects_missing_key(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "baseline.json"
            _write(root, "backend/src/handlers/h.rs", "use crate::db::repo;\n")
            _write(root, "flutter/lib/ui/payments/p.dart", "import '../dashboard/dashboard_controller.dart';\n")

            # Seed initial baseline
            r1 = afl.run_fitness_check(root, baseline, update_baseline=True)
            self.assertTrue(r1["passed"])
            self.assertEqual(json.loads(baseline.read_text())["be-handler-db-import"], 1)

            # Adding a second offender fails the ratchet
            _write(root, "backend/src/handlers/h2.rs", "use crate::db::repo;\n")
            r2 = afl.run_fitness_check(root, baseline)
            self.assertFalse(r2["passed"])
            self.assertEqual(r2["ratchet_exceeded"][0]["metric"], "be-handler-db-import")

            # --update-baseline refuses to raise the limit
            r3 = afl.run_fitness_check(root, baseline, update_baseline=True)
            self.assertFalse(r3["passed"])
            self.assertEqual(json.loads(baseline.read_text())["be-handler-db-import"], 1)

            # Removing both offenders allows lowering the baseline to 0
            (root / "backend/src/handlers/h.rs").write_text("use crate::services::s;\n", encoding="utf-8")
            (root / "backend/src/handlers/h2.rs").unlink()
            r4 = afl.run_fitness_check(root, baseline, update_baseline=True)
            self.assertTrue(r4["passed"])
            self.assertEqual(json.loads(baseline.read_text())["be-handler-db-import"], 0)

            # Missing key in an existing baseline file must fail loudly
            partial = json.loads(baseline.read_text())
            partial.pop("be-handler-db-import")
            baseline.write_text(json.dumps(partial), encoding="utf-8")
            r5 = afl.run_fitness_check(root, baseline)
            self.assertFalse(r5["passed"])
            self.assertEqual(r5["ratchet_exceeded"][0]["metric"], "be-handler-db-import")
            self.assertEqual(r5["ratchet_exceeded"][0]["reason"], "missing_baseline_key")


if __name__ == "__main__":
    unittest.main()
