# Cloud-Native Engineering Harness Analysis

**Status:** Draft for Review  
**Date:** 2026-12-26  
**Scope:** Running issue development, PR review, repair loops, and merging without a local PC, while preserving local development support for models without a dedicated cloud IDE/environment (e.g., DeepSeek).

---

## 1. Intent

### Problem Statement
The current Engineering Harness automates multi-role software development, PR review dispatch, and safe PR merging, **but its operational control plane assumes a single-user local Linux workstation** running continuously:
- Local processes managed by `harness_stack.py` (Console, Coordinator, Review Dispatcher, PR Merge Coordinator)
- Local runtime state in `.agents/local/`, SQLite WAL databases, POSIX `fcntl` locks, and local git worktrees
- Loopback-only web console (`127.0.0.1`) with no user authentication
- Hardcoded `systemd --user` watchdog path under `%h/Documents/source/epam/ai-powered-engineering`

When the developer's PC is powered off, issue dispatch, PR review, follow-up fixes, and auto-merge stop completely.

### Goals
1. **PC-independent end-to-end lifecycle**: Issue pickup → implementation → CI → PR review (`local-reviewer-agent[bot]`) → fix loop → merge → cleanup must run in the cloud with no local machine online.
2. **Multi-provider cloud support**: Support **Claude**, **Codex**, and **Antigravity** cloud execution options, plus **DeepSeek** without requiring a DeepSeek-hosted cloud environment.
3. **First-class local development compatibility**: Keep the existing local harness intact and allow switching cleanly between local and cloud review dispatch with a single flag (`REVIEW_MODE=local|cloud`), plus seamless handoff for local models (e.g., DeepSeek via CLI).
4. **Preserve existing repository guardrails**: Reuse existing scripts (`issue_claim.py`, `review_bot.py`, `pr_review_queue.py`, `pr_merge_coordinator.py`), PR round semantics (`draft` → green CI → `ready_for_review` → single verdict), and security constraints.

### Non-Goals
- Building a custom multi-tenant SaaS dashboard or hosted Kubernetes orchestrator.
- Replacing GitHub CI (`sitepulse-ci.yml`) or weakening branch protection / review gates.
- Retiring the local harness or running duplicate local and cloud review/merge daemons simultaneously.
- Using API-key-billed tokens (`OPENAI_API_KEY`, `DEEPSEEK_API_KEY`, `ANTHROPIC_API_KEY`) for automated PR reviews (reviews must stay on subscription/limit-based pools).

---

## 2. Current Harness Assessment

### What Exists Today

| Component | Purpose | Cloud Readiness | Key Constraint |
|---|---|---|---|
| [`scripts/engineering_harness/`](../../../../../scripts/engineering_harness/) | Durable role engine, Docker sandbox, budget reservations, audit log | **Partial** | Local SQLite WAL ([`store.py`](../../../../../scripts/engineering_harness/store.py)), local `docker` CLI with bind mounts & `--pull=never` ([`backend.py`](../../../../../scripts/engineering_harness/backend.py)), no auto-PR creation |
| [`gateway_bridge.py`](../../../../../scripts/engineering_harness/gateway_bridge.py) | Credential-free worker loop over OpenAI-compatible gateway | **Partial** | Requires an external credential-brokering gateway proxy; no shell/command tool (only `read_file`, `search`, `list_files`, `write_file`, `finish`) |
| [`model-registry.example.json`](../../../../../config/engineering-harness/model-registry.example.json) | Model pricing/capabilities config for gateway workers | **Not configured** | Intentionally ships empty (`"targets": []`) |
| [`Dockerfile`](../../../../../config/engineering-harness/Dockerfile) | Base worker container image | **Partial** | Python 3.12 + bridge only; lacks SitePulse toolchains (Rust, Flutter, PostgreSQL, browser) |
| [`harness_stack.py`](../../../../../scripts/harness_stack.py) | Local supervisor for 4 background services | **Local-only** | Subprocesses, `fcntl` locks, local `.agents/local/` state |
| [`harness_console/web.py`](../../../../../scripts/harness_console/web.py) | Web UI & SSE control plane | **Local-only** | Strictly loopback (`127.0.0.1`), refuses non-loopback bind, no per-user bearer auth |
| [`review_dispatcher.py`](../../../../../scripts/review_dispatcher.py) | 0-token PR review listener + quota probe | **Local-only** | Expects local listener process, local `review_dispatch_state.json`, local CLI binaries |
| [`pr_merge_coordinator.py`](../../../../../scripts/pr_merge_coordinator.py) | Conservative PR auto-merger | **Cloud-ready** | Pure `gh` CLI logic; runs cleanly as a one-shot command (`once --pr <n> --apply`) |
| [`review_bot.py`](../../../../../scripts/review_bot.py) | Posts reviews as `local-reviewer-agent[bot]` | **Cloud-ready** | Only needs App ID, Installation ID, and PEM key (movable to GitHub Secrets) |
| [`launchers.json`](../../../../../config/engineering-harness/launchers.json) | Headless CLI argv templates | **Local-oriented** | Default `argv` templates are read-only and assume locally logged-in CLIs |
| [`harness-watchdog.service`](../../../../../deploy/systemd/harness-watchdog.service) | Auto-restarts local stack | **Local-only** | Hardcoded `%h/Documents/source/epam/ai-powered-engineering` |
| [`agent-relaunch.yml`](../../../../../.github/workflows/agent-relaunch.yml) | Runs Claude, Codex, or DeepSeek on `ubuntu-24.04` | **Cloud-ready** | Already claims issues, runs agents, pushes branches, and opens draft PRs |

