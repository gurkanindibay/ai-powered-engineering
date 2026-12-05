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


class PagesConcurrencyTests(unittest.TestCase):
    def test_archive_and_deployment_jobs_share_a_non_cancelling_lock(self):
        jobs = [
            ("sitepulse-ci.yml", "build-pages"),
            ("sitepulse-ci.yml", "deploy-pages"),
            ("engineering-harness-pages.yml", "publish-harness"),
            ("engineering-harness-pages.yml", "deploy-pages"),
        ]
        for workflow, job in jobs:
            with self.subTest(workflow=workflow, job=job):
                block = concurrency_block(workflow, job)
                self.assertEqual(block["group"], "pages-archive-writer")
                self.assertEqual(block["cancel-in-progress"], "false")
                self.assertEqual(block["queue"], "max")

    def test_pages_workflow_has_no_global_lock_that_blocks_test_jobs(self):
        self.assertIsNone(concurrency_block("engineering-harness-pages.yml"))

    def test_deploy_skips_an_artifact_when_the_archive_has_advanced(self):
        for workflow in ("sitepulse-ci.yml", "engineering-harness-pages.yml"):
            with self.subTest(workflow=workflow):
                text = (WORKFLOWS / workflow).read_text(encoding="utf-8")
                self.assertIn("archive_commit: ${{ steps.archive_commit.outputs.commit }}", text)
                self.assertIn('[ "$ARCHIVE_SHA" = "$EXPECTED_ARCHIVE_SHA" ]', text)

    def test_sitepulse_ci_keeps_only_latest_pending_run(self):
        ci = concurrency_block("sitepulse-ci.yml")
        self.assertEqual(ci["group"], "sitepulse-ci-${{ github.ref }}")
        self.assertEqual(ci["cancel-in-progress"], "${{ github.event_name == 'pull_request' }}")
        self.assertEqual(ci["queue"], "single")


if __name__ == "__main__":
    unittest.main()
