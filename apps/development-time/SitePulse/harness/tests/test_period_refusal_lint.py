"""Tests for scripts/period_refusal_lint.py."""
import tempfile
import unittest
from pathlib import Path

from scripts.period_refusal_lint import run_lint, scan_service_file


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
