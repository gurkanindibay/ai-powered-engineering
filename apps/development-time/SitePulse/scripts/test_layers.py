#!/usr/bin/env python3
"""Per-layer test metrics for SitePulse reports (issue #1362).

The headline "passing" count mixes browser tests with Rust, Flutter widget and API/SQL tests.
This module classifies every collected case into one reporting layer and aggregates the counts:

  playwright_ui   pytest-playwright tests that drive a browser (and pytest-bdd scenarios)
  flutter_widget  Flutter widget/unit tests (mocked backend)
  e2e_api_sql     `e2e/tests` tests that never open a browser (API/SQL) incl. pure-math
                  and ignored Cargo wrappers, reported with a `breakdown`
  rust_backend    cargo test suites
  other           harness self-tests, API system checks, schema integrity, money fixtures

An `e2e/tests` test is classified by `@pytest.mark.layer("gui"|"api"|"math"|"cargo")` when it
declares one; otherwise by static analysis: it is `gui` when it requests (directly or through a
fixture) a Playwright page, else `api`.

CLI: `python3 scripts/test_layers.py [--json] [--check]` prints the static e2e classification
and with `--check` (gate `test-layers-lint`) fails when a declared marker contradicts the inferred layer
or two tests of one module share a name. The inferred api count (107) is below the 117 API/SQL estimate in
docs/testing/e2e-ui-coverage-evaluation-2026-12-19.md because that estimate used file-level heuristics.
"""
from __future__ import annotations

import argparse
import ast
import json
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
E2E_TESTS = ROOT / "e2e" / "tests"

# Fixtures that put a Playwright page (a browser) under the test.
BROWSER_ROOTS = frozenset({"page", "context", "browser", "login_page", "login_as", "journey"})
LAYER_NAMES = ("gui", "api", "math", "cargo")

# Report layers, in display order.
REPORT_LAYERS = (
    ("playwright_ui", "Playwright UI"),
    ("flutter_widget", "Flutter Widget"),
    ("e2e_api_sql", "E2E API/SQL"),
    ("rust_backend", "Rust Backend"),
    ("other", "Other (harness, system checks)"),
)
E2E_BREAKDOWN = ("api", "math", "cargo")


def _is_fixture(node: ast.FunctionDef) -> bool:
    for deco in node.decorator_list:
        target = deco.func if isinstance(deco, ast.Call) else deco
        if (isinstance(target, ast.Attribute) and target.attr == "fixture") or \
                (isinstance(target, ast.Name) and target.id == "fixture"):
            return True
    return False


def _args(node: ast.FunctionDef) -> list[str]:
    a = node.args
    return [x.arg for x in (*a.posonlyargs, *a.args, *a.kwonlyargs)]


def _declared_layer(node: ast.FunctionDef, module_layer: str | None) -> str | None:
    for deco in node.decorator_list:
        if (isinstance(deco, ast.Call) and isinstance(deco.func, ast.Attribute) and deco.func.attr == "layer"
                and deco.args and isinstance(deco.args[0], ast.Constant)):
            return str(deco.args[0].value)
    return module_layer


def _module_layer(tree: ast.Module) -> str | None:
    for stmt in tree.body:
        if isinstance(stmt, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "pytestmark" for t in stmt.targets):
            for call in ast.walk(stmt.value):
                if (isinstance(call, ast.Call) and isinstance(call.func, ast.Attribute) and call.func.attr == "layer"
                        and call.args and isinstance(call.args[0], ast.Constant)):
                    return str(call.args[0].value)
    return None


def _browser_fixtures(trees: list[ast.Module]) -> set[str]:
    deps: dict[str, set[str]] = {}
    for tree in trees:
        for node in ast.walk(tree):
            if isinstance(node, ast.FunctionDef) and _is_fixture(node):
                deps.setdefault(node.name, set()).update(_args(node))
    browser = set(BROWSER_ROOTS)
    changed = True
    while changed:
        changed = False
        for name, needs in deps.items():
            if name not in browser and needs & browser:
                browser.add(name)
                changed = True
    return browser


def classify_e2e_tests(tests_dir: Path = E2E_TESTS) -> dict[str, dict]:
    """{"<module>::<test>": {"layer": ..., "declared": ..., "inferred": ...}} for every test function.

    `<module>` is the dotted path below `e2e` (for example `tests.test_epic06_auth`), matching a
    JUnit classname; a test class is not part of the key because test names are unique per module.
    """
    files = sorted(tests_dir.rglob("*.py"))
    trees = {path: ast.parse(path.read_text(encoding="utf-8"), filename=str(path)) for path in files}
    e2e_root = tests_dir.parent
    conftests = [ast.parse(p.read_text(encoding="utf-8")) for p in sorted(e2e_root.glob("conftest.py"))]
    browser = _browser_fixtures([*conftests, *trees.values()])
    result: dict[str, dict] = {}
    duplicates: dict[str, int] = {}
    for path, tree in trees.items():
        if not path.name.startswith("test_"):
            continue
        module = ".".join(path.relative_to(e2e_root).with_suffix("").parts)
        module_layer = _module_layer(tree)
        bdd = any(isinstance(n, ast.Call) and getattr(n.func, "id", "") == "scenarios" for n in ast.walk(tree))
        for node in ast.walk(tree):
            if not (isinstance(node, ast.FunctionDef) and node.name.startswith("test_")):
                continue
            declared = _declared_layer(node, module_layer)
            inferred = "gui" if set(_args(node)) & browser else "api"
            key = f"{module}::{node.name}"
            if key in result:
                # Same-named tests in two classes of one module share a JUnit key; keep both visible.
                duplicates[key] = duplicates.get(key, 1) + 1
                if result[key]["layer"] != (declared or inferred):
                    result[key]["conflict"] = True
                continue
            result[key] = {"layer": declared or inferred, "declared": declared, "inferred": inferred}
        if bdd:
            result[f"{module}::*"] = {"layer": "gui", "declared": None, "inferred": "gui"}
    for key, count in duplicates.items():
        result[key]["duplicates"] = count
    return result


