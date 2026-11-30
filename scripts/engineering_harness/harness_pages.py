#!/usr/bin/env python3
"""Build a public-safe engineering harness status site from CI evidence."""
from __future__ import annotations

import argparse
import html
import json
import math
import re
import sys
import time
from pathlib import Path
from urllib.parse import quote
from urllib.request import Request, urlopen

# The product status report owns the look of the published site; the harness pages reuse it.
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "apps/development-time/SitePulse/scripts"))
import product_status as product  # noqa: E402

SHA = re.compile(r"^[0-9a-f]{40}$")
RUN_ID = re.compile(r"^\d{1,20}$")
WORKFLOW = "https://github.com/gurkanindibay/ai-powered-engineering/actions/runs/"
STATUSES = {"passed", "failed", "incomplete", "cancelled", "running"}


def load_json(path: Path) -> dict:
    value = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError(f"expected JSON object: {path.name}")
    return value


def safe_report(raw: dict, catalogue: dict, evidence: dict, catalogue_path: Path | None = None) -> dict:
    identity = (raw.get("run_id"), raw.get("run_attempt"), raw.get("tested_sha"))
    if (not isinstance(identity[0], str) or not RUN_ID.fullmatch(identity[0])
            or type(identity[1]) is not int or identity[1] < 1
            or not isinstance(identity[2], str) or not SHA.fullmatch(identity[2])):
        raise ValueError("invalid report identity")
    if type(raw.get("schema_version")) is not int or raw.get("status") not in STATUSES:
        raise ValueError("unsupported report schema or status")
    cv = raw.get("catalogue_version")
    if (not isinstance(cv, dict) or cv.get("schema_version") != catalogue.get("schema_version")
            or cv.get("evidence_schema_version") != evidence.get("schema_version")):
        raise ValueError("report catalogue version does not match checked out catalogue")
    for key in ("catalog_sha256", "evidence_sha256"):
        digest = cv.get(key)
        if digest is not None and (not isinstance(digest, str) or not re.fullmatch(r"[0-9a-f]{64}", digest)):
            raise ValueError("invalid catalogue or evidence digest")

    def safe_count(value: object) -> int:
        return value if type(value) is int and value >= 0 else 0

    def safe_duration(value: object) -> float | int | None:
        return value if type(value) in (int, float) and value >= 0 and math.isfinite(value) else None
    cases = []
    for group in (raw.get("suites", []), raw.get("gates", [])):
        if not isinstance(group, list):
            raise ValueError("invalid report groups")
        for row in group:
            if not isinstance(row, dict) or row.get("status") not in STATUSES | {"skipped"}:
                raise ValueError("invalid suite or gate row")
            name = row.get("name")
            if not isinstance(name, str) or len(name) > 160:
                raise ValueError("invalid suite or gate name")
            clean_cases = []
            for case in row.get("cases", []):
                if not isinstance(case, dict):
                    continue
                case_id = case.get("id")
                status = case.get("status")
                if isinstance(case_id, str) and len(case_id) <= 240 and status in {
                    "passed", "failed", "error", "skipped", "expected_failure", "unexpected_success"
                }:
                    clean_cases.append({"id": case_id, "status": status,
                                        "duration_seconds": safe_duration(case.get("duration_seconds"))})
            kind = row.get("kind", "suite")
            if kind not in {"suite", "gate", "unittest", "fixture", "workflow"}:
                kind = "suite"
            cases.append({"name": name, "kind": kind, "status": row["status"],
                          "completion": row.get("completion") if row.get("completion") in {"complete", "incomplete"} else "incomplete",
                          "expected_count": safe_count(row.get("expected_count")),
                          "observed_count": safe_count(row.get("observed_count", len(clean_cases))),
                          "duration_seconds": safe_duration(row.get("duration_seconds")),
                          "cases": clean_cases})
    rollups = raw.get("scenarios", [])
    by_id = {row.get("id"): row for row in rollups if isinstance(row, dict)} if isinstance(rollups, list) else {}
    evidence_rows = evidence.get("evidence", [])
    evidence_by_id: dict[str, list[dict]] = {}
    for item in evidence_rows if isinstance(evidence_rows, list) else []:
        if isinstance(item, dict): evidence_by_id.setdefault(item.get("scenario", ""), []).append(item)
    stories = []
    for epic in catalogue.get("epics", []):
        story_rows = []
        for story in (s for s in catalogue.get("stories", []) if s.get("epic") == epic.get("id")):
            scenario_rows = []
            feature = (catalogue_path.parent if catalogue_path else Path("specs/engineering-harness")) / story.get("feature", "")
            tag = re.compile(r"^\s*@(?P<id>[A-Z]+-\d{2}-\d{2}-\d+)\s*$")
            pending_id = None
            feature_scenarios = []
            for line in feature.read_text(encoding="utf-8").splitlines() if feature.is_file() else []:
                match = tag.match(line)
                if match:
                    pending_id = match.group("id")
                elif pending_id and (line.strip().startswith("Scenario:") or line.strip().startswith("Scenario Outline:")):
                    feature_scenarios.append((pending_id, line.split(":", 1)[1].strip()))
                    pending_id = None
            for identifier, scenario_title in feature_scenarios:
                if identifier not in evidence_by_id:
                    continue
                result = by_id.get(identifier, {})
                named = []
                for item in evidence_by_id[identifier]:
                    for group in cases:
                        if group["name"] == (f"fixture:{item['suite']}" if item.get("suite") == "coordinator-simulation" else f"unit:{item['suite']}"):
                            named.extend({"id": c["id"], "status": c["status"], "lane": item.get("lane", "unknown"),
                                          "duration_seconds": c.get("duration_seconds")}
                                         for c in group["cases"] if c["id"] == item.get("case"))
                scenario_rows.append({"id": identifier, "title": scenario_title or identifier,
                                      "lane": ", ".join(sorted({str(i.get("lane", "unknown")) for i in evidence_by_id[identifier]})),
                                      "state": result.get("status", "missing_result"), "evidence": named})
            story_rows.append({"id": story.get("id"), "title": story.get("title", story.get("id")), "scenarios": scenario_rows})
        stories.append({"id": epic.get("id"), "title": epic.get("title", epic.get("id")), "stories": story_rows})
    workflow = raw.get("workflow", "Engineering harness")
    if not isinstance(workflow, str) or len(workflow) > 100:
        workflow = "Engineering harness"
    return {"schema_version": 1, "run_id": identity[0], "attempt": identity[1], "sha": identity[2],
            "run_number": raw.get("run_number") if type(raw.get("run_number")) is int and raw["run_number"] > 0 else int(identity[0]), "status": raw["status"],
            "workflow": workflow, "report_schema": raw["schema_version"],
            "catalogue_schema": catalogue["schema_version"],
            "evidence_schema": evidence.get("schema_version"), "catalogue_hash": cv.get("catalog_sha256"),
            "evidence_hash": cv.get("evidence_sha256"), "suites": cases, "epics": stories}


