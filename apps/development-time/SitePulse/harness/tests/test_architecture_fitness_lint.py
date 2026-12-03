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
    def test_clean_repo_passes_all_hard_rules(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "backend/src/domain/money.rs", "pub fn add(a: i64, b: i64) -> i64 { a + b }\n")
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
                "flutter/lib/ui/payments/bad_http.dart",
                "import 'package:http/http.dart' as http;\n",
            )
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            rules = {f["rule"] for f in report["hard_findings"]}
            self.assertIn("fe-design-system-purity", rules)
            self.assertIn("fe-domain-no-ui", rules)
            self.assertIn("fe-ui-no-raw-http", rules)

    def test_dart_import_cycle_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "flutter/lib/ui/a.dart", "import 'b.dart';\n")
            _write(root, "flutter/lib/ui/b.dart", "import 'a.dart';\n")
            report = afl.run_fitness_check(root, None)
            self.assertFalse(report["passed"])
            rules = {f["rule"] for f in report["hard_findings"]}
            self.assertIn("fe-no-dart-import-cycles", rules)

    def test_ratchet_enforces_no_increase_and_allows_lowering(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "baseline.json"
            _write(root, "backend/src/handlers/h.rs", "use crate::db::repo;\n")
            _write(root, "flutter/lib/ui/payments/p.dart", "import '../../domain/services/api_client.dart';\n")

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


if __name__ == "__main__":
    unittest.main()
