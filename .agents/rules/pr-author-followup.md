---
description: After opening a PR, the author agent watches it (no schedule), fixes review notes, merges once approved, closes the issue and cleans up its worktree and branches.
trigger: always_on
---

# PR Author Follow-up Loop (All Agents, including Antigravity)

Operationalizes AGENTS.md rule 15 (extends rules 11–12). A task is **not** complete when CI turns green; it ends when the PR is merged and cleaned up (or hits a stop condition). Follow [pr-review-rounds.md](pr-review-rounds.md) for draft/ready rounds.

## PR Merge Coordinator

`harness_stack.py up` starts the **PR Merge Coordinator** in dry-run mode (auto-restarted by `harness_coordinator.py serve`; Cockpit stop respected until next `up`). It only merges claimed PRs with: a current-head approval from an allowed approver (default `local-reviewer-agent[bot]`, override `PR_MERGE_COORDINATOR_APPROVER_LOGINS`), ≥1 reported check with all checks green, GitHub reporting mergeable, and—when the approval lists actionable minor notes—an author comment `Minor notes follow-up: this session`. Apply mode requires `--apply`, `PR_MERGE_COORDINATOR_CONFIRM=I_UNDERSTAND_MERGE`, and `PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS=<pr>` (CLI: `harness_coordinator.py pr-merge once|serve [--pr <pr>] [--apply]`). Even when active, the author still handles review fixes and post-merge cleanup.

For Dependabot-authored PRs, a repository collaborator with write, maintain, or admin permission may make that acknowledgement and assumes responsibility for the follow-up. The coordinator verifies permission against GitHub; other bot and human authors still require their own acknowledgement.

## Event-driven watch loop

Keep claim labels intact while waiting. Prefer a host-native event watch; never use `gh pr checks --watch`, model timers, or poll loops.

- **T3 Code**: call `watch_pull_request` with `until: "checks"` on the draft PR and end the turn. After sending with `gh pr ready <pr>`, call `watch_pull_request` with `until: "merged"` and end the turn.
- **Other harnesses**: use `scripts/pr_review_watch.py --author-pr <pr>` (keep snapshots outside the worktree; use a distinct output file per wait; exit 2 = error, exit 3 = bounded wait ended). Run as an awaited foreground tool call unless the host has verified process-exit wake integration:
  ```bash
  # 1. CI wait: snapshot first; wait ONLY if .ci is pending or fresh none (if terminal, act now).
  python3 scripts/pr_review_watch.py --author-pr <pr> --snapshot > "$pr_baseline"
  python3 scripts/pr_review_watch.py --author-pr <pr> --ci-grace 300 --after "$pr_baseline" --json > "$pr_wake"
  # 2. Review wait: after gh pr ready, take a fresh baseline, handle existing feedback, and always wait (no --ci-grace).
  python3 scripts/pr_review_watch.py --author-pr <pr> --snapshot > "$review_baseline"
  python3 scripts/pr_review_watch.py --author-pr <pr> --after "$review_baseline" --json > "$review_wake"
  ```
  Advance the baseline to each handled wake-up (keep across pushes/CI waits so feedback during fixes is not missed).
- **After green CI**: recheck live `gh pr checks <pr>`. Ordinary PRs run `gh pr ready <pr>` and enter review wait. An eligible `review:skip` follow-up PR may go straight to Merge once label, linked parent approval, and strict minor-notes scope are verified.
- **Compact before every wake-up**: carry `(PR, issue, branch, worktree, harness/claim session id, author snapshot path, blocking-note fix count)`. Verify live head and CI on GitHub before acting.

### Act on exactly one case