# Harness result vocabulary mapped to the product report's visual states.
TONES = {"passed": "passing", "passing": "passing", "failed": "failing", "failing": "failing", "error": "failing",
         "unexpected_success": "failing", "planned": "planned", "skipped": "planned", "running": "in_progress",
         "expected_failure": "passing"}
ICONS = {"passing": "✓", "failing": "✕", "planned": "○", "in_progress": "◐", "no_result": "?"}
BAR_LABELS = {"passing": "Passing", "failing": "Failing", "no_result": "No passing result", "planned": "Planned"}
# Additions only: everything else comes from the product report stylesheet.
HARNESS_CSS = """
code{overflow-wrap:anywhere}.master-freshness{background:var(--surface);border:1px solid var(--grid);
border-left:4px solid var(--warn);border-radius:10px;padding:10px 14px;font-size:13px}.master-freshness:empty{display:none}
.evidence-table.lanes{--label-4:"Lane"}header>div{flex:1 1 480px;min-width:0}
"""


def _tone(status: object) -> str:
    return TONES.get(str(status), "no_result")


def _health(status: object, label: str | None = None) -> str:
    tone = _tone(status)
    return (f'<span class="health {tone}"><span aria-hidden="true">{ICONS[tone]}</span> '
            f'{html.escape(str(status) if label is None else label)}</span>')


def _scenarios(epic: dict) -> list[dict]:
    return [scenario for story in epic.get("stories", []) for scenario in story.get("scenarios", [])]


def _counts(scenarios: list[dict]) -> dict:
    row = {state: 0 for state in product.STATES}
    for scenario in scenarios:
        row[_tone(scenario["state"]) if _tone(scenario["state"]) in row else "no_result"] += 1
    return {**row, "scenarios": len(scenarios)}


def _duration(value: float | None) -> str:
    return f"{value:.2f}s" if value is not None else "Unavailable"


def _document(title: str, meta: str, links: tuple[str, str, str], body: str, script: str = "") -> str:
    nav = (f'<nav><a href="{links[0]}">SitePulse product status</a><a href="{links[1]}">Latest harness report</a>'
           f'<a href="{links[2]}">History and trends</a></nav>')
    script_tag = f"<script>{script}</script>" if script else ""
    return (f'<!doctype html>\n<html lang="en"><head><meta charset="utf-8">'
            f'<meta name="viewport" content="width=device-width,initial-scale=1">\n<title>{title}</title>\n'
            f'<style>{product.CSS}{HARNESS_CSS}</style></head>\n'
            f'<body><main><header><div><h1>{title}</h1><p class="meta">{meta}</p></div>\n{nav}</header>\n'
            f'{body}</main>\n{script_tag}</body></html>\n')


