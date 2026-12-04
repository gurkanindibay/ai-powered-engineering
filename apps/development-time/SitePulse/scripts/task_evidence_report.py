#!/usr/bin/env python3
"""Render public-safe SitePulse task evidence for the Pages dashboard."""
from __future__ import annotations

import html
import json
import math
import re
from pathlib import Path
from typing import Any

TASK_ID = re.compile(r"^task-\d{2,3}$")
REQ_ID = re.compile(r"^REQ-\d{3}$")
SHA = re.compile(r"^[0-9a-f]{40}$")
TASK_STATUSES = {"COMPLETED", "FAILED", "BLOCKED", "IN_PROGRESS", "UNVERIFIED", "PENDING"}
JOB_STATUSES = {"success", "failure", "cancelled", "skipped", "unknown"}


def _load_json(path: Path) -> dict[str, Any] | None:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return value if isinstance(value, dict) else None


def _rtm_statuses(path: Path) -> dict[str, dict[str, str]]:
    statuses: dict[str, dict[str, str]] = {}
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return statuses
    for line in lines:
        if not line.strip().startswith("|") or "**REQ-" not in line:
            continue
        columns = [column.strip() for column in line.strip().split("|")[1:-1]]
        if len(columns) < 9:
            continue
        req_id = re.sub(r"[`*]", "", columns[0]).strip()
        task_id = re.sub(r"`", "", columns[4]).strip()
        status = re.sub(r"[`*]", "", columns[8]).strip().upper()
        if REQ_ID.fullmatch(req_id) and TASK_ID.fullmatch(task_id):
            statuses[task_id] = {"requirement_id": req_id, "status": status[:32]}
    return statuses


def _clean_evidence(raw: dict[str, Any] | None, task_id: str, expected_commit: str) -> dict[str, Any] | None:
    if raw is None or raw.get("task_id") != task_id or type(raw.get("passed")) is not bool:
        return None
    commit = raw.get("commit") if isinstance(raw.get("commit"), str) and SHA.fullmatch(raw["commit"]) else ""
    gates = []
    for item in raw.get("gates", []) if isinstance(raw.get("gates"), list) else []:
        if not isinstance(item, dict) or not isinstance(item.get("name"), str):
            continue
        duration = item.get("duration_s")
        gates.append({
            "name": item["name"][:120],
            "passed": item.get("passed") is True,
            "duration_s": round(duration, 2) if type(duration) in (int, float) and math.isfinite(duration) and duration >= 0 else None,
        })
    acceptance = []
    for item in raw.get("acceptance_tests", []) if isinstance(raw.get("acceptance_tests"), list) else []:
        if not isinstance(item, dict) or not isinstance(item.get("id"), str):
            continue
        acceptance.append({"id": item["id"][:240], "passed": item.get("passed") is True})
    return {
        "passed": raw["passed"],
        "commit": commit,
        "current_commit": bool(commit and commit == expected_commit),
        "dirty": raw.get("dirty") is True,
        "started_at": raw.get("started_at")[:32] if isinstance(raw.get("started_at"), str) else "",
        "finished_at": raw.get("finished_at")[:32] if isinstance(raw.get("finished_at"), str) else "",
        "gates": gates,
        "acceptance_tests": acceptance,
    }


