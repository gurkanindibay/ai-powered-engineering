#!/usr/bin/env python3
"""Validate engineering-harness acceptance scenarios and evidence references."""

from __future__ import annotations

import argparse
import ast
import json
import re
import sys
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "specs/engineering-harness/catalog.json"
EVIDENCE = ROOT / "specs/engineering-harness/evidence.json"
SCENARIO_ID = re.compile(r"^HSC-\d{2}-\d{2}-\d{2}$")
LANES = {"deterministic", "integration", "container", "adapter", "live"}


class CatalogueError(ValueError):
    """Raised when the catalogue or evidence map is inconsistent."""


def load_json(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise CatalogueError(f"{path.relative_to(ROOT)}: {error}") from error
    if not isinstance(value, dict):
        raise CatalogueError(f"{path.relative_to(ROOT)} must contain a JSON object")
    return value


def unittest_cases() -> tuple[set[str], dict[str, Path]]:
    cases: set[str] = set()
    modules: dict[str, Path] = {}
    for path in (ROOT / "tests").rglob("test_*.py"):
        relative = path.relative_to(ROOT / "tests")
        # Workflow suites are discovered with their suite directory as the
        # unittest top-level, so case IDs start at the module inside that dir.
        module = ".".join(relative.with_suffix("").parts[1:])
        modules[module] = path
        try:
            tree = ast.parse(path.read_text(encoding="utf-8"))
        except (OSError, SyntaxError) as error:
            raise CatalogueError(f"cannot inspect {path.relative_to(ROOT)}: {error}") from error
        for node in ast.walk(tree):
            if not isinstance(node, ast.ClassDef):
                continue
            for method in node.body:
                if isinstance(method, (ast.FunctionDef, ast.AsyncFunctionDef)) and method.name.startswith("test_"):
                    cases.add(f"{module}.{node.name}.{method.name}")
    return cases, modules


def fixture_ids() -> set[str]:
    path = ROOT / "config/engineering-harness/coordinator-scenarios.json"
    data = load_json(path)
    scenarios = data.get("scenarios")
    if not isinstance(scenarios, list):
        raise CatalogueError("coordinator-scenarios.json must contain a scenarios array")
    return {item["id"] for item in scenarios if isinstance(item, dict) and isinstance(item.get("id"), str)}


def validate() -> dict[str, int]:
    catalog = load_json(CATALOG)
    evidence_doc = load_json(EVIDENCE)
    epics = catalog.get("epics")
    stories = catalog.get("stories")
    evidence = evidence_doc.get("evidence")
    if not all(isinstance(value, list) for value in (epics, stories, evidence)):
        raise CatalogueError("catalog.json needs epics and stories arrays; evidence.json needs evidence array")

    epic_ids = [item.get("id") for item in epics if isinstance(item, dict)]
    story_ids = [item.get("id") for item in stories if isinstance(item, dict)]
    if len(epic_ids) != len(epics) or len(set(epic_ids)) != len(epic_ids):
        raise CatalogueError("epic IDs must be present and unique")
    if len(story_ids) != len(stories) or len(set(story_ids)) != len(story_ids):
        raise CatalogueError("story IDs must be present and unique")
    epic_by_id = {item["id"]: item for item in epics}
    story_by_id = {item["id"]: item for item in stories}
    for epic in epics:
        linked = epic.get("stories", [])
        if any(story not in story_by_id for story in linked):
            raise CatalogueError(f"{epic['id']} references an unknown story")
    for story in stories:
        if story.get("epic") not in epic_by_id or story["id"] not in epic_by_id[story["epic"]].get("stories", []):
            raise CatalogueError(f"{story['id']} has an invalid epic link")
        feature = ROOT / "specs/engineering-harness" / str(story.get("feature", ""))
        if not feature.is_file():
            raise CatalogueError(f"{story['id']} feature file is missing: {feature.relative_to(ROOT)}")

    scenarios: dict[str, str] = {}
    for story in stories:
        feature = ROOT / "specs/engineering-harness" / story["feature"]
        text = feature.read_text(encoding="utf-8")
        for scenario_id in re.findall(r"(?m)^\s*@(HSC-[\w-]+)\s*$", text):
            if not SCENARIO_ID.fullmatch(scenario_id):
                raise CatalogueError(f"invalid scenario ID {scenario_id} in {feature.relative_to(ROOT)}")
            if scenario_id in scenarios:
                raise CatalogueError(f"duplicate scenario ID {scenario_id}")
            scenario_story = scenario_id.removeprefix("HSC-").rsplit("-", 1)[0]
            if scenario_story != story["id"].removeprefix("H-"):
                raise CatalogueError(f"{scenario_id} does not belong to story {story['id']}")
            scenarios[scenario_id] = story["id"]
        if not re.search(r"(?m)^\s*Scenario(?: Outline)?:", text):
            raise CatalogueError(f"{story['id']} feature has no Gherkin scenario")

    tests, modules = unittest_cases()
    fixtures = fixture_ids()
    mapped: set[str] = set()
    for item in evidence:
        if not isinstance(item, dict):
            raise CatalogueError("each evidence entry must be an object")
        scenario = item.get("scenario")
        lane, suite, case = item.get("lane"), item.get("suite"), item.get("case")
        if scenario not in scenarios:
            raise CatalogueError(f"evidence references unknown scenario {scenario!r}")
        if lane not in LANES:
            raise CatalogueError(f"{scenario} has invalid evidence lane {lane!r}")
        if not all(isinstance(value, str) and value for value in (suite, case)):
            raise CatalogueError(f"{scenario} evidence needs non-empty suite and case IDs")
        if case == "planned":
            if scenario not in {"HSC-08-01-01", "HSC-08-01-02"} or lane != "live":
                raise CatalogueError(f"planned evidence is only valid for live qualification: {scenario}")
        elif item.get("role") == "supporting":
            if case not in tests:
                raise CatalogueError(f"stale supporting unittest reference: {case}")
        elif suite == "coordinator-simulation":
            if case not in fixtures:
                raise CatalogueError(f"unknown coordinator fixture ID {case}")
        else:
            if case not in tests:
                raise CatalogueError(f"stale unittest reference: {case}")
            module = case.split(".", 1)[0]
            if module not in modules:
                raise CatalogueError(f"unknown unittest module in {case}")
            expected_suite = "tests/" + str(modules[module].relative_to(ROOT / "tests").parent)
            if suite != expected_suite:
                raise CatalogueError(f"{case} belongs to suite {expected_suite}, not {suite}")
        mapped.add(scenario)

    missing = sorted(set(scenarios) - mapped)
    if missing:
        raise CatalogueError(f"scenarios without evidence mappings: {', '.join(missing)}")
    return {"epics": len(epics), "stories": len(stories), "scenarios": len(scenarios), "evidence": len(evidence)}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json", action="store_true", help="print a machine-readable validation summary")
    args = parser.parse_args()
    try:
        summary = validate()
    except CatalogueError as error:
        if args.json:
            print(json.dumps({"ok": False, "error": str(error)}, sort_keys=True))
        else:
            print(f"Harness catalogue validation failed: {error}", file=sys.stderr)
        return 1
    if args.json:
        print(json.dumps({"ok": True, **summary}, sort_keys=True))
    else:
        print("Harness catalogue valid: " + ", ".join(f"{key}={value}" for key, value in summary.items()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
