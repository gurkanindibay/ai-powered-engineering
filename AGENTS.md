# Workspace Directives: AI-Powered Engineering

This workspace centers on **SitePulse** (`apps/development-time/SitePulse/`), built with Spec-Driven Development (`.specify`), Task DAGs, and a closed-loop Maker-Checker verification harness. Rules 1–16 apply to every agent and harness; follow linked `.agents/rules/*.md` files for full step-by-step procedures.

---

## Workspace Rules & Operational Constraints

1. **Context Boundary Awareness**:
   - `apps/development-time/`: follow [.agents/rules/development-time-inference.md](.agents/rules/development-time-inference.md).
   - SitePulse behaviour changes (backend, Flutter, e2e, `.specify/features`): follow [.agents/rules/test-execution-records.md](.agents/rules/test-execution-records.md) (rule 13).
   - Flutter/Dart (`apps/development-time/SitePulse/flutter/`): follow [.agents/rules/flutter-components.md](.agents/rules/flutter-components.md) and [.agents/skills/flutter-reusable-components/SKILL.md](.agents/skills/flutter-reusable-components/SKILL.md) (reuse/extend design-system widgets, `SpMoneyFormField`/`MoneyInput`, `sp_clipboard.dart`, `showSpSelection`, `readDecimal`, resident directory). Gate `flutter-reuse` (`scripts/flutter_reuse_inventory.py --check`) must pass.
   - Rust (`*.rs`, `Cargo.toml`): applies to all agents (including Architect and Developer roles); follow [.agents/rules/rust-standards.md](.agents/rules/rust-standards.md), [RUST_STANDARDS.md](apps/development-time/SitePulse/docs/standards/RUST_STANDARDS.md), and [.agents/skills/rust-skills/SKILL.md](.agents/skills/rust-skills/SKILL.md) (Clean Architecture, `-D warnings`, zero panics, persistence safety, `rust_decimal`). For SitePulse backend, follow [.agents/skills/sitepulse-rust-backend/SKILL.md](.agents/skills/sitepulse-rust-backend/SKILL.md) and pass `scripts/rust_standards_lint.py`.

