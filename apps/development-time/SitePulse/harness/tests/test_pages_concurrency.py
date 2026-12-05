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
        self.assertEqual(block["group"], "engineering-harness-pages-refs/heads/master")
        self.assertEqual(block["cancel-in-progress"], "false")
        self.assertEqual(block["queue"], "max")

    def test_sitepulse_ci_keeps_only_latest_pending_run(self):
        ci = concurrency_block("sitepulse-ci.yml")
        pages = concurrency_block("engineering-harness-pages.yml")
        self.assertEqual(ci["group"], "sitepulse-ci-${{ github.ref }}")
        self.assertEqual(ci["cancel-in-progress"], "${{ github.event_name == 'pull_request' }}")
        self.assertEqual(ci["queue"], "single")
        self.assertNotEqual(ci["group"].replace("${{ github.ref }}", "refs/heads/master"), pages["group"])


if __name__ == "__main__":
    unittest.main()
