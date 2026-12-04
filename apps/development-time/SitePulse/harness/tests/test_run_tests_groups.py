"""The CI gate groups in scripts/run_tests.py must cover every gate exactly once.

CI runs one job per group (`run_tests.py --group <name>`), so a gate in ORDER that no group
lists, or a group that no CI job runs, would silently never run in CI.
"""
import importlib.util
import io
import re
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

PROJECT_ROOT = Path(__file__).resolve().parents[2]
REPO_ROOT = PROJECT_ROOT.parents[2]
WORKFLOW = REPO_ROOT / ".github" / "workflows" / "sitepulse-ci.yml"


def _load_run_tests():
    spec = importlib.util.spec_from_file_location("sitepulse_run_tests", PROJECT_ROOT / "scripts" / "run_tests.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


run_tests = _load_run_tests()
import ci_case_results

DOMAIN_MODULE_DECLARATION = re.compile(
    r"^\s*(?:(?:pub(?:\([^)]*\))?)\s+)?mod\s+([A-Za-z_][A-Za-z0-9_]*)\s*;",
    re.MULTILINE,
)


class GateGroupTests(unittest.TestCase):
    # covers: SC-05-05-01
    def test_groups_partition_order(self):
        grouped = [gate for gates in run_tests.GATE_GROUPS.values() for gate in gates]
        self.assertEqual(len(grouped), len(set(grouped)), "a gate is listed in more than one group")
        self.assertEqual(set(grouped), set(run_tests.ORDER), "groups must list every gate in ORDER exactly once")

    def test_every_gate_is_known(self):
        self.assertFalse(set(run_tests.ORDER) - set(run_tests.GATES))

    def test_rust_ci_commands_cover_every_workspace_crate(self):
        for gate_name in ("rust-build", "rust-clippy", "rust-test", "money-fixtures"):
            cargo_commands = [
                command
                for command in run_tests.GATES[gate_name]
                if command.argv and command.argv[0] == "cargo"
            ]
            self.assertTrue(cargo_commands, f"{gate_name} must include a Cargo command")
            for command in cargo_commands:
                self.assertIn("--workspace", command.argv, f"{gate_name} must include domain crate tests")
        standards_command = run_tests.GATES["rust-standards-lint"][0]
        self.assertIn("rust_standards_lint.py", standards_command.argv[1])

    def test_domain_changes_select_only_relevant_areas(self):
        def matched(path):
            return {
                name for name, area in run_tests.AREAS.items()
                if any(re.search(pattern, path) for pattern in area.path_patterns)
            }

        self.assertIn(
            "finance",
            matched("backend/crates/sitepulse-domain/src/domain/apportionment.rs"),
        )
        self.assertNotIn(
            "finance",
            matched("backend/crates/sitepulse-domain/src/domain/unit_state.rs"),
        )
        self.assertNotIn(
            "auth",
            matched("backend/crates/sitepulse-domain/src/domain/ids.rs"),
        )
        self.assertIn(
            "finance",
            matched("backend/crates/sitepulse-domain/src/domain/accrual_schedule.rs"),
        )
        self.assertIn(
            "residents",
            matched("backend/crates/sitepulse-domain/src/domain/unit_state.rs"),
        )
        self.assertIn(
            "auth",
            matched("backend/crates/sitepulse-domain/src/domain/fingerprint.rs"),
        )

    def test_every_domain_module_has_a_targeted_area_or_core_only_mapping(self):
        domain_mod = PROJECT_ROOT / "backend" / "crates" / "sitepulse-domain" / "src" / "domain" / "mod.rs"
        modules = DOMAIN_MODULE_DECLARATION.findall(domain_mod.read_text(encoding="utf-8"))
        self.assertTrue(modules)
        self.assertEqual(self._unmapped_domain_modules(modules), [])

    @staticmethod
    def _unmapped_domain_modules(modules):
        unmapped = []
        for module in modules:
            path = f"backend/crates/sitepulse-domain/src/domain/{module}.rs"
            matches = {
                name for name, area in run_tests.AREAS.items()
                if any(re.search(pattern, path) for pattern in area.path_patterns)
            }
            if module in run_tests.CORE_ONLY_DOMAIN_MODULES:
                if matches != {"core"}:
                    unmapped.append(module)
            elif not matches - {"core"}:
                unmapped.append(module)
        return unmapped

    def test_domain_module_guard_recognizes_visibility_and_digit_names(self):
        declarations = """\
mod example_private;
pub(crate) mod example2;
pub(in crate::domain) mod restricted3;
"""
        modules = DOMAIN_MODULE_DECLARATION.findall(declarations)
        self.assertEqual(modules, ["example_private", "example2", "restricted3"])
        self.assertEqual(
            self._unmapped_domain_modules(modules),
            ["example_private", "example2", "restricted3"],
        )

    def test_area_library_tests_run_across_workspace_crates(self):
        captured = []
        plan = run_tests.build_area_execution_plan(["finance"])

        def capture_command(name, spec, root):
            if name.startswith("rust-area-unit"):
                captured.append(spec.argv)
            return run_tests.GateResult(name, True)

        with mock.patch.object(run_tests, "run_gate", return_value=run_tests.GateResult("gate", True)), \
                mock.patch.object(run_tests, "run_command", side_effect=capture_command), \
                mock.patch.object(run_tests, "announce"), \
                mock.patch.object(run_tests, "record"):
            run_tests.execute_area_plan(plan, PROJECT_ROOT)

        self.assertEqual(len(captured), 1)
        self.assertIn("--workspace", captured[0])
        self.assertEqual(captured[0][1:3], ["nextest", "run"])
        self.assertIn("-E", captured[0])
        self.assertIn("test(/accrual_schedule::/)", captured[0][-1])
        self.assertIn("test(/virtual_iban::/)", captured[0][-1])

    def test_report_gate_manifest_tracks_ci_group_partition(self):
        expected = dict(run_tests.GATE_GROUPS)
        expected["verify"] = expected.pop("final")
        self.assertEqual(ci_case_results.expected_gates(), expected)

    def test_lint_gates_run_before_compiles(self):
        order = run_tests.ORDER
        first_compile = order.index("rust-build")
        for gate in run_tests.GATE_GROUPS["lint"]:
            self.assertLess(order.index(gate), first_compile, gate)
        self.assertEqual(order[-1], "test-run-recorded")

    # covers: SC-05-05-01
    def test_one_command_runs_every_lane_and_returns_their_exit_code(self):
        executed = []

        def passing(name, root):
            executed.append(name)
            return run_tests.GateResult(name, True)

        # A root with no backend/.env: main must not load local database settings,
        # and SUMMARY is restored after the call.
        with tempfile.TemporaryDirectory() as bare_root:
            with mock.patch.object(run_tests, "ROOT", Path(bare_root)), \
                    mock.patch.object(run_tests, "SUMMARY", False), \
                    mock.patch.object(run_tests, "run_gate", passing), redirect_stdout(io.StringIO()):
                self.assertEqual(run_tests.main([]), 0, "exit code 0 when every gate passes")
        self.assertEqual(executed, run_tests.ORDER, "the single command runs every gate in order")
        for lane in ("harness-selftest", "feature-traceability", "rust-test", "flutter-test"):
            self.assertIn(lane, executed, f"the {lane} lane executes")
        self.assertIn(
            "harness/tests",
            [arg for spec in run_tests.GATES["harness-selftest"] for arg in spec.argv],
            "the harness lane runs the suite that holds the task DAG tests",
        )

        def rust_fails(name, root):
            return run_tests.GateResult(name, name != "rust-test")

        with tempfile.TemporaryDirectory() as bare_root:
            with mock.patch.object(run_tests, "ROOT", Path(bare_root)), \
                    mock.patch.object(run_tests, "SUMMARY", False), \
                    mock.patch.object(run_tests, "run_gate", rust_fails), redirect_stdout(io.StringIO()):
                self.assertEqual(run_tests.main([]), 1, "a failing gate makes the exit code non-zero")

    def test_unknown_group_is_rejected(self):
        self.assertEqual(run_tests.main(["--group", "nope"]), 2)

    @unittest.skipUnless(WORKFLOW.exists(), "workflow file not in this checkout")
    def test_ci_runs_every_group(self):
        used = set()
        for match in re.finditer(r"run_tests\.py\s+--group\s+([a-z0-9,-]+)", WORKFLOW.read_text()):
            used.update(match.group(1).split(","))
        self.assertEqual(used, set(run_tests.GATE_GROUPS), "every gate group must run in sitepulse-ci.yml")


if __name__ == "__main__":
    unittest.main()
