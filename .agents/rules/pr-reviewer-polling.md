---
description: The reviewer agent acts as local-reviewer-agent, watches for PR events (no timer), wakes when an author sends a PR for a review round, and approves formally when the changes are OK.
trigger: always_on
---

# Event-Driven PR Reviewer Dispatch (All Agents, including Antigravity)

Operationalizes AGENTS.md rule 16. Reviews post as **`local-reviewer-agent[bot]`** via [pr-review-bot.md](pr-review-bot.md) (never `gurkanindibay`; stop if `review_bot.py whoami` fails). Round lifecycle and queue reason codes live in [pr-review-rounds.md](pr-review-rounds.md); author follow-up lives in [pr-author-followup.md](pr-author-followup.md).

## Event-driven dispatch (primary, 0-token coordinator)

```bash
python3 scripts/harness_coordinator.py review-serve --source webhook --json   # 0-token webhook + local trigger listener
python3 scripts/harness_coordinator.py review-event --pr <n> --json           # one-shot event + live quota probe
python3 scripts/harness_coordinator.py review-emit --pr <n> --json            # wake review-serve via local event file
```

- **Instant wake-up**: `gh webhook forward` relays GitHub events to `ReviewEventListener`; local triggers use `review-emit` or HTTP `POST /trigger` (zero LLM calls while idle).
- **Idle timeout & reactivation**: `--idle-timeout` defaults to `0` (never auto-stops; console-managed service runs `--idle-timeout 0` and renews shared activity). When a positive timeout is set, `token_tracker.py probe` and `review-serve` enter `DORMANT` / `stopped_inactive` with zero probes and resume on activation (`review-activate`, `review-emit`, `review-event`, `probe --activate`, `heartbeat`, webhook/trigger, or newly sent review). Activation cannot relaunch an exited process—restart it.
- **Quota gate**: runs SQLite-free `scripts/token_tracker/probe.py` (cached in `probe_cache.json`) before spawning; skips `EXHAUSTED` providers and parks `parked_awaiting_quota` if none are healthy.
- **Model chain** (`scripts/review_dispatcher.py`): Claude Opus 5.5 → GPT-6.3 Astra (medium) → Gemini 4 Neon → OpenCode Gemini 4 Neon → OpenCode DeepSeek 4.1 Flash. Delegated review-fix subagents MUST use Sonnet 5.5 (`claude-sonnet-5-5`; `model: "sonnet"`).
- **Round dedup**: recorded per `(pr_number, head[:12], ci)` in `.agents/local/review_dispatch_state.json` (max once per round; red CI waits as `waiting_green_ci`).
- **Permissions**: launches with `review_argv` from `config/engineering-harness/launchers.json` (Claude `dontAsk` allow-list: `review_bot.py`, read-only `gh`, `/tmp` writes; Codex `workspace-write` with network). Run the dispatcher from a checkout outside `/tmp`.

## Standalone watcher (legacy / manual sessions)

```bash
python3 scripts/pr_review_watch.py --json [--seen N@SHA:<ci>] [--seen-activity CURSOR] [--repo owner/name]
python3 scripts/pr_review_queue.py [--json | --all]   # one-shot queue (uses bot review history as state)
```

- Prefers `gh webhook forward` (rechecks API on event; never trusts payload); falls back to read-only `gh` polling every `--interval` (60s), with `--ci-grace` (300s) for newly pushed heads and `--recheck` (900s) full refresh. Never use model timers, `ScheduleWakeup`, cron, or `/loop`.
- Pass `--seen N@SHA:<ci>` (e.g. `:failed`) for ready PRs intentionally left without a verdict so a green rerun still wakes you. With `--any-change`, acknowledge handled `feedback` items with `--seen-activity CURSOR`.
- **Compact before every wake-up**: carry only repo, bot check, watcher command, `--seen`, and `--seen-activity`. Stop the watcher when done; skip re-reading unchanged diffs (rule 9).

## Reviewing

1. Check linked issue acceptance criteria, applicable `AGENTS.md` rules, and live CI. Read with normal `gh`; write via `review_bot.py` pinned to `--commit <sha>` (exit 1 if head moved → re-review).
2. Post **one** review on the PR (plus a one-line issue pointer via `review_bot.py comment` on first-time block or final approval). Findings must cite file, line, problem, and fix.
3. Choose verdict:

   | Result | Event | Requirements |
   |---|---|---|
   | Blocking issues (bugs, missing/failing tests, rule violations) | `REQUEST_CHANGES` | List each blocking note |
   | OK with non-blocking nits | `APPROVE` | Exact `Minor notes:` heading + one bullet per note (drives `review:skip` follow-up) |
   | OK, no notes | `APPROVE` | Brief verification summary + `Minor notes:` followed by `- None` |

   Use real GitHub `APPROVE` whenever accepted; fall back to an `APPROVED`-prefixed comment (`review_bot.py comment`) only if GitHub refuses formal approval.
4. **Red or pending CI**: never approve and post nothing (`COMMENT` ends the round); restart watcher with `--seen N@SHA:failed`.

## Limits & Watchdog

- Never merge, push, edit branches, offer to merge, alter author claim labels, or paste secrets/tokens. Do not flip a `requested` verdict without new evidence.
- **Watchdog**: `python3 scripts/harness_stack.py watch` polls every 30s and runs `up`/restarts unhealthy console. User service: `cp deploy/systemd/harness-watchdog.service ~/.config/systemd/user/ && systemctl --user daemon-reload && systemctl --user enable --now harness-watchdog` (inspect via `journalctl --user -u harness-watchdog`).
