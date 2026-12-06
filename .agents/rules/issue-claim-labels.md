---
description: Always claim an issue and its PR with `scripts/issue_claim.py`; a bare `in progress` label is not enough.
trigger: always_on
---

# Issue and PR Claim Labels (All Agents, including Antigravity)

Operationalizes AGENTS.md rule 10. Applies the moment you pick an issue, before any other work.
Use [.agents/rules/issue-priority.md](issue-priority.md) and `scripts/issue_select.py` to choose eligible work. Grade unprioritized issues before claiming them; do not claim an issue merely because it is easy to find.

## Your agent name

The user tells agents apart by name, not by session id. Each model family has its own five or more names, and no name is shared between families, so a name always identifies the model (`python3 scripts/agent_names.py roster`; roster in `config/agent-names.json`). An agent takes its family's first free name; a number is added only when all are busy (`Alparslan 2`). A model with no family is refused: pass the exact model id, or add the family with five names. **Never choose or type a name yourself**: the tools assign it.

- **Working on an issue**: `claim` (step 2) reserves the name, adds the `agent:<name>` label and prints the session title.
- **Any other task** (review, investigation, work with no issue): reserve one before you start:

  ```bash
  python3 scripts/agent_names.py reserve --harness claude --session <your-session-id> --model <your-model-id>
  ```

  When you finish: `python3 scripts/agent_names.py release --harness claude --session <your-session-id>`.
- **Show it in the harness.** The session title must start with `[<name>]`, followed by the issue and a short summary, e.g. `[Alparslan] #123 Show held advance`. If your harness has a rename tool (Claude Code desktop: `set_session_title`), use it right after reserving. If it has none, begin your first reply with that line (harnesses build the session summary from it). Either way, begin every final report and task summary with `[<name>]`.
- **Delegated subagents** that claim an issue pass their own model id and claim id, so they get their own name.
- Pass the model you are actually running on. If it changes mid-task, claim again with the new model.

`python3 scripts/agent_names.py list` shows who holds each name, with model, harness, session and issues. Reservations are local and never committed (`.agents/local/` in the main checkout, shared by all worktrees).

`claim` requires `--model` (or `$AGENT_MODEL`) and refuses an unlisted model, so the first session on a new model family must add it to the roster before it can claim. Both claim tools need Linux or macOS (`agent_names.py` locks with POSIX `fcntl`).

## Taking over another agent's work

Before you start fresh on work another agent began (a released or handed-over claim, a `handover:pending` issue, or a user telling you to continue someone's task), look for half-finished work first:

1. Run `python3 scripts/issue_claim.py doctor` and `git worktree list`; match worktrees and branches by issue number, task name, and the previous owner's recorded `worktree`/`branch` (shown by `doctor`; `issue_claim.py status <n> --json` only reports the label-derived owner). Also check for an open, draft or closed PR (`gh pr list --state all --search "#<n> in:body"`) and any `handover.py capture` output.
2. If a matching worktree or branch exists, inspect it before deciding: `git -C <path> status --porcelain`, `git -C <path> log origin/master..HEAD --oneline`, and `git -C <path> diff origin/master --stat`.
3. **Use it when it is useful**: it is on the right task, applies to current `master` (rebase or merge `origin/master` first), and what it holds saves work rather than adding cleanup. Continue in that worktree and branch, and keep its PR if one exists, instead of starting a new worktree (rule 11 start-fresh applies only when nothing reusable exists).
4. **Skip it when it is not useful**: unrelated, stale beyond sensible rebase, or wrong approach. Say why in your report, and leave its contents untouched. Never delete or reset another agent's worktree or WIP; unresolved leftovers go to the user.
5. Never reuse a worktree whose claim another live session still owns; ask the user, or follow the `transfer`/`accept` flow of `issue_claim.py`.

## Claiming

1. Check the issue is free: `python3 scripts/issue_claim.py status <issue> --json` (`in_progress` must be false).
2. Claim it. Do **not** add `in progress` by hand (`gh issue edit` or the web UI): that leaves an unidentified claim other harnesses cannot attribute.

   ```bash
   python3 scripts/issue_claim.py claim <issue> --harness antigravity --session <your-session-id> --model <your-model-id>
   ```

   Use your own harness name (`codex`, `claude`, `antigravity`). Use your session or conversation id; if you have none, keep the id the tool prints, `release` needs it.
3. When you open the PR, label it the same way:

   ```bash
   python3 scripts/issue_claim.py sync <issue> --pr <pr>
   ```

4. When the PR is merged or you set the work aside, verify the worktree is clean and either merged/closed or captured into a Draft PR + `handover.py capture`, then release both:

   ```bash
   python3 scripts/issue_claim.py release <issue> --harness antigravity --session <id> --pr <pr>
   ```

   `release` **refuses** (exit code 1) if the issue's worktree still has uncommitted/untracked files, unpushed commits, or commits ahead of `master` without a PR—never bypass this unless `--handoff` (after `handover.py capture`) or `--discard-wip` (when the user explicitly asks to discard WIP) applies. Always check `git status --porcelain` and `python3 scripts/issue_claim.py doctor` before answering a prompt about unclaiming or releasing work.

   For release safety checks, the script prefers the explicit worktree, the issue's recorded worktree, and linked worktrees whose branch names identify the issue. If none is found, it also checks the current linked worktree when its branch does not name another issue. This fallback protects a free-form task branch when the claim was recorded from the main checkout; invoking release from a different free-form worktree can therefore make that worktree a release candidate too.

5. `claim` likewise refuses dirty worktrees, worktrees already bound to another issue, or claiming a second active issue in the same `(harness, session)` (`one task per session`, `AGENTS.md` Rule 9). An exit code of 1 means someone else owns it or a safety check refused: resolve or pick another issue. Never use `--force` unless the user says so.