def _history_body(history: list[dict]) -> str:
    esc = lambda value: html.escape(str(value), quote=True)
    runs = "".join(
        f'<tr><td><a href="runs/{r["run_id"]}-{r["attempt"]}/">{esc(r["run_id"])}</a> · '
        f'<a href="{WORKFLOW}{quote(str(r["run_id"]))}">Actions</a></td><td>{_health(r["status"])}</td>'
        f'<td><code>{esc(r["sha"][:12])}</code></td><td class="num">{r["attempt"]}</td></tr>' for r in history)
    trend = ""
    for index, item in enumerate(history):
        scenarios = [scenario for epic in item.get("epics", []) for scenario in _scenarios(epic)]
        counts = _counts(scenarios)
        older = history[index + 1] if index + 1 < len(history) else None
        hashes = ""
        for key in ("catalogue_hash", "evidence_hash"):
            changed = " <strong>changed</strong>" if older and item.get(key) != older.get(key) else ""
            hashes += f'<td><code>{esc((item.get(key) or "unavailable")[:12])}</code>{changed}</td>'
        bar = product._bar(counts) if scenarios else ""
        trend += (f'<tr><td>{esc(item["run_id"])} · {item["attempt"]}</td>'
                  f'<td class="mix">{bar}<span class="counts">{counts["passing"]}/{len(scenarios)} passing</span></td>'
                  f'<td>report {esc(item["report_schema"])}, catalogue {esc(item["catalogue_schema"])}, '
                  f'evidence {esc(item["evidence_schema"])}</td>{hashes}</tr>')
    return (f'<section><h2>Published runs</h2><p class="lede">Newest first; open a run for its full report.</p>'
            f'<div class="scroll"><table><thead><tr><th>Run</th><th>Status</th><th>SHA</th><th class="num">Attempt</th>'
            f'</tr></thead><tbody>{runs}</tbody></table></div></section>'
            f'<section><h2>Coverage and schema trend</h2><p class="lede">Scenario results and schema boundaries '
            f'of each structured run.</p><div class="scroll"><table><thead><tr><th>Run</th><th>Scenarios passing</th>'
            f'<th>Schema boundary</th><th>Catalogue hash</th><th>Evidence hash</th></tr></thead>'
            f'<tbody>{trend}</tbody></table></div></section>')


def _tiles(report: dict) -> str:
    suites, epics = report.get("suites", []), report.get("epics", [])
    scenarios = [scenario for epic in epics for scenario in _scenarios(epic)]
    counts = _counts(scenarios)
    passed = sum(s["status"] == "passed" for s in suites)
    verified = sum(bool(_scenarios(e)) and _counts(_scenarios(e))["passing"] == len(_scenarios(e)) for e in epics)
    stories = [story for epic in epics for story in epic.get("stories", [])]
    specified = sum(bool(story.get("scenarios")) for story in stories)
    return '<section class="tiles">' + "".join([
        product._tile("Latest harness run", _health(report["status"], str(report["status"]).upper()),
                      f"{passed} of {len(suites)} suites and gates passed"),
        product._tile("Epics verified", f'{verified}<small>/{len(epics)}</small>', "every scenario passing"),
        product._tile("Stories specified", f'{specified}<small>/{len(stories)}</small>',
                      f"{product._pct(specified, len(stories))}% have acceptance scenarios"),
        product._tile("Acceptance scenarios", str(len(scenarios)), "in the harness catalogue"),
        product._tile("Passing", f'{product._pct(counts["passing"], len(scenarios))}%',
                      f'{counts["passing"]} of {len(scenarios)} scenarios · {counts["planned"]} planned'),
        product._tile("Failing", str(counts["failing"]), "scenarios in this run"),
    ]) + "</section>"


def _coverage(epics: list[dict]) -> str:
    esc = lambda value: html.escape(str(value), quote=True)

    def cells(scenarios: list[dict]) -> str:
        counts = _counts(scenarios)
        text = " · ".join(f"{counts[s]} {BAR_LABELS[s].lower()}" for s in product.STATES if counts[s]) or "no scenarios"
        return (f'<td class="mix">{product._bar(counts)}<span class="counts">{esc(text)}</span></td>'
                f'<td class="num">{product._pct(counts["passing"], counts["scenarios"])}%</td>')

    rows = ""
    for epic in epics:
        scenarios = _scenarios(epic)
        counts = _counts(scenarios)
        health = ("failing" if counts["failing"] else "not_specified" if not scenarios
                  else "verified" if counts["passing"] == len(scenarios)
                  else "not_automated" if counts["planned"] == len(scenarios) else "in_progress")
        covered = sum(bool(story.get("scenarios")) for story in epic.get("stories", []))
        rows += (f'<tr><td class="epic"><span class="epic-id">{esc(epic["id"])}</span> {esc(epic["title"])}</td>'
                 f'<td class="num">{covered}/{len(epic.get("stories", []))}</td>{cells(scenarios)}'
                 f'<td><span class="health {health}"><span aria-hidden="true">{product.HEALTH_ICONS[health]}</span> '
                 f'{esc(product.HEALTH_LABELS[health])}</span></td></tr>')
    everything = [scenario for epic in epics for scenario in _scenarios(epic)]
    stories = [story for epic in epics for story in epic.get("stories", [])]
    legend = "".join(f'<span class="key"><i class="seg {state}"></i>{BAR_LABELS[state]}</span>'
                     for state in product.STATES)
    return (f'<section><h2>Acceptance coverage by epic</h2><p class="lede">Each bar is the epic\'s acceptance '
            f'scenarios, split by their state in this harness run.</p><div class="legend">{legend}</div>'
            f'<div class="scroll"><table class="epics"><thead><tr><th>Epic</th>'
            f'<th class="num">Stories with scenarios</th><th>Scenarios</th><th class="num">Passing</th><th>Health</th>'
            f'</tr></thead><tbody>{rows}</tbody><tfoot><tr><td class="epic"><b>All epics</b></td>'
            f'<td class="num">{sum(bool(s.get("scenarios")) for s in stories)}/{len(stories)}</td>{cells(everything)}'
            f'<td></td></tr></tfoot></table></div></section>')


