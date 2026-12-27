"""Bounded Claude Code calls for journey actions and independent scoring passes."""

from __future__ import annotations

import json
import subprocess
import sys
from dataclasses import dataclass
from time import monotonic


class BudgetExceeded(RuntimeError):
    """A journey stopped after reaching its time or model-token limit."""


@dataclass
class RunBudget:
    """Token allowance shared by every journey and viewport in one invocation."""

    limit: int
    used: int = 0

    def check(self) -> None:
        if self.used >= self.limit:
            raise BudgetExceeded("The run reached its model-token budget")

    def charge(self, tokens: int) -> None:
        self.used += tokens
        if self.used > self.limit:
            raise BudgetExceeded("The run exceeded its model-token budget")


class Claude:
    def __init__(self, repo, workspace, token_limit: int, time_limit: int, run_budget: RunBudget | None = None):
        self.repo = repo
        self.workspace = workspace
        self.token_limit = token_limit
        self.deadline = monotonic() + time_limit
        self.tokens = 0
        self.run_budget = run_budget

    def preflight(self, model: str):
        probe = subprocess.run(
            [sys.executable, str(self.repo / "scripts" / "token_tracker.py"), "probe",
             "--provider", "claude", "--model", model, "--json"],
            check=False, capture_output=True, text=True, timeout=40,
        )
        try:
            quota = json.loads(probe.stdout)
        except json.JSONDecodeError as error:
            raise RuntimeError(f"Could not check Claude quota for {model}") from error
        if quota.get("status", "").upper() != "HEALTHY":
            raise RuntimeError(f"Claude quota for {model} is {quota.get('status', 'unknown')}")
        if probe.returncode:
            raise RuntimeError(f"Could not check Claude quota for {model}")

    def call(self, model: str, prompt: str, schema: dict, *, screenshots: bool = False) -> dict:
        if self.run_budget is not None:
            self.run_budget.check()
        remaining_time = self.deadline - monotonic()
        if self.tokens >= self.token_limit or remaining_time <= 0:
            raise BudgetExceeded("The journey reached its model-token or time budget")
        args = [
            "claude", "--print", "--no-session-persistence", "--output-format", "json",
            "--model", model, "--effort", "high" if screenshots else "medium",
            "--setting-sources", "", "--strict-mcp-config", "--no-chrome",
            "--tools", "Read" if screenshots else "", "--json-schema", json.dumps(schema),
        ]
        if screenshots:
            args.extend(["--allowedTools", f"Read({self.workspace}/step-*.png)"])
        try:
            run = subprocess.run(
                args, input=prompt, cwd=self.workspace, capture_output=True,
                text=True, timeout=remaining_time, check=False,
            )
        except subprocess.TimeoutExpired as error:
            raise BudgetExceeded("The journey reached its time budget") from error
        if run.returncode:
            raise RuntimeError(f"Claude {model} exited with code {run.returncode}")
        response = json.loads(run.stdout)
        usage = response.get("usage", {})
        if not usage:
            raise RuntimeError("Claude response has no token usage")
        used = sum(
            int(usage.get(field, 0)) for field in (
                "input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"
            )
        )
        self.tokens += used
        if self.run_budget is not None:
            self.run_budget.charge(used)
        if self.tokens > self.token_limit:
            raise BudgetExceeded("The journey exceeded its model-token budget")
        result = response.get("structured_output")
        if response.get("is_error") or not isinstance(result, dict):
            raise RuntimeError(f"Claude {model} did not return a structured answer")
        return result