### Key Insight
The repository **already contains the hardest cloud building block**: [`agent-relaunch.yml`](../../../../../.github/workflows/agent-relaunch.yml) proves that **Claude**, **Codex**, and **DeepSeek** can run directly on GitHub-hosted runners (`ubuntu-24.04`) and coordinate through GitHub labels (`claim:*`, `agent:*`, `in progress`).

Moving to the cloud does **not** require rewriting `development_harness.py` into a distributed service. It requires promoting **GitHub (Issues, Labels, PRs, Actions)** to be the sole control plane for development, review, and merge.

---

## 3. Proposed Solution: GitHub-Native Cloud Control Plane

```mermaid
flowchart TD
    Issue["GitHub Issue (label or dispatch)"] --> Dispatch["Workflow: Agent Dispatch (agent-work.yml)"]
    LocalPC["Local PC (DeepSeek / local CLI)"] -->|"git push + gh pr ready"| PR

    subgraph CloudAgents["Cloud Execution"]
        Claude["Claude Action / Claude Cloud"]
        Codex["Codex Action / Codex Cloud"]
        DeepSeekCloud["DeepSeek via Claude Code Action"]
        Antigravity["Antigravity Cloud (or headless token)"]
    end

    Dispatch --> Claude
    Dispatch --> Codex
    Dispatch --> DeepSeekCloud
    Dispatch --> Antigravity

    Claude --> PR["Draft Pull Request"]
    Codex --> PR
    DeepSeekCloud --> PR
    Antigravity --> PR

    PR --> CI["CI Checks (sitepulse-ci.yml)"]
    CI -->|"Green + ready_for_review"| Review["Workflow: PR Review (pr-review.yml)"]
    Review -->|"review_bot.py as local-reviewer-agent[bot]"| Verdict{"Review Verdict"}

    Verdict -->|"CHANGES_REQUESTED"| FixLoop["Workflow: Fix Loop (re-run agent on PR branch)"]
    FixLoop --> PR

    Verdict -->|"APPROVED (no notes)"| Merge["Workflow: Auto-Merge (pr_merge_coordinator.py)"]
    Verdict -->|"APPROVED (minor notes)"| AckNotes["Ack + Merge + review:skip follow-up PR"]
```

### Core Principle
- **Single source of truth:** GitHub holds all coordination state (claims, PR heads, check status, review verdicts, follow-up notes).
- **Zero always-on infrastructure:** Every stage runs ephemerally on GitHub Actions or the provider's cloud environment. No persistent VM, no local daemon, no SSH tunnel.
- **Same contract for cloud and local:** Any agent—whether on GitHub Actions, a provider cloud UI, or a local laptop—simply claims an issue, pushes a branch, opens a draft PR, waits for green CI, and marks it ready for review.

---

## 4. Provider Execution Matrix

