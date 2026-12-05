---
description: The reviewer agent acts as local-reviewer-agent, watches for PR events (no timer), wakes when an author sends a PR for a review round, and approves formally when the changes are OK.
trigger: always_on
---

# Event-Driven PR Reviewer Dispatch (All Agents, including Antigravity)

Operationalizes AGENTS.md rule 16. Applies whenever dispatching or running PR reviews as **`local-reviewer-agent[bot]`** (never as `gurkanindibay`). If `python3 scripts/review_bot.py whoami` fails, stop and tell the user.

Reviews run in rounds: [pr-review-rounds.md](pr-review-rounds.md) defines when a round opens. An author's **Ready for review** (with finished green CI) triggers a review event, and one submitted review closes the round.

Pair rule for authors: [pr-author-followup.md](pr-author-followup.md), which watches for your review and merges after approval.

## Event-driven dispatch (primary, 0-token coordinator)

Instead of keeping an LLM reviewer session parked idle on a poll loop, run the 0-token coordinator dispatcher (`scripts/harness_coordinator.py` + `scripts/review_dispatcher.py`):

```bash
python3 scripts/harness_coordinator.py review-serve --source webhook --json   # blocks on GitHub webhooks + local HTTP/dropbox triggers (0 LLM tokens while waiting)
python3 scripts/harness_coordinator.py review-event --pr 560 --json           # immediate one-shot event handling + live quota probe
python3 scripts/harness_coordinator.py review-emit --pr 560 --json            # emit a local review-ready event file to wake review-serve
```

How each event works:

1. **Instant wake-up:** `gh webhook forward` relays GitHub PR/check/review events to `ReviewEventListener`, and authors/automation can also trigger immediately via `review-emit` or HTTP `POST /trigger` (zero model calls while idle).
2. **Inactivity auto-stop & reactivation:** token expiration detection + `review-serve` automatically pause/stop after `--idle-timeout` seconds of inactivity when one is set (default `0` for the token probe, `review-event` and `review-serve`, i.e. review detection never goes dormant on its own; a set value returns `DORMANT` / `stopped_inactive` with zero ongoing probes) and start/resume immediately on any activation (`review-activate`, `review-emit`, `review-event`, `probe --activate`, `heartbeat`, or HTTP webhook/trigger). A newly sent review also resets the window. Activation reopens the window but does not launch an exited process, which has no HTTP listener left: start it again. The console-managed service therefore runs with `--idle-timeout 0` and stays up until deactivated or stopped (idle passes poll GitHub and call no model). While that persistent listener is running, it renews the shared activity window after token-probe idle expiry, so token detection does not become dormant on its own; use an explicit deactivation or stop to end it.
3. **Quota gate (live canary probe):** before spawning any reviewer, the dispatcher probes candidates without SQLite (`scripts/token_tracker/probe.py`, cached in `probe_cache.json`). Exhausted providers (for example Claude Opus at weekly limit) are skipped, routing to the highest-priority healthy reviewer or parking (`parked_awaiting_quota`).
4. **Round deduplication:** dispatches are recorded by `(pr_number, head[:12], ci)` in `.agents/local/review_dispatch_state.json`, so each round dispatches at most once; red CI heads wait until green (`waiting_green_ci`).
5. **Reviewer permissions:** the dispatcher launches with `review_argv` from `config/engineering-harness/launchers.json` when a provider has one (handover workers and quota probes keep `argv`). Claude runs in `dontAsk` mode with an allow-list (`review_bot.py`, read-only `gh` commands, `/tmp` writes); Codex runs in the `workspace-write` sandbox with network access, which is not limited to GitHub. Run the dispatcher from a checkout outside `/tmp`, so reviewers cannot edit the code that launches them.

## Standalone watcher (legacy / manual sessions)

A standalone interactive reviewer session can still block on `pr_review_watch.py`:

```bash
python3 scripts/pr_review_watch.py --json                      # blocks; exits 0 with the ready PRs
python3 scripts/pr_review_watch.py --json --seen 257@ab12cd34ef56:failed   # ignore a PR you left without a verdict on red CI, until its head or CI state changes
```

It waits on GitHub events and costs no model tokens while it waits:

- **Webhook (preferred).** With the `cli/gh-webhook` extension installed (`gh extension install cli/gh-webhook`, needs admin on the repository), `gh webhook forward` relays PR, submitted review, inline review comment, conversation comment and CI events to a listener on 127.0.0.1. An event only triggers a recheck of the queue through the GitHub API; the payload is never trusted.
- **Poll fallback.** Without the extension, or if the forwarder dies (for example another forwarder already holds the repository's hook), it checks with `gh` every `--interval` seconds (default 60) and runs the per-PR review lookups only when the open-PR list (heads, drafts, CI state, update times) changed. That is still polling, but by a script, not by the model.
- Right after a push GitHub briefly shows no checks for the new head; the watcher holds such a head for `--ci-grace` seconds (default 300) so it never wakes you before CI has even started. A PR that really runs no CI is released after the grace period.
- A full refresh of the bot's review history runs on every webhook event and, whatever the source, every `--recheck` seconds (default 900) on its own deadline, so a lost event or a review-only change (for example a dismissed review) delays a review but never loses it.
- `--repo owner/name` scopes the listener, the PR listing and the review history to one repository.

Do not use a model-driven timer, `ScheduleWakeup`, a 30-minute cron or `/loop` for the reviewer. When the watcher exits, handle the wake-up below, then start it again. Pass `--seen N@SHA:<ci>` for each ready PR you deliberately left without a final verdict on that head, with `<ci>` taken from the wake-up you handled (usually `:failed`, when you are waiting on red CI). The suppression lasts while the head *and* its CI state are unchanged, so a same-commit rerun from red to green wakes you, even if the rerun is already pending when the watcher starts. A bare `N@SHA` also works: it binds to the first state the watcher sees, or to `absent` if the PR is not ready at that moment, otherwise the watcher wakes you again at once. Stop the watcher when you stop reviewing.

**Compact before every wake-up.** Before acting on a wake-up, compact your context (`/compact` in Claude Code, or your harness's equivalent; if none exists, continue in a fresh session). Nothing needs carrying over except the repo, the bot identity check, the watcher command and its `--seen` arguments (plus `--seen-activity` with `--any-change`). The bot's review history supplies the last verdict for each PR. Drop diffs and review drafts from earlier wake-ups.

Comments do not wake the reviewer between rounds. With `--any-change` only, a watcher entry with `reason: feedback` means someone posted or edited a conversation or inline comment after the bot's final review of the current head. Read the activity links, respond to actionable feedback via the review bot, and pass each handled item's `cursor` as a `--seen-activity` argument on the next invocation. Save those arguments with the session so a restart does not replay handled feedback. Acknowledgement applies to that version of the comment, so an edit can wake the reviewer again.

For a fresh verdict, the one-shot queue tool shows which PRs need a review. It reads the bot's own review history as the state (no local file to lose), so one short call replaces the manual listing:

```bash
python3 scripts/pr_review_queue.py            # ready PRs: number, reason, CI, head, title
python3 scripts/pr_review_queue.py --json     # ready, waiting_ci and skipped, with reasons
python3 scripts/pr_review_queue.py --all      # also show PRs waiting on CI and skipped ones
```

A PR is **ready** when it is not a draft, all its CI checks have finished (passed or failed), and it has a submission the bot has not answered. The `reason` tells you where to start:

- `new`: the bot never reviewed it (opened ready, or a draft sent for the first time). Review the whole PR.
- `new_head`: the author sent it again with new commits. Look first at what changed (`git diff <last_reviewed>..<head>`; the `--json` output has both SHAs), then at the whole PR if the change is wide.
- `requested`: the author sent the same head again. Read their reply, then submit a new review.
- `unfinished`: the bot's last review of this head was dismissed (with `--any-change`, also a `COMMENT`). Submit a new verdict.
- `approved`: the PR has an active approval and no later explicit author submission; incidental pushes do not reopen it.
- `feedback` (watcher with `--any-change` only): a comment was posted or edited after the bot's final review. Read it and acknowledge its cursor after handling it.

PRs under `waiting_ci` need a review but CI is still running: the watcher wakes you when their CI finishes. `skipped` covers drafts, PRs you authored (`--skip-author <login>`), approved PRs (`approved`), heads the bot already reviewed (`already_reviewed`) and new commits the author has not sent yet (`not_submitted`).

If a wake-up turns out to need nothing (the PR changed again meanwhile), restart the watcher with one line. Do not re-read diffs you already reviewed (AGENTS.md rule 9).

## Reviewing

1. Review against the linked issue's acceptance criteria, the AGENTS.md rules that apply to the files touched, and the PR's CI status. Reading uses your normal `gh` login; only writes use the bot.
2. Write the body to a file, pin the review to the head SHA you read (`--commit <sha>`; the tool refuses if the head moved, then re-review).
3. Put the review **on the PR** (and, for a first-time block or final approval, a one-line pointer on the linked issue via `review_bot.py comment`). Findings need file and line, what is wrong and what to change.
4. Pick the event:

   | Result | Event |
   |---|---|
   | Blocking problems (wrong behaviour, failing or missing tests, rule violations) | `REQUEST_CHANGES`, list each blocking note |
   | Fine, with small non-blocking notes (naming, comment wording, nits) | `APPROVE`, list each note under the exact heading `Minor notes:` as a separate bullet. The author opens a `review:skip` issue covering the notes, links it in an author PR comment, then merges and closes the PR, closes the developed issue, and develops the new issue |
   | Fine | `APPROVE` with a short verification summary and `Minor notes:` followed by `- None` |

   Reviewer dispatch follows the ordered model chain in `scripts/review_dispatcher.py`: GPT-6.2 Sol at medium reasoning effort, Gemini 4 Neon, OpenCode Gemini 4 Neon, then OpenCode DeepSeek 4.1 Flash. The live quota probe skips exhausted providers and advances through this chain; if all candidates are exhausted, the round parks awaiting quota. When a subagent is delegated to fix a review finding, run it on Sonnet 5.5 (`claude-sonnet-5-5`; `model: "sonnet"`), set explicitly.

   ```bash
   python3 scripts/review_bot.py review <n> --event APPROVE --body-file review.md --commit <sha>
   ```

5. **Approval is a real GitHub approval** whenever it is available. Only if GitHub refuses the formal review, fall back to a conversation comment that starts with `APPROVED` (`review_bot.py comment`), so the author's loop still recognises it.
6. Do not approve while CI is failing or still running on the head. Post nothing and restart the watcher with `--seen N@SHA:failed`; it wakes you when CI changes or a new head is sent. A `COMMENT` ends the round ([pr-review-rounds.md](pr-review-rounds.md)).

## Limits

- **The reviewer never merges, pushes code or edits the branch.** The author merges after approval (rule 15). The reviewer does not offer to merge either.
- Submit one review per round. On a `requested` round, do not flip the verdict without new evidence.
- The author's claim labels (`in progress`, `claim:...`) on the PR belong to the author. A reviewer does not need to claim a PR to review it, and does not remove the author's labels.
- Never paste tokens, keys or `.env` values into a review.

**Watchdog:** `python3 scripts/harness_stack.py watch` polls the stack every 30 s and runs `up` (or restarts an unhealthy console) when any service is down. Install it as a user service: `cp deploy/systemd/harness-watchdog.service ~/.config/systemd/user/ && systemctl --user daemon-reload && systemctl --user enable --now harness-watchdog`. It restarts itself (`Restart=always`); check it with `journalctl --user -u harness-watchdog`.
