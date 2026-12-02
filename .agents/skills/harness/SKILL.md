---
name: harness
description: Check Engineering Harness status and statistics, or start, stop, and restart its services from an agent client.
---

# Harness control

Use this skill when the user invokes `/harness` or asks to manage the Engineering Harness.

The repository provides the shared `harness` MCP tool with `action` values `status`, `stats`, `start`, `stop`, and `restart`. If that MCP tool is connected, call it and summarize the service states and available counters.

Lifecycle actions require the operator to enable local control with `HARNESS_ALLOW_LIFECYCLE_CONTROL=1` (also accepts `true`, `yes`, or `on`) in the client process environment. Status and stats remain read-only and need no opt-in. `python3 scripts/harness_mcp_register.py register` sets this flag for Claude Code, Codex and Antigravity by default (`--no-lifecycle` for read-only).

If MCP is unavailable, use the local CLI:

```text
python3 scripts/harness_console.py harness status --json
python3 scripts/harness_console.py harness stats --json
python3 scripts/harness_console.py harness start --json
python3 scripts/harness_console.py harness stop --json
python3 scripts/harness_console.py harness restart --json
```

Only run a lifecycle action when the user requests it, or during post-merge cleanup after a PR changing the harness is merged (see [.agents/rules/pr-author-followup.md](../../rules/pr-author-followup.md): fast-forward the harness checkout if clean on `master`, and restart only when the stack is `running` or `degraded`). Report errors without retrying a start, stop, or restart automatically.