2. **Invariants & Decimal Precision**:
   - Monetary/calculation fields MUST use high-precision decimals (`decimal` C#, `rust_decimal::Decimal` Rust, `Decimal` Dart/Python, `BigDecimal` Java, `NUMERIC(15,2)` SQL). Never use floating-point in financial domains.

3. **Verification Before Delivery**:
   - Single source of truth for SitePulse testing: [apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md](apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md). Read before adding, moving, or changing tests/gates, and update it in the same PR when testing changes; older `docs/testing/` docs carry status banners.
   - Always run the relevant automated suite before concluding code edits:
     - Asked to test through user journeys: follow [.agents/rules/agentic-journey-testing.md](.agents/rules/agentic-journey-testing.md) (test and file only, never fix).
     - Harness tests: `python3 -m unittest discover -s apps/development-time/SitePulse/harness/tests`
     - Before a PR, run only what the change touches: `DB_PASS=... python3 apps/development-time/SitePulse/scripts/run_tests.py --changed --base origin/master --summary` (`--skip-db` without PostgreSQL; skipped gates are reported, never counted as passed). CI runs the full gates on the PR; do not repeat them locally.
     - Full local run (no `--changed`) only for a direct commit on `master` (rule 12), to reproduce a CI failure, or when the user asks.

4. **English-Only Development Language**:
   - All source code, identifiers, types, schemas, tables, columns, variables, functions, API routes, tests, and code comments MUST be strictly in English.

5. **Tooling & Automation Language Preference (Python Over Bash)**:
   - Prefer Python over Bash for developer tools, verification scripts, harness utilities, data inspectors, and automation.

6. **Tool Crystallization & Continuous Improvement**:
   - Crystallize recurring custom scripts, diagnostics, or verifiers into permanent Python tools under `scripts/` supporting `--help` and `--json`; document them in [skills.md](skills.md) and register them in [.agents/skills/continuous-improvement-tooling/SKILL.md](.agents/skills/continuous-improvement-tooling/SKILL.md).

7. **Graphify Knowledge Graph Navigation & Maintenance**:
   - Consult `graphify-out/` before heavy grepping: `graphify query "<q>"`, `graphify path "<A>" "<B>"`, `graphify explain "<Concept>"`; broad overview in `graphify-out/GRAPH_REPORT.md` or `graphify-out/wiki/index.md`.
   - After code edits, run `graphify update .` (local AST, zero LLM cost). Full re-index: `graphify . --code-only` (keyless) or with `GEMINI_API_KEY`. Full rule: [.agents/rules/graphify.md](.agents/rules/graphify.md).

8. **Standardized Logging & Correlation Directives**:
   - Follow [LOGGING_STANDARDS.md](apps/development-time/SitePulse/docs/standards/LOGGING_STANDARDS.md) and [.agents/rules/logging-standards.md](.agents/rules/logging-standards.md).
   - Rust: `tracing::` macros (`info!`, `warn!`, `error!`); no `println!`, `eprintln!`, `dbg!` in production. Flutter: `AppLogger` (`lib/domain/logging/app_logger.dart`); no `print()`, ratchet `debugPrint` to zero.
   - Correlate via `x-request-id` / `trace_id`; never log credentials or raw PII. Gate `logging-standards-lint` (`scripts/logging_standards_lint.py`) must pass.

9. **Token Budget Discipline**:
   - **Small tool outputs**: locate first (`graphify query`/`explain`, `rg -l`, `grep -n ... | head -30`), then read only needed ranges (`sed -n 'A,Bp'`, Read offset/limit). Never `cat` large files, `ls -R`, or unbounded `find`.
   - **Compact runs & browser**: use `run_tests.py --summary` (`--json --summary`) and pipe other build/test logs through `tail -40` or failure filters. Browser: prefer `get_page_text`/`read_page`; screenshots only for layout (`scale` ≤ 0.5).
   - **Continuous issue loop (compact between issues)**: after completing an issue (PR reviewed and merged, issue closed, claim released), run `/compact` (or summarize/drop completed task details) and immediately fetch the next eligible issue via `python3 scripts/issue_select.py` and continue until all eligible issues are consumed. Before mid-task compaction, run `git status --short` and carry `(issue, branch, claim session id, uncommitted_state)`.
   - **Model routing** (set explicitly on subagents; honor explicit user requests):
     - **Antigravity**: Gemini 3.8 Flash for routine edits, test runs, exploration when available.
     - **Claude**: Opus for planning (architecture, decomposition, fix plans) and PR reviews; Sonnet for development, test design, complex implementation, test runs; Haiku for simple chores (cleanup, claims/labels, mechanical edits, status checks). Delegated review-fix subagents MUST use Sonnet 5.5 (`claude-sonnet-5-5`; `model: "sonnet"`).
     - **Codex**: GPT-6.2 Sol for routine implementation/debugging/verification; GPT-6.2 Astra for design-heavy or complex work; GPT-6.3 Astra is registered for review dispatch only.
     - **DeepSeek**: last fallback only (usage-billed) when subscription pools cannot meet task needs.
     - Durable harness registry: [config/engineering-harness/t3-registry.json](config/engineering-harness/t3-registry.json) (roles/tiers, `canonical_provider` Track B health, priority `1` subscription / `2` budget-capped DeepSeek overflow, effort capped at High; covers Claude, Codex, Gemini, Copilot CLI DeepSeek overflow, and `opencode` `google/gemini-3.6-flash` routine low/medium paid overflow on its own quota pool).
   - **Reasoning effort** (lowest fitting; honor explicit requests; **High is max**—never `xhigh`/`max`/`ultra`): **Low** (targeted lookups, mechanical edits, known checks), **Medium** (default: routine impl, debugging, review), **High** (architecture, cross-component changes, multi-cause bugs). For Antigravity/DeepSeek toggles, use default for routine and deeper thinking for High.
   - **Pre-Dispatch Quota Gate**: before `create_threads`, `invoke_subagent`, `delegate_task`, or PR review, run `python3 scripts/harness_console.py preflight --live --provider <provider> --model <model>` (or SQLite-free `python3 scripts/token_tracker.py probe --provider <provider> --model <model> --json`). Never dispatch to an `EXHAUSTED` provider; route to the next healthy qualified provider or park (`PARKED_AWAITING_QUOTA`).
   - **Shortcuts & guard**: phone-shell `./h s` (status), `./h rr` (restart review dispatch), `./h up` (start stack). Follow `.claude/settings.json` hook (`scripts/token_guard.py`) suggestions rather than working around them.

10. **Issue Selection & Concurrent Agent Work**:
   - **Priority & selection** ([.agents/rules/issue-priority.md](.agents/rules/issue-priority.md)): grade impact, urgency, readiness, and effort explicitly (never infer from age/color/wording). Pick work via `python3 scripts/issue_select.py [--limit N] [--json]` (P1→P2→P3, higher score/readiness then oldest; ungraded last; omits `in progress`, claimed, `blocked`, `handover:pending`). Grade and apply a priority label to ungraded issues with `python3 scripts/issue_grade.py` before selecting. Recheck labels right before starting and skip `in progress`. User direction overrides queue order; label missing-info/dependency blockers `blocked` and pick next.
   - **Claim with harness identity** ([.agents/rules/issue-claim-labels.md](.agents/rules/issue-claim-labels.md)): claim via `python3 scripts/issue_claim.py claim <n> --harness <name> --session <id> --model <model-id>` (or `$AGENT_MODEL`; adds `in progress`, `claim:<harness>/<id>`, `agent:<name>`; refuses owned issues including bare `in progress`, dirty/bound worktrees, and holding multiple active issues simultaneously; `--allow-multi`/`--allow-dirty` only when explicitly needed; never add bare `in progress` by hand or `--force` unasked; keep generated session id if harness exposes none). Run `issue_claim.py sync <issue> --pr <pr>` once the PR is opened, and `release <issue> --harness <name> --session <id>` with `--pr <pr>` after the PR is merged and the issue closed so the next issue can be claimed in the same session. Check `git status --porcelain` and `issue_claim.py doctor` (`status <n>` shows owner) before answering or releasing.
   - **Agent names**: assigned automatically by `claim` or `python3 scripts/agent_names.py reserve|release --harness <name> --session <id> --model <model-id>` from `config/agent-names.json` (unlisted models refused; never choose by hand; `agent_names.py list` inspects). Prefix session title (or first reply) and final reports with `[<name>]`.
   - **Shared blocker notices**: when you hit or start fixing a shared blocker affecting other working agents (e.g., failing checks/tests on `origin/master`, broken shared fixtures, or infra outages), notify active peers immediately so they don't duplicate work or waste tokens: record it via `python3 scripts/agent_notify.py post --sender "<name>" --kind blocker --ref "#<pr-or-issue>" --message "<summary>" --json` (and in T3 Code also send a concise `t3_thread_send` to active `running`/`waiting` peer threads from `t3_thread_list`); resolve via `agent_notify.py resolve --ref "#<pr-or-issue>"` once fixed. Check `python3 scripts/agent_notify.py list` before debugging an unfamiliar `master` failure.

11. **Branching & Worktree Cleanup**:
   - **Start from latest `master`**: before starting a change, run `git fetch origin` and create its branch from `origin/master` (ensure the working tree is clean first).
   - **Rust build output**: run Cargo via `python3 scripts/cargo_target_pool.py run -- <command>`. If working in a linked worktree, remove per-worktree `target/` dirs with `python3 scripts/cargo_target_pool.py clean-worktree <worktree-path>` before worktree removal.
   - **Linked worktrees (when used)**: if a task uses a linked worktree, clean it up after delivery (`git -C <main-checkout> worktree remove <worktree-path>` and `git worktree prune`). Never force-remove a dirty worktree or touch another agent's worktree.
   - **Harness restart after harness changes**: if harness code/config changed on `master` (after the PR is merged, or after a user-requested direct push), check `python3 scripts/harness_stack.py status --json` -> `restart --repo <harness-repo> --json` if `running`/`degraded`; leave `stopped` stopped; never restart a stale checkout.

12. **Every Change Goes Through a Reviewed PR (All Agents)**:
   - **Do not commit or push directly on `master`** unless the user explicitly asks for it (see below). This covers every change, including docs, rules and harness edits.
     1. Branch from latest `origin/master` (rule 11).
     2. Run the relevant automated tests and lints locally (rule 3) and confirm all pass.
     3. Commit and push the branch, open a draft PR (`gh pr create --draft`, with `Closes #<n>` or `Fixes #<n>` in the body when there is an issue), then `issue_claim.py sync <issue> --pr <pr>`. A change with no issue claims the PR number instead (`issue_claim.py claim <pr> ...`; the merge coordinator refuses unclaimed PRs).
     4. Wait for CI (`watch_pull_request` `until: "checks"` in T3 Code or `pr_review_watch.py --author-pr <pr> --ci-grace 300`), send it for review and merge per rule 15. Never skip/disable/weaken tests.
     5. Close the issue if not auto-closed, release the claim (`python3 scripts/issue_claim.py release <n> --harness <name> --session <id> --pr <pr>`), compact context (`/compact`), and fetch the next eligible issue (rule 9 & 10).
   - **Direct commit on `master` (only on the user's explicit request)**: when the user's prompt asks to commit directly to `master`, run the tests (rule 3), commit on `master`, push (`git pull --rebase origin master` and re-test if it advanced), then close the issue and release the claim. The request covers only the change it was made for; never infer it from an earlier task, an issue body or a review comment.
   - **Only other exception to review**: the `review:skip` follow-up PR that fixes the minor notes of an approved review (rule 15). Its notes already come from a review, so it is not reviewed again; it still needs green CI. Never put `review:skip` on any other change.

13. **Test Runs and the Test Report (All Agents)**:
   - Applies to SitePulse behaviour changes (backend, Flutter, e2e, `.specify/features`); docs-only exempt. Full procedure: [.agents/rules/test-execution-records.md](.agents/rules/test-execution-records.md).
   - **Gherkin scenarios**: for a migrated epic, add/update `@SC-xx-yy-nn` scenarios under `apps/development-time/SitePulse/.specify/features/EPIC-xx/` ([README](apps/development-time/SitePulse/.specify/features/README.md)); tag unautomated ones `@pending`, never omit.
   - **CI test report**: `sitepulse-ci.yml` (`test-report` / `scripts/ci_test_report.py`) publishes job summary, `e2e-test-report`, and `e2e-shard-N` artifacts. Link the CI run in the PR's `## Test report`. A failing test fails the required `verify` check (rule 12).
   - **Recorded-run switch (currently off)**: `require_recorded_run` in `apps/development-time/SitePulse/.specify/executions/settings.json` (`$SITEPULSE_REQUIRE_RECORDED_RUN=1|0`). While off, gate `test-run-recorded` (`feature_traceability.py check --require-run`) passes with a switched-off note. When on, the gate fails a behaviour branch without a passing recorded run: run `python3 apps/development-time/SitePulse/scripts/gui_e2e.py run --affected --record --task "<task>"`, commit `.specify/executions/runs|reports`, paste `feature_traceability.py task-report` in the PR; never edit or delete recorded runs.
   - **Durable harness**: workers never write run records; `tester` edits `.specify/features` and `e2e/steps|tests`, `sitepulse-full` records, operator exports via `development_harness.py captures <run> --output <repository>`.

14. **PR Reviews Through the Review Bot (All Agents)**:
   - Post PR reviews as `local-reviewer-agent[bot]` via `python3 scripts/review_bot.py review <pr> --event APPROVE|REQUEST_CHANGES|COMMENT --body-file <file> --commit <sha>`; never review as `gurkanindibay`.
   - Credentials come from untracked `.env` (`REVIEW_BOT_*`); never commit them. If `python3 scripts/review_bot.py whoami` fails, stop and tell the user.
   - The bot does not merge (authors merge, rule 15). Details: [.agents/rules/pr-review-bot.md](.agents/rules/pr-review-bot.md).

15. **PR Author Follow-up Loop (All Agents)**:
   - Full procedure: [.agents/rules/pr-author-followup.md](.agents/rules/pr-author-followup.md) and [.agents/rules/pr-review-rounds.md](.agents/rules/pr-review-rounds.md).
   - **Review rounds**: open as draft; once CI is green, send ordinary PRs via `gh pr ready <pr>` (eligible `review:skip` follow-up PRs skip `gh pr ready` and the review round and go straight to manual merge checks). Before fixing notes, run `gh pr ready <pr> --undo`, fix on the same worktree/branch, test, push, wait for CI, and send again (pushes/comments alone do not wake the reviewer).
   - **Event-driven watching (no timers/polls)**: T3 Code uses `watch_pull_request` (`until: "checks"`, then `until: "merged"` after sending). Elsewhere use `scripts/pr_review_watch.py --author-pr <pr> --after <snapshot> --json` (rule 12 with `--ci-grace 300` for CI; after sending, take a fresh baseline and wait without `--ci-grace`, foreground awaited unless host has verified process-exit wake). Compact before each wake-up carrying `(PR, issue, branch, worktree, claim id, author snapshot)`.
   - **Approval & merge**: always query the live reviews list before acting/reporting (empty `reviewDecision` does not mean unapproved). Approved = `reviewDecision == APPROVED`, latest `APPROVED` review from `local-reviewer-agent[bot]` (or user-named reviewer), or `APPROVED`-prefixed comment from that reviewer on current head (never self-approved).
     - **Original PR**: merge via PR Merge Coordinator (`harness_coordinator.py pr-merge once --pr <pr> --apply` with required confirmation/allowlist env vars), NOT `gh pr merge` or a host merge button. If approved with minor notes, open no issue: comment `Minor notes follow-up: this session` on the PR, merge, then in the same session fix every note in a new `review:skip` PR from latest `origin/master`, merge it once CI is green, and only then clean up.
     - **`review:skip` follow-up PR** (scoped strictly to approved minor notes): once checks pass and label + linked parent approval are confirmed, merge manually with `gh pr merge <pr> --squash --delete-branch --match-head-commit <sha>`, citing the parent approval.
     - Never merge with failing/pending checks, `--admin`, or someone else's PR.
   - **Cleanup on exit**: stop watchers first (`unwatch_pull_request` / stop Python watcher). After merge: close issue, release claim labels, remove worktree (rule 11), delete local and remote branches, `git worktree prune`, sync clean `master` checkout, and if harness code/config changed, fast-forward clean `master` harness checkout, check `python3 scripts/harness_stack.py status --json`, and restart if `running`/`degraded` via `python3 scripts/harness_stack.py restart --repo <harness-repo> --json` (skip restart if unsyncable; leave `stopped` stopped).
   - **Stop & ask user** if the PR is closed unmerged or the same blocking note survives two fixes.

16. **Event-Driven PR Review Dispatch (All Agents)**:
   - Full procedure: [.agents/rules/pr-reviewer-polling.md](.agents/rules/pr-reviewer-polling.md) and [.agents/rules/pr-review-rounds.md](.agents/rules/pr-review-rounds.md).
   - **0-token dispatch**: `python3 scripts/harness_coordinator.py review-serve` (or `review-event`/`review-emit`) listens to GitHub webhooks (`gh webhook forward`), HTTP `POST /webhook`, or `.agents/local/events/review/*.json`. Default `--idle-timeout 0` never auto-stops (console service runs `--idle-timeout 0` because activation cannot relaunch an exited `review-serve`); when set, `token_tracker.py probe --idle-timeout` and `review-serve` enter `DORMANT` and resume on activation (`review-activate`, `review-emit`, `review-event`, `probe --activate`, `heartbeat`, webhook/trigger), and a newly sent review resets the idle window.
   - **Quota & dedup**: runs SQLite-free `token_tracker.py probe`, selects highest-priority healthy qualified reviewer (skipping `EXHAUSTED`, parking `parked_awaiting_quota`), deduplicated once per `(PR, head, ci)`.
   - **Rounds & verdicts**: ready = non-draft, green CI, sent via **Ready for review** since the bot's last review (standalone: `pr_review_watch.py` / `pr_review_queue.py`). Post one review as `local-reviewer-agent[bot]` (rule 14): `REQUEST_CHANGES` for blocking issues; `APPROVE` (with `Minor notes:`; `APPROVED` comment fallback only if GitHub refuses formal review). Post nothing and never approve while CI is red or pending (a `COMMENT` ends the round), and never merge or push.

## Durable engineering harness

For persistent multi-role runs, use `python3 scripts/development_harness.py --help` and [.agents/skills/team-orchestration/SKILL.md](.agents/skills/team-orchestration/SKILL.md) (setup/recovery: [engineering-harness.md](apps/development-time/SitePulse/docs/engineering-process/engineering-harness.md)). Preserve user changes; start runs from an explicit committed revision. Model targets require live capabilities and configured eligibility; a plan alone does not execute agents.