def _chips(scenarios: list[dict], marker: str) -> str:
    issues = sum(s["state"] not in {"passing", "planned"} for s in scenarios)
    planned = sum(s["state"] == "planned" for s in scenarios)
    chip = (f'<span class="chip bad">{issues} non-passing</span>' if issues
            else f'<span class="chip">{planned} planned</span>' if planned
            else '<span class="chip good">all passing</span>')
    word = "scenario" if len(scenarios) == 1 else "scenarios"
    return f'<span class="chip" {marker}>{len(scenarios)} {word}</span>{chip}'


def _scenario_row(scenario: dict) -> str:
    esc = lambda value: html.escape(str(value), quote=True)
    cases = []
    for ev in scenario["evidence"]:
        duration = f', {ev["duration_seconds"]:.2f}s' if ev["duration_seconds"] is not None else ""
        cases.append(f'<li><code class="test-name">{esc(ev["id"])}</code> '
                     f'<span class="muted">[{esc(ev["status"])}{duration}]</span></li>')
    missing = "planned; no deterministic evidence" if scenario["state"] == "planned" else "named evidence missing"
    tests = f'<ul class="test-list">{"".join(cases)}</ul>' if cases else f'<span class="muted">{missing}</span>'
    return (f'<tr data-status="{esc(scenario["state"])}"><th scope="row" class="sc-cell"><code>{esc(scenario["id"])}</code>'
            f'<span class="sc-name">{esc(scenario["title"])}</span></th><td class="tests-cell">{tests}</td>'
            f'<td class="result-cell">{_health(scenario["state"])}</td>'
            f'<td class="prov-cell">{esc(scenario["lane"])}</td></tr>')


def _evidence(epics: list[dict]) -> str:
    esc = lambda value: html.escape(str(value), quote=True)
    scenarios = [scenario for epic in epics for scenario in _scenarios(epic)]
    if not scenarios:
        return ""
    blocks = []
    for epic in epics:
        stories = []
        for story in epic.get("stories", []):
            if not story.get("scenarios"):
                continue
            caption = f'{story["id"]} scenario evidence'
            stories.append(
                f'<details class="evidence-story" data-story="{esc(story["id"])}" data-total="{len(story["scenarios"])}">'
                f'<summary><span class="story-summary-main"><span class="epic-id">{esc(story["id"])}</span> '
                f'<span class="story-title">{esc(story["title"])}</span></span>'
                f'<span class="chips">{_chips(story["scenarios"], "data-ne-story-count")}</span></summary>'
                f'<div class="scroll evidence-table-wrap" tabindex="0" role="region" aria-label="{esc(caption)}">'
                f'<table class="evidence-table lanes"><thead><tr><th scope="col">Scenario</th><th scope="col">Test cases</th>'
                f'<th scope="col">Result</th><th scope="col">Lane</th></tr></thead>'
                f'<tbody>{"".join(map(_scenario_row, story["scenarios"]))}</tbody></table></div></details>')
        if stories:
            blocks.append(
                f'<details class="evidence-epic" data-epic="{esc(epic["id"])}" data-total="{len(_scenarios(epic))}">'
                f'<summary><span class="epic-summary-main"><span class="epic-id">{esc(epic["id"])}</span> '
                f'<span class="epic-title">{esc(epic["title"])}</span></span>'
                f'<span class="chips">{_chips(_scenarios(epic), "data-ne-epic-count")}</span></summary>'
                f'<div class="evidence-epic-body">{"".join(stories)}</div></details>')
    states = sorted({s["state"] for s in scenarios})
    buttons = f'<button type="button" class="chip-btn" data-ne-status="all" aria-pressed="true">All ({len(scenarios)})</button>'
    if len(states) > 1:
        buttons += "".join(
            f'<button type="button" class="chip-btn" data-ne-status="{esc(state)}" aria-pressed="false">'
            f'{esc(state.replace("_", " ").capitalize())} ({sum(s["state"] == state for s in scenarios)})</button>'
            for state in states)
    return (
        '<section id="named-evidence"><h2>Named scenario evidence</h2>'
        '<p class="lede">Named harness test cases linked to acceptance scenarios.</p>'
        f'<details class="evidence-browser"><summary>Browse all {len(scenarios)} scenarios across {len(blocks)} '
        f'epic{"" if len(blocks) == 1 else "s"}</summary><div class="evidence-browser-body">'
        '<search role="search" class="evidence-controls"><div class="evidence-search-field">'
        '<label for="ne-filter">Filter all scenarios or tests</label>'
        '<input id="ne-filter" type="search" placeholder="Scenario ID, story, title, or test name" autocomplete="off"></div>'
        f'<div class="evidence-filter-row" role="group" aria-label="Filter by status">{buttons}'
        '<button type="button" class="chip-btn" id="ne-toggle-all" aria-expanded="false">Expand all</button></div>'
        f'<output id="ne-count" for="ne-filter" aria-live="polite">Showing {len(scenarios)} of {len(scenarios)} scenarios</output>'
        f'</search>{"".join(blocks)}</div></details></section>')