def build_report(artifact_dir: Path | None, rtm_path: Path, commit: str,
                 run_id: str, job_status: str) -> dict[str, Any]:
    """Allowlist task evidence and RTM status; omit commands, diagnostics and raw payloads."""
    safe_commit = commit if isinstance(commit, str) and SHA.fullmatch(commit) else ""
    safe_run = run_id if re.fullmatch(r"\d{1,20}", run_id) else ""
    safe_job = job_status if isinstance(job_status, str) and job_status in JOB_STATUSES else "unknown"
    report: dict[str, Any] = {
        "commit": safe_commit,
        "run_id": safe_run,
        "job_status": safe_job,
        "tasks": [],
        "artifact_available": False,
    }
    if artifact_dir is None:
        return report
    spec_dir = artifact_dir / ".specify"
    if not (spec_dir / "tasks" / "task-dag.json").is_file():
        # upload-artifact strips the common `.specify` path prefix from this artifact.
        spec_dir = artifact_dir
    dag = _load_json(spec_dir / "tasks" / "task-dag.json")
    if dag is None or not isinstance(dag.get("tasks"), list):
        return report
    report["artifact_available"] = True
    rtm = _rtm_statuses(rtm_path)
    evidence_dir = spec_dir / "evidence"
    for task in dag["tasks"]:
        if not isinstance(task, dict) or not isinstance(task.get("id"), str) or not TASK_ID.fullmatch(task["id"]):
            continue
        task_id = task["id"]
        raw_status = task.get("status")
        status = raw_status if isinstance(raw_status, str) and raw_status in TASK_STATUSES else "UNVERIFIED"
        evidence = _clean_evidence(_load_json(evidence_dir / f"{task_id}.json"), task_id, safe_commit)
        current_passing_evidence = bool(
            evidence and evidence["passed"] and evidence["current_commit"] and not evidence["dirty"]
        )
        requirements = rtm.get(task_id)
        report["tasks"].append({
            "id": task_id,
            "name": task.get("name", task_id)[:180] if isinstance(task.get("name", task_id), str) else task_id,
            "status": status,
            "attempts": task.get("attempts", 0) if type(task.get("attempts", 0)) is int and task.get("attempts", 0) >= 0 else 0,
            "requirement_id": requirements["requirement_id"] if requirements else "",
            "requirement_status": requirements["status"] if requirements else "NOT_MAPPED",
            "requirement_status_reproven": bool(
                requirements and requirements["status"] == "VERIFIED" and current_passing_evidence
            ),
            "current_passing_evidence": current_passing_evidence,
            "evidence": evidence,
        })
    return report


def render_html(report: dict[str, Any]) -> str:
    tasks = report.get("tasks", [])
    completed = sum(task["status"] == "COMPLETED" for task in tasks)
    current_passing = sum(task.get("current_passing_evidence", False) for task in tasks)
    without_current_passing_evidence = sum(not task.get("current_passing_evidence", False) for task in tasks)
    failed = sum(task["status"] == "FAILED" or
                 (task.get("evidence") is not None and not task["evidence"]["passed"])
                 for task in tasks)
    blocked = sum(task["status"] == "BLOCKED" for task in tasks)
    total = len(tasks)
    run_id = report.get("run_id", "")
    run_link = f'<a href="https://github.com/gurkanindibay/ai-powered-engineering/actions/runs/{run_id}">{run_id}</a>' if run_id else "unavailable"
    if not report.get("artifact_available"):
        message = "Task evidence artifact is missing or unavailable for this run."
    elif not tasks:
        message = "The task evidence artifact did not contain a valid task DAG."
    else:
        message = ("DAG completion records workflow state. Current passing evidence requires a passing, clean record "
                   "for this commit. A declared RTM VERIFIED status is marked not re-proven when that evidence is missing, "
                   "stale, dirty, or failed.")
    rows = []
    for task in tasks:
        evidence = task.get("evidence")
        if evidence is None:
            evidence_label = "Not recorded"
            freshness_label = "No evidence"
        else:
            evidence_label = "Passed" if evidence["passed"] else "Failed"
            freshness_label = ("Unknown SHA" if not evidence["commit"] else
                               "Current SHA" if evidence["current_commit"] else "Stale SHA")
            if evidence["dirty"]:
                freshness_label += " · dirty snapshot"
        details = []
        if evidence:
            gate_rows = []
            for gate in evidence["gates"]:
                duration = f' · {gate["duration_s"]:.2f}s' if gate["duration_s"] is not None else ""
                gate_rows.append(
                    f'<li>{html.escape(gate["name"])}: {"PASS" if gate["passed"] else "FAIL"}{duration}</li>')
            gates = "".join(gate_rows)
            tests = "".join(
                f'<li>{html.escape(test["id"])}: {"PASS" if test["passed"] else "FAIL"}</li>'
                for test in evidence["acceptance_tests"]
            )
            commit = html.escape(evidence["commit"][:12] if evidence["commit"] else "unknown")
            details.append(f"<p>Evidence commit: <code>{commit}</code></p>")
            if gates:
                details.append(f"<h4>Gates</h4><ul>{gates}</ul>")
            if tests:
                details.append(f"<h4>Acceptance tests</h4><ul>{tests}</ul>")
        requirement = html.escape(task["requirement_id"] or "—")
        requirement_status = html.escape(task["requirement_status"])
        if requirement_status == "VERIFIED" and not task.get("requirement_status_reproven", False):
            requirement_status += " · NOT RE-PROVEN"
        rows.append(
            f'<tr><td><details><summary><b>{html.escape(task["id"])}</b> · {html.escape(task["name"])}</summary>'
            f'{"".join(details) if details else "<p>No task evidence record is present.</p>"}</details></td>'
            f'<td><span class="status {task["status"].lower()}">{html.escape(task["status"])}</span></td>'
            f'<td>{html.escape(evidence_label)}</td><td>{html.escape(freshness_label)}</td><td>{requirement}</td>'
            f'<td>{requirement_status}</td><td>{task["attempts"]}</td></tr>'
        )
    full_commit = report.get("commit", "")
    commit = (f'<a href="https://github.com/gurkanindibay/ai-powered-engineering/commit/{full_commit}">'
              f'<code>{html.escape(full_commit[:12])}</code></a>' if full_commit else "unavailable")
    job_status = report.get("job_status", "unknown")
    normalized_job_status = job_status.strip() if isinstance(job_status, str) else ""
    job_label = (normalized_job_status
                 if normalized_job_status and normalized_job_status.casefold() != "unknown"
                 else "Not recorded for this run")
    job = html.escape(job_label)
    table = ("<div class=scroll><table><thead><tr><th>Task</th><th>DAG status</th><th>Run result</th>"
             "<th>Evidence freshness</th><th>Requirement</th><th>RTM declared status</th><th>Attempts</th></tr></thead><tbody>"
             + "".join(rows) + "</tbody></table></div>") if rows else ""
    return f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>SitePulse task evidence</title><style>
