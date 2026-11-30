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


def render_page(report: dict, history: list[dict], page: str) -> str:
    esc = lambda value: html.escape(str(value), quote=True)
    current = report
    links = ('../../../', '../../', '../../history.html') if page == "detail" else ('../', './', 'history.html')
    if page == "history":
        content = "<h1>Engineering harness history</h1><table><thead><tr><th>Run</th><th>Status</th><th>SHA</th><th>Attempt</th></tr></thead><tbody>"
        content += "".join(f'<tr><td><a href="runs/{r["run_id"]}-{r["attempt"]}/">{esc(r["run_id"])}</a> · <a href="{WORKFLOW}{quote(str(r["run_id"]))}">Actions</a></td><td>{esc(r["status"])}</td><td><code>{esc(r["sha"][:12])}</code></td><td>{r["attempt"]}</td></tr>' for r in history)
        content += "</tbody></table>"
        content += '<h2>Coverage and schema trend</h2><table><thead><tr><th>Run</th><th>Scenarios passing</th><th>Schema boundary</th><th>Catalogue hash</th><th>Evidence hash</th></tr></thead><tbody>'
        for index, item in enumerate(history):
            statuses = [scenario["state"] for epic in item.get("epics", []) for story in epic.get("stories", []) for scenario in story.get("scenarios", [])]
            older = history[index + 1] if index + 1 < len(history) else None
            catalogue_hash = item.get("catalogue_hash")
            evidence_hash = item.get("evidence_hash")
            catalogue_change = " <strong>changed</strong>" if older and catalogue_hash != older.get("catalogue_hash") else ""
            evidence_change = " <strong>changed</strong>" if older and evidence_hash != older.get("evidence_hash") else ""
            content += (f'<tr><td>{esc(item["run_id"])} · {item["attempt"]}</td>'
                        f'<td>{statuses.count("passing")}/{len(statuses)}</td>'
                        f'<td>report {esc(item["report_schema"])}, catalogue {esc(item["catalogue_schema"])}, evidence {esc(item["evidence_schema"])}</td>'
                        f'<td><code>{esc((catalogue_hash or "unavailable")[:12])}</code>{catalogue_change}</td>'
                        f'<td><code>{esc((evidence_hash or "unavailable")[:12])}</code>{evidence_change}</td></tr>')
        content += '</tbody></table>'
    else:
        actions = f'{WORKFLOW}{quote(current["run_id"])}'
        content = (f'<h1>Engineering harness status</h1><p><b>{esc(current["status"]).upper()}</b> · '
                   f'Run <a href="{actions}">{esc(current["run_id"])} attempt {current["attempt"]}</a> · '
                   f'<code>{esc(current["sha"])}</code></p><p>Report schema {esc(current.get("report_schema", "Unavailable"))}; '
                   f'catalogue {esc(current.get("catalogue_schema", "Unavailable"))}; evidence schema {esc(current.get("evidence_schema", "Unavailable"))}. '
                   f'<a href="{links[2]}">History and trends</a></p>')
        attention = [s for s in current.get("suites", []) if s["status"] not in {"passed", "skipped"} or s["completion"] != "complete"]
        scenario_attention = [scenario for epic in current.get("epics", []) for story in epic["stories"]
                              for scenario in story["scenarios"] if scenario["state"] not in {"passing", "planned"}]
        content += '<h2>Items needing attention</h2>'
        if attention or scenario_attention:
            content += '<ul>' + ''.join(f'<li>{esc(s["name"])}: {esc(s["status"])} ({esc(s["completion"])})</li>' for s in attention)
            content += ''.join(f'<li>{esc(s["id"])}: {esc(s["state"])}</li>' for s in scenario_attention) + '</ul>'
        elif current["status"] == "missing evidence":
            content += '<ul><li>Structured report artifact: missing; scenario results are unavailable.</li></ul>'
        else:
            content += '<p>None in the latest structured run. Planned live qualification remains visible below.</p>'
        content += '<h2>Acceptance coverage by epic</h2>'
        for epic in current.get("epics", []):
            content += f'<section><h3>{esc(epic["id"])} · {esc(epic["title"])}</h3>'
            for story in epic["stories"]:
                content += f'<h4>{esc(story["id"])} · {esc(story["title"])}</h4><ul>'
                for scenario in story["scenarios"]:
                    named = ", ".join(f'{ev["id"]} [{ev["status"]}{", " + format(ev["duration_seconds"], ".2f") + "s" if ev["duration_seconds"] is not None else ""}]' for ev in scenario["evidence"])
                    if not named:
                        named = "planned; no deterministic evidence" if scenario["state"] == "planned" else "named evidence missing"
                    content += f'<li>{esc(scenario["id"])} · {esc(scenario["title"])}: {esc(scenario["state"])} ({esc(scenario["lane"])}) — {esc(named or "named evidence missing")}</li>'
                content += '</ul>'
            content += '</section>'
        content += '<h2>Suite and gate inventory</h2><table><thead><tr><th>Type</th><th>Name</th><th>Status</th><th>Cases</th><th>Duration</th><th>Completion</th></tr></thead><tbody>'
        content += ''.join(f'<tr><td>{esc(s["kind"])}</td><td>{esc(s["name"])}</td><td>{esc(s["status"])}</td><td>{s["observed_count"]}/{s["expected_count"]}</td><td>{format(s["duration_seconds"], ".2f") + "s" if s["duration_seconds"] is not None else "Unavailable"}</td><td>{esc(s["completion"])}</td></tr>' for s in current.get("suites", []))
        content += '</tbody></table><h2>Trends</h2><p>Trend begins with the first structured run; changes in report, catalogue, or evidence schema are shown in each run record.</p>'
    return f'''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Engineering harness status</title><style>body{{font:16px system-ui;max-width:1100px;margin:3rem auto;padding:0 1rem;color:#172033}}a{{color:#1459a6}}code{{overflow-wrap:anywhere}}table{{border-collapse:collapse;width:100%}}td,th{{padding:.6rem;text-align:left;border-bottom:1px solid #d8dee8}}section{{border-top:1px solid #d8dee8}}nav{{margin:1rem 0}}</style><nav><a href="{links[0]}">SitePulse product status</a> · <a href="{links[1]}">Latest harness report</a> · <a href="{links[2]}">History</a></nav><main>{content}</main></html>'''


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


def placeholder(site: Path) -> dict:
    root = site / "harness"
    if root.is_symlink():
        raise ValueError("harness route must not be a symbolic link")
    if (root / "index.html").exists():
        return {"created": False}
    root.mkdir(parents=True, exist_ok=True)
    (root / "index.html").write_text(
        '<!doctype html><html lang="en"><meta charset="utf-8"><title>Engineering harness status</title>'
        '<main><h1>Engineering harness status</h1><p><strong>Missing evidence:</strong> '
        'No structured harness run has been published yet.</p></main><nav><a href="../">SitePulse product status</a> · '
        '<a href="history.html">History</a></nav></html>', encoding="utf-8")
    (root / "history.html").write_text(
        '<!doctype html><html lang="en"><meta charset="utf-8"><title>Engineering harness history</title>'
        '<main><h1>Engineering harness history</h1><p>Missing evidence: no structured runs are available.</p></main>'
        '<nav><a href="../">SitePulse product status</a> · <a href="./">Latest</a></nav></html>', encoding="utf-8")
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