def _attention_body(report: dict) -> str:
    esc = lambda value: html.escape(str(value), quote=True)
    items = [f'<li>{esc(s["name"])}: {esc(s["status"])} ({esc(s["completion"])})</li>'
             for s in report.get("suites", [])
             if s["status"] not in {"passed", "skipped"} or s["completion"] != "complete"]
    items += [f'<li><span class="epic-id">{esc(s["id"])}</span> {esc(s["state"])}</li>'
              for epic in report.get("epics", []) for s in _scenarios(epic)
              if s["state"] not in {"passing", "planned"}]
    if items:
        note = f'<div class="note bad"><h3>✕ {len(items)} to review</h3><ul>{"".join(items)}</ul></div>'
    elif report["status"] == "missing evidence":
        note = ('<div class="note bad"><h3>✕ Missing evidence</h3><ul><li>Structured report artifact: missing; '
                'scenario results are unavailable.</li></ul></div>')
    else:
        note = ('<div class="note good"><h3>✓ Nothing needs attention</h3><p>None in the latest structured run. '
                'Planned live qualification remains visible above.</p></div>')
    return f'<section><h2>Needs attention</h2><div class="notes">{note}</div></section>'


def _suite_inventory(suites: list[dict]) -> str:
    esc = lambda value: html.escape(str(value), quote=True)
    rows = "".join(
        f'<tr><td>{esc(s["kind"])}</td><td><b>{esc(s["name"])}</b></td><td>{_health(s["status"])}</td>'
        f'<td>{s["observed_count"]}/{s["expected_count"]}</td><td>{_duration(s["duration_seconds"])}</td>'
        f'<td>{esc(s["completion"])}</td></tr>' for s in suites)
    return ('<section><h2>Suite and gate inventory</h2><p class="lede">Every suite and gate of this run.</p>'
            '<div class="scroll"><table><thead><tr><th>Type</th><th>Name</th><th>Status</th><th>Cases</th>'
            f'<th>Duration</th><th>Completion</th></tr></thead><tbody>{rows}</tbody></table></div></section>')


def render_page(report: dict, history: list[dict], page: str) -> str:
    esc = lambda value: html.escape(str(value), quote=True)
    links = ('../../../', '../../', '../../history.html') if page == "detail" else ('../', './', 'history.html')
    if page == "history":
        return _document("Engineering harness history",
                         f'{len(history)} published run{"" if len(history) == 1 else "s"}', links,
                         _history_body(history))
    meta = (f'Run <a href="{WORKFLOW}{quote(report["run_id"])}">{esc(report["run_id"])} attempt {report["attempt"]}</a> · '
            f'commit <code>{esc(report["sha"])}</code> · report schema {esc(report.get("report_schema", "Unavailable"))} · '
            f'catalogue {esc(report.get("catalogue_schema", "Unavailable"))} · '
            f'evidence schema {esc(report.get("evidence_schema", "Unavailable"))}')
    epics = report.get("epics", [])
    body = (_tiles(report) + _coverage(epics) + _evidence(epics) + _suite_inventory(report.get("suites", []))
            + _attention_body(report))
    return _document("Engineering harness status", meta, links, body, product.EVIDENCE_FILTER_JS)


def ensure_product_navigation(site: Path) -> bool:
    home = site / "index.html"
    if not home.is_file():
        return False
    body = home.read_text(encoding="utf-8")
    if 'href="harness/">Engineering harness status' in body:
        return False
    nav_link = '<nav><a href="harness/">Engineering harness status</a></nav>'
    if re.search(r"<body[^>]*>", body, flags=re.I):
        body = re.sub(r"<body[^>]*>", lambda match: match.group(0) + nav_link, body, count=1, flags=re.I)
    else:
        body = nav_link + body
    home.write_text(body, encoding="utf-8")
    return True


def build(site: Path, report_path: Path, catalogue_path: Path, evidence_path: Path,
          current_sha: str | None = None) -> dict:
    report = safe_report(load_json(report_path), load_json(catalogue_path), load_json(evidence_path), catalogue_path)
    root = site / "harness"
    if root.is_symlink():
        raise ValueError("harness route must not be a symbolic link")
    ensure_product_navigation(site)
    runs = root / "runs"
    runs.mkdir(parents=True, exist_ok=True)
    history_path = root / "data" / "history.json"
    try:
        history = json.loads(history_path.read_text(encoding="utf-8"))
        if not isinstance(history, list): history = []
    except (OSError, json.JSONDecodeError):
        history = []
    key = (report["run_id"], report["attempt"])
    history = [row for row in history if (row.get("run_id"), row.get("attempt")) != key]
    history.append(report)
    history.sort(key=lambda row: (int(row.get("run_number", 0)), int(row.get("attempt", 0))), reverse=True)
    latest_path = root / "data" / "latest.json"
    latest = history[0]
    previous_latest = load_json(latest_path) if latest_path.is_file() else None
    supersedes_retry = bool(previous_latest and previous_latest.get("run_id") == report["run_id"]
                            and previous_latest.get("sha") == report["sha"]
                            and report["attempt"] > previous_latest.get("attempt", 0))
    if supersedes_retry:
        latest = report
    promote = not current_sha or report["sha"] == current_sha or supersedes_retry
    if current_sha and report["sha"] != current_sha and previous_latest and not supersedes_retry:
        latest = previous_latest
    latest_path.parent.mkdir(parents=True, exist_ok=True)
    if promote:
        latest_path.write_text(json.dumps(latest, indent=2) + "\n", encoding="utf-8")
    history_path.write_text(json.dumps(history, indent=2) + "\n", encoding="utf-8")
    run_dir = runs / f'{report["run_id"]}-{report["attempt"]}'
    run_dir.mkdir(parents=True, exist_ok=True)
    (run_dir / "index.html").write_text(render_page(report, history, "detail"), encoding="utf-8")
    if promote:
        (root / "index.html").write_text(render_page(latest, history, "latest"), encoding="utf-8")
    elif not (root / "index.html").exists():
        placeholder(site)
    (root / "history.html").write_text(render_page(latest, history, "history"), encoding="utf-8")
    return {"run_id": report["run_id"], "attempt": report["attempt"], "sha": report["sha"], "latest": promote and key == (latest["run_id"], latest["attempt"]), "history": len(history)}


