"""Tests for scripts/period_refusal_lint.py."""
import tempfile
import unittest
from pathlib import Path

from scripts.period_refusal_lint import (
    FLUTTER_CATALOGUE,
    ROOT,
    RUST_CATALOGUE,
    run_lint,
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
