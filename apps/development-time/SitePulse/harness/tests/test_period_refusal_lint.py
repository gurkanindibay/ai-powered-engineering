"""Tests for scripts/period_refusal_lint.py."""
import tempfile
import unittest
from pathlib import Path

from scripts.period_refusal_lint import (
    FLUTTER_CATALOGUE,
    ROOT,
    RUST_CATALOGUE,
    run_lint,
    scan_flutter_file,
    scan_service_file,
)


def _seed_catalogues(root: Path) -> None:
    rust_path = root / RUST_CATALOGUE.relative_to(ROOT)
    dart_path = root / FLUTTER_CATALOGUE.relative_to(ROOT)
    rust_path.parent.mkdir(parents=True, exist_ok=True)
    dart_path.parent.mkdir(parents=True, exist_ok=True)
    rust_path.write_text(
        "\n".join(f'"RC-{i}"' for i in range(1, 11)),
        encoding="utf-8",
    )
    dart_path.write_text(
        "\n".join(f"'RC-{i}'" for i in range(1, 11)),
        encoding="utf-8",
    )


class PeriodRefusalLintTests(unittest.TestCase):
    def test_repo_passes_period_refusal_lint(self):
        findings = run_lint()
        self.assertEqual(findings, [])

    def test_flags_period_refusal_without_rc_code(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            target = root / "backend" / "src" / "services" / "billing_period_service.rs"
            target.parent.mkdir(parents=True)
            target.write_text(
                'return Err(conflict("Reopen later billing periods first"));\n',
                encoding="utf-8",
            )
            findings = scan_service_file(target, root)
            self.assertEqual(len(findings), 1)
            self.assertEqual(findings[0].rule, "missing-rc-code")

    def test_run_lint_scans_db_files_and_flags_missing_rc_code(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_catalogues(root)
            db_target = root / "backend" / "src" / "db" / "billing_period_repository.rs"
            db_target.parent.mkdir(parents=True)
            db_target.write_text(
                'return Err(conflict("Close earlier billing periods first"));\n',
                encoding="utf-8",
            )
            findings = run_lint(root)
            self.assertEqual(len(findings), 1)
            self.assertEqual(findings[0].rule, "missing-rc-code")
            self.assertEqual(findings[0].file, "backend/src/db/billing_period_repository.rs")


class ScreenBypassTests(unittest.TestCase):
    IMPORT = "import 'package:x/period_refusal_catalogue.dart';\n"

    def _scan(self, source: str, siblings: dict[str, str] | None = None):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            lib = root / "flutter" / "lib"
            lib.mkdir(parents=True)
            for name, text in (siblings or {}).items():
                (lib / name).write_text(text, encoding="utf-8")
            target = lib / "screen.dart"
            target.write_text(source, encoding="utf-8")
            return scan_flutter_file(target, root)

    def test_flags_hand_written_refusal_text(self):
        findings = self._scan("final text = 'RC-7: earlier';\n")
        self.assertEqual([f.rule for f in findings], ["screen-bypasses-catalogue"])

    def test_importing_the_catalogue_does_not_exempt_a_file(self):
        parse = "final c = PeriodRefusalCatalogue.parseCode(e);\n"
        self.assertEqual(len(self._scan(self.IMPORT + parse)), 1)
        self.assertEqual(len(self._scan(self.IMPORT + "f('RC-9');\n")), 1)

    def test_passes_a_file_that_shows_the_catalogue_text(self):
        source = self.IMPORT + (
            "final c = PeriodRefusalCatalogue.parseCode(e);\n"
            "show(PeriodRefusalCatalogue.forCode(c!).messageTr);\n"
        )
        self.assertEqual(self._scan(source), [])

    def test_hand_off_passes_only_when_the_named_file_shows_the_text(self):
        source = (
            "// period-refusal: shown by view.dart\n"
            "final c = PeriodRefusalCatalogue.parseCode(e);\n"
        )
        shows = {"view.dart": "PeriodRefusalCatalogue.forCode(c);\n"}
        self.assertEqual(self._scan(source, shows), [])
        self.assertEqual(len(self._scan(source, {"view.dart": "\n"})), 1)
