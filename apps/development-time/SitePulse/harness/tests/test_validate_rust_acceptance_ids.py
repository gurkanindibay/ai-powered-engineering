from __future__ import annotations

import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from scripts.validate_rust_acceptance_ids import compiled_test_names, validate_acceptance_ids


class RustAcceptanceIdValidation(unittest.TestCase):
    def test_compiled_module_paths_are_matched_and_ignored_tests_are_separate(self):
        runnable, ignored = compiled_test_names({
            "rust-suites": {
                "sitepulse-backend": {
                    "testcases": {
                        "domain::dues_ledger::tests::records_payment": {"kind": "test", "ignored": False},
                        "domain::dues_ledger::tests::old_case": {"kind": "test", "ignored": True},
                        "a_benchmark": {"kind": "benchmark", "ignored": False},
                    }
                }
            }
        })

        report = validate_acceptance_ids({"tasks": [{
            "id": "task-06",
            "acceptance_tests": [
                "rust:lib::domain::dues_ledger::tests::records_payment",
                "rust:lib::domain::dues_ledger::tests::old_case",
                "rust:lib::dues_ledger::tests::missing_case",
                "flutter:test/payments_test.dart",
            ],
        }]}, runnable, ignored)

        self.assertFalse(report["passed"])
        self.assertEqual([row["status"] for row in report["results"]], ["passed", "ignored", "missing"])
        self.assertEqual(report["checked"], 3)

    def test_rejects_missing_nextest_suite_inventory(self):
        with self.assertRaisesRegex(ValueError, "rust-suites"):
            compiled_test_names({})

    def test_rejects_malformed_suite_inventory(self):
        with self.assertRaisesRegex(ValueError, "testcases"):
            compiled_test_names({"rust-suites": {"sitepulse-backend": {}}})


if __name__ == "__main__":
    unittest.main()