def check_e2e_layers(classified: dict[str, dict]) -> list[str]:
    """Problems: an unknown layer name, or a `gui` label on a test that never opens a browser (and the reverse), or duplicate `<module>::<test>` keys."""
    problems = []
    for key, row in sorted(classified.items()):
        if row.get("duplicates"):
            problems.append(f"{key}: {row['duplicates']} tests share this module::name key"
                            + (" with different layers" if row.get("conflict") else "")
                            + "; rename one so reports can tell them apart")
        declared, inferred = row["declared"], row["inferred"]
        if declared is None:
            continue
        if declared not in LAYER_NAMES:
            problems.append(f"{key}: unknown layer {declared!r}")
        elif (declared == "gui") != (inferred == "gui"):
            problems.append(f"{key}: declared {declared!r} but the test {'opens' if inferred == 'gui' else 'never opens'} a browser")
    return problems


def _split_native_id(native_id: str) -> tuple[str, str]:
    parts = native_id.split("::")
    if len(parts) < 2:
        return "", native_id
    classname, name = parts[-2], parts[-1]
    return classname, name.split("[", 1)[0]


def layer_of_case(case: dict, e2e: dict[str, dict]) -> tuple[str, str | None]:
    """(report layer, e2e sublayer) of one collected case."""
    suite, runner = str(case.get("suite", "")), str(case.get("runner", ""))
    if suite == "e2e" or runner == "pytest-playwright":
        classname, name = _split_native_id(str(case.get("native_id", "")))
        # JUnit classnames of class-based tests carry the class as a trailing component.
        parts = classname.split(".")
        for end in range(len(parts), 0, -1):
            row = e2e.get(".".join(parts[:end]) + "::" + name) or e2e.get(".".join(parts[:end]) + "::*")
            if row:
                sub = row["layer"]
                return ("playwright_ui", None) if sub == "gui" else ("e2e_api_sql", sub)
        return "playwright_ui", None  # unmapped browser-suite case (e.g. generated BDD scenario)
    if suite == "flutter" or (runner == "flutter" and suite != "money-fixtures"):
        return "flutter_widget", None
    if suite in {"rust", "rust-db-test"}:
        return "rust_backend", None
    return "other", None


def aggregate(cases: list[dict], e2e: dict[str, dict] | None = None) -> dict:
    """Public per-layer counts: {"schema": 1, "layers": [...], "e2e_breakdown": {...}, "total": n}."""
    e2e = classify_e2e_tests() if e2e is None else e2e
    totals = {key: Counter() for key, _ in REPORT_LAYERS}
    breakdown: dict[str, Counter] = {key: Counter() for key in E2E_BREAKDOWN}
    for case in cases:
        if not isinstance(case, dict):
            continue
        layer, sub = layer_of_case(case, e2e)
        status = str(case.get("status", "unknown")).lower()
        bucket = {"passed": "passed", "failed": "failed", "error": "failed", "skipped": "skipped"}.get(status, "other")
        for counter in (totals[layer], breakdown[sub] if sub else None):
            if counter is not None:
                counter["total"] += 1
                counter[bucket] += 1
    layers = [{"layer": key, "label": label,
               **{f: totals[key].get(f, 0) for f in ("total", "passed", "failed", "skipped", "other")}}
              for key, label in REPORT_LAYERS]
    return {"schema": 1, "layers": layers,
            "e2e_breakdown": {key: {f: breakdown[key].get(f, 0) for f in ("total", "passed", "failed", "skipped", "other")}
                              for key in E2E_BREAKDOWN},
            "total": sum(row["total"] for row in layers)}


def render_markdown(report: dict) -> str:
    lines = ["## Tests by layer", "", "| Layer | Tests | Passed | Failed | Skipped |", "|---|---|---|---|---|"]
    for row in report.get("layers", []):
        lines.append(f"| {row['label']} | {row['total']} | {row['passed']} | {row['failed']} | {row['skipped']} |")
    br = report.get("e2e_breakdown", {})
    if br:
        lines += ["", "E2E API/SQL tests by kind: " + ", ".join(
            f"{name} {br.get(name, {}).get('total', 0)}" for name in E2E_BREAKDOWN) + "."]
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--json", action="store_true", help="print machine-readable output")
    parser.add_argument("--check", action="store_true", help="fail when a declared layer contradicts the inferred one")
    args = parser.parse_args(argv)
    classified = classify_e2e_tests()
    problems = check_e2e_layers(classified) if args.check else []
    counts = Counter(row["layer"] for row in classified.values())
    if args.json:
        print(json.dumps({"counts": dict(counts), "problems": problems,
                          "tests": classified}, indent=2, sort_keys=True))
    else:
        print("e2e/tests layers: " + ", ".join(f"{k}={v}" for k, v in sorted(counts.items())))
        for problem in problems:
            print("  " + problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
