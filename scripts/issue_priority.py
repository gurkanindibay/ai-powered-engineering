#!/usr/bin/env python3
"""Shared issue priority grading, GitHub access, and selection helpers."""

from __future__ import annotations

import json
import re
import subprocess
import urllib.parse
from dataclasses import dataclass
from typing import Callable, Sequence

PRIORITY_PREFIX = "priority:"
SCORE_MARKER = re.compile(r"<!-- issue-priority: v1 score=(\d+) impact=(\d+) urgency=(\d+) readiness=(\d+) effort=(\d+) -->")
Runner = Callable[..., subprocess.CompletedProcess[str]]


class IssuePriorityError(Exception):
    """Actionable CLI or GitHub error."""

    def __init__(self, message: str, *, status_code: int | None = None) -> None:
        super().__init__(message)
        self.status_code = status_code


@dataclass(frozen=True)
class Grade:
    impact: int
    urgency: int
    readiness: int
    effort: int
    score: int
    priority: str


def grade_issue(impact: int, urgency: int, readiness: int, effort: int) -> Grade:
    for field, value in (("impact", impact), ("urgency", urgency), ("readiness", readiness), ("effort", effort)):
        if not 1 <= value <= 5:
            raise IssuePriorityError(f"{field} must be between 1 and 5")
    raw = (impact * 40 + urgency * 30 + readiness * 20 + (6 - effort) * 10) / 5
    score = int(raw + 0.5)
    priority = priority_for_score(score)
    return Grade(impact, urgency, readiness, effort, score, priority)


def priority_for_score(score: int) -> str:
    if not 0 <= score <= 100:
        raise IssuePriorityError("score must be between 0 and 100")
    return "P1" if score >= 70 else "P2" if score >= 45 else "P3"


def gh_json(args: Sequence[str], *, run: Runner = subprocess.run, input_text: str | None = None) -> object:
    try:
        result = run(["gh", *args], text=True, capture_output=True, check=False, input=input_text)
    except OSError as exc:
        raise IssuePriorityError(f"could not run gh: {exc}") from exc
    if result.returncode:
        message = result.stderr.strip() or result.stdout.strip() or "GitHub command failed"
        status_match = re.search(r"\bHTTP\s+(\d{3})\b", message, flags=re.IGNORECASE)
        status_code = int(status_match.group(1)) if status_match else None
        raise IssuePriorityError(message, status_code=status_code)
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise IssuePriorityError("GitHub returned invalid JSON") from exc


def resolve_repo(repo: str | None, *, run: Runner = subprocess.run) -> str:
    if repo:
        return repo
    value = gh_json(["repo", "view", "--json", "nameWithOwner"], run=run)
    if not isinstance(value, dict) or not value.get("nameWithOwner"):
        raise IssuePriorityError("could not determine repository; pass --repo OWNER/REPO")
    return str(value["nameWithOwner"])


def issue_endpoint(repo: str, number: int) -> str:
    return f"repos/{repo}/issues/{number}"


def score_from_body(body: str | None) -> int | None:
    match = SCORE_MARKER.search(body or "")
    return int(match.group(1)) if match else None


def readiness_from_body(body: str | None) -> int | None:
    match = SCORE_MARKER.search(body or "")
    return int(match.group(4)) if match else None


def recorded_grade_matches_priority(body: str | None, priority: str | None) -> bool:
    score = score_from_body(body)
    if score is None or priority is None:
        return False
    try:
        return priority_for_score(score) == priority
    except IssuePriorityError:
        return False


def score_marker(grade: Grade) -> str:
    return (f"<!-- issue-priority: v1 score={grade.score} impact={grade.impact} "
            f"urgency={grade.urgency} readiness={grade.readiness} effort={grade.effort} -->")


def set_marker(body: str | None, marker: str) -> str:
    body = body or ""
    if SCORE_MARKER.search(body):
        return SCORE_MARKER.sub(marker, body, count=1)
    return f"{body.rstrip()}\n\n{marker}".lstrip()


def apply_grade(repo: str, number: int, grade: Grade, *, run: Runner = subprocess.run) -> None:
    encoded_repo = "/".join(urllib.parse.quote(part, safe="") for part in repo.split("/"))
    priority_label = f"{PRIORITY_PREFIX}{grade.priority}"
    ensure_priority_label(encoded_repo, priority_label, run=run)
    issue = gh_json(["api", issue_endpoint(encoded_repo, number)], run=run)
    if not isinstance(issue, dict):
        raise IssuePriorityError(f"GitHub returned no issue #{number}")
    current = [str(item["name"]) for item in issue.get("labels", []) if isinstance(item, dict) and item.get("name")]
    for old_label in current:
        if old_label.startswith(PRIORITY_PREFIX) and old_label != priority_label:
            label_path = urllib.parse.quote(old_label, safe="")
            gh_json(["api", f"{issue_endpoint(encoded_repo, number)}/labels/{label_path}", "--method", "DELETE"],
                    run=run)
    gh_json(["api", f"{issue_endpoint(encoded_repo, number)}/labels", "--method", "POST", "--input", "-"],
            run=run, input_text=json.dumps({"labels": [priority_label]}))
    body = set_marker(str(issue.get("body") or ""), score_marker(grade))
    gh_json(["api", issue_endpoint(encoded_repo, number), "--method", "PATCH", "--input", "-"],
            run=run, input_text=json.dumps({"body": body}))


def ensure_priority_label(encoded_repo: str, label: str, *, run: Runner = subprocess.run) -> None:
    label_path = urllib.parse.quote(label, safe="")
    try:
        gh_json(["api", f"repos/{encoded_repo}/labels/{label_path}"], run=run)
        return
    except IssuePriorityError as exc:
        if exc.status_code != 404:
            raise
    colors = {"priority:P1": "B60205", "priority:P2": "FBCA04", "priority:P3": "0E8A16"}
    descriptions = {
        "priority:P1": "Priority 1: do next",
        "priority:P2": "Priority 2: schedule",
        "priority:P3": "Priority 3: later",
    }
    gh_json(["api", f"repos/{encoded_repo}/labels", "--method", "POST", "--field", f"name={label}",
             "--field", f"color={colors[label]}", "--field", f"description={descriptions[label]}"], run=run)
