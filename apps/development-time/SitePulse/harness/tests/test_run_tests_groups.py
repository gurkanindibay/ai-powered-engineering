"""The CI gate groups in scripts/run_tests.py must cover every gate exactly once.

CI runs one job per group (`run_tests.py --group <name>`), so a gate in ORDER that no group
lists, or a group that no CI job runs, would silently never run in CI.
"""
import importlib.util
import io
import os
import re
import sys
import tempfile
import tomllib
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
    r'(?:(?P<attribute>#\s*\[\s*path\s*=\s*"(?P<path>[^"]+)"\s*\])\s*)?'
    r'(?:pub(?:\s*\([^)]*\))?\s+)?mod\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)\s*;',
    re.DOTALL,
)


def _without_rust_comments(source):
    """Strip comments from declaration-only domain/mod.rs input.

    This handles ordinary quoted #[path] strings and nested block comments, not
    character literals or raw strings. Do not reuse it as a general Rust lexer.
    """
    cleaned = []
    index = 0
    in_string = False
    escaped = False
    while index < len(source):
        char = source[index]
        following = source[index + 1] if index + 1 < len(source) else ""
        if in_string:
            cleaned.append(char)
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
            index += 1
        elif char == '"':
            in_string = True
            cleaned.append(char)
            index += 1
        elif char == "/" and following == "/":
            while index < len(source) and source[index] != "\n":
                index += 1
        elif char == "/" and following == "*":
            index += 2
            depth = 1
            while index < len(source) and depth:
                pair = source[index:index + 2]
                if pair == "/*":
                    depth += 1
                    index += 2
                elif pair == "*/":
                    depth -= 1
                    index += 2
                else:
                    if source[index] == "\n":
                        cleaned.append("\n")
                    index += 1
        else:
            cleaned.append(char)
            index += 1
    return "".join(cleaned)


