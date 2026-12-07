---
description: After opening a PR, the author agent watches it (no schedule), fixes review notes, merges once approved, closes the issue and cleans up its worktree and branches.
trigger: always_on
---

# PR Author Follow-up Loop (All Agents, including Antigravity)

Operationalizes AGENTS.md rule 15. Applies to the agent that developed a GitHub issue and opened its PR. It extends rules 11 and 12: the task is **not** finished when the PR is green. It is finished when the PR is merged and cleaned up (or closed, see Stop conditions).

Reviews run in rounds: follow [pr-review-rounds.md](pr-review-rounds.md). Open the PR as a draft, send each finished round with `gh pr ready <pr>`, and convert it back with `gh pr ready <pr> --undo` before fixing notes. Pushes and comments alone do not wake the reviewer.

Pair rule for reviewers: [pr-reviewer-polling.md](pr-reviewer-polling.md).

## The loop

After opening and labeling the PR, watch it until it is merged or closed. Keep its claim labels in place while waiting. The **PR Merge Coordinator** can take over the final merge while an author session is offline: it merges only claimed PRs with a current-head approval from an allowed reviewer, at least one reported check with all checks green, and GitHub reporting the PR mergeable. If the current-head approval lists actionable minor notes, the coordinator also requires an author comment in the exact form `Minor notes follow-up: #<issue>` and verifies that issue carries `review:skip`. A PR with no reported checks remains ineligible for automatic merge. `harness_stack.py up` starts it in dry-run mode, and the long-running `harness_coordinator.py serve` restarts it after an unexpected exit. Start/stop/restart it from Cockpit → Service status & controls. Apply mode must be requested explicitly with `--apply`, and merges additionally require both `PR_MERGE_COORDINATOR_CONFIRM=I_UNDERSTAND_MERGE` and the PR number in the comma-separated `PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS` environment variable. Allowed approvers default to `local-reviewer-agent[bot]`; override with the comma-separated `PR_MERGE_COORDINATOR_APPROVER_LOGINS`. Its CLI is `python3 scripts/harness_coordinator.py pr-merge once` (dry-run), `python3 scripts/harness_coordinator.py pr-merge once --pr <pr> --apply`, or `python3 scripts/harness_coordinator.py pr-merge serve --apply`. An explicit Cockpit stop is respected until the next `harness_stack.py up`. When the service is active, the author remains responsible for review fixes and issue/worktree cleanup, then observes the eventual merge on resume. If it is stopped, follow the author merge loop below. Prefer a host-native event watch. Use a detached Python watcher only when the host has verified process-exit wake integration. Otherwise run the watcher as an awaited foreground tool call in the active turn; do not detach it, end the turn, or poll it with a model timer. If the host cannot keep that call pending until the process exits, it does not have a working watcher wake path: use a native event watch or leave the task waiting for an explicit user continuation.

