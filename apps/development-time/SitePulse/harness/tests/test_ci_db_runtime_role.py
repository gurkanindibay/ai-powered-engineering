"""CI jobs that run the database gates must not connect as a role that bypasses RLS."""
import re
import unittest
from pathlib import Path

WORKFLOW = Path(__file__).resolve().parents[5] / ".github" / "workflows" / "sitepulse-ci.yml"

# `rust` runs the gates on every PR; `record-evidence` replays them on pushes only,
# so a difference between the two would not show up before the merge.
JOBS = ("rust", "record-evidence")


def job_block(name: str) -> str:
    """Return the text of one job, up to the next job at the same indentation."""
    text = WORKFLOW.read_text(encoding="utf-8")
    match = re.search(rf"^  {re.escape(name)}:\n(.*?)(?=^  [\w-]+:\n|\Z)", text,
                      re.MULTILINE | re.DOTALL)
    if match is None:
        raise AssertionError(f"job {name} not found")
    return match.group(1)


def job_env(block: str) -> dict[str, str]:
    match = re.search(r"^    env:\n((?:      \S.*\n)+)", block, re.MULTILINE)
    if match is None:
        return {}
    return dict(line.strip().split(": ", 1) for line in match.group(1).splitlines())


class CiDatabaseRoleTests(unittest.TestCase):
    def test_database_jobs_run_as_the_runtime_role(self):
        for name in JOBS:
            with self.subTest(job=name):
                env = job_env(job_block(name))
                self.assertEqual(env.get("DB_USER"), "sitepulse_runtime")
                self.assertEqual(env.get("DB_ADMIN_USER"), "sitepulse_user")

    def test_database_jobs_provision_a_role_that_cannot_bypass_rls(self):
        for name in JOBS:
            with self.subTest(job=name):
                block = job_block(name)
                match = re.search(r"CREATE ROLE sitepulse_runtime LOGIN PASSWORD '([^']+)'\s+"
                                  r"NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB;", block)
                self.assertIsNotNone(match, "the runtime role must be unable to bypass RLS")
                # The gates log in with the job's DB_PASS, so it must be the provisioned one.
                self.assertEqual(job_env(block).get("DB_PASS"), match.group(1))


if __name__ == "__main__":
    unittest.main()
