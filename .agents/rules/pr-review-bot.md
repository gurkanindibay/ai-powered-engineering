---
description: Post PR reviews, approvals and review comments as the review bot GitHub App (`scripts/review_bot.py`), never as the repository owner's account.
trigger: always_on
---

# PR Reviews Through the Review Bot (All Agents, including Antigravity)

Operationalizes AGENTS.md rule 14. Every agent reviewing a PR MUST post as GitHub App **`local-reviewer-agent[bot]`**—never as personal account `gurkanindibay`. Because the bot is a separate identity, its `APPROVE` / `REQUEST_CHANGES` reviews count as real GitHub reviews.

## Setup (untracked `.env`, once per machine)

Reads worktree `.env` first, then main checkout `.env` (never commit keys or `.env`):

```bash
REVIEW_BOT_APP_ID=<app id>
REVIEW_BOT_INSTALLATION_ID=<installation id>
REVIEW_BOT_KEY=~/.config/github-apps/local-reviewer-agent.pem   # chmod 600
REVIEW_BOT_REPO=gurkanindibay/ai-powered-engineering
```

Verify with `python3 scripts/review_bot.py whoami` (`login: local-reviewer-agent[bot]`, `repo_accessible: True`). If this fails, stop and tell the user—never fall back to `gurkanindibay`.

## Workflow

1. **Keep author claims intact**: do not add, remove, or alter the author's `in progress` / `claim:*` / `agent:*` labels.
2. **Read normally, write via bot**: read diffs/CI with standard `gh`; pin writes to the reviewed SHA (`gh pr view <n> --json headRefOid`). Exit 1 means the head moved—re-review the new head.

   ```bash
   python3 scripts/review_bot.py review <n> --event APPROVE|REQUEST_CHANGES|COMMENT --body-file review.md --commit <sha>
   python3 scripts/review_bot.py comment <n> --body-file note.md
   python3 scripts/review_bot.py gh -- api -X POST repos/{owner}/{repo}/pulls/<n>/comments ...   # inline comments
   ```

3. **One review per round**: posting is idempotent per `(PR, head, verdict)`—re-posting the same verdict on the same commit rewrites the existing bot review unless its `Reviewed by model:` line names a different model (which adds beside it). A changed verdict creates a new review. Never work around this to post duplicates.
4. Release any reviewer claim once the review is posted.

## Limits

- **No merges or pushes**: app permissions are `pull_requests: write` and `contents: read`. Authors merge (rule 15); see [pr-reviewer-polling.md](pr-reviewer-polling.md) for dispatch/watching.
- **Token hygiene**: installation tokens last 1h and cache in `~/.cache/review-bot/` (mode 600). Never paste tokens, keys, or `.env` values anywhere.