1. **CI, then send or merge.** In T3 Code, call `watch_pull_request` with `until: "checks"` and end the turn; T3 resumes you when checks finish. In other harnesses capture an author snapshot first and inspect its `ci` field. If it is `pending` or fresh `none`, run the author watcher using that exact snapshot and `--ci-grace 300`. Use a detached background watcher only with verified process-exit wake integration; otherwise keep it attached as an awaited foreground tool call in the same active turn until it reports an event. The explicit 300-second grace handles `none`, then wakes so a PR with no checks can proceed. If the snapshot already shows a terminal CI state, handle that state without waiting. This ordering closes the race where CI completes between a status query and baseline capture. Do not use `gh pr checks --watch` or a model timer/repeated status-check loop. After wake-up, recheck live checks. When every check passes on the draft, a `review:skip` PR may go directly to Merge only after verifying the label, confirming the linked parent approval is current on its head and the follow-up contains only those approved minor notes; record the parent approval link in the merge record. Send every other PR with `gh pr ready <pr>` and wait for review activity.
2. **Review activity.** After sending the PR for review, capture a fresh baseline and inspect any review or comment already present in it before waiting. Keep the file outside the worktree. Always wait for new review activity regardless of CI state.

   ```bash
   python3 scripts/pr_review_watch.py --author-pr <pr> --snapshot > "$pr_baseline"
   # CI wait: inspect the snapshot's top-level .ci; start --after only for pending or fresh none.
   python3 scripts/pr_review_watch.py --author-pr <pr> --ci-grace 300 --after "$pr_baseline" --json > "$pr_wake"
   # After sending, review wait: take a fresh baseline and always wait, whatever its .ci value.
   python3 scripts/pr_review_watch.py --author-pr <pr> --snapshot > "$review_baseline"
   python3 scripts/pr_review_watch.py --author-pr <pr> --after "$review_baseline" --json > "$review_wake"
   ```

   The watcher reports new or edited reviews, conversation comments, inline review comments and changes to the PR's head, state, finished CI, draft status, review decision or confirmed merge conflicts. It filters out the PR author's own comments. A wake-up contains changed fields, links to new activity and a snapshot that can be passed directly to `--after`. This same watcher replaces a separate CI wait in non-T3 harnesses. For CI, capture and inspect the snapshot before waiting; start `--after` from that exact snapshot only when CI is `pending` or fresh `none`. Keep the watcher attached to the active turn unless the host can prove it resumes the agent on process exit. In author mode, pass `--ci-grace 300` only during this CI wait; a `none` state then waits for registration grace before waking, so genuinely check-free PRs can proceed. Review waits omit `--ci-grace`, so quiet check-free PRs do not wake repeatedly. For review activity, take a fresh baseline after sending and always start the watcher regardless of CI state; handle feedback already in the baseline before waiting. Passing the snapshot file to `--after` detects a CI completion between capture and watcher startup. In T3 Code, use `watch_pull_request` with `until: "merged"` after sending the PR for review; end the turn while T3 waits and let it wake you on an event. After handling the wake-up, advance the baseline to that output and restart the watcher. Keep the handled baseline across pushes and CI waits so that feedback arriving during fixes is picked up on the next call. Use a different output path from the input for every wait. Exit 2 reports a watcher error, and exit 3 ends a bounded wait without new activity.

**Compact before every wake-up.** Carry the PR, issue, branch, worktree, harness and claim session ID, author snapshot path, and fix count for each blocking note. Read linked reviews and comments in GitHub and verify the live head and CI before acting. The snapshot can become stale between the wake-up and an action.

Then act on exactly one of these cases:

1. **Nothing new** (no review or comment since your last push or last wake-up): do nothing and go back to watching.
2. **Review notes to fix** (a `CHANGES_REQUESTED` review, or a comment or review body that lists problems): convert the PR to draft (`gh pr ready <pr> --undo`), fix every note in your own worktree and branch, run the relevant local suite (rule 3), push, reply on the PR with what changed (one comment, citing the commit), wait for CI to go green (rule 12), send the next round (`gh pr ready <pr>`), then resume from the last handled baseline. Your own draft changes may show up as one `draft` wake-up; advance the baseline past it.
   - If you disagree with a note, do not silently skip it: reply with the reasoning, then send a round so the reviewer can decide.
   - If you delegate fixing review notes to a subagent, run it on Sonnet 5.5 (`claude-sonnet-5-5`; `model: "sonnet"`), set explicitly.
3. **Approved with no notes**: go to Merge.
4. **Approved with minor notes**: do **not** push new commits to the existing PR. Open a follow-up issue covering the minor notes, quoting every note verbatim and linking the review and original issue so it is self-contained. There is no trivial-nit exception: if the reviewer lists it under `Minor notes`, include it in the issue. Create it with `python3 scripts/issue_claim.py create-review-skip --title "..." --body "..."`; this provisions `review:skip` if needed and applies it as part of issue creation, so the issue cannot enter the work queue unlabeled. Do not use plain `gh issue create` for this case. After creation, add a PR comment exactly in the form `Minor notes follow-up: #<issue>`; the merge coordinator verifies this author comment and the issue label before merging. When the follow-up PR exists, run `python3 scripts/issue_claim.py mark-review-skip <issue> --pr <pr>` (or claim/sync the issue to that PR) before making the PR ready; this applies the label to both issue and PR. Confirm the PR shows `review:skip` before `gh pr ready`. The review queue skips PRs carrying it, preventing a second review round for already-approved follow-up work. Use this label only when the follow-up PR implements the already-approved minor notes and nothing beyond them. Link the parent PR in the follow-up PR description. The parent PR's current-head approval is the approval basis for merging the follow-up PR once its checks pass; explain that basis in the merge record. Then go to Merge to merge and close the existing PR. After closing the developed issue and completing cleanup (worktree, branches, claims), start developing the newly opened issue (claim it, create a fresh worktree from latest `origin/master`, and follow the standard issue-to-PR workflow).
5. **Merge conflict or `master` moved in a way that breaks CI**: merge or rebase `origin/master` into your branch, rerun the suite, push, wait for CI, go back to watching.