:root{{color-scheme:light dark;--bg:#f9f9f7;--surface:#fff;--text:#161616;--muted:#595959;--line:#deded8;--link:#185abc;--green:#147d32;--red:#b42318;--amber:#9a6700}}
@media(prefers-color-scheme:dark){{:root{{--bg:#101110;--surface:#1b1c1b;--text:#eee;--muted:#bbb;--line:#393a39;--link:#8ab4f8;--green:#63c174;--red:#ff7168;--amber:#f4bf4f}}}}
*{{box-sizing:border-box}}body{{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 system-ui,sans-serif}}main{{max-width:1200px;margin:0 auto;padding:28px 16px 64px}}a{{color:var(--link)}}header{{display:flex;justify-content:space-between;gap:12px;align-items:end;flex-wrap:wrap}}h1{{margin:0;font-size:26px}}h2{{font-size:18px}}.meta,.lede{{color:var(--muted);font-size:13px}}nav{{display:flex;gap:12px}}.cards{{display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:10px;margin:22px 0}}.card{{background:var(--surface);border:1px solid var(--line);border-radius:10px;padding:12px}}.card b{{display:block;font-size:24px}}.notice{{background:var(--surface);border-left:4px solid var(--amber);padding:12px 14px;margin:14px 0}}.scroll{{overflow-x:auto}}table{{border-collapse:collapse;width:100%;background:var(--surface)}}th,td{{padding:10px;text-align:left;border-bottom:1px solid var(--line);vertical-align:top}}th{{font-size:12px;color:var(--muted)}}.status{{font-weight:650}}.status.completed{{color:var(--green)}}.status.failed{{color:var(--red)}}.status.blocked{{color:var(--amber)}}details summary{{cursor:pointer;min-width:230px}}details p,ul{{font-size:13px}}code{{font-size:12px}}footer{{margin-top:24px;color:var(--muted);font-size:12px}}
</style></head><body><main><header><div><h1>SitePulse task evidence</h1><p class="meta">Commit {commit} · evidence job: {job} · Actions run {run_link}</p></div>
<nav><a href="index.html">Product status</a><a href="latest.html">Latest test report</a></nav></header>
<p class="notice">{html.escape(message)}</p><section class="cards"><div class="card">Tasks<b>{total}</b></div><div class="card">DAG completed<b>{completed}</b></div>
<div class="card">Current passing evidence<b>{current_passing}</b></div><div class="card">Without current passing evidence<b>{without_current_passing_evidence}</b></div>
<div class="card">Failed<b>{failed}</b></div><div class="card">Blocked<b>{blocked}</b></div></section>
<p class="lede">Detailed commands and failure diagnostics are not published. Expand a task to see allowlisted gate and acceptance-test outcomes.</p>{table}
<footer>Source: same-run sitepulse-evidence artifact and the committed RTM. Task execution status and requirement verification are shown separately.</footer></main></body></html>'''


def render_page(artifact_dir: Path | None, rtm_path: Path, commit: str,
                run_id: str, job_status: str) -> str:
    return render_html(build_report(artifact_dir, rtm_path, commit, run_id, job_status))
