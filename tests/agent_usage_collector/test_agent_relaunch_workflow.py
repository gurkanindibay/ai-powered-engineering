"""Static safety checks for the manually dispatched relaunch workflow."""

from __future__ import annotations

import unittest
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import agent_names
import issue_claim


class AgentRelaunchWorkflowTests(unittest.TestCase):
    def test_claim_steps_pass_a_registered_model_for_every_harness(self) -> None:
        workflow = (ROOT / ".github/workflows/agent-relaunch.yml").read_text(encoding="utf-8")

        models = {
            "claude": "claude-sonnet-5-5",
            "codex": "gpt-6.2-sol",
            "deepseek": "deepseek-chat",
        }
        for harness, model in models.items():
            mapping = f'{harness}) model="{model}" ;;'
            with self.subTest(mapping=mapping):
                self.assertIn(mapping, workflow)
                self.assertIsNotNone(agent_names.require_family(agent_names.load_roster(), model))
                parsed = issue_claim.build_parser().parse_args(
                    ["claim", "42", "--harness", harness, "--session", "gha-test", "--model", model, "--force"]
                )
                self.assertEqual(parsed.model, model)

        claim_commands = [line for line in workflow.splitlines() if "scripts/issue_claim.py claim" in line]
        self.assertEqual(len(claim_commands), 2)
        self.assertTrue(all('--model "$model"' in line for line in claim_commands))

    def test_relaunch_uses_pat_for_ci_triggering_writes_and_checks_collaborator(self) -> None:
        workflow = (ROOT / ".github/workflows/agent-relaunch.yml").read_text(encoding="utf-8")

        self.assertIn("GH_TOKEN: ${{ secrets.AGENT_RELAUNCH_TOKEN }}", workflow)
        self.assertIn("RELAUNCH_TOKEN: ${{ secrets.AGENT_RELAUNCH_TOKEN }}", workflow)
        self.assertIn("token: ${{ secrets.AGENT_RELAUNCH_TOKEN }}", workflow)
        self.assertEqual(workflow.count("github_token: ${{ secrets.AGENT_RELAUNCH_TOKEN }}"), 2)
        self.assertNotIn("${{ github.token }}", workflow)
        self.assertIn("OWNER|MEMBER|COLLABORATOR", workflow)
        self.assertIn("relaunch-collaborator-comments.json", workflow)
        self.assertIn("map(select(.author_association == \"OWNER\" or .author_association == \"MEMBER\" or .author_association == \"COLLABORATOR\"))", workflow)
        self.assertIn("do not fetch or follow other issue comments", workflow)
        self.assertIn("--arg claim_label \"$previous\"", workflow)

    def test_agent_monitor_workflow_runs_when_relaunch_workflow_changes(self) -> None:
        workflow = (ROOT / ".github/workflows/agent-monitor-ci.yml").read_text(encoding="utf-8")

        pull_request_start = workflow.index("  pull_request:")
        push_start = workflow.index("  push:")
        dispatch_start = workflow.index("  workflow_dispatch:")
        pull_request_paths = workflow[pull_request_start:push_start]
        push_paths = workflow[push_start:dispatch_start]

        self.assertIn("'.github/workflows/agent-relaunch.yml'", pull_request_paths)
        self.assertIn("'.github/workflows/agent-relaunch.yml'", push_paths)


if __name__ == "__main__":
    unittest.main()