def _declared_domain_module_sources(mod_file):
    """Resolve each external module declaration to the source path Rust loads."""
    module_root = mod_file.parent
    source = _without_rust_comments(mod_file.read_text(encoding="utf-8"))
    declarations = []
    for match in DOMAIN_MODULE_DECLARATION.finditer(source):
        module_name = match.group("name")
        if match.group("path") is not None:
            source_file = module_root / match.group("path")
        else:
            candidates = [
                candidate
                for candidate in (module_root / f"{module_name}.rs", module_root / module_name / "mod.rs")
                if candidate.is_file()
            ]
            if len(candidates) != 1:
                raise AssertionError(
                    f"expected one file-backed source for module {module_name!r} in {mod_file}, found {candidates}"
                )
            source_file = candidates[0]

        if not source_file.is_file():
            raise AssertionError(f"module {module_name!r} source does not exist: {source_file}")
        try:
            relative_source = source_file.relative_to(module_root)
        except ValueError as error:
            raise AssertionError(f"module {module_name!r} source escapes the domain module tree") from error

        source_path = Path("backend/crates/sitepulse-domain/src/domain") / relative_source
        declarations.append((module_name, source_path.as_posix()))

    return declarations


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
        self._assert_domain_modules_mapped(domain_mod)

    @staticmethod
    def _unmapped_domain_modules(domain_mod):
        unmapped = []
        declarations = _declared_domain_module_sources(domain_mod)
        if not declarations:
            raise AssertionError(f"no file-backed modules found in {domain_mod}")
        for module, path in declarations:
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

    def _assert_domain_modules_mapped(self, domain_mod):
        unmapped = self._unmapped_domain_modules(domain_mod)
        self.assertEqual(unmapped, [], f"domain modules have no targeted area: {unmapped}")

    def test_domain_module_guard_recognizes_visibility_and_digit_names(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            domain_mod = root / "mod.rs"
            domain_mod.write_text(
                '''#[path = "apportionment.rs"] mod example_private;
pub(crate) mod example2;
pub(in crate::domain)
mod restricted3
;
pub mod new_finance; // finance mapping must be required
''',
                encoding="utf-8",
            )
            (root / "apportionment.rs").write_text("", encoding="utf-8")
            (root / "example2").mkdir()
            (root / "example2" / "mod.rs").write_text("", encoding="utf-8")
            (root / "restricted3.rs").write_text("", encoding="utf-8")
            (root / "new_finance.rs").write_text("", encoding="utf-8")

            declarations = _declared_domain_module_sources(domain_mod)
            self.assertEqual(
                [module for module, _ in declarations],
                ["example_private", "example2", "restricted3", "new_finance"],
            )
            self.assertTrue(declarations[1][1].endswith("/example2/mod.rs"))
            self.assertEqual(
                self._unmapped_domain_modules(domain_mod),
                ["example2", "restricted3", "new_finance"],
            )
            with self.assertRaisesRegex(AssertionError, "example2.*restricted3.*new_finance"):
                self._assert_domain_modules_mapped(domain_mod)

    def test_area_rust_tests_use_exact_module_segments(self):
        captured = {}
        plan = run_tests.build_area_execution_plan(["finance"])

        def capture_command(name, spec, root):
            if name.startswith("rust-area-integration"):
                captured["integration"] = spec.argv
            elif name.startswith("rust-area-unit"):
                captured["unit"] = spec.argv
            return run_tests.GateResult(name, True)

        with mock.patch.object(run_tests, "run_gate", return_value=run_tests.GateResult("gate", True)), \
                mock.patch.object(run_tests, "run_command", side_effect=capture_command), \
                mock.patch.object(run_tests, "announce"), \
                mock.patch.object(run_tests, "record"):
            run_tests.execute_area_plan(plan, PROJECT_ROOT)

        self.assertEqual(set(captured), {"integration", "unit"})
        for command in captured.values():
            self.assertEqual(command[1:3], ["nextest", "run"])
            self.assertIn("-E", command)
        self.assertIn("test(/(^|::)accrual_schedule::/)", captured["unit"][-1])
        self.assertIn("test(/(^|::)iban::/)", captured["unit"][-1])
        self.assertIn("test(/(^|::)virtual_iban::/)", captured["unit"][-1])
        self.assertNotIn("test(/iban::/)", captured["unit"][-1])
        self.assertIn("test(/(^|::)payment_compliance_tests::/)", captured["integration"][-1])
        self.assertRegex("sitepulse_domain::domain::iban::tests::matches", r"(^|::)iban::")
        self.assertNotRegex("sitepulse_domain::domain::virtual_iban::tests::matches", r"(^|::)iban::")
        self.assertRegex("sitepulse_domain::domain::clock::tests::matches", r"(^|::)clock::")
        self.assertNotRegex("sitepulse_domain::domain::wall_clock::tests::matches", r"(^|::)clock::")
        self.assertIn("--workspace", captured["unit"])
        self.assertEqual(captured["integration"][captured["integration"].index("--profile") + 1], "ci")
        self.assertEqual(captured["unit"][captured["unit"].index("--profile") + 1], "area-unit")

        nextest_config = PROJECT_ROOT / "backend" / ".config" / "nextest.toml"
        profiles = tomllib.loads(nextest_config.read_text(encoding="utf-8"))["profile"]
        self.assertNotEqual(
            profiles["ci"]["junit"]["path"],
            profiles["area-unit"]["junit"]["path"],
        )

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


class ChangedFileGatesTest(unittest.TestCase):
    """A targeted --changed run must still run the cheap checks CI would fail on."""

    LINTS = set(run_tests.GATE_GROUPS["lint"]) - {"harness-selftest"}

    def test_docs_only_change_runs_just_the_lints(self):
        self.assertEqual(run_tests.changed_file_gates({"docs/a.md"}), self.LINTS)

    def test_language_changes_add_their_static_check(self):
        gates = run_tests.changed_file_gates({"backend/src/app.rs", "flutter/lib/main.dart"})
        self.assertEqual(gates - self.LINTS, {"rust-clippy", "flutter-analyze"})

    def test_harness_change_adds_the_selftest(self):
        for path in (
            "apps/development-time/SitePulse/harness/loop/x.py",
            "scripts/issue_select.py",
            "docs/api/openapi.json",
            "apps/development-time/SitePulse/e2e/nightly/tenant_operation_inventory.json",
        ):
            self.assertIn("harness-selftest", run_tests.changed_file_gates({path}), path)

    def test_changed_files_widen_the_area_plan(self):
        plan = run_tests.build_area_execution_plan(["finance"], changed_files={"backend/src/app.rs"})
        self.assertIn("rust-clippy", plan["gates"])
        self.assertIn("security-lint", plan["gates"])


class NotificationSenderTest(unittest.TestCase):
    """No gate may inherit a sender that reaches real people."""

    REAL_SETTINGS = {
        "SITEPULSE_NOTIFICATION_SENDER": "GMAIL",
        "SITEPULSE_GMAIL_ADDRESS": "sender@example.test",
        "SITEPULSE_GMAIL_APP_PASSWORD": "not-a-real-password",
        "SITEPULSE_NOTIFICATION_WEBHOOK_URL": "https://gateway.example.test/send",
        "SITEPULSE_NOTIFICATION_WEBHOOK_TOKEN": "not-a-real-token",
    }

    def _environment_after_loading(self, env_file_text="", shell=None):
        with tempfile.TemporaryDirectory() as root:
            (Path(root) / "backend").mkdir()
            (Path(root) / "backend" / ".env").write_text(env_file_text, encoding="utf-8")
            with mock.patch.dict(os.environ, shell or {}, clear=True), \
                    mock.patch.object(run_tests, "ROOT", Path(root)), \
                    mock.patch.object(run_tests, "SUMMARY", False), \
                    redirect_stdout(io.StringIO()):
                self.assertEqual(run_tests.main(["--area", "core", "--plan"]), 0)
                return dict(os.environ)

    def _assert_log_only(self, env):
        self.assertEqual(env["SITEPULSE_NOTIFICATION_SENDER"], "LOG")
        for name in self.REAL_SETTINGS:
            if name != "SITEPULSE_NOTIFICATION_SENDER":
                self.assertNotIn(name, env)

    def test_env_file_sender_settings_do_not_reach_gates(self):
        text = "".join(f"{name}={value}\n" for name, value in self.REAL_SETTINGS.items())
        self._assert_log_only(self._environment_after_loading(env_file_text=text))

    def test_shell_sender_settings_do_not_reach_gates(self):
        self._assert_log_only(self._environment_after_loading(shell=dict(self.REAL_SETTINGS)))


if __name__ == "__main__":
    unittest.main()