| Provider | Cloud Execution Path | Local Execution Path | Required Auth / Secret |
|---|---|---|---|
| **Claude** | `anthropics/claude-code-action` with `CLAUDE_CODE_OAUTH_TOKEN` (`claude setup-token`, rides Claude Pro/Max subscription limits) **or** native Claude cloud session | `claude` CLI locally | `CLAUDE_CODE_OAUTH_TOKEN` |
| **Codex** | Native Codex Cloud session (no official CI subscription token; `openai/codex-action` expects `OPENAI_API_KEY`, and copying `~/.codex/auth.json` into CI carries session/ToS/refresh-token risks) | `codex` CLI locally (subscription login) | Cloud UI / local login (coding Action only if `OPENAI_API_KEY` approved) |
| **DeepSeek** | **GitHub Actions acts as its cloud environment** via `anthropics/claude-code-action` with `ANTHROPIC_BASE_URL=https://api.deepseek.com/anthropic` (coding only; excluded from reviews) | Local CLI / `deepseek` API or local harness runner | `DEEPSEEK_API_KEY` |
| **Antigravity** | Native Antigravity cloud session (no official CI OAuth token; `agy -p` uses OS keyring / local fallback token file and burns cold-cache quota faster) | Local `agy` CLI (`launchers.json`) | Cloud UI / local login (`useAiCredits: false`, `useG1Credits: false`) |

---

## 5. Solution Components

### 5.1 Issue Intake & Agent Dispatch (`agent-work.yml`)
Generalize [`agent-relaunch.yml`](../../../../../.github/workflows/agent-relaunch.yml) (or add a sibling workflow) so it handles **new issues**, not just stalled relaunches:
- **Triggers**: `workflow_dispatch`, issue label (e.g., `run:claude`, `run:codex`, `run:deepseek`), or optional scheduled picker using `scripts/issue_select.py`.
- **Behavior**:
  1. Validates issue author association (`OWNER`/`MEMBER`/`COLLABORATOR`) to block untrusted prompt injection.
  2. Claims the issue with `scripts/issue_claim.py claim` (without `--force` for new issues).
  3. Runs the selected provider action.
  4. Pushes branch and opens a **draft PR** linked with `Closes #<issue>`.
  5. Syncs the claim label to the PR (`scripts/issue_claim.py sync <issue> --pr <pr>`).

