---
description: Always claim an issue and its PR with `scripts/issue_claim.py`; a bare `in progress` label is not enough.
trigger: always_on
---

# Issue and PR Claim Labels (All Agents, including Antigravity)

Operationalizes AGENTS.md rule 10. Pick eligible work first via [issue-priority.md](issue-priority.md) and `scripts/issue_select.py`; grade unprioritized issues before claiming.

## Agent names

Each model family has ≥5 unique names in `config/agent-names.json` (`python3 scripts/agent_names.py roster|list`; local reservations in `.agents/local/` using POSIX `fcntl` on Linux/macOS). **Never choose or type a name yourself**; pass your actual `--model` (or `$AGENT_MODEL`; unlisted models are refused—add the family first). Re-claim if your model changes mid-task. Delegated subagents claiming an issue pass their own model and session id.

- **Issue work**: `issue_claim.py claim` reserves the name, applies `agent:<name>`, and prints the session title.
- **Non-issue work** (review, investigation, ad-hoc task): reserve before starting and release when done:
  ```bash
  python3 scripts/agent_names.py reserve --harness <name> --session <id> --model <model-id>
  python3 scripts/agent_names.py release --harness <name> --session <id>
  ```
- **Visibility**: prefix the session title with `[<name>]` (e.g. `[Alparslan] #123 Show held advance`) via rename tool if available, else open your first reply with it; begin every final report/summary with `[<name>]`.

## Cross-agent notices for shared blockers

When you hit or start fixing a shared issue that impacts other working agents (e.g., a pre-existing CI/test/lint failure on `origin/master`, a broken shared fixture, or an infra outage):

1. Post a notice to the shared local board (`<main checkout>/.agents/local/agent-notices.json`):
   ```bash
   python3 scripts/agent_notify.py post --sender "<name>" --kind blocker --ref "#<pr-or-issue>" --message "<concise summary + PR link>" --json
   ```
2. In T3 Code, list active peer threads (`t3_thread_list` with `statuses: ["running", "waiting"]`) and send a concise `t3_thread_send` (`mode: "auto"`) to each active peer thread (excluding your own).
3. Once the fix merges (or the blocker clears), resolve the notice (`python3 scripts/agent_notify.py resolve --ref "#<pr-or-issue>" --by "<name>"`) and notify still-active peers if relevant.
4. Before debugging an unfamiliar `master` failure, check active notices with `python3 scripts/agent_notify.py list`. Use `python3 scripts/agent_notify.py peers` to list active reservations in `agent-names.json` (expired reservations are filtered out).

## Taking over another agent's work

Before starting fresh on a released, handed-over, or `handover:pending` task:

1. Run `python3 scripts/issue_claim.py doctor`, `git worktree list`, `gh pr list --state all --search "#<n> in:body"`, and check any `handover.py capture` output. Match by issue number, task name, and `doctor`'s recorded `worktree`/`branch`.
2. Inspect matching worktree/branch: `git -C <path> status --porcelain`, `log origin/master..HEAD --oneline`, `diff origin/master --stat`.
3. **Reuse when useful**: rebase/merge `origin/master`, continue in that worktree/branch, and keep its PR (rule 11 start-fresh applies only when nothing reusable exists).
4. **Skip when stale/wrong**: explain why in your report and leave it untouched. Never delete or reset another agent's WIP.
5. Never reuse a worktree owned by a live session; ask the user or use `issue_claim.py transfer`/`accept`.

## Claim, sync, and release

1. Verify unclaimed: `python3 scripts/issue_claim.py status <issue> --json` (`in_progress` must be `false`).
2. Claim (never add bare `in progress` via `gh issue edit` or UI; keep the generated session id if your harness exposes none):
   ```bash
   python3 scripts/issue_claim.py claim <issue> --harness <codex|claude|antigravity> --session <id> --model <model-id>
   ```
   Refuses (exit 1) if owned, dirty/bound worktree, or session already holds another active issue (rule 9). When one PR delivers several issues, `--allow-multi` lets the same harness and session claim more of them in its bound worktree; each is released separately. Never pass `--force` unless the user says so.
3. Sync to the PR once it is opened: `python3 scripts/issue_claim.py sync <issue> --pr <pr>`.
4. Release after PR merge (and closing the issue), after the push of a user-requested direct `master` commit (rule 12; without `--pr`), or handoff (check `git status --porcelain` and `issue_claim.py doctor` first):
   ```bash
   python3 scripts/issue_claim.py release <issue> --harness <name> --session <id> [--pr <pr>]
   ```
   Pass `--pr <pr>` for the delivered PR. Refuses (exit 1) if the worktree (explicit, recorded, branch-matched, or current free-form linked worktree) has dirty/untracked files, unpushed commits, or commits ahead of `master` without a PR—bypass only with `--handoff` (after `handover.py capture`) or user-approved `--discard-wip`. Once released, the same session may compact (`/compact`) and claim the next issue.
