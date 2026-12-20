"""Per-layer test metrics (issue #1362): classification, aggregation, schema and Pages sanitising."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import pages_site  # noqa: E402
import product_status as ps  # noqa: E402
import test_layers as tl  # noqa: E402


def case(suite, runner, native_id, status="passed"):
    return {"suite": suite, "runner": runner, "native_id": native_id, "status": status}


E2E = {
    "tests.test_a::test_ui": {"layer": "gui", "declared": None, "inferred": "gui"},
    "tests.test_a::test_api": {"layer": "api", "declared": "api", "inferred": "api"},
    "tests.test_m::test_sum": {"layer": "math", "declared": "math", "inferred": "api"},
    "tests.test_features::*": {"layer": "gui", "declared": None, "inferred": "gui"},
}


class ClassifyTest(unittest.TestCase):
    def write(self, files):
        root = Path(tempfile.mkdtemp())
        (root / "tests").mkdir()
        for name, text in files.items():
            (root / "tests" / name).write_text(text)
        return root / "tests"

    def test_browser_fixtures_and_transitive_fixtures_are_gui_and_the_rest_api(self):
        tests = self.write({"test_x.py": (
            "import pytest\n"
            "@pytest.fixture\ndef ui(login_page):\n    return 1\n"
            "def test_direct(page):\n    pass\n"
            "def test_transitive(ui):\n    pass\n"
            "def test_api_only(api, stack):\n    pass\n"
            "@pytest.mark.layer('math')\ndef test_math():\n    pass\n")})
        found = tl.classify_e2e_tests(tests)
        self.assertEqual(found["tests.test_x::test_direct"]["layer"], "gui")
        self.assertEqual(found["tests.test_x::test_transitive"]["layer"], "gui")
        self.assertEqual(found["tests.test_x::test_api_only"]["layer"], "api")
        self.assertEqual(found["tests.test_x::test_math"], {"layer": "math", "declared": "math", "inferred": "api"})

    def test_pytest_bdd_modules_are_gui(self):
        tests = self.write({"test_features.py": "from pytest_bdd import scenarios\nscenarios('x')\n"})
        self.assertEqual(tl.classify_e2e_tests(tests)["tests.test_features::*"]["layer"], "gui")

    def test_check_flags_a_label_that_contradicts_the_test_body(self):
        tests = self.write({"test_y.py": (
            "import pytest\n@pytest.mark.layer('api')\ndef test_lies(page):\n    pass\n"
            "@pytest.mark.layer('nope')\ndef test_unknown(api):\n    pass\n")})
        problems = tl.check_e2e_layers(tl.classify_e2e_tests(tests))
        self.assertEqual(len(problems), 2)

    def test_check_flags_same_named_tests_in_two_classes_of_one_module(self):
        tests = self.write({"test_z.py": (
            "class TestA:\n    def test_same(self, api):\n        pass\n"
            "class TestB:\n    def test_same(self, page):\n        pass\n")})
        found = tl.classify_e2e_tests(tests)
        self.assertEqual(found["tests.test_z::test_same"]["duplicates"], 2)
        problems = tl.check_e2e_layers(found)
        self.assertEqual(len(problems), 1)
        self.assertIn("with different layers", problems[0])

    def test_repository_tests_have_no_contradicting_labels_and_label_every_non_browser_test(self):
        found = tl.classify_e2e_tests()
        self.assertEqual(tl.check_e2e_layers(found), [])
        self.assertTrue(all(row["declared"] for row in found.values() if row["layer"] != "gui" and row["inferred"] != "gui"))
        self.assertGreater(sum(1 for key, row in found.items() if row["layer"] == "math"), 0)


class AggregateTest(unittest.TestCase):
    def test_counts_per_layer_with_e2e_breakdown(self):
        cases = [
            case("e2e", "pytest-playwright", "tests.test_a::test_ui[chromium]"),
            case("e2e", "pytest-playwright", "tests.test_a::test_ui[webkit]", "failed"),
            case("e2e", "pytest-playwright", "tests.test_a::test_api"),
            case("e2e", "pytest-playwright", "tests.test_m::test_sum", "skipped"),
            case("e2e", "pytest-playwright", "tests.test_features::test_scenario_one"),
            case("flutter", "flutter", "test/a_test.dart::x"),
            case("rust", "cargo", "mod::t"), case("rust-db-test", "cargo", "mod::t2", "failed"),
            case("harness-selftest", "unittest", "T.t"),
            case("money-fixtures", "flutter", "fixture"),
        ]
        report = tl.aggregate(cases, E2E)
        rows = {row["layer"]: row for row in report["layers"]}
        self.assertEqual(report["schema"], 1)
        self.assertEqual((rows["playwright_ui"]["total"], rows["playwright_ui"]["passed"], rows["playwright_ui"]["failed"]), (3, 2, 1))
        self.assertEqual(rows["e2e_api_sql"]["total"], 2)
        self.assertEqual(rows["e2e_api_sql"]["skipped"], 1)
        self.assertEqual(rows["flutter_widget"]["total"], 1)
        self.assertEqual((rows["rust_backend"]["total"], rows["rust_backend"]["failed"]), (2, 1))
        self.assertEqual(rows["other"]["total"], 2)
        self.assertEqual(report["total"], len(cases))
        self.assertEqual(report["e2e_breakdown"]["api"]["total"], 1)
        self.assertEqual(report["e2e_breakdown"]["math"]["skipped"], 1)
        self.assertEqual([row["label"] for row in report["layers"]][:4],
                         ["Playwright UI", "Flutter Widget", "E2E API/SQL", "Rust Backend"])

    def test_class_based_junit_names_resolve_and_unmapped_browser_cases_stay_ui(self):
        e2e = {"tests.journeys.test_j::test_step": {"layer": "api", "declared": "api", "inferred": "api"}}
        report = tl.aggregate([case("e2e", "pytest-playwright", "tests.journeys.test_j.TestJ::test_step"),
                               case("e2e", "pytest-playwright", "tests.unknown::test_z")], e2e)
        rows = {row["layer"]: row for row in report["layers"]}
        self.assertEqual((rows["e2e_api_sql"]["total"], rows["playwright_ui"]["total"]), (1, 1))

    def test_empty_input_has_all_layers_with_zero_counts(self):
        report = tl.aggregate([], {})
        self.assertEqual(len(report["layers"]), 5)
        self.assertEqual(report["total"], 0)

    def test_markdown_lists_each_layer(self):
        text = tl.render_markdown(tl.aggregate([case("rust", "cargo", "a")], E2E))
        for label in ("Playwright UI", "Flutter Widget", "E2E API/SQL", "Rust Backend"):
            self.assertIn(label, text)


class SnapshotAndPagesTest(unittest.TestCase):
    def layers(self):
        return tl.aggregate([case("rust", "cargo", "a"), case("e2e", "pytest-playwright", "tests.test_a::test_api")], E2E)

    def test_snapshot_carries_layers_only_when_provided(self):
        import feature_traceability as ft
        catalogue = ft.load_catalogue()
        with_layers = ps.build_snapshot(catalogue, [], {"test_layers": self.layers()})
        self.assertEqual(with_layers["test_layers"]["schema"], 1)
        self.assertNotIn("test_layers", ps.build_snapshot(catalogue, [], {}))

    def test_pages_snapshot_keeps_known_layers_and_drops_unknown_or_non_numeric_fields(self):
        raw = {"layers": [{"layer": "rust_backend", "label": "Rust Backend", "total": 3, "passed": 2, "failed": "x", "evil": 1},
                          {"layer": "unknown", "label": "x", "total": 9}],
               "e2e_breakdown": {"api": {"total": 4}, "bogus": {"total": 1}}}
        clean = pages_site._safe_test_layers(raw)
        self.assertEqual(clean["layers"], [{"layer": "rust_backend", "label": "Rust Backend", "total": 3, "passed": 2}])
        self.assertEqual(clean["e2e_breakdown"], {"api": {"total": 4}})
        self.assertIsNone(pages_site._safe_test_layers({"layers": []}))
        self.assertIsNone(pages_site._safe_test_layers("x"))

    def test_dashboard_renders_the_layers_section(self):
        section = ps._layers_section(self.layers())
        self.assertIn("Tests by layer", section)
        self.assertIn("Playwright UI", section)
        self.assertEqual(ps._layers_section(None), "")


if __name__ == "__main__":
    unittest.main()
