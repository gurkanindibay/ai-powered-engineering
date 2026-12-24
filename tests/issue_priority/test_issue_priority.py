from __future__ import annotations

import json
import subprocess
import sys
import threading
import unittest
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from unittest.mock import patch
from urllib.parse import quote, unquote

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))

import issue_priority as priority  # noqa: E402
import issue_select  # noqa: E402


def labels(*names: str) -> list[dict[str, str]]:
    return [{"name": name} for name in names]


def marker(score: int, readiness: int) -> str:
    return (f"<!-- issue-priority: v1 score={score} impact=3 urgency=3 "
            f"readiness={readiness} effort=3 -->")


def issue(number: int, priority_label: str | None, created: str, score: int | None = None,
          readiness: int = 3) -> dict[str, object]:
    names = [priority_label] if priority_label else []
    body = marker(score, readiness) if score is not None else ""
    return {"number": number, "title": f"Issue {number}", "createdAt": created, "body": body,
            "labels": labels(*names), "url": f"https://example.test/issues/{number}"}


class FakeRunner:
    def __init__(self, *, lock_barrier: threading.Barrier | None = None,
                 issue_labels: list[str] | None = None, body: str = "Original description",
                 fail_priority_add: str | None = None, fail_body_patch_after_write: bool = False,
                 fail_repo_label_delete: bool = False, edit_body_on_priority_add: bool = False) -> None:
        self.calls: list[tuple[list[str], str | None]] = []
        self.issue_labels = list(issue_labels or ["priority:P2", "dart", "in progress", "claim:codex/session", "agent:Tester"])
        self.repo_labels = {"priority:P1", "priority:P2", "priority:P3"}
        self.body = body
        self.events: list[tuple[int, str]] = []
        self.next_event_id = 1
        self.lock = threading.Lock()
        self.lock_barrier = lock_barrier
        self.fail_priority_add = fail_priority_add
        self.fail_body_patch_after_write = fail_body_patch_after_write
        self.fail_repo_label_delete = fail_repo_label_delete
        self.edit_body_on_priority_add = edit_body_on_priority_add

    def __call__(self, args: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
        input_text = kwargs.get("input")
        self.calls.append((args, input_text if isinstance(input_text, str) else None))
        command = " ".join(args)
        should_wait = False
        with self.lock:
            if "/events" in command:
                active = set(self.issue_labels)
                event_lines = [f"{event_id} {label}" for event_id, label in self.events if label in active]
                return subprocess.CompletedProcess(args, 0, "\n".join(event_lines), "")
            if "/labels/" in command and "issues/12" not in command:
                label = unquote(command.split("/labels/", 1)[1].split()[0])
                if "--method DELETE" in command:
                    if self.fail_repo_label_delete:
                        self.fail_repo_label_delete = False
                        return subprocess.CompletedProcess(args, 1, "", "gh: Service Unavailable (HTTP 503)")
                    self.repo_labels.discard(label)
                    return subprocess.CompletedProcess(args, 0, "", "")
                elif label in self.repo_labels:
                    output = {"name": label}
                else:
                    return subprocess.CompletedProcess(args, 1, "", "gh: Not Found (HTTP 404)")
                return subprocess.CompletedProcess(args, 0, json.dumps(output), "")
            if "repos/acme/project/labels" in command and "--method POST" in command:
                name = next(value.split("=", 1)[1] for value in args if value.startswith("name="))
                self.repo_labels.add(name)
                return subprocess.CompletedProcess(args, 0, json.dumps({"name": name}), "")
            if command.endswith("repos/acme/project/issues/12") and "--method" not in args:
                output = {"body": self.body, "labels": labels(*self.issue_labels)}
            elif "issues/12/labels/" in command and "--method DELETE" in command:
                label = unquote(command.split("/labels/", 1)[1].split()[0])
                if label in self.issue_labels:
                    self.issue_labels.remove(label)
                output = labels(*self.issue_labels)
            elif "issues/12/labels" in command and "--method POST" in command:
                additions = json.loads(input_text if isinstance(input_text, str) else "{}")["labels"]
                if self.fail_priority_add in additions:
                    self.fail_priority_add = None
                    self.body += "\nAuthor edit"
                    return subprocess.CompletedProcess(args, 1, "", "gh: Service Unavailable (HTTP 503)")
                for label in additions:
                    if label not in self.issue_labels:
                        self.issue_labels.append(label)
                        self.events.append((self.next_event_id, label))
                        self.next_event_id += 1
                if self.edit_body_on_priority_add and any(label in priority.PRIORITY_LABELS for label in additions):
                    self.edit_body_on_priority_add = False
                    self.body += "\nAuthor edit during successful label POST"
                should_wait = self.lock_barrier is not None and any(label.startswith("priority-grade:") for label in additions)
                output = labels(*self.issue_labels)
            elif "issues/12" in command and "--method PATCH" in command:
                self.body = json.loads(input_text if isinstance(input_text, str) else "{}")["body"]
                if self.fail_body_patch_after_write:
                    self.fail_body_patch_after_write = False
                    self.body += "\nAuthor body edit"
                    return subprocess.CompletedProcess(args, 1, "", "gh: Service Unavailable (HTTP 503)")
                output = {"updated": True}
            else:
                raise AssertionError(f"unexpected gh call: {args}")
            result = subprocess.CompletedProcess(args, 0, json.dumps(output), "")
        if should_wait:
            assert self.lock_barrier is not None
            self.lock_barrier.wait(timeout=5)
        return result


class IssuePriorityTests(unittest.TestCase):
    def test_priority_score_boundaries(self) -> None:
        expected = {20: "P3", 44: "P3", 45: "P2", 69: "P2", 70: "P1", 100: "P1"}
        for score, grade in expected.items():
            with self.subTest(score=score):
                self.assertEqual(priority.priority_for_score(score), grade)
        self.assertEqual(priority.grade_issue(1, 1, 1, 5).score, 20)
        self.assertEqual(priority.grade_issue(5, 5, 5, 1).score, 100)

    def test_rejects_out_of_range_scores_and_factors(self) -> None:
        for score in (-1, 101):
            with self.subTest(score=score), self.assertRaises(priority.IssuePriorityError):
                priority.priority_for_score(score)
        for field in range(4):
            values = [3, 3, 3, 3]
            values[field] = 0
            with self.subTest(field=field), self.assertRaises(priority.IssuePriorityError):
                priority.grade_issue(*values)
            values[field] = 6
            with self.subTest(field=field), self.assertRaises(priority.IssuePriorityError):
                priority.grade_issue(*values)

    def test_score_marker_inserts_into_empty_and_replaces_existing(self) -> None:
        grade = priority.grade_issue(4, 3, 5, 2)
        expected = priority.score_marker(grade)
        self.assertEqual(priority.set_marker("", expected), expected)
        body = f"Issue details\n\n{marker(80, 2)}\nextra text"
        updated = priority.set_marker(body, expected)
        self.assertIn("Issue details", updated)
        self.assertIn("extra text", updated)
        self.assertEqual(updated.count("<!-- issue-priority:"), 1)
        self.assertEqual(priority.score_from_body(updated), 78)
        self.assertEqual(priority.readiness_from_body(updated), 5)

    def test_score_marker_preserves_leading_and_trailing_body_whitespace(self) -> None:
        body = "  ```md\n  indented content\n  ```\n"
        updated = priority.set_marker(body, marker(80, 4))
        self.assertTrue(updated.startswith(body))
        self.assertIn("  ```md\n", updated)

    def test_selector_orders_priority_score_readiness_and_age(self) -> None:
        candidates = [
            issue(1, "priority:P1", "2026-01-01T00:00:00Z", 90, 3),
            issue(2, "priority:P1", "2026-02-01T00:00:00Z", 90, 5),
            issue(3, "priority:P1", "2025-01-01T00:00:00Z"),
            issue(4, "priority:P2", "2025-01-01T00:00:00Z", 60, 4),
            issue(7, "priority:P2", "2026-01-01T00:00:00Z", 60, 4),
            issue(5, "priority:P3", "2025-01-01T00:00:00Z", 30, 4),
            issue(6, None, "2025-01-01T00:00:00Z"),
        ]
        rows, _ = issue_select.select_candidates(candidates)
        self.assertEqual([row["number"] for row in rows], [2, 1, 3, 4, 7, 5, 6])

    def test_selector_ignores_stale_score_after_priority_override(self) -> None:
        older = issue(1, "priority:P2", "2025-01-01T00:00:00Z", 90, 5)
        newer = issue(2, "priority:P2", "2026-01-01T00:00:00Z", 60, 2)
        rows, _ = issue_select.select_candidates([newer, older])
        self.assertEqual([row["number"] for row in rows], [2, 1])
        self.assertEqual(issue_select.rank(older)[1:3], (0, 0))

    def test_selector_excludes_claimed_blocked_and_handover_pending(self) -> None:
        rows = [
            issue(1, "priority:P1", "2026-01-01T00:00:00Z"),
            {**issue(2, "priority:P1", "2026-01-01T00:00:00Z"), "labels": labels("in progress")},
            {**issue(3, "priority:P1", "2026-01-01T00:00:00Z"), "labels": labels("claim:codex/run")},
            {**issue(4, "priority:P1", "2026-01-01T00:00:00Z"), "labels": labels("blocked")},
            {**issue(5, "priority:P1", "2026-01-01T00:00:00Z"), "labels": labels("handover:pending")},
            issue(6, None, "2026-01-01T00:00:00Z"),
        ]
        candidates, counts = issue_select.select_candidates(rows)
        self.assertEqual([row["number"] for row in candidates], [1, 6])
        self.assertEqual(counts["claimed"], 2)
        self.assertEqual(counts["blocked"], 2)
        self.assertEqual(counts["ungraded"], 1)
        graded, only_graded_counts = issue_select.select_candidates(rows, include_ungraded=False)
        self.assertEqual([row["number"] for row in graded], [1])
        self.assertEqual(only_graded_counts["ungraded"], 1)

    def test_only_graded_cli_option(self) -> None:
        items = [issue(1, "priority:P1", "2026-01-01T00:00:00Z", 80), issue(2, None, "2026-01-01T00:00:00Z")]
        output = StringIO()
        with patch.object(issue_select, "resolve_repo", return_value="acme/project"), \
             patch.object(issue_select, "list_open_issues", return_value=items), redirect_stdout(output):
            exit_code = issue_select.main(["--only-graded", "--json"])
        payload = json.loads(output.getvalue())
        self.assertEqual(exit_code, 0)
        self.assertEqual([row["number"] for row in payload["candidates"]], [1])
        self.assertEqual(payload["counts"]["ungraded"], 1)

    def test_open_issues_are_paged_over_rest_without_pull_requests(self) -> None:
        item = {"title": "t", "body": "", "labels": [], "html_url": "u", "created_at": "2026-01-01"}
        pages = [[{**item, "number": n} for n in range(99)] + [{**item, "number": 99, "pull_request": {}}],
                 [{**item, "number": 100}]]
        calls = []

        def run(args, **kwargs):
            calls.append(args)
            return subprocess.CompletedProcess(args, 0, json.dumps(pages[len(calls) - 1]), "")

        issues = priority.list_open_issues("o/r", run=run)
        self.assertEqual(len(issues), 100)
        self.assertEqual(issues[-1], {"number": 100, "title": "t", "body": "", "labels": [], "url": "u",
                                      "createdAt": "2026-01-01"})
        self.assertEqual(calls[1], ["gh", "api", "repos/o/r/issues?state=open&per_page=100&page=2"])

    def test_selector_reports_1000_issue_truncation(self) -> None:
        items = [issue(number, None, "2026-01-01T00:00:00Z") for number in range(1, 1001)]
        output = StringIO()
        with patch.object(issue_select, "resolve_repo", return_value="acme/project"), \
             patch.object(issue_select, "list_open_issues", return_value=items), redirect_stdout(output):
            exit_code = issue_select.main(["--repo", "acme/project", "--json"])
        self.assertEqual(exit_code, 0)
        self.assertTrue(json.loads(output.getvalue())["counts"]["truncated"])

    def test_apply_grade_only_mutates_priority_labels_and_body(self) -> None:
        runner = FakeRunner()
        grade = priority.grade_issue(4, 3, 5, 2)
        priority.apply_grade("acme/project", 12, grade, run=runner)
        calls = [call[0][1:] for call in runner.calls]
        target_add = next(index for index, (args, payload) in enumerate(runner.calls)
                          if "issues/12/labels" in " ".join(args) and payload == '{"labels": ["priority:P1"]}')
        old_delete = next(index for index, args in enumerate(calls)
                          if args == ["api", f"repos/acme/project/issues/12/labels/{quote('priority:P2', safe='')}",
                                      "--method", "DELETE"])
        body_patch = next(index for index, args in enumerate(calls)
                          if args == ["api", "repos/acme/project/issues/12", "--method", "PATCH", "--input", "-"])
        self.assertEqual(json.loads(runner.calls[target_add][1] or "{}"), {"labels": ["priority:P1"]})
        self.assertLess(target_add, old_delete)
        self.assertEqual(set(json.loads(runner.calls[body_patch][1] or "{}")), {"body"})
        self.assertCountEqual(runner.issue_labels, ["priority:P1", "dart", "in progress", "claim:codex/session", "agent:Tester"])

    def test_concurrent_grades_leave_one_matching_priority_and_marker(self) -> None:
        runner = FakeRunner(lock_barrier=threading.Barrier(2), issue_labels=["dart", "claim:codex/session"])
        grades = [priority.grade_issue(5, 5, 5, 1), priority.grade_issue(1, 1, 1, 5)]

        def apply(grade: priority.Grade) -> tuple[priority.Grade | None, Exception | None]:
            try:
                priority.apply_grade("acme/project", 12, grade, run=runner, sleep=lambda _: None)
                return grade, None
            except Exception as exc:  # competing grade is an expected refusal
                return None, exc

        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(apply, grades))
        successful = [grade for grade, error in results if error is None and grade is not None]
        failed = [error for _, error in results if error is not None]
        final_priorities = [label for label in runner.issue_labels if label in priority.PRIORITY_LABELS]
        self.assertEqual(len(successful), 1)
        self.assertEqual(len(failed), 1)
        self.assertEqual(final_priorities, [f"priority:{successful[0].priority}"])
        self.assertEqual(priority.score_from_body(runner.body), successful[0].score)
        self.assertIn("claim:codex/session", runner.issue_labels)
        self.assertFalse(any(label.startswith(priority.GRADING_LOCK_PREFIX) for label in runner.issue_labels))

    def test_failed_replacement_add_preserves_existing_grade(self) -> None:
        old_body = marker(60, 3)
        runner = FakeRunner(body=old_body, fail_priority_add="priority:P1")
        with self.assertRaises(priority.IssuePriorityError):
            priority.apply_grade("acme/project", 12, priority.grade_issue(5, 5, 5, 1), run=runner,
                                 sleep=lambda _: None)
        self.assertIn("priority:P2", runner.issue_labels)
        self.assertNotIn("priority:P1", runner.issue_labels)
        self.assertEqual(runner.body, f"{old_body}\nAuthor edit")
        self.assertFalse(any("--method PATCH" in " ".join(args) for args, _ in runner.calls))

    def test_successful_regrade_preserves_body_edit_during_priority_add(self) -> None:
        runner = FakeRunner(edit_body_on_priority_add=True)
        grade = priority.grade_issue(5, 5, 5, 1)
        priority.apply_grade("acme/project", 12, grade, run=runner, sleep=lambda _: None)
        self.assertIn("Author edit during successful label POST", runner.body)
        self.assertIn("priority:P1", runner.issue_labels)
        self.assertEqual(priority.score_from_body(runner.body), grade.score)

    def test_marker_rollback_preserves_author_body_edit(self) -> None:
        old_body = "Original description"
        runner = FakeRunner(body=old_body, fail_body_patch_after_write=True)
        with self.assertRaises(priority.IssuePriorityError):
            priority.apply_grade("acme/project", 12, priority.grade_issue(5, 5, 5, 1), run=runner,
                                 sleep=lambda _: None)
        self.assertIn("priority:P2", runner.issue_labels)
        self.assertNotIn("priority:P1", runner.issue_labels)
        self.assertIn("Original description", runner.body)
        self.assertIn("Author body edit", runner.body)
        self.assertIsNone(priority.score_from_body(runner.body))

    def test_cleanup_failure_does_not_mask_grading_failure(self) -> None:
        runner = FakeRunner(fail_priority_add="priority:P1", fail_repo_label_delete=True)
        with self.assertRaises(priority.IssuePriorityError) as context:
            priority.apply_grade("acme/project", 12, priority.grade_issue(5, 5, 5, 1), run=runner,
                                 sleep=lambda _: None)
        self.assertIn("HTTP 503", str(context.exception))
        self.assertIn("cleanup also failed", str(context.exception))

    def test_label_creation_only_follows_404(self) -> None:
        calls: list[list[str]] = []

        def forbidden(args: list[str], **_: object) -> subprocess.CompletedProcess[str]:
            calls.append(args)
            return subprocess.CompletedProcess(args, 1, "", "gh: Forbidden (HTTP 403)")

        with self.assertRaises(priority.IssuePriorityError) as context:
            priority.ensure_priority_label("acme/project", "priority:P1", run=forbidden)
        self.assertEqual(context.exception.status_code, 403)
        self.assertEqual(len(calls), 1)

    def test_missing_priority_label_is_created_after_404(self) -> None:
        calls: list[list[str]] = []

        def missing_then_create(args: list[str], **_: object) -> subprocess.CompletedProcess[str]:
            calls.append(args)
            if len(calls) == 1:
                return subprocess.CompletedProcess(args, 1, "", "gh: Not Found (HTTP 404)")
            return subprocess.CompletedProcess(args, 0, json.dumps({"name": "priority:P2"}), "")

        priority.ensure_priority_label("acme/project", "priority:P2", run=missing_then_create)
        self.assertEqual(len(calls), 2)
        self.assertIn("--method", calls[1])
        self.assertIn("POST", calls[1])


if __name__ == "__main__":
    unittest.main()
