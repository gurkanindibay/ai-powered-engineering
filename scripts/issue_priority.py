#!/usr/bin/env python3
"""Shared issue priority grading, GitHub access, and selection helpers."""

from __future__ import annotations

import json
import re
import subprocess
import time
import urllib.parse
import uuid
from dataclasses import dataclass
from typing import Callable, Sequence

import claim_guards

PRIORITY_PREFIX = "priority:"
PRIORITY_LABELS = {"priority:P1", "priority:P2", "priority:P3"}
GRADING_LOCK_PREFIX = "priority-grade:"
SCORE_MARKER = re.compile(r"<!-- issue-priority: v1 score=(\d+) impact=(\d+) urgency=(\d+) readiness=(\d+) effort=(\d+) -->")
Runner = Callable[..., subprocess.CompletedProcess[str]]
Sleep = Callable[[float], None]
EVENT_RETRIES = 5
EVENT_RETRY_SECONDS = 1.0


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
    output = gh_text(args, run=run, input_text=input_text)
    try:
        return json.loads(output)
    except json.JSONDecodeError as exc:
        raise IssuePriorityError("GitHub returned invalid JSON") from exc


def gh_text(args: Sequence[str], *, run: Runner = subprocess.run, input_text: str | None = None) -> str:
    try:
        result = run(["gh", *args], text=True, capture_output=True, check=False, input=input_text)
    except OSError as exc:
        raise IssuePriorityError(f"could not run gh: {exc}") from exc
    if result.returncode:
        message = result.stderr.strip() or result.stdout.strip() or "GitHub command failed"
        status_match = re.search(r"\bHTTP\s+(\d{3})\b", message, flags=re.IGNORECASE)
        status_code = int(status_match.group(1)) if status_match else None
        raise IssuePriorityError(message, status_code=status_code)
    return result.stdout


def resolve_repo(repo: str | None) -> str:
    value = repo or claim_guards.repo_from_remote()
    if not value:
        raise IssuePriorityError("could not determine repository; pass --repo OWNER/REPO")
    return value


def list_open_issues(repo: str, *, limit: int = 1000, run: Runner = subprocess.run) -> list[dict[str, object]]:
    """Open issues (not PRs) over REST, shaped like `gh issue list --json`."""
    issues: list[dict[str, object]] = []
    page = 1
    while len(issues) < limit:
        batch = gh_json(["api", f"repos/{repo}/issues?state=open&per_page=100&page={page}"], run=run)
        if not isinstance(batch, list):
            raise IssuePriorityError("GitHub returned an unexpected issue list")
        issues += [{"number": item.get("number"), "title": item.get("title"), "body": item.get("body"),
                    "labels": item.get("labels", []), "url": item.get("html_url"),
                    "createdAt": item.get("created_at")}
                   for item in batch if "pull_request" not in item]
        if len(batch) < 100:
            break
        page += 1
    return issues[:limit]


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
    if not body:
        return marker
    separator = "" if body.endswith("\n\n") else "\n" if body.endswith("\n") else "\n\n"
    return f"{body}{separator}{marker}"


def read_issue(repo: str, number: int, *, run: Runner = subprocess.run) -> dict[str, object]:
    issue = gh_json(["api", issue_endpoint(repo, number)], run=run)
    if not isinstance(issue, dict):
        raise IssuePriorityError(f"GitHub returned no issue #{number}")
    return issue


def issue_labels(issue: dict[str, object]) -> list[str]:
    labels = issue.get("labels") or []
    return [str(item["name"]) for item in labels if isinstance(item, dict) and item.get("name")]


def issue_priority_labels(issue: dict[str, object]) -> list[str]:
    return [label for label in issue_labels(issue) if label.startswith(PRIORITY_PREFIX)]


def add_issue_labels(repo: str, number: int, labels: list[str], *, run: Runner = subprocess.run) -> None:
    gh_json(["api", f"{issue_endpoint(repo, number)}/labels", "--method", "POST", "--input", "-"],
            run=run, input_text=json.dumps({"labels": labels}))


