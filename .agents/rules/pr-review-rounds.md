---
description: PR reviews run in rounds. The author sends the PR with GitHub's "Ready for review" button, any submitted review ends the round, and only the next submission wakes the reviewer. Works when the author and the repository owner are the same single account.
trigger: always_on
---

# PR Review Rounds (All Agents, including Antigravity)

Operationalizes AGENTS.md rules 15–16. Defines **when** the reviewer wakes; [pr-author-followup.md](pr-author-followup.md) and [pr-reviewer-polling.md](pr-reviewer-polling.md) define what each side does once awake. Goal: one reviewer wake-up per round; pushes, CI runs, and comments between rounds spend zero reviewer tokens.

## Lifecycle signals

| Direction | Signal | Meaning |
|---|---|---|
| Author → reviewer | **Ready for review** (`gh pr ready <pr>`, timeline `ready_for_review`) | "Review this head now" |
| Reviewer → author | **Submit review** (`APPROVE`, `REQUEST_CHANGES`, or `COMMENT`) | "This round is over" |

`local-reviewer-agent[bot]` is a separate GitHub App identity (rule 14), so it can formally approve/request changes on the owner's PRs. Use **Ready for review** (`gh pr ready`), not GitHub's Request/Re-request review UI (though the queue also accepts a `review_requested` event naming the bot if recorded).

## Author: one round

1. Open the PR as a draft (`gh pr create --draft`). Drafts never wake the reviewer.
2. Finish work in draft: run local tests, push, and wait for green CI (rule 12).
3. Send for review: `gh pr ready <pr>`, then take the author baseline/watch (rule 15).
4. After `REQUEST_CHANGES` or an actionable `COMMENT`:
   - Convert to draft (`gh pr ready <pr> --undo`), fix notes, push, reply once citing the commit, wait for green CI, then `gh pr ready <pr>`.
   - Reply-only round (disagreement/clarification without commits): post comment, then `gh pr ready <pr> --undo` and `gh pr ready <pr>`.
5. After `APPROVE`: merge directly (no notes), or merge and then fix the minor notes in a `review:skip` follow-up PR in the same session (no issue) per [pr-author-followup.md](pr-author-followup.md). Any post-approval push (including `origin/master` rebase/merge) invalidates approval and requires a new draft → CI → `gh pr ready` round.

Send only when a round is complete; never re-send while awaiting a verdict or when the user sends rounds manually.

## Reviewer: one round

1. Wake via dispatcher or `python3 scripts/pr_review_watch.py --json` only for non-draft PRs with finished CI and an unanswered submission.
2. Submit **exactly one** review via [pr-review-bot.md](pr-review-bot.md):
   - `REQUEST_CHANGES`: blocking notes (author drafts, fixes, re-sends).
   - `APPROVE`: OK (must include `Minor notes:` with one bullet per note, or `- None`).
   - `COMMENT`: need author's answer before a verdict.
3. **Never post while CI is red** (`COMMENT` ends the round so a green rerun won't wake you); restart watcher with `--seen N@SHA:failed`. Stay idle between rounds.

## Queue reason codes

- `new`: never reviewed by the bot (opened ready or first `gh pr ready`).
- `new_head`: re-sent with new commits (`git diff <last_reviewed>..<head>`).
- `requested`: re-sent on the same commit (read author's reply first).
- `unfinished`: bot's last review on this head was dismissed.
- `approved`: active approval with no later explicit submission.
- Skipped `not_submitted`: new commits pushed without sending a round.

A PR opened non-draft counts as sent once; later rounds need `gh pr ready`. Use `--any-change` only for authors outside this workflow.