def record_missing(site: Path, run_id: str, attempt: int, sha: str, catalogue_path: Path,
                   evidence_path: Path, current_sha: str | None = None) -> dict:
    if not RUN_ID.fullmatch(run_id) or attempt < 1 or not SHA.fullmatch(sha):
        raise ValueError("invalid missing-evidence identity")
    root = site / "harness"
    if root.is_symlink():
        raise ValueError("harness route must not be a symbolic link")
    ensure_product_navigation(site)
    history_path = root / "data" / "history.json"
    try:
        history = json.loads(history_path.read_text(encoding="utf-8"))
        if not isinstance(history, list): history = []
    except (OSError, json.JSONDecodeError):
        history = []
    catalogue = load_json(catalogue_path)
    evidence = load_json(evidence_path)
    projected = safe_report({"schema_version": 1, "run_id": run_id, "run_attempt": attempt,
                             "tested_sha": sha, "workflow": "Engineering harness", "status": "incomplete",
                             "catalogue_version": {"schema_version": catalogue.get("schema_version"),
                                                   "evidence_schema_version": evidence.get("schema_version")},
                             "suites": [], "gates": [], "scenarios": []},
                            catalogue, evidence, catalogue_path)
    row = {**projected, "run_number": int(run_id), "status": "missing evidence", "report_schema": None}
    key = (run_id, attempt)
    history = [item for item in history if (item.get("run_id"), item.get("attempt")) != key]
    history.append(row)
    history.sort(key=lambda item: (int(item.get("run_number", 0)), int(item.get("attempt", 0))), reverse=True)
    latest_path = root / "data" / "latest.json"
    latest = history[0]
    previous_latest = load_json(latest_path) if latest_path.is_file() else None
    supersedes_retry = bool(previous_latest and previous_latest.get("run_id") == run_id
                            and previous_latest.get("sha") == sha and attempt > previous_latest.get("attempt", 0))
    if supersedes_retry:
        latest = row
    promote = not current_sha or sha == current_sha or supersedes_retry
    if current_sha and sha != current_sha and previous_latest and not supersedes_retry: latest = previous_latest
    latest_path.parent.mkdir(parents=True, exist_ok=True)
    if promote:
        latest_path.write_text(json.dumps(latest, indent=2) + "\n", encoding="utf-8")
    history_path.write_text(json.dumps(history, indent=2) + "\n", encoding="utf-8")
    run_dir = root / "runs" / f"{run_id}-{attempt}"
    run_dir.mkdir(parents=True, exist_ok=True)
    (run_dir / "index.html").write_text(render_page(row, history, "detail"), encoding="utf-8")
    if promote:
        (root / "index.html").write_text(render_page(latest, history, "latest"), encoding="utf-8")
    elif not (root / "index.html").exists():
        placeholder(site)
    (root / "history.html").write_text(render_page(latest, history, "history"), encoding="utf-8")
    return {"run_id": run_id, "attempt": attempt, "sha": sha, "status": "missing evidence",
            "latest": promote and key == (latest["run_id"], latest["attempt"])}


def mark_master(site: Path, sha: str) -> dict:
    if not SHA.fullmatch(sha): raise ValueError("invalid master SHA")
    path = site / "harness" / "data" / "master.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({"master_sha": sha}, indent=2) + "\n", encoding="utf-8")
    try:
        latest = load_json(site / "harness" / "data" / "latest.json")
    except FileNotFoundError:
        return {"master_sha": sha, "latest_evidence_sha": None, "stale": True}
    stale = latest.get("sha") != sha
    page = site / "harness" / "index.html"
    body = page.read_text(encoding="utf-8")
    notice = ('<strong>Historical evidence:</strong> this report was tested against an earlier master revision. '
              f'Current master is <code>{html.escape(sha)}</code>; no harness run has reported for it.') if stale else ''
    body = re.sub(r'<p class="master-freshness">.*?</p>', '', body, flags=re.S)
    body = body.replace('<main>', f'<main><p class="master-freshness">{notice}</p>', 1)
    page.write_text(body, encoding="utf-8")
    for record in json.loads((site / "harness" / "data" / "history.json").read_text(encoding="utf-8")):
        detail = site / "harness" / "runs" / f'{record["run_id"]}-{record["attempt"]}' / "index.html"
        if detail.is_file():
            detail_body = detail.read_text(encoding="utf-8")
            if record.get("sha") != sha:
                historical_notice = ('<p class="master-freshness"><strong>Historical run:</strong> tested against '
                                     f'<code>{html.escape(str(record.get("sha", "")))}</code>; current master is '
                                     f'<code>{html.escape(sha)}</code>.</p>')
            else:
                historical_notice = ''
            detail_body = re.sub(r'<p class="master-freshness">.*?</p>', '', detail_body, flags=re.S)
            detail_body = detail_body.replace('<main>', f'<main>{historical_notice}', 1)
            detail.write_text(detail_body, encoding="utf-8")
    return {"master_sha": sha, "latest_evidence_sha": latest.get("sha"), "stale": stale}