1. **Nothing new**: resume watching (minimal tokens, no re-reading diffs—rule 9).
2. **Review notes to fix** (`CHANGES_REQUESTED` or problem notes): run `gh pr ready <pr> --undo`, fix every note on your worktree/branch, run local tests (rule 3), push, reply once citing the commit, wait for green CI (rule 12), run `gh pr ready <pr>`, and resume from the last handled baseline (advance past your own `draft` wake-up). For disagreements, reply with reasoning and re-send the round. Delegated review-fix subagents MUST use Sonnet 5.5 (`claude-sonnet-5-5`; `model: "sonnet"`).
3. **Approved with no notes**: go to [Merge](#merge).
4. **Approved with minor notes**: do **not** push new commits to this PR, and do **not** open an issue. This session owns the notes end to end.
   - Comment on the PR in the exact form: `Minor notes follow-up: this session`.
   - Go to [Merge](#merge), then run [Minor-notes follow-up PR](#minor-notes-follow-up-pr) before cleanup and before any other work.
5. **Merge conflict or `master` broke CI**: merge/rebase `origin/master`, rerun local tests, push, wait for CI, and resume watching.

## How to check approval

Always query GitHub live before reporting or acting on approval state (never infer from older comments, green CI, or a subagent summary; host PR monitors like Auto-fix do not replace `--author-pr` watching):

```bash
gh pr view <pr> --json state,headRefOid,reviewDecision,mergeable
gh api --paginate repos/{owner}/{repo}/pulls/<pr>/reviews --jq '.[] | [.submitted_at, .user.login, .state, .commit_id] | @tsv'
gh api --paginate repos/{owner}/{repo}/issues/<pr>/comments --jq '.[] | select(.user.login == "local-reviewer-agent[bot]" and (.body | startswith("APPROVED"))) | [.created_at, .user.login] | @tsv'
gh pr checks <pr>
```

- **Empty `reviewDecision` ≠ unapproved**: always read the reviews list.
- Per reviewer, take their newest `APPROVED`, `CHANGES_REQUESTED`, or `DISMISSED` review (`COMMENTED` does not cancel approval) and compare `commit_id` against `headRefOid`.
- **What counts as approved** (on current head, never self-approved, no newer `CHANGES_REQUESTED`): `reviewDecision == APPROVED`, latest `APPROVED` review from `local-reviewer-agent[bot]` (or user-named reviewer), or an `APPROVED`-prefixed review/comment from that reviewer (fallback when formal approval is refused). Blocking notes are never "minor".
- **Delegation**: include these commands in the subagent brief, require the matching review line + current head, and re-run them yourself before merging.

## Merge

Merge only when approved, every check passed (or none ran), no unresolved `CHANGES_REQUESTED`, `mergeable != CONFLICTING`, and minor-note gates pass. Never use `--admin`, bypass branch protection, or merge with failing/pending checks.

- **Original PR** (never `gh pr merge` or UI button—they bypass the minor-note gate):
  ```bash
  PR_MERGE_COORDINATOR_CONFIRM=I_UNDERSTAND_MERGE PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS=<pr> \
    python3 scripts/harness_coordinator.py pr-merge once --pr <pr> --apply
  ```
- **`review:skip` follow-up PR exception only** (after verifying `review:skip` label, green checks, strict minor-notes scope, and linked parent approval; record parent approval link in merge record):
  ```bash
  gh pr merge <pr> --squash --delete-branch --match-head-commit <sha>
  ```

If `--delete-branch` leaves the remote branch behind, run `git push origin --delete <branch>`.

## Minor-notes follow-up PR

Same session, no issue, no review round. Run it right after the original PR merges.

1. In the same worktree, branch from the merged result: `git fetch origin && git switch -c <branch>-notes origin/master`.
2. Fix **every** minor note (no trivial-nit exception), nothing else. Run the local tests (rule 3), commit, push.
3. Open it ready for review (not draft, so it can be merged) with the label applied at creation, so no reviewer wakes:
   `gh pr create --label review:skip --title "..." --body-file <file>`. The body links the parent PR and its approval review and quotes every note verbatim.
4. Claim it (`issue_claim.py claim <follow-up-pr> --harness <name> --session <id>`) and comment `Minor notes fixed in #<follow-up-pr>` on the parent PR.
5. Wait for green CI (the CI wait above), fixing failures on the same branch, then merge with the `review:skip` command in [Merge](#merge).
6. Release the claim on the follow-up PR, then run cleanup once, covering both branches.

If a note needs more than a minor change, or you disagree with it, say so on the parent PR and ask the user; do not widen the `review:skip` PR.

## Close and clean up (in order)


1. **Stop watchers first** (`unwatch_pull_request` in T3 Code, stop Python watcher task, cancel any legacy timers) on **every** exit (merge, close, stop, handoff).
2. **Close issue**: verify closed (`Closes #<n>`), else `gh issue close <issue> --comment "Delivered in #<pr>"`.
3. **Release claims**: `python3 scripts/issue_claim.py release <issue> --harness <name> --session <id> --pr <pr>`.
4. **Remove worktree** (rule 11): verify clean & pushed, run `python3 scripts/cargo_target_pool.py clean-worktree <worktree-path>`, then `git -C <main-checkout> worktree remove <worktree-path>` (or host cleanup / report path + branch). Never force-remove dirty worktrees or touch another agent's worktree.
5. **Delete local branch**: `git -C <main-checkout> branch -D <branch>`.
6. **Delete remote branch** if present: `git ls-remote --exit-code --heads origin <branch>` → `git push origin --delete <branch>`.
7. **Prune**: `git worktree prune && git fetch --prune origin`.
8. **Sync `master` & restart harness if changed**: fast-forward clean `master` checkout (`git -C <main-checkout> pull --ff-only origin master`; if dirty/other branch, leave untouched and warn). If the PR touched harness code/config (`scripts/harness_*.py`, `scripts/harness_console/`, `scripts/engineering_harness/`, `scripts/pr_merge_coordinator.py`, `scripts/review_dispatcher.py`, `scripts/review_bot.py`, `scripts/pr_review_*.py`, `scripts/token_tracker*`, `config/engineering-harness/`, `config/provider-quotas.json`, `h`):
   - Inspect `python3 scripts/harness_stack.py status --json` and the harness checkout (`repo_root` in `.agents/local/harness_stack.json`, else main checkout); fast-forward it if clean on `master` (otherwise leave untouched and warn).
   - If `status` is `running` or `degraded` and the checkout synced, restart that verified checkout: `python3 scripts/harness_stack.py restart --repo <harness-repo> --json` (or `harness_console.py harness restart --repo <harness-repo> --json` with `HARNESS_ALLOW_LIFECYCLE_CONTROL=1`). The `harness` MCP restart accepts only an `action` argument and acts on the repository configured on its server; use it only after verifying that configured repository is `<harness-repo>`. Leave `stopped` stopped.
9. **Report**: merge commit, closed issue, cleanup done, and any harness restart or checkout warning.

## Stop conditions

- PR closed unmerged → stop watchers, release claims, report, leave cleanup to user.
- Unrelated CI failure (red on `master` / infra) → report check name + log excerpt; keep watching unless told otherwise.
- Same blocking note survives 2 fixes, or blocking disagreement → stop and ask the user.
- User overrides (stop, merge, hold) always win.
