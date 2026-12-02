---
name: harness
description: Check Engineering Harness status and statistics, or start, stop, and restart its services from GitHub Copilot.
---

# Harness control

Use the connected `harness` MCP tool with `action` set to `status`, `stats`, `start`, `stop`, or `restart`. If it is unavailable, run `python3 scripts/harness_console.py harness <action> --json`. Only run lifecycle actions when the user requests them. Summarize service status and counters, and report errors without automatically retrying an action.

Start/stop/restart requires the local `HARNESS_ALLOW_LIFECYCLE_CONTROL=1` opt-in (also accepts `true`, `yes`, or `on`) in the client process environment; status and stats remain read-only. `python3 scripts/harness_mcp_register.py register` sets this flag for Claude Code, Codex and Antigravity by default (`--no-lifecycle` for read-only).