def remove_issue_label(repo: str, number: int, label: str, *, run: Runner = subprocess.run) -> None:
    label_path = urllib.parse.quote(label, safe="")
    try:
        gh_json(["api", f"{issue_endpoint(repo, number)}/labels/{label_path}", "--method", "DELETE"], run=run)
    except IssuePriorityError as exc:
        if exc.status_code != 404:
            raise


def set_issue_body(repo: str, number: int, body: str, *, run: Runner = subprocess.run) -> None:
    gh_json(["api", issue_endpoint(repo, number), "--method", "PATCH", "--input", "-"],
            run=run, input_text=json.dumps({"body": body}))


def priority_grade_lock_won(repo: str, number: int, own: str, *, run: Runner = subprocess.run,
                            sleep: Sleep = time.sleep) -> bool:
    for attempt in range(EVENT_RETRIES):
        current = read_issue(repo, number, run=run)
        active_locks = {label for label in issue_labels(current) if label.startswith(GRADING_LOCK_PREFIX)}
        if own not in active_locks:
            return False
        event_output = gh_text(["api", "--paginate", f"{issue_endpoint(repo, number)}/events", "--jq",
                                r'.[] | select(.event=="labeled") | "\(.id) \(.label.name)"'], run=run)
        observed: list[tuple[int, str]] = []
        for line in event_output.splitlines():
            fields = line.split(" ", 1)
            if len(fields) == 2 and fields[1] in active_locks:
                try:
                    observed.append((int(fields[0]), fields[1]))
                except ValueError:
                    continue
        observed.sort()
        observed_labels = {label for _, label in observed}
        if active_locks <= observed_labels:
            return observed[0][1] == own
        if attempt < EVENT_RETRIES - 1:
            sleep(EVENT_RETRY_SECONDS)
    raise IssuePriorityError("could not confirm priority grading order from GitHub events; retry the grade")


def restore_marker(current_body: str, previous_body: str, expected_marker: str) -> str:
    current_match = SCORE_MARKER.search(current_body)
    if current_match is None or current_match.group(0) != expected_marker:
        return current_body
    previous_match = SCORE_MARKER.search(previous_body)
    replacement = previous_match.group(0) if previous_match else ""
    return SCORE_MARKER.sub(replacement, current_body, count=1)


def restore_grade_state(repo: str, number: int, previous_priority_labels: list[str], previous_body: str,
                        expected_marker: str, *, restore_body_marker: bool,
                        run: Runner = subprocess.run) -> None:
    current = read_issue(repo, number, run=run)
    current_priorities = issue_priority_labels(current)
    wanted = set(previous_priority_labels)
    for label in current_priorities:
        if label not in wanted:
            remove_issue_label(repo, number, label, run=run)
    missing = [label for label in previous_priority_labels if label not in current_priorities]
    if missing:
        add_issue_labels(repo, number, missing, run=run)
    if restore_body_marker:
        latest = read_issue(repo, number, run=run)
        current_body = str(latest.get("body") or "")
        restored_body = restore_marker(current_body, previous_body, expected_marker)
        if restored_body != current_body:
            set_issue_body(repo, number, restored_body, run=run)


def cleanup_grading_lock(repo: str, number: int, lock_label: str, *, run: Runner = subprocess.run) -> None:
    remove_issue_label(repo, number, lock_label, run=run)
    lock_path = urllib.parse.quote(lock_label, safe="")
    try:
        gh_text(["api", f"repos/{repo}/labels/{lock_path}", "--method", "DELETE"], run=run)
    except IssuePriorityError as exc:
        if exc.status_code != 404:
            raise


