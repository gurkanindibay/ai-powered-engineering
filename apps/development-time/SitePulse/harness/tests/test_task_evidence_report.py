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
            "| **REQ-001** | A requirement | `SPEC-001` | `ARCH-001` | `task-01` | `src/a.rs` | `rust:lib::test_safe` | criterion | **VERIFIED** |\n"
            "| **REQ-002** | Another requirement | `SPEC-002` | `ARCH-002` | `task-02` | `src/b.rs` | test | criterion | **VERIFIED** |\n",
            encoding="utf-8")
        return artifact, rtm

    def test_report_shows_task_and_requirement_status_without_raw_diagnostics(self):
        with tempfile.TemporaryDirectory() as temporary:
            artifact, rtm = self._artifact(Path(temporary))
            page = report.render_page(artifact, rtm, "a" * 40, "123456", "failure")

        self.assertIn("task evidence", page)
        self.assertIn("DAG completed<b>1</b>", page)
        self.assertIn("Blocked<b>1</b>", page)
        self.assertIn("REQ-001", page)
        self.assertIn("VERIFIED", page)
        self.assertIn("NOT RE-PROVEN", page)
        self.assertIn("Current passing evidence<b>1</b>", page)
        self.assertIn("Without current passing evidence<b>1</b>", page)
        self.assertIn("Passed</td><td>Current SHA", page)
        self.assertIn("/commit/" + "a" * 40, page)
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

    def test_unknown_evidence_job_status_uses_user_facing_wording(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            page = report.render_page(root / "missing", root / "missing-rtm.md", "b" * 40, "456", "unknown")

        self.assertIn("evidence job: Not recorded for this run", page)
        self.assertNotIn("evidence job: unknown", page)

    def test_render_html_unavailable_job_status_uses_user_facing_wording(self):
        for job_status in ("", "  ", " unknown ", " Unknown ", "UNKNOWN", None):
            with self.subTest(job_status=job_status):
                page = report.render_html({"job_status": job_status})

                self.assertIn("evidence job: Not recorded for this run", page)

    def test_render_html_trims_valid_job_status_and_escapes_it(self):
        page = report.render_html({"job_status": " success "})

        self.assertIn("evidence job: success ·", page)
        self.assertNotIn("evidence job:  success ", page)

        escaped_page = report.render_html({"job_status": "<b>success</b>"})
        self.assertIn("evidence job: &lt;b&gt;success&lt;/b&gt;", escaped_page)
        self.assertNotIn("evidence job: <b>success</b>", escaped_page)

    def test_stale_commit_is_not_presented_as_current_evidence(self):
        with tempfile.TemporaryDirectory() as temporary:
            artifact, rtm = self._artifact(Path(temporary))
            page = report.render_page(artifact, rtm, "b" * 40, "789", "success")

        self.assertIn("Stale SHA", page)
        self.assertNotIn("Passed</td><td>Current SHA", page)
        self.assertIn("NOT RE-PROVEN", page)

    def test_failed_current_evidence_does_not_reprove_declared_requirement(self):
        with tempfile.TemporaryDirectory() as temporary:
            artifact, rtm = self._artifact(Path(temporary))
            (artifact / ".specify" / "evidence" / "task-01.json").write_text(json.dumps({
                "task_id": "task-01", "passed": False, "commit": "a" * 40, "dirty": False,
                "gates": [{"name": "failed gate", "passed": False}], "acceptance_tests": [],
            }), encoding="utf-8")
            page = report.render_page(artifact, rtm, "a" * 40, "123456", "success")

        self.assertIn("Failed</td><td>Current SHA", page)
        self.assertIn("NOT RE-PROVEN", page)
        self.assertIn("Current passing evidence<b>0</b>", page)

    def test_dirty_current_evidence_does_not_reprove_declared_requirement(self):
        with tempfile.TemporaryDirectory() as temporary:
            artifact, rtm = self._artifact(Path(temporary))
            evidence_path = artifact / ".specify" / "evidence" / "task-01.json"
            evidence = json.loads(evidence_path.read_text(encoding="utf-8"))
            evidence["dirty"] = True
            evidence_path.write_text(json.dumps(evidence), encoding="utf-8")
            page = report.render_page(artifact, rtm, "a" * 40, "123456", "success")

        self.assertIn("Current SHA · dirty snapshot", page)
        self.assertIn("VERIFIED · NOT RE-PROVEN", page)
        self.assertIn("Current passing evidence<b>0</b>", page)
        self.assertIn("Without current passing evidence<b>2</b>", page)


if __name__ == "__main__":
    unittest.main()
