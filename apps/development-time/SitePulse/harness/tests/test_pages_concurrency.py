"""Pages archive jobs serialize without blocking unrelated CI work."""
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parents[5] / ".github" / "workflows"


def concurrency_block(name: str, job: str | None = None) -> dict[str, str] | None:
    """Return the key/value lines for workflow or job concurrency, if configured."""
    lines = (WORKFLOWS / name).read_text(encoding="utf-8").splitlines()
    if job is None:
        start, indent = 0, 0
        end = len(lines)
    else:
        job_line = f"  {job}:"
        start = next((index for index, line in enumerate(lines) if line == job_line), -1)
        if start < 0:
            raise AssertionError(f"{name} has no {job} job")
        end = next(
            (index for index in range(start + 1, len(lines))
             if lines[index].startswith("  ") and not lines[index].startswith("    ")
             and lines[index].rstrip().endswith(":")),
            len(lines),
        )
        indent = 4

    key = f"{' ' * indent}concurrency:"
    marker = next((index for index in range(start, end) if lines[index] == key), -1)
    if marker < 0:
        return None
    values = []
    for line in lines[marker + 1:end]:
        if line.strip() and len(line) - len(line.lstrip()) == indent + 2:
            values.append(line.strip())
        elif line.strip() and len(line) - len(line.lstrip()) <= indent:
            break
    return dict(line.split(": ", 1) for line in values)


def job_section(name: str, job: str) -> str:
    """Return a top-level job's text, excluding the next job."""
    lines = (WORKFLOWS / name).read_text(encoding="utf-8").splitlines()
    start = next((index for index, line in enumerate(lines) if line == f"  {job}:"), -1)
    if start < 0:
        raise AssertionError(f"{name} has no {job} job")
    end = next(
        (index for index in range(start + 1, len(lines))
         if lines[index].startswith("  ") and not lines[index].startswith("    ")
         and lines[index].rstrip().endswith(":")),
        len(lines),
    )
    return "\n".join(lines[start:end])


class PagesConcurrencyTests(unittest.TestCase):
    def test_archive_publish_and_deploy_stay_under_one_non_cancelling_lock(self):
        jobs = [
            ("sitepulse-ci.yml", "build-pages"),
            ("engineering-harness-pages.yml", "publish-harness"),
        ]
        for workflow, job in jobs:
            with self.subTest(workflow=workflow, job=job):
                block = concurrency_block(workflow, job)
                self.assertEqual(block["group"], "pages-archive-writer")
                self.assertEqual(block["cancel-in-progress"], "false")
                self.assertEqual(block["queue"], "max")
                section = job_section(workflow, job)
                self.assertIn("pages_archive.py publish", section)
                self.assertIn("actions/deploy-pages@", section)
                self.assertIn("verify-remote", section)
                self.assertNotIn("\n  deploy-pages:", (WORKFLOWS / workflow).read_text(encoding="utf-8"))

    def test_pages_workflow_has_no_global_lock_that_blocks_test_jobs(self):
        self.assertIsNone(concurrency_block("engineering-harness-pages.yml"))

    def test_sitepulse_ci_keeps_only_latest_pending_run(self):
        ci = concurrency_block("sitepulse-ci.yml")
        self.assertEqual(ci["group"], "sitepulse-ci-${{ github.ref }}")
        self.assertEqual(ci["cancel-in-progress"], "${{ github.event_name == 'pull_request' }}")
        self.assertEqual(ci["queue"], "single")


if __name__ == "__main__":
    unittest.main()
