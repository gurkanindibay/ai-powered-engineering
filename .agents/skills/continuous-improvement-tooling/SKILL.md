---
name: continuous-improvement-tooling
description: >
  Evaluates, crystallizes, and registers reusable developer tools, inspection utilities, and
  verification scripts created during feature development or debugging so they can be reused
  across subsequent development iterations.
license: MIT
metadata:
  author: Antigravity
  version: "1.0.0"
---

# Continuous Improvement Tooling & Script Crystallization Skill

This skill governs the autonomous identification, packaging, and persistence of developer tools created during feature development, debugging, and verification.

---

## 1. Core Principle: The Tool Crystallization Imperative

During software engineering tasks, agents and engineers constantly create bespoke code snippets, database queries, API inspection routines, verification scripts, and multi-step diagnostic pipelines. 

**Rule of Thumb:**
If a custom script or diagnostic sequence took non-trivial effort to write, requires domain knowledge to execute, or will likely be needed again in subsequent iterations (for regression testing, state verification, or operational maintenance), **do not discard it as an ephemeral scratch script.** 

**Crystallize it into a reusable workspace tool.**

---

## 2. When to Crystallize a Script

Evaluate whether a script meets any of the following reusability triggers:

| Trigger | Example Use Case | Action Required |
| :--- | :--- | :--- |
| **State Inspection** | Checking active residents, occupancy status, dual-ledger dues, or database tables | Package into a query/inspect CLI (e.g. `db_verify.py`) |
| **Data Verification** | Asserting data integrity, orphan foreign keys, balance invariants | Build into a `--verify` integrity command |
| **API Workflow Automation** | Multi-step REST sequence (e.g., login -> accrual -> reconciliation -> receipt) | Script into an automation CLI with curl/requests |
| **Harness & Mock Seeding** | Generating deterministic test fixtures or resetting demo environments | Create a dedicated seed/reset script |
| **Log / Event Diagnostics** | Parsing container event logs, error traces, or memory metrics | Create a diagnostic collector tool |

---

## 3. Tool Quality & Architecture Standards

Every crystallized tool must satisfy the following architectural criteria:

1. **Python Over Bash (Workspace Rule #5):**
   - Author tools in Python (`python3`).
   - Use standard library modules (`argparse`, `json`, `subprocess`, `sys`, `pathlib`) or pre-approved workspace libraries to eliminate unneeded external dependencies.

2. **Standard CLI Interface (`argparse`):**
   - Implement clear positional commands and optional flags.
   - Always support `--help` (`-h`) describing usage and subcommands.

3. **Dual Output Modes (Human & Machine Readable):**
   - **Default:** Clean, human-readable tabular or formatted output for developer/agent chat inspection.
   - **`--json` / `query-json`:** Machine-readable JSON output for automated test assertions, piping, or tool chaining.

4. **Robust Exit Codes & Error Handling:**
   - Exit `0` on success.
   - Exit non-zero on failure with concise, actionable error messages sent to `stderr`.
   - Never print raw stack traces unless `--debug` is explicitly passed.

5. **Cross-Platform & Container Compatibility:**
   - Detect running container engines (`docker`, `sudo docker`, or local fallback).
   - Read connection parameters from environment variables with sensible local defaults.

---

## 4. Packaging & Discovery Workflow

When creating a new reusable tool:

1. **Place in Project Tooling Directory:**
   - Put project-specific tools in `apps/<paradigm>/<Project>/scripts/` (e.g., `apps/development-time/SitePulse/scripts/db_verify.py`).
   - Create a root-level symlink in `scripts/` if it serves the general development workflow (e.g., `scripts/db_verify.py -> apps/...`).
   - Ensure execution permissions: `chmod +x <path_to_script>`.

2. **Register in `skills.md` (Workspace Root):**
   - Add the tool's name, purpose, command syntax, and sample usage to [skills.md](file:///skills.md).

3. **Create or Update Skill Definition:**
   - If the tool addresses a distinct functional domain (e.g., database verification, bank file testing), create or update its dedicated skill in `.agents/skills/<skill-name>/SKILL.md`.

4. **Reference in Workspace Directives (`AGENTS.md`):**
   - Ensure the workspace rules reference the capability so subsequent agent turns prioritize using the tool rather than reinventing the wheel.

---

## 5. Continuous Improvement Execution Checklist

When developing any feature:

- [ ] **Step 1 - Notice Repetitive Need:** Did I write a 3+ line bash command or ad-hoc query more than once?
- [ ] **Step 2 - Crystallize:** Extract the logic into a structured Python script under `scripts/`.
- [ ] **Step 3 - Add CLI Flags:** Support subcommand dispatch, `--help`, and `--json`.
- [ ] **Step 4 - Test Execution:** Run the script locally and verify both table and JSON outputs.
- [ ] **Step 5 - Register Skill:** Update `skills.md` and create/update `.agents/skills/<skill-name>/SKILL.md`.
- [ ] **Step 6 - Reuse in Subsequent Tasks:** Call the tool in subsequent testing and verification steps.

---

## 6. Registered Tools

### Workspace issue triage

| Tool | Path | Use it for |
| :--- | :--- | :--- |
| `issue_grade.py` | `scripts/issue_grade.py` | Grade an issue with the explicit priority rubric; `--apply` updates the priority label and score marker; `--json` emits structured output |
| `issue_select.py` | `scripts/issue_select.py` | List open, unclaimed, unblocked issues by priority and recorded score; `--only-graded` omits issues awaiting triage; `--json` emits structured output |

The policy and selection procedure live in `.agents/rules/issue-priority.md` and are referenced from `AGENTS.md` rule 10.

### SitePulse tools

Use these before writing ad-hoc commands (details and examples in [skills.md](file:///skills.md)):

| Tool | Path | Use it for |
| :--- | :--- | :--- |
| `run_tests.py` | `apps/development-time/SitePulse/scripts/run_tests.py` | The full gate run before concluding any change; `--from-dev-container` loads local development DB settings without exposing credentials; `--summary` gives compact, agent-friendly output |
| `po_journey_run.py` | `apps/development-time/SitePulse/scripts/po_journey_run.py` | Lint journey charters, run a product-owner journey against the local PM Workbench, or rebuild its evidence report (`--json`) |
| `pm_workbench.py` | `apps/development-time/SitePulse/scripts/pm_workbench.py` | Manual and exploratory lane: one command starts PostgreSQL, the `e2e` backend, Flutter Web and the Workbench UI, seeds any `pm_scenarios` preset, and moves the deterministic clock (`up`, `down`, `serve`, `seed`, `clock`, `status`; `--help`, `--json`). Playbook: [PM_TEST_PLAYBOOK.md](../../../apps/development-time/SitePulse/docs/testing/PM_TEST_PLAYBOOK.md) |
| `pm_workbench_web.py` / `pm_workbench_ui.html` | `apps/development-time/SitePulse/scripts/` | Workbench Web UI on `:9095`: scenario gallery, cheat sheet generated from `pm_scenarios`, Time Machine, companion bank/import files, ledger-health scorecard and redacted bug-bundle export |
| `pm_ledger_health.py` | `apps/development-time/SitePulse/scripts/pm_ledger_health.py` | Scores a seeded site against ledger invariants I1–I12 (`check --site-id N [--json]`); the five automated ones run site SQL, the seven journey-only ones report `MANUAL` with the covering suite. `bundle` writes the redacted Markdown bug report |
| `pm_scenarios` | `apps/development-time/SitePulse/scripts/pm_scenarios/` | The one preset catalogue (`REFERENCE_CLOCKS`, `EXPECTED_TOTALS`, `EXPECTED_UNIT_BALANCES`, `PM_CHECKLISTS`, `PERSONAS`) shared by the E2E seeder, the workbench CLI and the UI, so manual cheat sheets and automated expectations cannot drift |
| `test_strategy_scan.py` | `apps/development-time/SitePulse/scripts/test_strategy_scan.py` | Quarterly re-scan for the [test strategy](../../../apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md): how each test runs in CI, shortcut flags, and scenarios covered only on paper; `--json` summary, `--output` full rows |
| `validate_rust_acceptance_ids.py` | `apps/development-time/SitePulse/scripts/validate_rust_acceptance_ids.py` | Compare every `rust:lib::…` task-DAG acceptance ID with `cargo nextest list --lib --message-format json`; reports missing and ignored tests, with `--json`; run in the Rust CI job after its test gate to reuse compiled test binaries |
| `test_quality_lint.py` | `apps/development-time/SitePulse/scripts/test_quality_lint.py` | Ratchets weak assertions, unwrap-only/weak-only tests, wait-only GUI tests, fixed sleeps, test environment mutations and backend `Utc::now()` reads; tracks tests with more than three scenario claims in `test_quality_baseline.json` (gate `test-quality-lint`) |
| `test_layers.py` | `apps/development-time/SitePulse/scripts/test_layers.py` | Classifies `e2e/tests` into gui/api/math/cargo layers (`@pytest.mark.layer`), aggregates per-layer test counts for the CI report and Pages dashboard, and `--check` rejects contradicting labels and duplicate `module::test` keys (gate `test-layers-lint`) |
| `e2e_shard.py` | `apps/development-time/SitePulse/scripts/e2e_shard.py` | Duration-balanced sharding of the GUI suite on recorded and CI-fed JUnit durations; `plan --shards N` shows expected shard times, `ingest-junit` updates the cacheable duration store, and `gui_e2e.py run --shard I/N` loads the planner as a pytest plugin |
| `ci_e2e_plan.py` | `apps/development-time/SitePulse/scripts/ci_e2e_plan.py` | Computes GitHub Actions E2E lane selection from `feature_traceability.py affected`: docs-only PR skip, targeted smoke/core plus impacted epics, full suite for shared changes and master; supports `--help`, `--json`, and GitHub output |
| `api_system_check.py` | `apps/development-time/SitePulse/scripts/api_system_check.py` | HTTP auth, tenancy, webhook, concurrency, restart, match-all-in-place, payer identity, site purge, per-debtor virman, reversal, scoped webhook claims, receipt issuer snapshot, aging snapshot, ledger drift, session rotation/revocation, transactional audit failure, audit RLS, scoped review, support approval, archived identity reuse without restart, atomic invitation, provider payment, household persistence/rollback and budget checks against a real DB, with ledger invariants checked after each scenario |

| `schema_integrity_check.py` | `apps/development-time/SitePulse/scripts/schema_integrity_check.py` | Migration and seed replay (including repeated loads and archived-identity reuse), constraint tests (incl. the V16 append-only payment ledger and the V17 reversal / webhook-claim / issuer / status rules) and the upgrade test |
| `gui_e2e.py` | `apps/development-time/SitePulse/scripts/gui_e2e.py` | Playwright GUI suite in a real browser against an isolated stack (`serve` mode for writing tests); source/API-origin fingerprint prevents stale bundle reuse and resets preserve append-only audit evidence |
| `testid_lint.py` | `apps/development-time/SitePulse/scripts/testid_lint.py` | Every widget `Key` has a matching GUI `testId` (gate `testid-lint`) |
| `ui_style_lint.py` | `apps/development-time/SitePulse/scripts/ui_style_lint.py` | Design-system rules: 12 px floor, `MoneyFormatter` for amounts, no emoji icons, no popups/partial sheets (`no-popup`); ratchet on literal font sizes and colours (gate `ui-style-lint`) |
| `ux_usability_audit.py` | `apps/development-time/SitePulse/scripts/ux_usability_audit.py` | Static UX & usability scorecard (`UX-01`–`UX-11`): contrast fills, tooltips, `<48 dp` targets, form usability, legacy snackbars, `.withOpacity`, icon mix, overflow-risk rows, jargon copy, unguarded dev controls; `--json`, `--markdown`, `--check --baseline`. Pairs with `flutter/test/support/ux_audit_harness.dart` and `e2e/nightly/test_ux_usability.py` |
| `flutter_reuse_inventory.py` | `apps/development-time/SitePulse/scripts/flutter_reuse_inventory.py` | Flutter reuse inventory (token adoption, shared-widget usage) and guard rules: no raw clipboard writes, `Decimal.tryParse` in UI, JSON Decimal fallbacks, hand-rolled amount normalisation, raw `FilterChip`, hand-built `SpSelectionPage` or direct `SnackBar` (gate `flutter-reuse`). Catalogue: `.agents/skills/flutter-reusable-components/SKILL.md` |
| `architecture_fitness_lint.py` | `apps/development-time/SitePulse/scripts/architecture_fitness_lint.py` | Full-stack static architecture fitness tests for both Rust (`backend/src`) and Flutter (`flutter/lib`): hard rules (`be-domain-purity`, `be-service-no-transport`, `fe-design-system-purity`, `fe-domain-no-ui`, `fe-no-dart-import-cycles`, `fe-ui-no-raw-http`) plus 10 ratchet baselines in `architecture_fitness_baseline.json` (`--json`, `--details`, `--update-baseline`). Standard: `docs/standards/ARCHITECTURE_STANDARDS.md`; skills: `sitepulse-flutter-architecture`, `architecture-fitness-testing` |
| `openapi_flutter_contract.py` | `apps/development-time/SitePulse/scripts/openapi_flutter_contract.py` | Checks every literal Flutter `/api/v1/...` route against `docs/api/openapi.json` (gate `openapi-flutter-contract`); supports `--help`, `--json`, and `--check` |
| `gui_traceability.py` | `apps/development-time/SitePulse/scripts/gui_traceability.py` | Story → GUI scenario → test status; refreshes the section in `COMPLETION_STATUS.md` |
| `feature_traceability.py` | `apps/development-time/SitePulse/scripts/feature_traceability.py` | Epic → story → Gherkin scenario (`.specify/features`) → execution status per scenario and step, with the run history and per-task reports under `.specify/executions` (`check` is gate `feature-traceability`, `check --require-run` gate `test-run-recorded`, switched by `.specify/executions/settings.json`; `record`, `task-report`, `runs`, `report`, `history`, `html` dashboard) |
| `ci_test_report.py` | `apps/development-time/SitePulse/scripts/ci_test_report.py` | Merges CI e2e shard artifacts into one report (markdown, HTML dashboard, stats in the job summary); CI uploads it as artifact `e2e-test-report` |
| `ci_record_task_evidence.py` | `apps/development-time/SitePulse/scripts/ci_record_task_evidence.py` | Records the task DAG from matching CI gate, named-test and browser evidence artifacts |
| `ci_scenario_evidence.py` | `apps/development-time/SitePulse/scripts/ci_scenario_evidence.py` | Joins stable scenario links to named CI cases across test lanes; emits passing, failing, skipped, scheduled, planned and unresolved evidence in JSON/Markdown |
| `serenity_report.py` | `apps/development-time/SitePulse/scripts/serenity_report.py` | Converts the CI test report artifact into Serenity BDD outcomes, one per catalogue scenario |
| `cucumber_pilot_report.py` | `apps/development-time/SitePulse/scripts/cucumber_pilot_report.py` | Reconciles the five on-demand Cucumber pilot cases against native JUnit counts, then emits only allowlisted case IDs, static labels, outcomes, durations, comparison markers, and Actions run metadata; raw examples, steps, errors, and JUnit fields are omitted |
| `ci_case_results.py` / `ci_suite_collection.py` | `apps/development-time/SitePulse/scripts/` | Expected SitePulse CI suites, native test-result adapters, attempt-aware artifact selection, count parity checks, and machine-readable per-case collection for `ci_test_report.py`; `unittest_json_runner.py` retains unittest discovery while exporting cases |
| `mutation_scenarios.py` | `apps/development-time/SitePulse/scripts/mutation_scenarios.py` | Hand-designed mutation scenarios (`harness/mutation/scenarios.toml`) that plant one realistic bug each and report whether the suites kill it (`list`, `validate` drift check, `baseline`, `run` with mutation score, `restore`, `--changed` change-aware runs, `--strict` non-zero exit, `--root` for catalogues outside SitePulse such as `config/engineering-harness/mutation-scenarios.toml`) |
| `ci_mutation_report.py` | `apps/development-time/SitePulse/scripts/ci_mutation_report.py` | Aggregates individual layer mutation reports from scheduled CI into a consolidated Markdown summary for `$GITHUB_STEP_SUMMARY` and JSON artifact |
| `pages_site.py` | `apps/development-time/SitePulse/scripts/pages_site.py` | Stages the reviewed GitHub Pages report archive and checks its routes and deployment identity |
| `pages_archive.py` | `apps/development-time/SitePulse/scripts/pages_archive.py` | Restores the Pages archive and publishes it to `gh-pages-archive` as one replaced commit, so branch history does not grow |
| `product_status.py` | `apps/development-time/SitePulse/scripts/product_status.py` | Product status of the test report: coverage per epic (passing, failing, automated without a CI result, planned), trends of stories/scenarios/automation from git and the published runs, recent additions; the `gh-pages` site's `index.html` |
| `rust_standards_lint.py` | `apps/development-time/SitePulse/scripts/rust_standards_lint.py` | Rust standards §10–16: domain purity, layering, no inline email/Turkish-fold/IBAN rules, static regexes, explicit rounding, no floats, hashing only in `domain::fingerprint`, English identifiers; ratchet on unwrap/expect/String errors/pool branches/unformatted files (gate `rust-standards-lint`) |
| `memory_persistence_lint.py` | `apps/development-time/SitePulse/scripts/memory_persistence_lint.py` | Catching discarded database results |
| `tenant_isolation_lint.py` | `apps/development-time/SitePulse/scripts/tenant_isolation_lint.py` | Multi-tenant guardrails: handlers pin `site_id` through `TenantScope`, path object ids are ownership-checked, no guessed tenants, service transactions call `tx_bind_tenant`, every tenant-keyed table has row-level security (gate `tenant-lint`) |
| `tenant_operation_inventory.py` | `apps/development-time/SitePulse/scripts/tenant_operation_inventory.py` | Validates that generated OpenAPI operations match registered Rust routes and have an explicit tenant-applicability classification. Checks that runtime test references exist; `--require-runtime-evidence` also requires one for every tenant-applicable operation. It does not run those tests. |
| `lock_scope_lint.py` | `apps/development-time/SitePulse/scripts/lock_scope_lint.py` | No guard on the global `AppState` lock held across database/network I/O (gate `lock-lint`) |
| `person_scope_lint.py` | `apps/development-time/SitePulse/scripts/person_scope_lint.py` | RLS-exempt identity tables (`users`, `user_site_roles`, `persons`): every query states a site key or `// person-scope: site\|person\|identity\|platform` (gate `person-scope-lint`) |
| `security_lint.py` | `apps/development-time/SitePulse/scripts/security_lint.py` | Static security guardrails (gate `security-lint`): tracked credential files, hard-coded secrets, workflow permissions and untrusted input, unpinned images, reviewed public routes, guarded development routes, permissive CORS, weak crypto, client token storage, unsafe Python, error-leak ratchet (`security_lint_baseline.json`) |
| `dependency_audit.py` | `apps/development-time/SitePulse/scripts/dependency_audit.py` | Audits `Cargo.lock` and `pubspec.lock` against OSV advisories; allowlist with expiry (`dependency_audit_allowlist.json`); workflow `Security audit` |
| `db_verify.py` | `apps/development-time/SitePulse/scripts/db_verify.py` | Inspecting and auditing a database (parameterised; non-zero exit on issues) |
| `token_guard.py` | `scripts/token_guard.py` | Claude Code hook (`.claude/settings.json`) that denies context-flooding calls (large `cat`/`Read`, `ls -R`, unfiltered `find`, full-size screenshots), warns on oversized Bash output, and (Phase 4) enforces the 80% context / 85% quota checkpoint gate from session leases |
| `issue_claim.py` | `scripts/issue_claim.py` | Claim/release/inspect issues, `mark-review-skip` to label an existing issue or PR, and `sync` labels to `--pr`; enforce worktree/PR/single-task guards, and run `doctor [--json]` to detect orphaned dirty worktrees, un-PR'd branches, and stale claims |
| `agent_names.py` | `scripts/agent_names.py` | Readable agent names bound to models (`config/agent-names.json`): `reserve`, `release`, `list` (who works on what), `roster`; `issue_claim.py claim` uses it for the `agent:<name>` label; `--json` |
| `cleanup_unused_worktrees.py` | `scripts/cleanup_unused_worktrees.py` | Removes linked worktrees that are unlocked, idle, unused and clean, with a merged or closed PR and no open one; dry run unless `--apply`; `--json` |
| `agent_usage_collector.py` | `scripts/agent_usage_collector.py` | Token usage and quota of Claude Code, Codex, Copilot, DeepSeek and Antigravity on this machine, published to a secret gist for the Agent Monitor Android app (`apps/agent-monitor`) |
| `cargo_target_pool.py` | `scripts/cargo_target_pool.py` | Pool of leased Cargo target-dir slots so parallel agent worktrees share bounded, warm build output (`run -- <cmd>`), plus `measure`, `status`, `sweep`, `watchdog` (free-space guard) and `clean-worktree` |
| `cargo_target_benchmark.py` | `scripts/cargo_target_benchmark.py` | Compare SitePulse Cargo profiles, record sampled allocation peaks on leased slots, and verify warm cache reuse across source trees |
| `pr_review_watch.py` | `scripts/pr_review_watch.py` | GitHub webhook or quiet `gh` watcher for reviewer and author sessions. Reviewer uses `--seen` and `--seen-activity`; author uses `--author-pr N --snapshot` and `--after FILE`. Supports `--json` and `--timeout`. |
| `pr_review_queue.py` | `scripts/pr_review_queue.py` | Reviewer's one-shot check: lists PRs the author sent for review that the bot has not answered (not draft, CI finished) with the reason (`new`, `new_head`, `requested`, `unfinished`); `--any-change` ignores review rounds; `--json` for all buckets |
| `review_bot.py` | `scripts/review_bot.py` | Post PR reviews (approve / request changes / comment) as the `local-reviewer-agent` GitHub App, pinned to the reviewed head SHA; config from the untracked `.env` (`REVIEW_BOT_*`) |
| `webkit_load_soak.py` | `apps/development-time/SitePulse/scripts/webkit_load_soak.py` | Loads the web bundle hundreds of times in Playwright WebKit and counts CanvasKit errors and renderer deaths (`--web DIR --docker`, `--env KEY=VAL`, `--json`); re-check the WebKit launch workarounds on Playwright or Flutter upgrades |
| `harness_cli.py` | `apps/development-time/SitePulse/harness/harness_cli.py` | Task-scoped verification and evidence (`--record` in CI only) |
| `hash-password` | `apps/development-time/SitePulse/backend/src/bin/hash_password.rs` | argon2id hashes for seeds and resets |
| `token_tracker.py` | `scripts/token_tracker.py` | Cross-provider token & quota consumption tracker (Claude, Codex, Gemini, Copilot, T3) with SQLite WAL ledger, Decimal money, rolling-window health, reports, and budget gates (`ingest`, `record`, `health`, `report`, `budget-check`; `--help`, `--json`) |
| `handover.py` | `scripts/handover.py` | Canonical provider-neutral handover envelopes (`<= 64 KiB`, checksum, protected-path exclusion) plus deterministic 0-token WIP capture: `capture`, `validate`, `render` (collapsed PR comment) and `export-t3` (candidate export after `task_cancel`); pairs with `issue_claim.py transfer` and `t3.py`'s `handover_requested` status |
| `harness_coordinator.py` | `scripts/harness_coordinator.py` | Phase-4 0-token Tier-1 coordinator: session lease heartbeats, deterministic provider selection with risk-floor preservation, atomic claim transfer, three-transport dispatch (T3 payload after `task_cancel`, headless CLI with 429 capture, IDE pickup brief), Layer-3 watchdog recovery that never deletes worktrees, and selective reviewer escalation (`heartbeat`, `status`, `handover`, `serve`, `recover`, `provider-failed`, `simulate`; `--help`, `--json`, `--dry-run`) |
| `pr_merge_coordinator.py` | `scripts/pr_merge_coordinator.py` | Reconciles claimed GitHub PRs independently of author-session lifetime; requires a current-head approval from `PR_MERGE_COORDINATOR_APPROVER_LOGINS` (defaults to `local-reviewer-agent[bot]`), at least one reported check with all checks green and mergeability (no-check PRs remain ineligible); pins merge to the checked head SHA; per-PR and PR-list failures are reported without stopping persistent reconciliation; dry-run by default (`harness_coordinator.py pr-merge once` and both managed launchers); `--apply` only mutates with explicit command opt-in plus `PR_MERGE_COORDINATOR_CONFIRM=I_UNDERSTAND_MERGE` and the PR number in `PR_MERGE_COORDINATOR_ALLOW_PR_NUMBERS` (comma-separated); `serve` runs persistent reconciliation; `harness_stack up` starts it in dry-run mode and `harness_coordinator serve` recovers unexpected exits; Cockpit Service controls provide start/stop/restart |
| `ci_watchdog.py` | `scripts/ci_watchdog.py` | Detects unchanged GitHub Actions steps in current SitePulse PR runs. Rechecks the head and attempt before cancelling a workflow whose only remaining job is stalled. Stores cancellation intent and reruns that job and its downstream dependencies once after cancellation settles. CLI is read-only by default (`--pr 746 --json`); `--apply` requires Actions write access and uses the same state file as coordinator scans. |
| `harness_console.py` | `scripts/harness_console.py` | Phase-5 Unified Local Control Console (loopback-only `127.0.0.1` web dashboard + SSE stream + synchronized `--json` CLI) wired to an append-only SQLite WAL command queue (`.agents/local/harness_console.sqlite3`), `token_tracker`, `runs.sqlite3`, `leases`, and `harness_coordinator.py` (`serve`, `status`, `tail`, `timeline`, `commands`, `dispatch`, `pause`, `resume`, `kill`, `steer`, `handover`, `pin`, `unpin`, `takeover`, `set-budget`, `mark-status`, `set-gate`, `approve`, `pickups`) |
| `harness_stack.py` | `scripts/harness_stack.py` | Lifecycle supervisor for the local Engineering Harness stack: ingests token telemetry, starts and monitors Console, Coordinator, Review Dispatcher and PR Merge Coordinator workers, and manages whole-stack or per-service lifecycle and redacted logs (`up`, `down`, `status`, `logs`, `restart`; `--help`, `--json`, `--open`); `watch` is the watchdog that polls every 30 s and starts any service that is down (user service: `deploy/systemd/harness-watchdog.service`, `Restart=always`) |
| `h` | `h` | Phone-friendly harness shortcuts: `./h s` shows console/coordinator/review status, `./h rr` restarts the review dispatcher through the console's audited control endpoint, and `./h up` starts the stack; supports `--json` for status/actions |
| `harness_mcp.py` | `scripts/harness_mcp.py` | Phase-5 stdio JSON-RPC 2.0 MCP adapter wrapping `harness_console`'s SQLite command queue and harness lifecycle (`dispatch_task`, `steer_task`, `handover_task`, `pause_task`, `kill_task`, `get_status`, `list_pickups`, `harness`) for Claude/Codex/Copilot/T3 Desktop and Antigravity IDE; lifecycle control requires local `HARNESS_ALLOW_LIFECYCLE_CONTROL=1` (also `true`/`yes`/`on`), while status/stats remain read-only; lifecycle attempts are hash-chain audited with actor, transport and outcome acknowledgment |
| `harness_mcp_register.py` | `scripts/harness_mcp_register.py` | Idempotent registrar for the harness MCP server in Claude Code (`claude mcp add --scope user`), Codex (`~/.codex/config.toml` managed block) and Antigravity (`~/.gemini/config/mcp_config.json`); T3 Code inherits Claude/Codex. `register`/`check`/`remove`, `--client`, `--json`; lifecycle control is on by default (sets `HARNESS_ALLOW_LIFECYCLE_CONTROL=1`; `--no-lifecycle` registers read-only); backs each config up once |
| `/harness` skill | `.agents/skills/harness`, `.claude/skills/harness`, `.github/skills/harness` | Cross-client command to inspect status/stats or start/stop/restart the local harness; uses MCP when available and CLI otherwise; lifecycle actions require local opt-in |
| `ci_report.py` | `scripts/engineering_harness/ci_report.py` | Runs the existing harness unittest and fixture suites, records case outcomes and run/catalogue provenance, reconciles acceptance evidence, and emits the CI summary plus versioned Actions artifact (`run`, `check`; `--help`, `--json`) |
| `harness_pages.py` | `scripts/engineering_harness/harness_pages.py` | Projects validated structured harness evidence into public-safe latest/history/per-run Pages routes; handles retries, stale/out-of-order reports and missing artifacts, verifies staged/remote routes, and scans the full staged site for private diagnostics (`build`, `record-missing`, `verify`, `verify-remote`, `mark-master`, `placeholder`; `--help`, `--json`) |
| `agent_notify.py` | `scripts/agent_notify.py` | Cross-agent shared notice board (`.agents/local/agent-notices.json`) and peer lookup for broadcasting shared `origin/master`, CI, or infra blockers (`post`, `list`, `resolve`, `peers`; `--help`, `--json`) |

| `new_migration.py` | `apps/development-time/SitePulse/scripts/new_migration.py` | Creates a SitePulse SQL migration named with a UTC timestamp so parallel branches cannot pick the same number (`<name>`, `--json`, `--help`) |

## Registered workspace orchestration tool

`python3 scripts/development_harness.py --help` provides durable run planning/execution (Docker gateway workers or T3 child sessions via `t3-dispatch`/`t3-submit`), candidate-bound evidence, cancellation/recovery and evaluation. Reuse it instead of scratch orchestration scripts. Guide: [apps/development-time/SitePulse/docs/engineering-process/engineering-harness.md](../../../apps/development-time/SitePulse/docs/engineering-process/engineering-harness.md); role workflow: [team-orchestration](../team-orchestration/SKILL.md). Registration and examples: `skills.md` section 6.

## Registered agentic journey session tool

`python3 apps/development-time/SitePulse/scripts/po_journey_session.py --help` runs an isolated stack and a persistent browser per tester for agent-driven journey testing. Reuse it instead of scratch browser or server scripts. Protocol: [agentic-journey-testing](../../rules/agentic-journey-testing.md).

`python3 apps/development-time/SitePulse/scripts/po_journey_catalog.py --help` keeps the journey catalogue and run results (`new-run`, `record`, `due`, `compare`, `lint`). Do not edit `JOURNEY_PLAN.md` or `HISTORY.md` by hand.