def apply_grade(repo: str, number: int, grade: Grade, *, run: Runner = subprocess.run,
                sleep: Sleep = time.sleep) -> None:
    encoded_repo = "/".join(urllib.parse.quote(part, safe="") for part in repo.split("/"))
    priority_label = f"{PRIORITY_PREFIX}{grade.priority}"
    ensure_priority_label(encoded_repo, priority_label, run=run)
    previous = read_issue(encoded_repo, number, run=run)
    previous_body = str(previous.get("body") or "")
    previous_priority = issue_priority_labels(previous)
    lock_label = f"{GRADING_LOCK_PREFIX}{uuid.uuid4().hex}"
    ensure_repo_label(encoded_repo, lock_label, "5319e7", "Temporary issue priority grading lock", run=run)
    operation_error: Exception | None = None
    try:
        add_issue_labels(encoded_repo, number, [lock_label], run=run)
        if not priority_grade_lock_won(encoded_repo, number, lock_label, run=run, sleep=sleep):
            raise IssuePriorityError("another priority grade won the concurrent update; refresh and retry")
        current = read_issue(encoded_repo, number, run=run)
        current_priority = issue_priority_labels(current)
        if set(current_priority) != set(previous_priority) or str(current.get("body") or "") != previous_body:
            raise IssuePriorityError("issue priority or body changed while grading; refresh and retry")
        expected_marker = score_marker(grade)
        target_added = priority_label not in previous_priority
        body_update_attempted = False
        marker_base_body = previous_body
        try:
            if target_added:
                add_issue_labels(encoded_repo, number, [priority_label], run=run)
            marker_snapshot = read_issue(encoded_repo, number, run=run)
            marker_base_body = str(marker_snapshot.get("body") or "")
            updated_body = set_marker(marker_base_body, expected_marker)
            if updated_body != marker_base_body:
                body_update_attempted = True
                set_issue_body(encoded_repo, number, updated_body, run=run)
            for old_label in previous_priority:
                if old_label != priority_label:
                    remove_issue_label(encoded_repo, number, old_label, run=run)
            final_issue = read_issue(encoded_repo, number, run=run)
            final_priority = issue_priority_labels(final_issue)
            if final_priority != [priority_label] or score_from_body(str(final_issue.get("body") or "")) != grade.score:
                raise IssuePriorityError("priority grade did not reconcile to one matching label; refresh and retry")
        except IssuePriorityError as exc:
            try:
                restore_grade_state(encoded_repo, number, previous_priority, marker_base_body, expected_marker,
                                    restore_body_marker=body_update_attempted, run=run)
            except IssuePriorityError as rollback_error:
                raise IssuePriorityError(f"grade update failed ({exc}); restoring the previous grade also failed ({rollback_error})") from exc
            raise
    except Exception as exc:
        operation_error = exc
        raise
    finally:
        try:
            cleanup_grading_lock(encoded_repo, number, lock_label, run=run)
        except Exception as cleanup_error:
            if operation_error is None:
                raise
            operation_error.args = (f"{operation_error}; temporary lock cleanup also failed: {cleanup_error}",)


def ensure_priority_label(encoded_repo: str, label: str, *, run: Runner = subprocess.run) -> None:
    colors = {"priority:P1": "B60205", "priority:P2": "FBCA04", "priority:P3": "0E8A16"}
    descriptions = {"priority:P1": "Priority 1: do next", "priority:P2": "Priority 2: schedule",
                    "priority:P3": "Priority 3: later"}
    ensure_repo_label(encoded_repo, label, colors[label], descriptions[label], run=run)


def ensure_repo_label(encoded_repo: str, label: str, color: str, description: str,
                      *, run: Runner = subprocess.run) -> None:
    label_path = urllib.parse.quote(label, safe="")
    try:
        gh_json(["api", f"repos/{encoded_repo}/labels/{label_path}"], run=run)
        return
    except IssuePriorityError as exc:
        if exc.status_code != 404:
            raise
    gh_json(["api", f"repos/{encoded_repo}/labels", "--method", "POST", "--field", f"name={label}",
             "--field", f"color={color}", "--field", f"description={description}"], run=run)
