"""Public task-evidence report sanitizes and renders the Actions artifact."""
import json
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2] / "scripts"
sys.path.insert(0, str(SCRIPTS))
import task_evidence_report as report  # noqa: E402


class TaskEvidenceReportTests(unittest.TestCase):
    def _artifact(self, root: Path) -> tuple[Path, Path]:
        artifact = root / "artifact"
        spec = artifact / ".specify"
        (spec / "tasks").mkdir(parents=True)
        (spec / "evidence").mkdir()
        (spec / "tasks" / "task-dag.json").write_text(json.dumps({"tasks": [
            {"id": "task-01", "name": "<Task one>", "status": "COMPLETED", "attempts": 0},
            {"id": "task-02", "name": "Blocked task", "status": "BLOCKED", "attempts": 1},
        ]}), encoding="utf-8")
        (spec / "evidence" / "task-01.json").write_text(json.dumps({
            "task_id": "task-01", "passed": True, "commit": "a" * 40, "dirty": False,
            "gates": [{"name": "<schema gate>", "passed": True, "duration_s": 1.25,
                       "command": "PRIVATE_COMMAND"}],
            "acceptance_tests": [{"id": "rust:lib::test_safe", "passed": True}],
            "diagnostics": ["PRIVATE_DIAGNOSTIC"],
        }), encoding="utf-8")
        rtm = root / "traceability-matrix.md"
        rtm.write_text(
            "| **REQ-001** | A requirement | `SPEC-001` | `ARCH-001` | `task-01` | `src/a.rs` | `rust:lib::test_safe` | criterion | **VERIFIED** |\n",
            encoding="utf-8")
        return artifact, rtm

    def test_report_shows_task_and_requirement_status_without_raw_diagnostics(self):
        with tempfile.TemporaryDirectory() as temporary:
            artifact, rtm = self._artifact(Path(temporary))
            page = report.render_page(artifact, rtm, "a" * 40, "123456", "failure")

        self.assertIn("task evidence", page)
        self.assertIn("Completed<b>1</b>", page)
        self.assertIn("Blocked<b>1</b>", page)
        self.assertIn("REQ-001", page)
        self.assertIn("VERIFIED", page)
        self.assertIn("Passed</td><td>Current SHA", page)
        self.assertIn("Blocked task", page)
        self.assertIn("&lt;Task one&gt;", page)
        self.assertIn("&lt;schema gate&gt;", page)
        self.assertNotIn("PRIVATE_COMMAND", page)
        self.assertNotIn("PRIVATE_DIAGNOSTIC", page)

    def test_missing_artifact_is_visible_and_does_not_claim_task_status(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            page = report.render_page(root / "missing", root / "missing-rtm.md", "b" * 40, "456", "failure")

        self.assertIn("evidence job: failure", page)
        self.assertIn("artifact is missing or unavailable", page)
        self.assertIn("Tasks<b>0</b>", page)
        self.assertNotIn("VERIFIED", page)

    def test_stale_commit_is_not_presented_as_current_evidence(self):
        with tempfile.TemporaryDirectory() as temporary:
            artifact, rtm = self._artifact(Path(temporary))
            page = report.render_page(artifact, rtm, "b" * 40, "789", "success")

        self.assertIn("Stale SHA", page)
        self.assertNotIn("Passed</td><td>Current SHA", page)


if __name__ == "__main__":
    unittest.main()
