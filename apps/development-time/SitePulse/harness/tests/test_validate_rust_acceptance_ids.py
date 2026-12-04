from __future__ import annotations

import unittest
import sys
import contextlib
import io
import json
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from scripts.validate_rust_acceptance_ids import compiled_test_names, validate_acceptance_ids


class RustAcceptanceIdValidation(unittest.TestCase):
    def test_compiled_module_paths_are_matched_and_ignored_tests_are_separate(self):
        runnable, ignored = compiled_test_names({
            "rust-suites": {
                "sitepulse-backend": {
                    "kind": "lib",
                    "package-id": "path+file:///backend#sitepulse-backend@1.0.0",
                    "binary-id": "sitepulse-backend",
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

    def test_same_test_path_in_multiple_library_targets_is_ambiguous(self):
        suites = {
            name: {
                "kind": "lib",
                "package-id": f"path+file:///{name}#crate@1.0.0",
                "binary-id": name,
                "testcases": {"domain::tests::same_name": {"kind": "test", "ignored": False}},
            }
            for name in ("first-crate", "second-crate")
        }
        runnable, ignored = compiled_test_names({"rust-suites": suites})
        report = validate_acceptance_ids({"tasks": [{
            "id": "task-01",
            "acceptance_tests": ["rust:lib::domain::tests::same_name"],
        }]}, runnable, ignored)

        self.assertFalse(report["passed"])
        self.assertEqual(report["failures"][0]["status"], "ambiguous")
        self.assertEqual(len(report["failures"][0]["targets"]), 2)

    def test_json_failure_writes_summary_to_stderr_and_report_to_stdout(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            test_list = Path(temp_dir) / "tests.json"
            dag = Path(temp_dir) / "dag.json"
            test_list.write_text(json.dumps({"rust-suites": {"backend": {
                "kind": "lib", "binary-id": "backend", "testcases": {},
            }}}), encoding="utf-8")
            dag.write_text(json.dumps({"tasks": [{"id": "task-01", "acceptance_tests": [
                "rust:lib::domain::tests::missing",
            ]}]}), encoding="utf-8")
            stdout, stderr = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                from scripts.validate_rust_acceptance_ids import main
                exit_code = main(["--test-list", str(test_list), "--dag", str(dag), "--json"])

        self.assertEqual(exit_code, 1)
        self.assertIn('"status": "missing"', stdout.getvalue())
        self.assertIn("[FAIL] 1 of 1", stderr.getvalue())

    def test_text_mode_lists_targets_for_ambiguous_test_paths(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            test_list = Path(temp_dir) / "tests.json"
            dag = Path(temp_dir) / "dag.json"
            test_list.write_text(json.dumps({"rust-suites": {
                name: {
                    "kind": "lib",
                    "package-id": f"package-{name}",
                    "binary-id": name,
                    "testcases": {"domain::tests::duplicate": {"kind": "test", "ignored": False}},
                }
                for name in ("first", "second")
            }}), encoding="utf-8")
            dag.write_text(json.dumps({"tasks": [{"id": "task-01", "acceptance_tests": [
                "rust:lib::domain::tests::duplicate",
            ]}]}), encoding="utf-8")
            stdout, stderr = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                from scripts.validate_rust_acceptance_ids import main
                exit_code = main(["--test-list", str(test_list), "--dag", str(dag)])

        self.assertEqual(exit_code, 1)
        self.assertIn("ambiguous", stdout.getvalue())
        self.assertIn("package-first::first", stdout.getvalue())
        self.assertIn("package-second::second", stdout.getvalue())
        self.assertEqual(stderr.getvalue(), "")

    def test_text_mode_lists_target_for_ignored_test(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            test_list = Path(temp_dir) / "tests.json"
            dag = Path(temp_dir) / "dag.json"
            test_list.write_text(json.dumps({"rust-suites": {"backend": {
                "kind": "lib",
                "package-id": "package-backend",
                "binary-id": "backend",
                "testcases": {"domain::tests::ignored": {"kind": "test", "ignored": True}},
            }}}), encoding="utf-8")
            dag.write_text(json.dumps({"tasks": [{"id": "task-01", "acceptance_tests": [
                "rust:lib::domain::tests::ignored",
            ]}]}), encoding="utf-8")
            stdout = io.StringIO()
            with contextlib.redirect_stdout(stdout):
                from scripts.validate_rust_acceptance_ids import main
                exit_code = main(["--test-list", str(test_list), "--dag", str(dag)])

        self.assertEqual(exit_code, 1)
        self.assertIn("ignored in compiled Rust library tests (package-backend::backend)", stdout.getvalue())

    def test_text_mode_missing_test_has_no_target_suffix(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            test_list = Path(temp_dir) / "tests.json"
            dag = Path(temp_dir) / "dag.json"
            test_list.write_text(json.dumps({"rust-suites": {"backend": {
                "kind": "lib", "binary-id": "backend", "testcases": {},
            }}}), encoding="utf-8")
            dag.write_text(json.dumps({"tasks": [{"id": "task-01", "acceptance_tests": [
                "rust:lib::domain::tests::missing",
            ]}]}), encoding="utf-8")
            stdout = io.StringIO()
            with contextlib.redirect_stdout(stdout):
                from scripts.validate_rust_acceptance_ids import main
                exit_code = main(["--test-list", str(test_list), "--dag", str(dag)])

        self.assertEqual(exit_code, 1)
        failure_line = stdout.getvalue().splitlines()[0]
        self.assertEqual(
            failure_line,
            "[FAIL] task-01 rust:lib::domain::tests::missing: missing in compiled Rust library tests",
        )

    def test_bin_only_inventory_cli_exits_as_input_error(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            test_list = Path(temp_dir) / "tests.json"
            dag = Path(temp_dir) / "dag.json"
            test_list.write_text(json.dumps({"rust-suites": {"backend-bin": {
                "kind": "bin", "testcases": {},
            }}}), encoding="utf-8")
            dag.write_text(json.dumps({"tasks": [{"id": "task-01", "acceptance_tests": [
                "rust:lib::domain::tests::current",
            ]}]}), encoding="utf-8")
            stdout, stderr = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                from scripts.validate_rust_acceptance_ids import main
                exit_code = main(["--test-list", str(test_list), "--dag", str(dag), "--json"])

        self.assertEqual(exit_code, 2)
        self.assertEqual(stdout.getvalue(), "")
        self.assertIn("error: test list contains no library suites", stderr.getvalue())

    def test_rejects_missing_nextest_suite_inventory(self):
        with self.assertRaisesRegex(ValueError, "rust-suites"):
            compiled_test_names({})

    def test_rejects_malformed_suite_inventory(self):
        with self.assertRaisesRegex(ValueError, "testcases"):
            compiled_test_names({"rust-suites": {"sitepulse-backend": {}}})

    def test_rejects_inventory_without_library_suites(self):
        with self.assertRaisesRegex(ValueError, "no library suites"):
            compiled_test_names({"rust-suites": {"backend-bin": {
                "kind": "bin", "testcases": {},
            }}})


if __name__ == "__main__":
    unittest.main()
