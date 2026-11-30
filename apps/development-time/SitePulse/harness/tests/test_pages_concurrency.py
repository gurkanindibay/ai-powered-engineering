"""Pages archive writers must be serialized without dropping pending publishes."""
import re
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parents[5] / ".github" / "workflows"


def concurrency_block(name: str) -> dict[str, str]:
    """Return the key/value lines of a workflow's top-level `concurrency` mapping."""
    text = (WORKFLOWS / name).read_text(encoding="utf-8")
    match = re.search(r"^concurrency:\n((?:  \S.*\n)+)", text, re.MULTILINE)
    if match is None:
        raise AssertionError(f"{name} has no top-level concurrency mapping")
    return dict(line.strip().split(": ", 1) for line in match.group(1).splitlines())


class PagesConcurrencyTests(unittest.TestCase):
    def test_harness_publisher_queues_instead_of_replacing_pending_runs(self):
        block = concurrency_block("engineering-harness-pages.yml")
        self.assertEqual(block["group"], "sitepulse-ci-refs/heads/master")
        self.assertEqual(block["cancel-in-progress"], "false")
        self.assertEqual(block["queue"], "max")

    def test_sitepulse_ci_queues_on_master_and_still_supersedes_pull_requests(self):
        block = concurrency_block("sitepulse-ci.yml")
        # On master this resolves to the group the harness publisher uses.
        self.assertEqual(block["group"], "sitepulse-ci-${{ github.ref }}")
        # `queue: max` with `cancel-in-progress: true` is a workflow validation error,
        # so both expressions must switch on the same condition.
        self.assertEqual(block["cancel-in-progress"], "${{ github.event_name == 'pull_request' }}")
        self.assertEqual(block["queue"], "${{ github.event_name == 'pull_request' && 'single' || 'max' }}")


if __name__ == "__main__":
    unittest.main()