PRIVATE_PATTERNS = (
    re.compile(r"ci-only-password"),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"gh[pousr]_[A-Za-z0-9]{20,}"),
    re.compile(r"AKIA[0-9A-Z]{16}"),
    re.compile(r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{5,}"),
    re.compile(r"representative-secret|PRIVATE_DIAGNOSTIC_(?:PROMPT|LOG|PATCH)_MARKER|PRIVATE_CREDENTIAL_MARKER|PRIVATE_SESSION_TELEMETRY_MARKER"),
)


def verify_content(site: Path) -> int:
    checked = 0
    for path in site.rglob("*"):
        if not path.is_file() or ".git" in path.parts:
            continue
        content = path.read_text(encoding="utf-8", errors="replace")
        if any(pattern.search(content) for pattern in PRIVATE_PATTERNS):
            raise ValueError(f"private credential or diagnostic marker in staged site: {path.relative_to(site)}")
        checked += 1
    return checked


def rerender(site: Path) -> dict:
    """Redraw the archived pages from their stored data, so they follow the current template.

    A malformed archive record raises before any page is written and so stops the whole Pages
    deploy; inspect harness/data/history.json and latest.json on the Pages archive.
    """
    root = site / "harness"
    if root.is_symlink():
        raise ValueError("harness route must not be a symbolic link")
    history_path = root / "data" / "history.json"
    if not history_path.is_file():
        return {"rendered": 0}
    history = json.loads(history_path.read_text(encoding="utf-8"))
    if not isinstance(history, list) or not history:
        return {"rendered": 0}
    pages = {root / "history.html": render_page(history[0], history, "history")}
    for record in history:
        identity = (str(record.get("run_id")), record.get("attempt"))
        if not RUN_ID.fullmatch(identity[0]) or type(identity[1]) is not int:
            raise ValueError("invalid archived report identity")
        pages[root / "runs" / f"{identity[0]}-{identity[1]}" / "index.html"] = render_page(record, history, "detail")
    latest_path = root / "data" / "latest.json"
    if latest_path.is_file():
        pages[root / "index.html"] = render_page(load_json(latest_path), history, "latest")
    for path, body in pages.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(body, encoding="utf-8")
    return {"rendered": len(pages)}