### 5.2 Cloud PR Review (`pr-review.yml`)
Replaces local `review_dispatcher.py` + `review-serve`:
- **Triggers**: `pull_request: [ready_for_review]` and `check_suite: [completed]` (only for non-draft PRs with passing checks).
- **Behavior**:
  1. Uses `scripts/pr_review_queue.py` to enforce existing round semantics (only reviews heads submitted since the bot's last review; skips red/pending CI).
  2. Materializes `REVIEW_BOT_KEY` from GitHub Secrets to a `0600` temp file (never logged or committed).
  3. Runs a reviewer model (with configurable fallback order, e.g., Claude → Codex → DeepSeek).
  4. Posts **exactly one** review per round pinned to `--commit <head_sha>` via `scripts/review_bot.py`.
- **Safety**: Collaborator/author restriction prevents untrusted forks from accessing secrets or spending quota. Note that `pull_request` and `check_suite` triggers on fork PRs do not receive repository secrets; any move to `pull_request_target` must never check out or execute PR-head code while `REVIEW_BOT_KEY` is present.

### 5.3 Fix Loop & Minor-Notes Follow-Up (`pr-fix-loop.yml`)
- **On `CHANGES_REQUESTED`**:
  1. Converts the PR back to draft (`gh pr ready <pr> --undo`).
  2. Dispatches the author's provider (from the `claim:<harness>/...` label, or a fallback provider) against the existing PR branch.
  3. Pushes fixes, replies citing the commit, waits for green CI, and marks `gh pr ready <pr>`.
  4. Stops and labels `blocked` (or notifies user) after 2 failed repair attempts on the same blocking note.
- **On `APPROVED` with `Minor notes:`**:
  1. Posts the required acknowledgment comment (`Minor notes follow-up: this session`) if configured for automated follow-up.
  2. After merge, spawns a scoped `review:skip` follow-up PR from `origin/master` to fix only those notes.

### 5.4 Cloud Auto-Merge (`pr-merge.yml`)
Replaces the local `pr_merge_coordinator.py` daemon:
- **Triggers**: `pull_request_review: [submitted]` and `check_suite: [completed]`.
- **Behavior**:
  - Runs the existing script as a one-shot command:
    ```bash
    PR_MERGE_COORDINATOR_CONFIRM=I_UNDERSTAND_MERGE \
    PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS=<pr> \
      python3 scripts/pr_merge_coordinator.py once --pr <pr> --apply
    ```
  - Retains every existing safety check: claimed PR only, current-head approval from `local-reviewer-agent[bot]`, all reported checks passing, mergeable state, and minor-notes acknowledgment gate.
  - **Claim release:** `pr_merge_coordinator.py` itself only runs `gh pr merge --squash --delete-branch` and does not release claims; releasing claim labels (`issue_claim.py release`) must be a separate workflow step after the coordinator succeeds.

### 5.5 Hybrid Local Development (DeepSeek / Local PC)
No separate local daemon is required:
1. Developer runs DeepSeek locally on their PC, claims the issue via `scripts/issue_claim.py`.
2. Developer pushes commits, opens a draft PR, waits for/triggers CI, and marks `gh pr ready <pr>`.
3. Once pushed, the **PC can be turned off**—cloud CI, `pr-review.yml`, and `pr-merge.yml` complete the lifecycle.
4. **Mid-task handoff**: If switching from local PC to cloud mid-issue, push WIP to the PR branch, add `handover:pending`, and dispatch a cloud agent to continue the same branch.

### 5.6 Test Execution (PostgreSQL, Rust, and Flutter Runtimes)
[`sitepulse-ci.yml`](../../../../../.github/workflows/sitepulse-ci.yml) **already runs all three runtimes in the cloud**:
- **PostgreSQL:** `services.postgres` (`postgres:16-alpine`) in the `rust` and `rust-coverage` jobs.
- **Rust:** `dtolnay/rust-toolchain` (stable) with `cargo-nextest` and `cargo-llvm-cov`.
- **Flutter:** dedicated `flutter` job (with Rust/nextest setup for shared checks).

Two practical execution modes work without a local PC:

1. **Draft-PR-as-Test-Runner (recommended default — fastest, lowest cost)**
   - Inside `agent-work.yml`, the agent runs lightweight checks/lints (or `run_tests.py --changed --skip-db` when DB isn't attached), commits, and pushes to a **draft PR**.
   - `sitepulse-ci.yml` runs the real PostgreSQL, Rust, Flutter, and E2E gates authoritatively.
   - If CI fails, the fix loop feeds `gh run view --log-failed` back into the agent on the same draft PR branch until checks are green.
   - Avoids duplicating heavy Rust/Flutter toolchains and build times inside every agent job.
2. **Pre-provisioned Agent Runner (optional tight inner loop)**
   - Attach `postgres:16-alpine` as a workflow `services:` container and install Rust + Flutter (reusing the same `dtolnay/rust-toolchain` and Flutter setup steps from `sitepulse-ci.yml`, or baking a shared GHCR image/devcontainer).
   - Enables agents to execute `DB_PASS=... python3 apps/development-time/SitePulse/scripts/run_tests.py --changed --base origin/master --summary` before pushing.
   - Useful for complex DB/backend issues; higher startup time and runner minutes.

> **Important:** Native cloud agent sandboxes (Claude Cloud, Codex Cloud, etc.) typically do not ship pre-configured PostgreSQL/Rust/Flutter stacks unless configured in their environment setup scripts. Even if an agent uses `--skip-db` locally in its sandbox, **`sitepulse-ci.yml` remains the authoritative gate** before `ready_for_review` and merge.

### 5.7 Switchable Local / Cloud Mode (`REVIEW_MODE`)
To keep the existing local harness intact without ever double-dispatching reviews, both sides read a **single flag**: `REVIEW_MODE` (`local` or `cloud`).

- **Shared source of truth:** GitHub repository variable `vars.REVIEW_MODE` (`gh variable set REVIEW_MODE --body local` or `cloud`).
- **Local override (optional):** `REVIEW_MODE` environment variable or `--review-mode local|cloud` CLI flag on `review_dispatcher.py` / `harness_stack.py` for testing or temporary local runs. A local override may only force the local dispatcher **idle** (`cloud`); if a local override requests `local` while `vars.REVIEW_MODE == 'cloud'`, the dispatcher logs a loud warning and refuses to activate so both dispatchers can never run simultaneously.
- **Precedence:** GitHub `vars.REVIEW_MODE` is authoritative for preventing double-dispatch; an explicit local CLI flag or `REVIEW_MODE` env var may only downgrade local dispatch to `cloud` (idle), never override `cloud` back to `local`. If `vars.REVIEW_MODE` is unset, safe defaults apply (`local` for the local harness; disabled in GitHub Actions so missing configuration never causes double-dispatch).

| `REVIEW_MODE` | Local `review_dispatcher.py` (`review-serve`) | Cloud `pr-review.yml` (GitHub Actions) | Recommended reviewer pool |
|---|---|---|---|
| `local` | **Active** — runs the full fallback chain (`claude` → `codex` → `agy`) using logged-in subscription CLIs | **Skipped** (`if: vars.REVIEW_MODE == 'cloud'`) | All 3 subscription CLIs on local PC or small private VM |
| `cloud` | **Idle / skipped** — stays installed and healthy, logs `skipped (REVIEW_MODE=cloud)`, posts nothing | **Active** — runs `review_bot.py` on GitHub Actions | `CLAUDE_CODE_OAUTH_TOKEN` (no API credits); Codex/Antigravity via their cloud UIs |

**Switching workflow (no reinstall or workflow edits):**
```bash
# Switch to cloud (e.g., before turning off the local PC)
gh variable set REVIEW_MODE --body cloud

# Switch back to local (full Claude -> Codex -> Antigravity CLI fallback)
gh variable set REVIEW_MODE --body local
```

> **Fail-safe rule:** On startup and on each event, the local dispatcher checks the effective `REVIEW_MODE`. When no local `cloud` override is set and `gh` cannot reach GitHub to read `vars.REVIEW_MODE`, the local dispatcher pauses dispatch (fails closed) rather than assuming `cloud` is off.

---

## 6. Security, Secrets & Operational Guardrails

| Requirement | Mechanism |
|---|---|
| Bot credentials in cloud | Store `REVIEW_BOT_APP_ID`, `REVIEW_BOT_INSTALLATION_ID`, `REVIEW_BOT_KEY` in GitHub Actions Secrets; write key to `$RUNNER_TEMP` with `chmod 600` |
| CI triggering on bot pushes | Use fine-grained PAT `AGENT_RELAUNCH_TOKEN` (same pattern as `agent-relaunch.yml`) |
| Untrusted issue/PR protection | Enforce `OWNER` / `MEMBER` / `COLLABORATOR` check before invoking any paid model or bot secret. `pull_request` / `check_suite` triggers on fork PRs do not receive secrets; if `pull_request_target` is ever used, never check out or run PR-head code with `REVIEW_BOT_KEY` present. |
| No duplicate reviewers/mergers | Single `REVIEW_MODE` (`local` / `cloud`) gate (`vars.REVIEW_MODE` + local idle-only override): cloud workflows (`pr-review.yml`, and unless split into a separate `MERGE_MODE` variable, `pr-merge.yml` / `pr-fix-loop.yml`) run only when `vars.REVIEW_MODE == 'cloud'`; local `review_dispatcher.py` and the local `pr-merge` coordinator idle when effective mode is `cloud` |
| Concurrency control | Use GitHub Actions `concurrency:` groups keyed by issue/PR number (`cancel-in-progress: false`) |
| Cost & loop runaway protection | Bound `--max-turns`, workflow `timeout-minutes`, and max repair rounds (2 attempts before escalating to `blocked`) |
| Visibility without loopback UI | Use GitHub Actions job summaries, PR labels, and existing Pages reporting (`engineering-harness-pages.yml`) |

---

## 7. Trade-offs & Risks

- **No local Control Console UI**: GitHub's native UI (Issues, PRs, Actions, Labels) replaces the loopback dashboard. This removes rich local quota/receipt inspection, though `engineering-harness-pages.yml` can provide read-only visibility.
- **No persistent Docker-sandboxed multi-role DAG per issue**: GitHub Actions runs single-agent sessions per job rather than the 7-role `development_harness.py` SQLite controller. For high-risk/financial issues where strict multi-role separation is desired, the job can run sequential workflow steps (e.g., Implement job → Tester job → Review job).
- **Provider quota visibility**: The local `token_tracker` SQLite ledger isn't shared across ephemeral runners. Provider exhaustion must be handled via job exit classification + fallback model ordering in the workflow.
- **Antigravity headless automation**: Until a non-interactive cloud auth mechanism is configured for Actions, Antigravity participates via its cloud UI rather than automated `workflow_dispatch`.
- **GitHub Actions runner minutes**: Long Rust/Flutter builds and test loops consume runner minutes; caching and `--changed` test selection remain important.

---

## 8. Phased Rollout Plan

1. **Phase 1 — Secrets, `REVIEW_MODE` Flag & Cloud Review (`pr-review.yml`)**
   - Add `REVIEW_BOT_*` secrets and `REVIEW_MODE=local` repository variable in GitHub.
   - Add `REVIEW_MODE` check to local `review_dispatcher.py` / `harness_stack.py` (keeps local harness installed and ready).
   - Deploy `pr-review.yml` gated by `if: vars.REVIEW_MODE == 'cloud'`, reusing `review_bot.py`, `pr_review_queue.py`, and `CLAUDE_CODE_OAUTH_TOKEN`.
   - *Outcome*: Flip `REVIEW_MODE=cloud` whenever the PC is off; flip back to `local` anytime for full `claude` → `codex` → `agy` CLI fallback.
2. **Phase 2 — Cloud Issue Dispatch (`agent-work.yml`)**
   - Extend `agent-relaunch.yml` pattern for new issues (`run:claude`, `run:codex`, `run:deepseek`).
   - Verify issue claim, branch creation, draft PR creation, and `issue_claim.py sync`.
   - *Outcome*: End-to-end issue development works from a phone or browser.
3. **Phase 3 — Cloud Fix Loop & Auto-Merge (`pr-fix-loop.yml`, `pr-merge.yml`)**
   - Add one-shot `harness_coordinator.py pr-merge once --pr <n> --apply` workflow on approval + green CI (with a separate `issue_claim.py release` step after merge succeeds).
   - Add bounded `REQUEST_CHANGES` auto-fix dispatch and `review:skip` minor-notes handling.
   - Gate `pr-merge.yml` and `pr-fix-loop.yml` on `vars.REVIEW_MODE == 'cloud'` (or a dedicated `vars.MERGE_MODE` flag if decoupled later), with the local `pr-merge` coordinator idling in `cloud` mode so local and cloud never conflict.
   - *Outcome*: Full PC-independent lifecycle from issue to merged PR while keeping the local harness available on demand.
4. **Phase 4 — Antigravity Headless Integration (Optional)**
   - Wire Antigravity into `agent-work.yml` and `pr-review.yml` once non-interactive cloud auth is available.

### Verification Criteria
- Flipping `REVIEW_MODE` between `local` and `cloud` results in **exactly one** active reviewer dispatcher (zero duplicate verdicts on the same `(pr, head, ci)`).
- Turning off the local PC with `REVIEW_MODE=cloud` does not stall an open PR from `ready_for_review` → review → merge.
- With `REVIEW_MODE=local`, the local `review_dispatcher.py` runs the `claude` → `codex` → `agy` CLI fallback chain while `pr-review.yml` skips cleanly.
- A PR pushed locally from a DeepSeek session is picked up by cloud CI, reviewed by `local-reviewer-agent[bot]`, and merged without local daemons.
- A DeepSeek issue labeled `run:deepseek` completes on GitHub Actions using `DEEPSEEK_API_KEY`.
- Untrusted/external issues and PRs are rejected before accessing secrets or model tokens.
- Same blocking review note surviving 2 automated fix rounds stops and labels the PR `blocked`.

---

## 9. Open Decisions for Reviewers

1. **Auto-merge policy**: Should `pr-merge.yml` merge automatically on green + `local-reviewer-agent[bot]` approval for *all* PRs, or only PRs carrying an opt-in label (e.g., `automerge`)?
2. **Minor-notes handling**: Should automated approvals with minor notes trigger a separate `review:skip` follow-up PR automatically, or require a human decision?
3. **Reviewer provider priority**: Preferred fallback order in `pr-review.yml` (e.g., Claude Opus → Codex → DeepSeek).
4. **Antigravity integration**: Use Antigravity exclusively via its cloud UI for now, or pursue headless token setup in GitHub Actions?
5. **High-risk/financial issues**: Keep single-agent sessions with strict CI + review gates, or add a mandatory multi-step Architect/Tester job in Actions?
