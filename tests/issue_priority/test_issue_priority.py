from __future__ import annotations

import json
import subprocess
import sys
import unittest
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from unittest.mock import patch
from urllib.parse import quote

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
    def __init__(self) -> None:
        self.calls: list[tuple[list[str], str | None]] = []
        self.issue_labels = ["priority:P2", "dart", "in progress", "claim:codex/session", "agent:Tester"]

    def __call__(self, args: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
        input_text = kwargs.get("input")
        self.calls.append((args, input_text if isinstance(input_text, str) else None))
        command = " ".join(args)
        if command.endswith("repos/acme/project/labels/priority%3AP1"):
            output = {"name": "priority:P1"}
        elif command.endswith("repos/acme/project/issues/12") and "--method" not in args:
            output = {"body": "Original description", "labels": labels(*self.issue_labels)}
        elif "--method DELETE" in command:
            self.issue_labels.remove("priority:P2")
            output = labels(*self.issue_labels)
        elif "issues/12/labels" in command and "--method POST" in command:
            self.issue_labels.append("priority:P1")
            output = labels(*self.issue_labels)
        elif "issues/12" in command and "--method PATCH" in command:
            output = {"updated": True}
        else:
            raise AssertionError(f"unexpected gh call: {args}")
        return subprocess.CompletedProcess(args, 0, json.dumps(output), "")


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
             patch.object(issue_select, "gh_json", return_value=items), redirect_stdout(output):
            exit_code = issue_select.main(["--only-graded", "--json"])
        payload = json.loads(output.getvalue())
        self.assertEqual(exit_code, 0)
        self.assertEqual([row["number"] for row in payload["candidates"]], [1])
        self.assertEqual(payload["counts"]["ungraded"], 1)

    def test_selector_reports_1000_issue_truncation(self) -> None:
        items = [issue(number, None, "2026-01-01T00:00:00Z") for number in range(1, 1001)]
        output = StringIO()
        with patch.object(issue_select, "resolve_repo", return_value="acme/project"), \
             patch.object(issue_select, "gh_json", return_value=items), redirect_stdout(output):
            exit_code = issue_select.main(["--repo", "acme/project", "--json"])
        self.assertEqual(exit_code, 0)
        self.assertTrue(json.loads(output.getvalue())["counts"]["truncated"])

    def test_apply_grade_only_mutates_priority_labels_and_body(self) -> None:
        runner = FakeRunner()
        grade = priority.grade_issue(4, 3, 5, 2)
        priority.apply_grade("acme/project", 12, grade, run=runner)
        calls = [call[0][1:] for call in runner.calls]
        self.assertEqual(calls[0], ["api", f"repos/acme/project/labels/{quote('priority:P1', safe='')}"])
        self.assertEqual(calls[1], ["api", "repos/acme/project/issues/12"])
        self.assertEqual(calls[2], ["api", f"repos/acme/project/issues/12/labels/{quote('priority:P2', safe='')}",
                                   "--method", "DELETE"])
        self.assertEqual(calls[3], ["api", "repos/acme/project/issues/12/labels", "--method", "POST", "--input", "-"])
        self.assertEqual(json.loads(runner.calls[3][1] or "{}"), {"labels": ["priority:P1"]})
        self.assertEqual(calls[4], ["api", "repos/acme/project/issues/12", "--method", "PATCH", "--input", "-"])
        self.assertEqual(set(json.loads(runner.calls[4][1] or "{}")), {"body"})
        self.assertCountEqual(runner.issue_labels, ["priority:P1", "dart", "in progress", "claim:codex/session", "agent:Tester"])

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