## How to check approval (agents and subagents)

Query GitHub **at the moment you report or act on a PR's approval state**: on every wake-up, whenever the user asks about the PR or its checks, right after a re-run or pending check turns green, and before saying that a PR "still needs approval". This applies to the author, to any subagent or side session it delegates to, and to an agent reporting on another agent's PR.

```bash
gh pr view <pr> --json state,headRefOid,reviewDecision,mergeable
gh api --paginate repos/{owner}/{repo}/pulls/<pr>/reviews --jq '.[] | [.submitted_at, .user.login, .state, .commit_id] | @tsv'
gh api --paginate repos/{owner}/{repo}/issues/<pr>/comments --jq '.[] | select(.user.login == "local-reviewer-agent[bot]" and (.body | startswith("APPROVED"))) | [.created_at, .user.login] | @tsv'
gh pr checks <pr>
```

- **An empty `reviewDecision` does not mean "not approved".** GitHub can leave it empty although an `APPROVED` review exists (seen on PR 412), so always read the reviews list. The second and third commands are the evidence for the rules in [What counts as approved](#what-counts-as-approved). If the user named another reviewer for this PR, add that login to the third command's filter.
- For each reviewer, take their newest `APPROVED`, `CHANGES_REQUESTED` or `DISMISSED` review. A later `COMMENTED` review does not cancel an approval. Compare its `commit_id` with `headRefOid`.
- **Do not infer the state from older text or other signals.** A review saying "I'll approve once CI is green" describes what the reviewer intended then; the approval may have arrived since. Green checks, an earlier report, a CI event or a subagent's summary say nothing about the current reviews.
- A host's PR monitor (for example Auto-fix, which reports CI failures, merge conflicts and review comments) does not replace the `--author-pr` watcher in [The loop](#the-loop): do not rely on it to wake you for an approval.
- **Delegating:** put these commands, or a link to this section, in the subagent's brief, and ask it to return the matching review line (time, reviewer, state, commit) and the current head, not just "approved" or "waiting". Re-run the queries yourself before merging.

## What counts as approved

Any of these on the PR's current head:

- `reviewDecision` is `APPROVED`, or the latest review by `local-reviewer-agent[bot]` (or another reviewer) is `APPROVED`.
- A review or conversation comment that starts with `APPROVED` **and** is authored by `local-reviewer-agent[bot]` or by a reviewer the user named for this PR (the fallback used when GitHub refuses a formal approval). A comment from anyone else, however worded, never counts.

A `CHANGES_REQUESTED` review that is newer than the latest approval cancels the approval. An approval from the PR's own author does not count. Notes that the reviewer calls blocking are never "minor", fix them and treat the PR as case 2.

## Merge

Merge your original PR through the PR Merge Coordinator, and only when **all** hold: approved (above), every check passed (or none ran), no unresolved `CHANGES_REQUESTED`, `mergeable` is not `CONFLICTING`, and any minor-note follow-up gate passes. Do not merge the original PR with `gh pr merge` or a host merge button because those paths bypass the minor-note gate. For a `review:skip` follow-up PR, the linked parent PR's current-head approval satisfies the approval condition only when the follow-up contains only those approved minor notes; record the parent PR approval link when merging. Merge that follow-up PR manually as the author after confirming its `review:skip` label, all checks are green, and the linked parent approval is current on its head. The PR Merge Coordinator requires an approval on the follow-up PR itself and cannot merge this exception.

```bash
PR_MERGE_COORDINATOR_CONFIRM=I_UNDERSTAND_MERGE PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS=<pr> \
  python3 scripts/harness_coordinator.py pr-merge once --pr <pr> --apply
```

For the `review:skip` follow-up exception only, use `gh pr merge <pr> --squash --delete-branch --match-head-commit <sha>` after the manual checks above.

Use the repository's merge style (squash). Never use `--admin`, never bypass branch protection, never merge with a failing or pending check. If `--delete-branch` leaves the remote branch behind, delete it explicitly (`git push origin --delete <branch>`).

## Close and clean up (all of it, in this order)

1. **Stop the watchers first**, so nothing fires mid-cleanup or after the worktree is gone: in T3 Code call `unwatch_pull_request` for the active PR watch; in other harnesses stop the Python watcher using its background task handle and confirm it is no longer running. Do this on every exit from the loop, including a merge, PR closed unmerged, user says stop, or handoff to the user. Cancel any legacy timer too.
2. **Close the issue**: confirm it is closed (the PR body should say `Closes #<n>`); if not, `gh issue close <issue> --comment "Delivered in #<pr>"`.
3. **Release the claims** on the issue and the PR: `python3 scripts/issue_claim.py release <issue> --harness <name> --session <id> --pr <pr>`.
4. **Remove your worktree** (rule 11): confirm it is clean and pushed, delete any Cargo build output in it (`python3 scripts/cargo_target_pool.py clean-worktree <worktree-path>`), then `git -C <main-checkout> worktree remove <worktree-path>`. If your host manages the worktree and you cannot remove it from inside, use the host's cleanup, or report the path and branch as ready to delete.
5. **Delete the local branch**: `git -C <main-checkout> branch -D <branch>` (it is merged by squash, so `-d` will refuse).
6. **Delete the remote branch** if still present: `git ls-remote --exit-code --heads origin <branch>` then `git push origin --delete <branch>`.
7. **Prune**: `git worktree prune` and `git fetch --prune origin`.
8. **Restart the harness if changed**: if the merged PR modified engineering harness code or configuration (`scripts/harness_*.py`, `scripts/harness_console/`, `scripts/engineering_harness/`, `scripts/pr_merge_coordinator.py`, `scripts/review_dispatcher.py`, `scripts/review_bot.py`, `scripts/pr_review_*.py`, `scripts/token_tracker*`, `config/engineering-harness/`, `config/provider-quotas.json`, or `h`):
   - Inspect `python3 scripts/harness_stack.py status --json` to get the stack state and check the harness checkout (`repo_root` in `.agents/local/harness_stack.json`, or the main checkout when unset). Regardless of stack status, if that checkout is clean and on `master`, fast-forward it (`git -C <harness-repo> pull --ff-only origin master`); if it is dirty or on another branch, leave it untouched and note in your report that the checkout could not be fast-forwarded to `master`.
   - If the stack `status` is `running` or `degraded`, restart the same verified checkout with `python3 scripts/harness_stack.py restart --repo <harness-repo> --json` (or pass that checkout to `harness` MCP / `harness_console.py harness restart` when `HARNESS_ALLOW_LIFECYCLE_CONTROL=1`)—skipping the restart only if the checkout could not be updated and would not run the merged code. If the stack is `stopped`, leave it stopped.
9. Report the merge commit, the closed issue, what was cleaned, and any harness restart or checkout warning.
10. If a follow-up issue was opened for minor notes (case 4), start developing that opened issue now.

Never force-remove a dirty worktree, and never touch a worktree or branch that belongs to another agent or task.

## Stop conditions

- **PR closed without merging**: stop watching (kill the watchers), release the claims, report it, and leave cleanup decisions to the user.
- **Failure unrelated to your change** (also red on `master`, infra outage): report it with the check name and log excerpt, keep watching only if the user has not said otherwise.
- **The same note comes back after you fixed it twice**, or the reviewer and you disagree on a blocking point: stop and ask the user instead of looping.
- **The user says stop**, or asks you to merge or not merge a specific PR: the user wins.

Every wake-up that finds nothing new should cost almost nothing: no long output, no re-reading the diff (AGENTS.md rule 9).