def placeholder(site: Path) -> dict:
    root = site / "harness"
    if root.is_symlink():
        raise ValueError("harness route must not be a symbolic link")
    if (root / "index.html").exists():
        return {"created": False}
    root.mkdir(parents=True, exist_ok=True)
    pages = (("index.html", "Engineering harness status", "No structured harness run has been published yet."),
             ("history.html", "Engineering harness history", "No structured runs are available."))
    for name, title, message in pages:
        note = (f'<section class="notes"><div class="note"><h3>Missing evidence</h3><p>{message}</p></div></section>')
        (root / name).write_text(_document(title, "Waiting for the first run", ("../", "./", "history.html"), note),
                                 encoding="utf-8")
    return {"created": True}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    build_parser = sub.add_parser("build")
    for flag in ("site", "report", "catalogue", "evidence"):
        build_parser.add_argument(f"--{flag}", type=Path, required=True)
    build_parser.add_argument("--current-sha")
    build_parser.add_argument("--json", action="store_true", help="emit machine-readable output (the default)")
    missing = sub.add_parser("record-missing")
    missing.add_argument("--site", type=Path, required=True)
    missing.add_argument("--run-id", required=True)
    missing.add_argument("--attempt", type=int, required=True)
    missing.add_argument("--sha", required=True)
    missing.add_argument("--catalogue", type=Path, required=True)
    missing.add_argument("--evidence", type=Path, required=True)
    missing.add_argument("--current-sha")
    missing.add_argument("--json", action="store_true", help="emit machine-readable output (the default)")
    verify = sub.add_parser("verify")
    verify.add_argument("--site", type=Path, required=True)
    verify.add_argument("--expected-run-id", required=True)
    verify.add_argument("--expected-attempt", type=int, required=True)
    verify.add_argument("--expected-sha", required=True)
    verify.add_argument("--allow-historical", action="store_true")
    verify.add_argument("--json", action="store_true", help="emit machine-readable output (the default)")
    mark = sub.add_parser("mark-master")
    mark.add_argument("--site", type=Path, required=True)
    mark.add_argument("--sha", required=True)
    mark.add_argument("--json", action="store_true", help="emit machine-readable output (the default)")
    rerender_parser = sub.add_parser("rerender", help="redraw archived pages with the current template")
    rerender_parser.add_argument("--site", type=Path, required=True)
    rerender_parser.add_argument("--json", action="store_true", help="emit machine-readable output (the default)")
    placeholder_parser = sub.add_parser("placeholder")
    placeholder_parser.add_argument("--site", type=Path, required=True)
    placeholder_parser.add_argument("--json", action="store_true", help="emit machine-readable output (the default)")
    remote = sub.add_parser("verify-remote")
    remote.add_argument("--url", required=True)
    remote.add_argument("--expected-run-id", required=True)
    remote.add_argument("--expected-attempt", type=int, required=True)
    remote.add_argument("--expected-sha", required=True)
    remote.add_argument("--attempts", type=int, default=12)
    remote.add_argument("--delay", type=float, default=10)
    remote.add_argument("--json", action="store_true", help="emit machine-readable output (the default)")
    content = sub.add_parser("verify-content")
    content.add_argument("--site", type=Path, required=True)
    content.add_argument("--json", action="store_true", help="emit machine-readable output (the default)")
    args = parser.parse_args()
    try:
        if args.command == "build":
            result = build(args.site, args.report, args.catalogue, args.evidence, args.current_sha)
        elif args.command == "record-missing":
            result = record_missing(args.site, args.run_id, args.attempt, args.sha,
                                    args.catalogue, args.evidence, args.current_sha)
        elif args.command == "verify":
            latest_path = args.site / "harness/data/latest.json"
            latest = load_json(latest_path) if latest_path.is_file() else {}
            if not args.allow_historical and (latest.get("run_id"), latest.get("attempt"), latest.get("sha")) != (args.expected_run_id, args.expected_attempt, args.expected_sha):
                raise ValueError("latest evidence identity mismatch")
            for rel in ("harness/index.html", "harness/history.html", f"harness/runs/{args.expected_run_id}-{args.expected_attempt}/index.html"):
                if not (args.site / rel).is_file(): raise ValueError(f"missing route: {rel}")
            detail_text = (args.site / f"harness/runs/{args.expected_run_id}-{args.expected_attempt}/index.html").read_text(encoding="utf-8")
            if (args.expected_sha not in detail_text or args.expected_run_id not in detail_text
                    or str(args.expected_attempt) not in detail_text
                    or f'runs/{args.expected_run_id}-{args.expected_attempt}/' not in (args.site / "harness/history.html").read_text(encoding="utf-8")):
                raise ValueError("run detail or history identity link is missing")
            home = (args.site / "index.html").read_text(encoding="utf-8")
            if 'href="harness/">Engineering harness status' not in home:
                raise ValueError("SitePulse home page is missing the harness status link")
            verify_content(args.site)
            result = {"routes": 3, "run_id": args.expected_run_id, "attempt": args.expected_attempt, "sha": args.expected_sha}
        elif args.command == "mark-master":
            result = mark_master(args.site, args.sha)
        elif args.command == "rerender":
            result = rerender(args.site)
        elif args.command == "placeholder":
            result = placeholder(args.site)
        elif args.command == "verify-content":
            result = {"files_checked": verify_content(args.site)}
        else:
            site_root = args.url.rstrip("/") + "/"
            harness_base = site_root + "harness/"
            routes = {
                "site-root": site_root,
                "data/latest.json": harness_base + "data/latest.json",
                "index.html": harness_base + "index.html",
                "history.html": harness_base + "history.html",
                f"runs/{args.expected_run_id}-{args.expected_attempt}/":
                    harness_base + f"runs/{args.expected_run_id}-{args.expected_attempt}/",
            }
            last_error = ""
            for attempt in range(args.attempts):
                try:
                    documents = {}
                    for route, url in routes.items():
                        with urlopen(Request(url, headers={"Cache-Control": "no-cache"}), timeout=20) as response:
                            if response.status != 200: raise ValueError(f"{route} returned HTTP {response.status}")
                            documents[route] = response.read().decode("utf-8")
                    marker = json.loads(documents["data/latest.json"])
                    identity = (args.expected_run_id, args.expected_attempt, args.expected_sha)
                    if (str(marker.get("run_id")), marker.get("attempt"), marker.get("sha")) != identity:
                        raise ValueError("deployed harness identity mismatch")
                    if f'runs/{args.expected_run_id}-{args.expected_attempt}/' not in documents["history.html"]:
                        raise ValueError("history does not link to the deployed run")
                    if 'href="harness/">Engineering harness status' not in documents["site-root"]:
                        raise ValueError("SitePulse home page is missing the harness status link")
                    for route in ("index.html", f"runs/{args.expected_run_id}-{args.expected_attempt}/"):
                        body = documents[route]
                        if args.expected_run_id not in body or str(args.expected_attempt) not in body or args.expected_sha not in body:
                            raise ValueError(f"{route} does not contain the expected run identity")
                    result = {"routes": len(documents), "run_id": args.expected_run_id,
                              "attempt": args.expected_attempt, "sha": args.expected_sha}
                    break
                except (OSError, ValueError, json.JSONDecodeError) as error:
                    last_error = str(error)
                    if attempt + 1 < args.attempts:
                        time.sleep(args.delay)
            else:
                raise ValueError(f"remote verification failed after {args.attempts} attempts: {last_error}")
        print(json.dumps(result, sort_keys=True))
        return 0
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f"harness_pages.py: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
