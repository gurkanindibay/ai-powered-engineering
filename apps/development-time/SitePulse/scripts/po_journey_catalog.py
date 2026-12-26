#!/usr/bin/env python3
"""Journey catalogue and run results for agentic screen-based journey tests.

The catalogue (docs/testing/po-journeys/catalogue/*.json) says what to test and
changes with the app. Each run keeps its results in runs/<date>-<build>/run.json.
JOURNEY_PLAN.md and HISTORY.md are generated from both; do not edit them.

    lint                     check the catalogue, the runs and the generated files
    render                   rewrite JOURNEY_PLAN.md and HISTORY.md
    new-run --build SHA      start a run folder with every active journey pending
    record RUN ID ...        store one journey's result
    due                      journeys never scored at their current revision
    compare OLD NEW          score changes for journeys that did not change between runs
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from datetime import date
from pathlib import Path

SITEPULSE = Path(__file__).resolve().parent.parent
ROOT = SITEPULSE / "docs" / "testing" / "po-journeys"
CHARTERS = SITEPULSE / "e2e" / "agentic" / "journeys"
ROLES = ["manager", "resident", "accountant", "auditor", "saas-admin", "chain"]
FIELDS = ["id", "rev", "status", "persona", "preset", "goal", "stories", "ux_focus"]
STATUSES = ["scored", "not_testable", "pending"]
KINDS = ["full", "targeted"]


def load_catalogue(root: Path) -> list[dict]:
    files = []
    for role in ROLES:
        path = root / "catalogue" / f"{role}.json"
        if path.exists():
            files.append(json.loads(path.read_text(encoding="utf-8")) | {"role": role})
    return files


def journeys(catalogue: list[dict]) -> dict[str, dict]:
    return {row["id"]: row | {"role": group["role"]} for group in catalogue for row in group["journeys"]}


def fingerprint(journey: dict) -> str:
    """Changes when what is being tested changes, not when metadata does."""
    meaning = [journey["persona"], journey["preset"], journey["goal"], journey.get("stages", [])]
    return hashlib.sha256(json.dumps(meaning, ensure_ascii=False).encode()).hexdigest()[:12]


def load_runs(root: Path) -> list[dict]:
    runs = [json.loads(path.read_text(encoding="utf-8")) | {"dir": path.parent.name}
            for path in (root / "runs").glob("*/run.json")]
    return sorted(runs, key=lambda run: (run["date"], run["dir"]))


def quadrant(execution: int, experience: int) -> str:
    if execution >= 85:
        return "Ship-ready" if experience >= 70 else "Works but painful"
    return "Looks fine, broken" if experience >= 70 else "Rework"


def mean(values: list[int]) -> int:
    """Half-up integer mean, without floating point."""
    return (2 * sum(values) + len(values)) // (2 * len(values))


def scored(run: dict) -> list[dict]:
    return [row for row in run["results"] if row["status"] == "scored"]


def problems(root: Path, charters: Path = CHARTERS) -> list[str]:
    found: list[str] = []
    catalogue = load_catalogue(root)
    seen: set[str] = set()
    for group in catalogue:
        for row in group["journeys"]:
            name = row.get("id", "?")
            missing = [field for field in FIELDS if field not in row]
            if missing:
                found.append(f"{name}: missing {', '.join(missing)}")
                continue
            if name in seen:
                found.append(f"{name}: listed twice; an ID is never reused")
            seen.add(name)
            if row["status"] not in ("active", "retired"):
                found.append(f"{name}: status must be active or retired")
            if row["status"] == "retired" and not row.get("retired_reason"):
                found.append(f"{name}: a retired journey needs retired_reason")
            if not isinstance(row["rev"], int) or row["rev"] < 1:
                found.append(f"{name}: rev must be a positive integer")
    if found:
        return found
    known = journeys(catalogue)
    for run in load_runs(root):
        ids = [row["journey"] for row in run["results"]]
        if run["kind"] not in KINDS:
            found.append(f"{run['dir']}: kind must be one of {', '.join(KINDS)}")
        if len(ids) != len(set(ids)):
            found.append(f"{run['dir']}: a journey has two results")
        for row in run["results"]:
            where = f"{run['dir']} {row['journey']}"
            journey = known.get(row["journey"])
            if journey is None:
                found.append(f"{where}: not in the catalogue; retire journeys, do not delete them")
                continue
            if row["rev"] > journey["rev"]:
                found.append(f"{where}: result rev {row['rev']} is newer than the catalogue")
            if row["rev"] == journey["rev"] and row["fingerprint"] != fingerprint(journey):
                found.append(f"{where}: goal, persona or preset changed after it was run; raise its rev")
            if row["status"] not in STATUSES:
                found.append(f"{where}: unknown status {row['status']!r}")
            if row["status"] == "scored" and not all(
                isinstance(row.get(key), int) and 0 <= row[key] <= 100 for key in ("execution", "experience")
            ):
                found.append(f"{where}: execution and experience must be 0-100")
    for path in sorted(charters.glob("*.yaml")):
        if path.stem not in known:
            found.append(f"{path.name}: headless charter has no catalogue journey")
    return found


def render_plan(catalogue: list[dict]) -> str:
    lines = [
        "# Agentic journey test plan", "",
        "<!-- Generated by scripts/po_journey_catalog.py render from catalogue/*.json. Do not edit. -->", "",
        "What [agentic screen-based journey tests](../TEST_STRATEGY.md#agentic-screen-based-journey-tests) walk. "
        "Structure and how to change a journey: [README](README.md). A goal is what the tester is given; "
        "the screens are for them to find.", "",
        "Viewports: desktop 1280x800 and the key screens at 375x812; resident journeys primarily at 375x812. "
        "Presets come from `scripts/pm_scenarios`, and expected amounts from the seeded manifest.",
    ]
    for group in catalogue:
        active = [row for row in group["journeys"] if row["status"] == "active"]
        lines += ["", f"## {group['title']} ({group['issue']})", "",
                  "| ID | Rev | Persona | Preset | Goal in user words | Stories | UX focus |",
                  "| --- | ---: | --- | --- | --- | --- | --- |"]
        for row in active:
            lines.append("| {id} | {rev} | {persona} | {preset} | {goal} | {s} | {u} |".format(
                s=row["stories"] or "-", u=row["ux_focus"] or "-", **{k: row[k] for k in FIELDS[:6]}))
        for row in active:
            if row.get("stages"):
                lines += ["", f"`{row['id']}` stages, each starting from the previous end state:", "",
                          "| Stage | Persona | Goal |", "| --- | --- | --- |"]
                lines += [f"| {n} | {stage['persona']} | {stage['goal']} |"
                          for n, stage in enumerate(row["stages"], 1)]
    retired = [row for group in catalogue for row in group["journeys"] if row["status"] == "retired"]
    if retired:
        lines += ["", "## Retired", ""] + [f"- {row['id']}: {row['retired_reason']}" for row in retired]
    return "\n".join(lines) + "\n"


def render_history(runs: list[dict]) -> str:
    lines = [
        "# Journey test history", "",
        "<!-- Generated by scripts/po_journey_catalog.py render from runs/*/run.json. Do not edit. -->", "",
        "Grades are comparable only for journeys whose revision did not change: use `compare`.", "",
        "| Run | Build | Kind | Scored | Pending | UX grade | Execution | Ship-ready |",
        "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |",
    ]
    for run in reversed(runs):
        done = scored(run)
        grade = mean([row["experience"] for row in done]) if done else "-"
        execution = mean([row["execution"] for row in done]) if done else "-"
        ready = sum(quadrant(row["execution"], row["experience"]) == "Ship-ready" for row in done)
        pending = sum(row["status"] == "pending" for row in run["results"])
        link = f"runs/{run['dir']}/SUMMARY.md"
        lines.append(f"| [{run['dir']}]({link}) | `{run['build']}` | {run['kind']} | {len(done)} | {pending} "
                     f"| {grade} | {execution} | {ready} |")
    return "\n".join(lines) + "\n"


def generated(root: Path) -> dict[Path, str]:
    return {root / "JOURNEY_PLAN.md": render_plan(load_catalogue(root)),
            root / "HISTORY.md": render_history(load_runs(root))}


def write_run(root: Path, run: dict) -> None:
    body = {key: value for key, value in run.items() if key != "dir"}
    path = root / "runs" / run["dir"] / "run.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(body, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def new_run(root: Path, build: str, day: str, only: list[str]) -> str:
    known = journeys(load_catalogue(root))
    if not re.fullmatch(r"[0-9a-f]{7,40}", build):
        raise ValueError("--build must be a commit hash")
    date.fromisoformat(day)
    unknown = [name for name in only if name not in known or known[name]["status"] != "active"]
    if unknown:
        raise ValueError(f"Not active journeys: {', '.join(unknown)}")
    name = f"{day}-{build[:8]}"
    if (root / "runs" / name / "run.json").exists():
        raise ValueError(f"Run {name} already exists")
    chosen = only or [key for key, row in known.items() if row["status"] == "active"]
    write_run(root, {
        "dir": name, "date": day, "build": build[:8], "kind": "targeted" if only else "full",
        "results": [{"journey": key, "rev": known[key]["rev"], "fingerprint": fingerprint(known[key]),
                     "status": "pending"} for key in chosen],
    })
    return name


def find_run(root: Path, name: str) -> dict:
    for run in load_runs(root):
        if run["dir"] == name:
            return run
    raise ValueError(f"Unknown run {name}")


def record(root: Path, name: str, journey: str, status: str, execution: int | None,
           experience: int | None, issues: list[int]) -> None:
    run = find_run(root, name)
    row = next((row for row in run["results"] if row["journey"] == journey), None)
    if row is None:
        raise ValueError(f"{journey} is not part of run {name}")
    if status == "scored" and not all(v is not None and 0 <= v <= 100 for v in (execution, experience)):
        raise ValueError("A scored journey needs --execution and --experience between 0 and 100")
    row.update(status=status, issues=issues)
    for key, value in (("execution", execution), ("experience", experience)):
        row.pop(key, None)
        if status == "scored":
            row[key] = value
    write_run(root, run)


def due(root: Path) -> list[str]:
    done = {(row["journey"], row["rev"]) for run in load_runs(root) for row in scored(run)}
    return [key for key, row in journeys(load_catalogue(root)).items()
            if row["status"] == "active" and (key, row["rev"]) not in done]


def compare(root: Path, old: str, new: str) -> dict:
    before = {row["journey"]: row for row in scored(find_run(root, old))}
    after = {row["journey"]: row for row in scored(find_run(root, new))}
    both = [key for key in after if key in before]
    same = [key for key in both if before[key]["fingerprint"] == after[key]["fingerprint"]]
    rows = [{"journey": key,
             "execution": [before[key]["execution"], after[key]["execution"]],
             "experience": [before[key]["experience"], after[key]["experience"]]} for key in same]
    return {"journeys": rows,
            "ux_grade": [mean([r["experience"][i] for r in rows]) for i in (0, 1)] if rows else None,
            "changed": sorted(set(both) - set(same)),
            "only_old": sorted(set(before) - set(after)), "only_new": sorted(set(after) - set(before))}


def parser() -> argparse.ArgumentParser:
    main = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    main.add_argument("--root", type=Path, default=ROOT, help=argparse.SUPPRESS)
    main.add_argument("--json", action="store_true", help="Emit machine-readable JSON")
    commands = main.add_subparsers(dest="command", required=True)
    commands.add_parser("lint")
    commands.add_parser("render")
    start = commands.add_parser("new-run")
    start.add_argument("--build", required=True)
    start.add_argument("--date", default=date.today().isoformat())
    start.add_argument("--journey", action="append", default=[], help="Limit to these journeys (repeatable)")
    store = commands.add_parser("record")
    store.add_argument("run")
    store.add_argument("journey")
    store.add_argument("--status", choices=STATUSES, default="scored")
    store.add_argument("--execution", type=int)
    store.add_argument("--experience", type=int)
    store.add_argument("--issue", type=int, action="append", default=[])
    commands.add_parser("due")
    diff = commands.add_parser("compare")
    diff.add_argument("old")
    diff.add_argument("new")
    return main


def run_command(args: argparse.Namespace) -> tuple[object, int]:
    root = args.root
    if args.command == "lint":
        found = problems(root)
        if not found:
            found = [f"{path.name} is stale: run render" for path, text in generated(root).items()
                     if not path.exists() or path.read_text(encoding="utf-8") != text]
        return {"problems": found}, 1 if found else 0
    if args.command == "render":
        for path, text in generated(root).items():
            path.write_text(text, encoding="utf-8")
        return {"written": [path.name for path in generated(root)]}, 0
    if args.command == "new-run":
        return {"run": new_run(root, args.build, args.date, args.journey)}, 0
    if args.command == "record":
        record(root, args.run, args.journey, args.status, args.execution, args.experience, args.issue)
        return {"recorded": args.journey}, 0
    if args.command == "due":
        return {"due": due(root)}, 0
    return compare(root, args.old, args.new), 0


def main(argv: list[str] | None = None) -> int:
    args = parser().parse_args(argv)
    try:
        result, code = run_command(args)
    except (ValueError, KeyError, OSError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    if args.json or args.command == "compare":
        print(json.dumps(result, ensure_ascii=False, indent=1))
    else:
        for key, value in result.items():
            for item in value if isinstance(value, list) else [value]:
                print(f"{key}: {item}")
    return code


if __name__ == "__main__":
    sys.exit(main())
