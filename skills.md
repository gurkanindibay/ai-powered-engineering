# Workspace Skills Registry

This document lists the available skills and custom tools available to AI agents in this workspace.

---

## 1. Database Verification & Inspection Tool (`database-verification`)

- **Skill Definition:** [.agents/skills/database-verification/SKILL.md](file:///.agents/skills/database-verification/SKILL.md)
- **Executable Script:** [apps/development-time/SitePulse/scripts/db_verify.py](file:///apps/development-time/SitePulse/scripts/db_verify.py) (symlinked to `scripts/db_verify.py`)
- **Purpose:** Direct PostgreSQL database access, data verification, schema inspection, and data integrity validation for the SitePulse platform (authored in Python for robust parsing and type handling).

### Capabilities:
- **`query <SQL>`**: Run arbitrary SQL query with formatted tabular output.
- **`query-json <SQL>`**: Run SQL query and return aggregated JSON array for automated assertions.
- **`tables`**: List all database tables, column counts, and live row counts.
- **`inspect <table_name>`**: Display column definitions, types, nullability, defaults, and 5 sample rows.
- **`residents [site_id]`**: Directory of all persons, units, owners, and tenants with active status and contact info.
- **`verify [site_id]`**: Full integrity report:
  1. Core entity counts (`sites`, `blocks`, `units`, `persons`, `users`, `dues_periods`, `dues_liabilities`, `collection_transactions`).
  2. Financial balances (total accrued, paid, delay penalties, status breakdowns).
  3. Orphan detection (orphaned units, orphaned dues, orphaned members).
  4. Virtual IBAN allocations per unit.

### Quick Usage Examples:
```bash
# Query any table
./scripts/db_verify.py query "SELECT id, full_name, email, person_type FROM persons;"

# Return JSON for automated checks
./scripts/db_verify.py query-json "SELECT * FROM units WHERE site_id = 1;"

# Inspect schema and sample data of a table
./scripts/db_verify.py inspect dues_liabilities

# Check all residents & owners of Site 1
./scripts/db_verify.py residents 1

# Run full health & integrity verification
./scripts/db_verify.py verify 1
```

---

## 1b. Schema Integrity Gate (`schema_integrity_check.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/schema_integrity_check.py](file:///apps/development-time/SitePulse/scripts/schema_integrity_check.py) (symlinked to `scripts/schema_integrity_check.py`)
- **Purpose:** `backend/migrations/V*.sql` is the only schema source (applied by the backend's migration runner, `backend/src/migrations.rs`). The gate replays the migrations into a throwaway database and proves the constraints reject bad data, then runs an **upgrade test**: V1–V7, V7-era rows, then V8 onwards, asserting the rows survive, backfills run, every constraint is validated and the upgraded schema equals a fresh install.

### Capabilities:
- **Negative cases:** domains and vocabularies, FKs (phantom unit/site), ledgers RESTRICT unit deletion, paid-amount invariants, case-insensitive e-mail uniqueness, receipt sequence uniqueness, IBAN format, one active bank account per site.
- **Negative cases (V16 payment ledger):** receipts, allocations, advance ledger and idempotency keys are append-only; a `SETTLED` entry needs a receipt; one entry per receipt; entry amount/unit/channel/date are immutable; only `UNMATCHED -> SETTLED` (with receipt) and `SETTLED -> REVERSED` transitions; penalty accrual date not before the due date.
- **Negative cases (V17 / SPEC-006):** a reversal receipt names its original and a receipt is reversed at most once; a contra entry needs a reason and its reversal columns are immutable; `SETTLED -> REVERSED` needs a contra entry; a receipt with advance names the advance debtor; site tax id is 10/11 digits; one webhook claim per (bank account, transaction) and the payload hash is SHA-256 hex; one English reconciliation vocabulary; a bank account with statement history cannot be deleted; `PAID` iff fully paid; `payer_role` has no default.
- **Positive cases:** national ids never stored in clear text, unit owner follows the ownership history, an `UNMATCHED` entry settles in place, payer identity resolves from the ownership history, the purge switch lifts the ledger guard for one transaction only, a full SQL reversal keeps the drift views clean, TAH and IAD series number independently, the same transaction id is accepted for another account/site, `v_dues_effective_status` derives `OVERDUE`, `v_integrity_violations` empty on seed data.
- **Seed replay:** repeated seed loads preserve identity IDs (including mixed-case emails); archived sites/people and inactive users with reused slugs/emails remain unchanged, with no active links to archived people. Runs in rolled-back transactions on scratch databases named per process, allowing concurrent gate runs.
- **Upgrade path:** existing rows survive V8+ (incl. legacy `IDEMPOTENCY:<key>` receipt references copied into `payment_idempotency_keys` and PascalCase reconciliation statuses translated); the upgraded schema has no drift from a fresh install.

### Quick Usage Examples:
```bash
./scripts/schema_integrity_check.py          # human-readable
./scripts/schema_integrity_check.py --json   # CI
```

Released migrations are append-only: add `V<n+1>__name.sql` and register it in `backend/src/migrations.rs` (a unit test fails if a file is not registered). Seeds live in `backend/db/seed/`.

---

## 1c. Database Schema Designer (`database-schema-designer`)

- **Skill Definition:** [.agents/skills/database-schema-designer/SKILL.md](file:///.agents/skills/database-schema-designer/SKILL.md)
- **Source:** [OneWave-AI/claude-skills](https://github.com/OneWave-AI/claude-skills/tree/main/database-schema-designer)
- **Purpose:** Designs relational and document database schemas from requirements or application specifications — tables, keys, relationships, constraints, indexes derived from real query patterns, ERDs, and reversible migration scripts, with PostgreSQL (including Supabase), MySQL, SQLite, and MongoDB supported.
- **Key References:**
  - [PostgreSQL Patterns & Idioms](file:///.agents/skills/database-schema-designer/references/postgres.md)
  - [Schema Templates & Worked Examples](file:///.agents/skills/database-schema-designer/references/schema-templates.md)
  - [Output Format Guidelines](file:///.agents/skills/database-schema-designer/references/output-format.md)
  - [Other Engines (MySQL, SQLite, MongoDB)](file:///.agents/skills/database-schema-designer/references/other-engines.md)
- **SitePulse / Workspace Integration:**
  - Complements `schema_integrity_check.py` and `db_verify.py` by ensuring all newly authored migrations strictly adhere to 3NF normalization, explicit foreign key cascades/restrictions, numeric monetary fields (`NUMERIC(15,2)` / `rust_decimal`), case-insensitive uniqueness, tenant scoping (`site_id`), and query-driven partial indexes.

---

## 2. Rust Engineering Skills & Standards (`rust-skills`)

- **Skill Definition:** [.agents/skills/rust-skills/SKILL.md](file:///.agents/skills/rust-skills/SKILL.md)
- **Authoritative Standards Document:** [apps/development-time/SitePulse/docs/standards/RUST_STANDARDS.md](file:///apps/development-time/SitePulse/docs/standards/RUST_STANDARDS.md)
- **Rule Directives:** [.agents/rules/rust-standards.md](file:///.agents/rules/rust-standards.md)
- **Purpose:** 265 coding rules across 26 categories ([leonardomso/rust-skills](https://github.com/leonardomso/rust-skills)) covering ownership, error handling, async patterns, concurrency, memory optimization, and numeric precision (`rust_decimal`).
- **Agent Bindings:** Formally bound to **Architect Agent** (contracts, DTOs, migrations, concurrency models) and **Developer Agent** (synthesis, zero-clippy, zero-unwrap, persistence safety).

### 2a. SitePulse Rust Backend Workflow (`sitepulse-rust-backend`)

- **Skill Definition:** [.agents/skills/sitepulse-rust-backend/SKILL.md](file:///.agents/skills/sitepulse-rust-backend/SKILL.md)
- **Purpose:** How to apply `apps/development-time/SitePulse/docs/standards/RUST_STANDARDS.md` sections 10–16 in the backend. Covers where new code goes (`src/domain/` vs services vs db vs handlers), which shared primitives to reuse (`apportion`, `fold_turkish`, `TrIban`, `NormalizedEmail`, `fingerprint`, `ParseReport`), recipes for domain primitives, persisted contracts, money, external input and multi-tenant state, test conventions, verification commands, and a review checklist.

### 2b. Rust Standards Lint (`rust_standards_lint.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/rust_standards_lint.py](file:///apps/development-time/SitePulse/scripts/rust_standards_lint.py) (symlinked to `scripts/rust_standards_lint.py`)
- **Purpose:** Mechanically enforces `apps/development-time/SitePulse/docs/standards/RUST_STANDARDS.md` sections 10–16 on `backend/src`.
  - **Hard rules** fail on any hit: `domain-purity` (no Axum/PostgreSQL/AppState/env in `src/domain/`), `layering` (only handlers/app/main import `crate::handlers`), `inline-email`, `inline-turkish-fold`, `inline-iban-check`, `regex-per-call`, `implicit-rounding` (`round_dp(..)`), `float-money`, `ad-hoc-hash` (SHA-256/HMAC outside `domain::fingerprint`), `non-english-identifier`, and `domain-unformatted`.
  - **Ratchet rules** count `unwrap`, `expect`, `string-error` (`Result<_, String>` in services), `pool-branch` and `unformatted-file`. These counts in `scripts/rust_standards_baseline.json` may only go down.
  - Comments, string/char literals and `#[cfg(test)]` modules are ignored. Run against the baseline commit, it reports all 75 issues fixed by the reusability work.
  - Gate `rust-standards-lint` in `run_tests.py`. Self-tests are in `harness/tests/test_rust_standards_lint.py`.

### Quick Usage Examples:
```bash
./scripts/rust_standards_lint.py                    # human-readable, exit 1 on findings
./scripts/rust_standards_lint.py --json             # CI / harness gate
./scripts/rust_standards_lint.py --no-fmt           # skip rustfmt-based rules (no cargo)
./scripts/rust_standards_lint.py --update-baseline  # lower the ratchet after paying down debt
```

---

## 3. Flutter & Dart Development Skills

- [dart-build-cli-app](file:///.agents/skills/dart-build-cli-app/SKILL.md): Dart CLI structure, argument parsing, and process control.
- [dart-add-unit-test](file:///.agents/skills/dart-add-unit-test/SKILL.md): Writing unit tests with `package:test`.
- [flutter-add-widget-test](file:///.agents/skills/flutter-add-widget-test/SKILL.md): Component-level UI tests with `WidgetTester`.
- [flutter-add-integration-test](file:///.agents/skills/flutter-add-integration-test/SKILL.md): Flutter Driver & end-to-end integration flows.
- [flutter-build-responsive-layout](file:///.agents/skills/flutter-build-responsive-layout/SKILL.md): Responsive UI layouts with `LayoutBuilder` and `MediaQuery`.
- [flutter-implement-json-serialization](file:///.agents/skills/flutter-implement-json-serialization/SKILL.md): JSON serialization models.
- [flutter-apply-architecture-best-practices](file:///.agents/skills/flutter-apply-architecture-best-practices/SKILL.md): Layered architecture (UI, Logic, Data).
- [dart-run-static-analysis](file:///.agents/skills/dart-run-static-analysis/SKILL.md): Static analysis and mechanical lint fixes.
- **[flutter-reusable-components](file:///.agents/skills/flutter-reusable-components/SKILL.md)**: SitePulse's shared Flutter component catalogue (`SpTone`, metrics, guidance cards, status badges, filter chips, `showSpSelection`, `SpMoneyFormField`/`MoneyInput`, `sp_clipboard.dart`, `ResidentSummary`, `readDecimal`, `BankFileParser`), when to promote a widget to a shared component, and the review checklist. Mandatory for SitePulse Flutter work through [.agents/rules/flutter-components.md](file:///.agents/rules/flutter-components.md); enforced by gate `flutter-reuse`.

---

## 4. Continuous Improvement & Tool Crystallization (`continuous-improvement-tooling`)

- **Skill Definition:** [.agents/skills/continuous-improvement-tooling/SKILL.md](file:///.agents/skills/continuous-improvement-tooling/SKILL.md)
- **Purpose:** Directs the agent to evaluate whether bespoke scripts, inspection routines, or verification procedures created during feature development or debugging have recurring value, and crystallize them into durable, well-documented Python CLI tools in `scripts/` for future iterations.

---

## 5. Persistence Lint (`memory_persistence_lint.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/memory_persistence_lint.py](file:///apps/development-time/SitePulse/scripts/memory_persistence_lint.py) (symlinked to `scripts/memory_persistence_lint.py`)
- **Purpose:** Fails when database results are discarded again: `let _ = <db call>`, `.await.ok();` on a DB call, `if let Ok(..) = client.query(..)`, `parse_id_to_i64(..).unwrap_or(n>0)`, or a missing `#![deny(unused_must_use)]` in `src/lib.rs`. (The original code had 215 such violations.)

### Quick Usage Examples:
```bash
./scripts/memory_persistence_lint.py
./scripts/memory_persistence_lint.py --json
```

## 5a. Multi-Tenant & Lock Guardrails (`tenant_isolation_lint.py`, `lock_scope_lint.py`)

- **Executable Scripts:** [apps/development-time/SitePulse/scripts/tenant_isolation_lint.py](file:///apps/development-time/SitePulse/scripts/tenant_isolation_lint.py), [apps/development-time/SitePulse/scripts/person_scope_lint.py](file:///apps/development-time/SitePulse/scripts/person_scope_lint.py) and [apps/development-time/SitePulse/scripts/lock_scope_lint.py](file:///apps/development-time/SitePulse/scripts/lock_scope_lint.py) (all symlinked into `scripts/`)
- **Purpose:** Keep one site's data out of another's reach and keep the shared state lock off I/O (`apps/development-time/SitePulse/docs/standards/RUST_STANDARDS.md` §15.4–15.11).
  - `tenant_isolation_lint.py` rules: `unscoped-site-input` (a handler takes a `site_id`-bearing Query/Json without `TenantScope`), `unscoped-object-path` (a route's path id is not middleware-attributable and the handler takes no scope, e.g. `/capital-projects/:id`; both `.route(..)` and table-style `post "/p" => handlers::x` routes are parsed, and an unparseable router fails the rule; an `AuthzContext` handler must call `ctx.require(..)`, pin via `TenantScope` or state `// tenant-scope: checked in <Service::fn>`), `guessed-tenant` (`unwrap_or_else(|| "1".to_string())`, hard-coded `"site-..."`), `unbound-tenant-transaction` (a service transaction without `tx_bind_tenant`), `rls-coverage` (a tenant-keyed table without `sp_enable_tenant_rls`). Run against the pre-guardrail commit it reports 83 findings (35 unscoped handlers, 7 object paths, 6 guessed tenants, 4 unbound transactions, 31 tables without RLS).
  - `person_scope_lint.py` audits the RLS-exempt identity tables (`users`, `user_site_roles`, `persons`, issue #535): every statement against them must carry a site key in its SQL or a `// person-scope: site|person|identity|platform` annotation naming why it is safe. It reports 120 identity query sites, 0 unscoped; the audit and the four scopes are recorded in `docs/database/tenant-fail-closed-plan.md`.
  - `lock_scope_lint.py` rules: `write-guard-across-io` / `read-guard-across-io` (an `inner` guard alive at a database, pool, HTTP or I/O-service `.await`; opt out with `// lock-scope: allow <reason>`). It matches a whole statement, so an `.await` on a continuation line is still found. It reported 16 sites in total (10 on the pre-guardrail commit, plus 6 that the line-based first version missed), all now fixed.
  - Gates `tenant-lint`, `person-scope-lint` and `lock-lint` in `run_tests.py`. Self-tests: `harness/tests/test_tenant_isolation_lint.py` and `harness/tests/test_person_scope_lint.py`.
  - `tenant_operation_inventory.py` checks every generated OpenAPI operation against the Rust route table and requires an explicit applicability classification. This inventory gate tracks completeness and checks that each `e2e/<file>.py::<test>` reference exists (`--require-runtime-evidence`, used by the nightly, also fails on an applicable operation without one), while nightly tenant fixtures provide runtime authorization evidence.
  - The database half of the guardrail is tested by `backend/tests/db_tenant_isolation_tests.rs` (gate `rust-db-test`, needs `DB_PASS`): RLS hides and refuses foreign rows in a bound transaction, GETs leave the ledger untouched, accrual offsets are booked with receipts and allocations, listings never cross sites, and ledger reads return 503 when PostgreSQL is gone.

### Quick Usage Examples:
```bash
./scripts/tenant_isolation_lint.py           # human-readable, exit 1 on findings
./scripts/tenant_isolation_lint.py --json    # gate tenant-lint
./scripts/person_scope_lint.py --json        # gate person-scope-lint
./scripts/lock_scope_lint.py --json          # gate lock-lint
./scripts/tenant_isolation_lint.py --backend /path/to/other/checkout/backend
(cd apps/development-time/SitePulse && python3 scripts/tenant_operation_inventory.py --require-runtime-evidence --json)
(cd apps/development-time/SitePulse/backend && DB_PASS=... cargo test --test db_tenant_isolation_tests -- --ignored --test-threads=1)
```

## 5b. API System Check (`api_system_check.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/api_system_check.py](file:///apps/development-time/SitePulse/scripts/api_system_check.py) (symlinked to `scripts/api_system_check.py`)
- **Purpose:** Creates a throwaway database, boots the real backend binary on a free port, seeds it, and checks over HTTP: every non-public route returns 401 without a token, forged tokens are rejected, cross-site resources return scoped 404, bank webhooks need a valid HMAC, 20 concurrent payments get unique receipt numbers, idempotent retries return the first receipt, receipts/inserts survive a backend restart, match-all settles an `UNMATCHED` entry in place (no duplicate ledger row), payments record the payer person on entry and receipt, the non-production site purge removes a site with ledger history atomically (SPEC-005 / V16); a tenant surplus is TENANT credit and a `TENANT -> OWNER` virman pays the owner's capital due (`tenant_surplus_virman`), a reversal issues an `IAD-` receipt with a contra entry, un-allocates, refunds advance, survives a restart and is idempotent (`reversal_restores_ledger`), webhook claims record account, receipt and payload hash and a reused id with other content is 409 (`webhook_claim_scoped`), the site tax id is validated and snapshotted on receipts (`issuer_snapshot_on_receipt`), the aging snapshot writes one row per unit/debtor per day (`debt_aging_snapshot_persisted`), and `v_integrity_violations` is empty afterwards (SPEC-006 / V17).

- **Additional payment coverage:** virman reversal, scoped statements, receipt PDFs/public verification, signed provider captures and budget-based accrual (SPEC-007 / V18).

```bash
DB_PASS=... ./scripts/api_system_check.py                    # all checks
DB_PASS=... ./scripts/api_system_check.py --only cross_site_forbidden,restart_persistence --json
```
Uses `psql` when on PATH, otherwise `docker exec <--pg-container> psql`.

SPEC-008 checks also verify durable household membership and rollback (`household_members_persisted`), session rotation/replay/logout (`security_session_lifecycle`), payment rollback on audit failure (`transactional_audit`), non-owner RLS and immutable evidence (`audit_scope_and_privileges`), database-only registration review (`registration_repository_scope`), second-approver support access (`support_grant_lifecycle`), and concurrent invitation consumption with identity/membership rollback (`invitation_atomic_registration`). The method/template inventory is parsed from the router registry. GUI bundles are rebuilt when source, dependencies, assets, or the API origin change; fixture resets preserve audit evidence.

- **Identity reuse:** `person_activation_lifecycle` checks immediate re-registration after archival, one active account, and preserved person history without a backend restart.

## 5a-2. Security Guardrails (`security_lint.py`, `dependency_audit.py`)

- **Executable Scripts:** [apps/development-time/SitePulse/scripts/security_lint.py](file:///apps/development-time/SitePulse/scripts/security_lint.py) and [apps/development-time/SitePulse/scripts/dependency_audit.py](file:///apps/development-time/SitePulse/scripts/dependency_audit.py)
- **Purpose:** Keep the weaknesses found in [SECURITY_ASSESSMENT.md](file:///apps/development-time/SitePulse/docs/quality/SECURITY_ASSESSMENT.md) from returning.
  - `security_lint.py` rules: `tracked-secret-file`, `hardcoded-secret`, `workflow-permissions`, `workflow-untrusted`, `unpinned-image`, `public-route` (a new `Public` route must be added to `public_routes` in the baseline after review), `dev-route-guard`, `permissive-cors`, `weak-crypto`, `insecure-token-storage`, `unsafe-python`, and the `internal-error-leak` ratchet. Accepted findings: `scripts/security_lint_baseline.json` (`--write-baseline` never accepts public routes). Only the working tree is scanned, not git history.
  - `dependency_audit.py` checks the versions pinned in `backend/Cargo.lock` and `flutter/pubspec.lock` against OSV. Accepted advisories go in `scripts/dependency_audit_allowlist.json` with `id`, `package`, `reason` and `expires`. Exit 2 means the audit could not run; it is never counted as passed.
  - Gate `security-lint` in `run_tests.py` (group `lint`); the dependency audit runs in `.github/workflows/security-audit.yml` (lock file changes, weekly, manual) because it needs the network. Self-tests: `harness/tests/test_security_lint.py`.

### Quick Usage Examples:
```bash
python3 apps/development-time/SitePulse/scripts/security_lint.py
python3 apps/development-time/SitePulse/scripts/security_lint.py --json
python3 apps/development-time/SitePulse/scripts/dependency_audit.py
python3 apps/development-time/SitePulse/scripts/dependency_audit.py --json
```

## 5b-2. GUI End-to-End Suite (`gui_e2e.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/gui_e2e.py](file:///apps/development-time/SitePulse/scripts/gui_e2e.py) (symlinked to `scripts/gui_e2e.py`)
- **Purpose:** Runs the Playwright GUI suite (`apps/development-time/SitePulse/e2e/`) in a real browser against an isolated stack: a throwaway database `sitepulse_e2e_<pid>`, the real backend on :8180 and the Flutter web E2E bundle (`--dart-define=E2E=true`) on :9190. It never touches the developer stack on :8080. The database is reset to the seed before every test; tests fail on uncaught page errors or backend 5xx. Scenario catalogue: `apps/development-time/SitePulse/docs/testing/GUI_TEST_PLAN.md`.
- **Writing tests:** locate widgets only through page objects (`e2e/pages/`) and `testId(...)` ids (`flutter/lib/testing/test_id.dart`); mark known product bugs and gaps `xfail(strict=True, reason=...)`.

```bash
./scripts/gui_e2e.py --env-file apps/development-time/SitePulse/backend/.env   # whole suite (DB_PASS from the file)
DB_PASS=... ./scripts/gui_e2e.py run -m smoke --json                        # P0 only, JSON summary
DB_PASS=... ./scripts/gui_e2e.py run -k login --headed                      # watch it in a browser window
DB_PASS=... ./scripts/gui_e2e.py run --shard 2/8 --json                    # one of 8 duration-balanced shards (CI matrix)
DB_PASS=... ./scripts/gui_e2e.py serve                                      # keep the stack up while writing tests
./scripts/gui_e2e.py build                                                  # rebuild the E2E web bundle
```
Failure traces and screenshots: `apps/development-time/SitePulse/e2e/.artifacts/`. Exit codes: 0 pass, 1 test failures, 2 setup error.

### 5b-2a. E2E Shard Planner (`e2e_shard.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/e2e_shard.py](file:///apps/development-time/SitePulse/scripts/e2e_shard.py)
- **Purpose:** Splits the GUI suite into N shards of similar run time, using the latest `duration_s` per test from `.specify/executions/runs` plus cache-fed CI JUnit durations (a test with no recorded duration counts as the median). `gui_e2e.py run --shard I/N` (or `$SITEPULSE_E2E_SHARD`) loads it as a pytest plugin that deselects other shards' tests after marker and `-k` filtering. `ingest-junit` merges master shard timings into the compact duration store for following runs. The partition is deterministic, so each test runs in exactly one shard. `sitepulse-ci.yml` runs the `e2e` job as an 8-shard matrix and ignores `e2e/tests/test_linked_backend_suites.py` there, because other CI gates already run the suites it wraps (`harness/tests/test_ci_linked_suites.py` enforces this). Self-tests: `harness/tests/test_e2e_shard.py`.

```bash
python3 apps/development-time/SitePulse/scripts/e2e_shard.py plan --shards 4          # expected seconds per shard
python3 apps/development-time/SitePulse/scripts/e2e_shard.py --json plan --shards 3
python3 apps/development-time/SitePulse/scripts/e2e_shard.py ingest-junit --junit-dir e2e/.artifacts --store /tmp/durations/ci-cache/durations.jsonl
```

### 5b-2b. CI E2E Lane Planner (`ci_e2e_plan.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/ci_e2e_plan.py](file:///apps/development-time/SitePulse/scripts/ci_e2e_plan.py)
- **Purpose:** Uses `feature_traceability.py affected` to run smoke/core plus impact-selected epics on PRs, keep full coverage for shared code and master, and skip browser setup for docs-only PRs. Supports `--help`, `--json`, and GitHub Actions output through `--github-output` or `GITHUB_OUTPUT`. Self-tests: `harness/tests/test_ci_e2e_plan.py`.

## 5b-3. testId Lint (`testid_lint.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/testid_lint.py](file:///apps/development-time/SitePulse/scripts/testid_lint.py) (symlinked to `scripts/testid_lint.py`)
- **Purpose:** Fails when a widget `Key('<id>')` under `flutter/lib/ui` has no `testId('<id>', ...)` with the same id in the same file, so new widgets cannot become invisible to the GUI suite. Constructors that cannot carry a Semantics wrapper (DropdownMenuItem, Tab, Expanded, ...) are skipped; a key that only resets state is exempted with `// testid-lint: ignore`. Gate `testid-lint` in `run_tests.py`.

```bash
./scripts/testid_lint.py           # exit 1 and file:line for every missing testId
./scripts/testid_lint.py --json
```

## 5b-3b. UI Style Lint (`ui_style_lint.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/ui_style_lint.py](file:///apps/development-time/SitePulse/scripts/ui_style_lint.py) (symlinked to `scripts/ui_style_lint.py`)
- **Purpose:** Enforces the design-system rules from `apps/development-time/SitePulse/docs/ux/UX_UI_EVALUATION_REPORT.md` on `flutter/lib/ui`. Hard rules fail on any hit: font sizes below 12 px, amounts printed by hand (`'₺${x.toStringAsFixed(2)}'`, `'₺$x'`; use `formatTry`/`MoneyFormatter`), emoji in string literals, the `Icons.g_mobiledata` stand-in, and floating popups or partial sheets (`no-popup`: `showDialog`, `showModalBottomSheet`, `AlertDialog`, `SimpleDialog`, `Dialog`; the constitution mandates full-screen pages, so use `AppFullscreenPage` or `showSpPage` with `SpAlertPage`/`SpDialogPage`/`SpSelectionPage` from `ui/components/sp_dialog_pages.dart`). Ratchet rules count literal `fontSize:` and `Color(0x…)` outside `ui/theme` and `ui/design_system`; the counts in `scripts/ui_style_baseline.json` may only go down. Comments are ignored. Gate `ui-style-lint` in `run_tests.py`.

```bash
./scripts/ui_style_lint.py                    # exit 1 with file:line:[rule] for every finding
./scripts/ui_style_lint.py --json
./scripts/ui_style_lint.py --update-baseline  # after removing literals: record the lower counts
```

## 5b-3c. Flutter Reuse Inventory (`flutter_reuse_inventory.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/flutter_reuse_inventory.py](file:///apps/development-time/SitePulse/scripts/flutter_reuse_inventory.py) (symlinked to `scripts/flutter_reuse_inventory.py`)
- **Purpose:** Tracks component reuse from [apps/development-time/SitePulse/docs/reusability/flutter-reusability-report.md](file:///apps/development-time/SitePulse/docs/reusability/flutter-reusability-report.md). The inventory counts design-token adoption and repeated patterns in `flutter/lib/ui` (`EdgeInsets.` vs `AppSpacing.`, raw colours vs `SpTone.`, `spSnackBar(` / `SpToast.`, shared-widget usage). Reuse rules fail with `--check`: `clipboard` (raw `Clipboard.setData` outside `sp_clipboard.dart`), `money-parse` (`Decimal.tryParse` in `lib/ui`; use `MoneyInput`/`SpMoneyFormField`), `json-decimal` (the `?? '0') ?? Decimal.zero` fallback; use `readDecimal`), and `bank-amount` (hand-rolled `.replaceAll('.', '').replaceAll(',', '.')`; use `BankFileParser.parseAmount`), `filter-chip` (raw `FilterChip(`; use `SpFilterChip`), `selection-page` (hand-built `SpSelectionPage(`; use `showSpSelection<T>`), `raw-snackbar` (direct `SnackBar(`; use `SpToast`/`spSnackBar(kind:)`), and `legacy-snackbar` (the removed `appSnackBar(` helper). Comments are ignored. Gate `flutter-reuse` in `run_tests.py`.

```bash
./scripts/flutter_reuse_inventory.py           # inventory table + rule findings (exit 0)
./scripts/flutter_reuse_inventory.py --check   # exit 1 when a reuse rule fires
./scripts/flutter_reuse_inventory.py --json
```

The full catalogue and the promotion procedure are in the [flutter-reusable-components](file:///.agents/skills/flutter-reusable-components/SKILL.md) skill. Shared Flutter components that the rules point to live in `flutter/lib/ui/design_system/` (`SpPageHeader`, `SpTone`, `SpMetricValue`/`SpIconMetric`, `SpGuidanceCard`, `SpStatusBadge`, `SpFilterChip`, `SpMoneyFormField`/`MoneyInput`, `SpIbanCopyRow`/`spCopyToClipboard`), `ui/components/sp_dialog_pages.dart` (`showSpSelection<T>`), `ui/residents/resident_directory.dart` (`ResidentSummary`, `matchesResidentFilters`, `ResidentOccupancyStats`) and `domain/formatting/json_decimal.dart` (`readDecimal`).

## 5b-3c-ii. UX & Usability Static Audit (`ux_usability_audit.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/ux_usability_audit.py](file:///apps/development-time/SitePulse/scripts/ux_usability_audit.py) (symlinked to `scripts/ux_usability_audit.py`)
- **Authoritative Standard:** [apps/development-time/SitePulse/docs/standards/UX_USABILITY_STANDARDS.md](file:///apps/development-time/SitePulse/docs/standards/UX_USABILITY_STANDARDS.md)
- **Purpose:** Evaluates Flutter `lib/ui` against `UX-01`–`UX-11` (WCAG AA white-on-accent fills, `IconButton` tooltips, `<48 dp` compact touch targets, unlabelled gestures, bare `TextField` / hint-only inputs / missing `textInputAction`, `.withOpacity(`, legacy `appSnackBar(`, icon style fragmentation, unwrapped multi-`Text` `Row`s, leaked technical jargon, unguarded role simulation, prefilled credentials, and monolithic >800-LOC screens) and emits a 0–100 dimension scorecard. Paired with the reusable Flutter widget harness `flutter/test/support/ux_audit_harness.dart` (`flutter/test/ux_usability_audit_test.dart`) and browser nightly suite `e2e/nightly/test_ux_usability.py`.

```bash
./scripts/ux_usability_audit.py                           # human scorecard + top findings
./scripts/ux_usability_audit.py --json                    # machine-readable JSON
./scripts/ux_usability_audit.py --markdown                # Markdown summary table
./scripts/ux_usability_audit.py --check --baseline b.json # ratchet enforcement
```

## 5b-3c-iii. Full-Stack Architecture Fitness Lint (`architecture_fitness_lint.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/architecture_fitness_lint.py](file:///apps/development-time/SitePulse/scripts/architecture_fitness_lint.py)
- **Authoritative Standard:** [apps/development-time/SitePulse/docs/standards/ARCHITECTURE_STANDARDS.md](file:///apps/development-time/SitePulse/docs/standards/ARCHITECTURE_STANDARDS.md)
- **Evaluation Report:** [apps/development-time/SitePulse/docs/architecture/FULLSTACK_ARCHITECTURE_EVALUATION_REPORT.md](file:///apps/development-time/SitePulse/docs/architecture/FULLSTACK_ARCHITECTURE_EVALUATION_REPORT.md)
- **Companion Skills:** [sitepulse-flutter-architecture](file:///.agents/skills/sitepulse-flutter-architecture/SKILL.md), [architecture-fitness-testing](file:///.agents/skills/architecture-fitness-testing/SKILL.md), [sitepulse-rust-backend](file:///.agents/skills/sitepulse-rust-backend/SKILL.md)
- **Purpose:** Verifies both Rust backend (`backend/src`) and Flutter frontend (`flutter/lib`) architectural boundaries. Hard rules fail on any finding (`be-domain-purity`, `be-service-no-transport`, `fe-design-system-purity`, `fe-domain-no-ui`, `fe-no-dart-import-cycles`, `fe-ui-no-raw-http`). Ratchet rules (`scripts/architecture_fitness_baseline.json`) freeze existing architectural debt (`be-handler-db-import`, `be-service-raw-sql`, `be-handler-raw-sql`, `be-reverse-layer-import`, `be-module-cycles`, `be-oversized-files`, `fe-dashboard-controller-loc`, `fe-dashboard-controller-dependents`, `fe-ui-direct-api-imports`, `fe-oversized-files`) so counts can only decrease.

```bash
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --details
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --json
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --update-baseline
```

## 5b-3c-iv. OpenAPI Flutter Route Contract (`openapi_flutter_contract.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/openapi_flutter_contract.py](file:///apps/development-time/SitePulse/scripts/openapi_flutter_contract.py)
- **Purpose:** Checks that every literal Flutter `/api/v1/...` route template exists in `docs/api/openapi.json`. The `openapi-flutter-contract` gate runs this check in the SitePulse `lint` group; the Rust `openapi_tests.rs` integration test compares the live router document to the committed file.

```bash
python3 apps/development-time/SitePulse/scripts/openapi_flutter_contract.py --help
python3 apps/development-time/SitePulse/scripts/openapi_flutter_contract.py --check
python3 apps/development-time/SitePulse/scripts/openapi_flutter_contract.py --check --json
```

## 5b-3d. Test Quality Lint (`test_quality_lint.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/test_quality_lint.py](file:///apps/development-time/SitePulse/scripts/test_quality_lint.py) (symlinked to `scripts/test_quality_lint.py`)
- **Purpose:** Ratchets weak `is_err()` assertions, unwrap-only and weak-only tests, wait-only GUI tests, fixed sleeps, environment mutation and `Utc::now()` reads in backend tests. The committed `test_quality_baseline.json` allows existing findings but rejects increased counts, new tests over the three-scenario claim limit, or increased claims in already over-limit tests. Gate `test-quality-lint` runs in the `lint` group and `run_tests.py`.

```bash
./scripts/test_quality_lint.py
./scripts/test_quality_lint.py --json
./scripts/test_quality_lint.py --update-baseline  # record an intentionally reviewed baseline change
```

## 5b-3e. Test Layers (`test_layers.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/test_layers.py](file:///apps/development-time/SitePulse/scripts/test_layers.py)
- **Purpose:** Classifies `e2e/tests` into browser (`gui`) and non-browser (`api`, `math`, `cargo` via `@pytest.mark.layer`) tests and aggregates per-layer counts (Playwright UI, Flutter Widget, E2E API/SQL, Rust Backend) for `ci_test_report.py` and the Pages dashboard. `--check` (gate `test-layers-lint`, group `lint`) rejects contradicting labels and duplicate `module::test` keys.

```bash
python3 scripts/test_layers.py            # counts per layer
python3 scripts/test_layers.py --check --json
```

## 5b-4. GUI Traceability (`gui_traceability.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/gui_traceability.py](file:///apps/development-time/SitePulse/scripts/gui_traceability.py) (symlinked to `scripts/gui_traceability.py`)
- **Purpose:** Joins the stories (`.specify/requirements`), the scenario catalogue (`apps/development-time/SitePulse/docs/testing/GUI_TEST_PLAN.md` §3) and the last GUI run (`e2e/.artifacts/junit.xml`, where each test records its `gui_ids`) into a per-story status: PASS, DEFECT (strict xfail), FAIL, NOT RUN, GAP, EXCLUDED or MISSING. `--write-status` refreshes the generated section in `COMPLETION_STATUS.md`. Exit 1 on FAIL or MISSING.

```bash
./scripts/gui_traceability.py                  # table
./scripts/gui_traceability.py --write-status   # after a GUI run
./scripts/gui_traceability.py --json
```

## 5b-5. Feature Traceability & Test History (`feature_traceability.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/feature_traceability.py](file:///apps/development-time/SitePulse/scripts/feature_traceability.py) (symlinked to `scripts/feature_traceability.py`)
- **Purpose:** Epic → story → Gherkin scenario → execution traceability. The acceptance criteria are the `.feature` files under `.specify/features/EPIC-xx/` (tags `@EPIC-xx`, `@STORY-xx-yy`, `@SC-xx-yy-nn`; conventions in [.specify/features/README.md](file:///apps/development-time/SitePulse/.specify/features/README.md)). CI reports every PR's run (artifact `e2e-test-report`, see 5b-6). `gui_e2e.py run --affected --record --task "<task>"` (only the smoke set plus the epics its changes affect, unless shared code changed) records a run into `.specify/executions/` (run records plus a markdown report). `check` is the static gate `feature-traceability`; `check --require-run` is the gate `test-run-recorded` (last gate of `run_tests.py`, global gate of `harness_cli.py verify`), which, only while `require_recorded_run` is true in `.specify/executions/settings.json` (or `SITEPULSE_REQUIRE_RECORDED_RUN=1`; currently off), fails when a branch that changes behaviour has no recorded run or its latest run has a failing scenario; `task-report` prints the task's latest run for the PR; `runs`, `report` and `history <SC-|STORY-|EPIC- id>` read the history; `html` writes the dashboard.

```bash
./scripts/feature_traceability.py affected      # full suite, or smoke + affected epics (impact-map.json)
./scripts/feature_traceability.py check --require-run
./scripts/feature_traceability.py task-report
./scripts/feature_traceability.py runs --detail --limit 5
./scripts/feature_traceability.py report --epic EPIC-10 --steps
./scripts/feature_traceability.py history SC-10-01-01 --limit 20
./scripts/feature_traceability.py html          # e2e/.artifacts/feature-report.html
```

## 5b-6. CI Test Report (`ci_test_report.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/ci_test_report.py](file:///apps/development-time/SitePulse/scripts/ci_test_report.py) (symlinked to `scripts/ci_test_report.py`)
- **Purpose:** Merges e2e shard JUnit and execution records with structured per-case results from the existing Cargo, Flutter, unittest, API and schema gates. It writes the suite manifest, gate timings, native count reconciliation, incomplete/reused attempt states, `case-results.jsonl`, `suite-report.md`, and `scenario-evidence.json`/`.md` alongside the existing scenario and product reports, without touching committed history. The included `ci_scenario_evidence.py` joins stable scenario `covers:` declarations to named cases across lanes and reports passing, failing, skipped, scheduled and unresolved links. Job `test-report` downloads attempt-specific artifacts and uploads the result as `e2e-test-report`. `ci_case_results.py --json` prints the expected suite manifest; its adapters preserve native case IDs and statuses. The CI unittest adapter uses the standard discovery loader through `unittest_json_runner.py` and writes machine-readable results when `SITEPULSE_GATE_ARTIFACT_DIR` is set.

```bash
./scripts/ci_test_report.py --shards shards --out /tmp/e2e-test-report --task "PR 131"
./scripts/ci_test_report.py --shards shards --out /tmp/e2e-test-report --json --no-summary
./apps/development-time/SitePulse/scripts/ci_scenario_evidence.py --artifact-dir /tmp/e2e-test-report --json
```

`python3 apps/development-time/SitePulse/scripts/ci_record_task_evidence.py --artifacts <gate-artifacts> --browser <current-scenarios.json> --output <directory> [--json]` writes the recorded DAG and task evidence from the run, attempt and SHA in the Actions environment.

## 5b-6a. Serenity Report from CI Results (`serenity_report.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/serenity_report.py](file:///apps/development-time/SitePulse/scripts/serenity_report.py)
- **Purpose:** Converts the `e2e-test-report` artifact into Serenity BDD JSON outcomes, one per catalogue scenario, without running tests. Run it on a checkout of the commit CI tested, then render with the Serenity command line jar (`npm ci --ignore-scripts` in `e2e-cucumber/` installs it). CI job `serenity-report` does both.

```bash
python3 apps/development-time/SitePulse/scripts/serenity_report.py --artifact-dir /tmp/e2e-test-report --out /tmp/serenity-json --json
```

## 5b-7. Publish CI Test Report History (`publish_test_report.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/publish_test_report.py](file:///apps/development-time/SitePulse/scripts/publish_test_report.py)
- **Purpose:** Adds a generated CI report to a cumulative static Pages site, keeps one URL per GitHub workflow run, updates `latest.html` (newest feature report), rebuilds the newest-first `history.html`, and renders the product status dashboard (5b-8) as `index.html`. `publish-test-report` in `sitepulse-ci.yml` publishes the site to `gh-pages` after master pushes.

```bash
python3 apps/development-time/SitePulse/scripts/publish_test_report.py --report /tmp/e2e-test-report --site /tmp/test-report-site --run-id 1234 --attempt 1 --json
```

## 5b-7a. GitHub Pages Report Staging (`pages_site.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/pages_site.py](file:///apps/development-time/SitePulse/scripts/pages_site.py)
- **Purpose:** Prepares a report archive from reviewed inputs and checks the staged or served Pages site's routes and run identity.

```bash
python3 apps/development-time/SitePulse/scripts/pages_site.py --help
python3 apps/development-time/SitePulse/scripts/pages_site.py --json verify-local --site /tmp/pages-site
```

## 5b-7b. Pages Archive Branch (`pages_archive.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/pages_archive.py](file:///apps/development-time/SitePulse/scripts/pages_archive.py)
- **Purpose:** Restores the Pages archive state as a git worktree and publishes it to `gh-pages-archive` as one parentless commit, so old report trees do not grow git history. It seeds from `gh-pages` (never written) while the archive branch does not exist, and refuses to publish if an archived report is missing or the branch changed since the restore. `publish` rewrites the remote branch; `build-pages` in `sitepulse-ci.yml` runs it.

```bash
python3 apps/development-time/SitePulse/scripts/pages_archive.py --help
python3 apps/development-time/SitePulse/scripts/pages_archive.py --json restore --site /tmp/pages-state
```

## 5b-8. Product Status Dashboard (`product_status.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/product_status.py](file:///apps/development-time/SitePulse/scripts/product_status.py) (symlinked to `scripts/product_status.py`)
- **Purpose:** The product view of the test report: per epic, how many stories have acceptance scenarios and how many scenarios are passing, failing, automated without a CI result, or planned; trends of stories, scenarios, automation and passing scenarios; what was added recently; and the CI run history. `snapshot` writes `product-status.json` for one run (catalogue growth is read from the git history of `.specify`, so it needs a full clone). `html` renders the dashboard from one or more snapshots or from a published site directory. `ci_test_report.py` writes the snapshot into artifact `e2e-test-report`; `publish_test_report.py` keeps one snapshot per run on `gh-pages` and renders the dashboard as the site's `index.html`.

```bash
./scripts/product_status.py snapshot --out /tmp/product-status.json
./scripts/product_status.py snapshot --executions apps/development-time/SitePulse/e2e/.artifacts/executions.jsonl --json
./scripts/product_status.py html --snapshot /tmp/product-status.json --out /tmp/product-status.html
./scripts/product_status.py html --site /tmp/test-report-site --out /tmp/product-status.html
```

## 5b-9. Mutation Scenarios (`mutation_scenarios.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/mutation_scenarios.py](file:///apps/development-time/SitePulse/scripts/mutation_scenarios.py) (symlinked to `scripts/mutation_scenarios.py`)
- **Purpose:** Tests the tests. Applies hand-designed mutants from [harness/mutation/scenarios.toml](file:///apps/development-time/SitePulse/harness/mutation/scenarios.toml) (one realistic bug each: boundaries, rounding, sign, tenancy and authorization checks) one at a time, runs the suites named for each, restores the file, and reports killed / survived / unviable / skipped with a mutation score. `validate` fails when production code drifts from a scenario. Supports `--changed [BASE]` for change-aware targeted mutation runs, and `--strict` to fail if any mutant survives or times out. The check also runs in `harness/tests/test_mutation_scenarios.py`, so it gates every PR: if a refactor touches a targeted line, rewrite that scenario's `original`/`mutant` for the new code instead of deleting it. Scheduled CI runs full mutation suites across parallel layer jobs in `.github/workflows/mutation-testing.yml`, aggregated by `ci_mutation_report.py`. Each checkout has its own crash-recovery journal, and a suite that times out has its whole process group killed. Suites that need PostgreSQL run only with `--with postgres`. `--root DIR` (a directory inside this checkout) runs a catalogue whose paths are relative to it; scenario files and suite directories may not leave it: the durable engineering harness keeps its own in `config/engineering-harness/mutation-scenarios.toml`, enforced with `--strict` by the `harness mutation tests` job in `engineering-harness-ci.yml` (pass `--root` to `restore` too). Analysis and results: [docs/testing/mutation-testing-analysis.md](file:///apps/development-time/SitePulse/docs/testing/mutation-testing-analysis.md) and [docs/testing/mutation-testing-ci-integration.md](file:///apps/development-time/SitePulse/docs/testing/mutation-testing-ci-integration.md).

```bash
python3 apps/development-time/SitePulse/scripts/mutation_scenarios.py validate
python3 apps/development-time/SitePulse/scripts/mutation_scenarios.py list --layer rust
python3 apps/development-time/SitePulse/scripts/mutation_scenarios.py run --changed --strict
python3 apps/development-time/SitePulse/scripts/mutation_scenarios.py run --area late-fee --markdown /tmp/mut.md --output /tmp/mut.json
python3 apps/development-time/SitePulse/scripts/mutation_scenarios.py restore   # after an interrupted run
# Engineering harness catalogue (paths relative to the repository root)
python3 scripts/mutation_scenarios.py run --root . --catalogue config/engineering-harness/mutation-scenarios.toml --strict
python3 apps/development-time/SitePulse/scripts/ci_mutation_report.py --reports-dir /tmp/shards --out /tmp/report
```

## 5b-10. Cucumber Pilot Safe Report (`cucumber_pilot_report.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/cucumber_pilot_report.py](file:///apps/development-time/SitePulse/scripts/cucumber_pilot_report.py)
- **Purpose:** Reconciles the Cucumber pilot's native JUnit case totals with its private execution JSONL, then emits a fixed public-safe summary for the five pilot cases. It includes static labels, distinct outline example IDs, status, duration, comparison-only labels, and Actions run metadata; it never copies step text, failure bodies, example values, or raw JUnit fields. The opt-in workflow retains only this JSON as artifact `cucumber-pilot-results-<run-id>-<attempt>`.

```bash
python3 apps/development-time/SitePulse/scripts/cucumber_pilot_report.py --help
python3 apps/development-time/SitePulse/scripts/cucumber_pilot_report.py \
  --junit /tmp/junit-report.xml --executions /tmp/executions.jsonl \
  --run-id 1234 --attempt 1 --commit 0123456789abcdef0123456789abcdef01234567 \
  --repository owner/repository --out /tmp/cucumber-results.json --json
```

## 5c. Test Execution & Verification Run (`run_tests.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/run_tests.py](file:///apps/development-time/SitePulse/scripts/run_tests.py) (`run-tests.sh` is a wrapper; symlinked to `scripts/run_tests.py`)
- **Test Plan & Matrix:** [apps/development-time/SitePulse/docs/testing/TEST_PLAN_AND_EXECUTION_MATRIX.md](file:///apps/development-time/SitePulse/docs/testing/TEST_PLAN_AND_EXECUTION_MATRIX.md)
- **Purpose:** Runs platform verification across 6 execution cases: full platform run, area-specific verification (`finance`, `auth`, `residents`, `ui`, `db`, `core`), or change-driven selective testing (`--changed`) using real compilers, linters, test targets, and database tools. The fast Python gates run first, so a lint failure reports in seconds. `GATE_GROUPS` splits the gates into the groups that `.github/workflows/sitepulse-ci.yml` runs as parallel jobs; `harness/tests/test_run_tests_groups.py` fails when a gate is in no group or a group is not run in CI.

```bash
# Area-specific verification & change-driven testing
./scripts/run_tests.py --list-areas               # list all 6 functional areas and their test assets
./scripts/run_tests.py --area ui                  # run UI design system & widget test battery
./scripts/run_tests.py --area finance --skip-db   # run finance invariants & ledger tests without DB
./scripts/run_tests.py --changed --skip-db        # auto-detect git diff/status and run tests covering changes
./scripts/run_tests.py --area finance --plan      # dry-run print execution plan without running tests

# Global & CI verification gates
DB_PASS=... ./scripts/run_tests.py            # everything including GUI Playwright suite
./scripts/run_tests.py --from-dev-container  # load local container credentials without printing them
./scripts/run_tests.py --skip-db              # DB gates (incl. gui-e2e) reported as SKIPPED, not passed
DB_PASS=... ./scripts/run_tests.py --skip-gui # everything except the browser suite (CI gate)
./scripts/run_tests.py --only rust-test,money-fixtures --json
./scripts/run_tests.py --group lint           # one CI job's gates: lint (Python, seconds), rust, flutter, e2e, final
./scripts/run_tests.py --changed --skip-db --summary   # agent-friendly: one line per gate, <=15 diagnostic lines per failure
```

## 5c-2. Token Guard Hook (`token_guard.py`)

- **Executable Script:** [scripts/token_guard.py](file:///scripts/token_guard.py), wired in [.claude/settings.json](file:///.claude/settings.json) as a `PreToolUse`/`PostToolUse` hook.
- **Purpose:** Keeps agent context small, because every tool result is re-sent on each later step. It denies `cat` of files over 50 KB, `ls -R`, unfiltered `find`, `Read` of files over 50 KB without offset/limit, and browser screenshots without `scale` <= 0.5 (including inside `browser_batch`). Each denial suggests a cheaper alternative. Bash results over 30K characters get a non-blocking reminder. **Phase 4 checkpoint gate:** at context >= 80% or quota >= 85% (from the session lease written by `harness_coordinator.py heartbeat`, then `$HARNESS_CONTEXT_PCT`/`$HARNESS_QUOTA_PCT`, then `--context-pct`/`--quota-pct`), new edits and wide reads are denied and only checkpointing stays allowed (`git status/diff/commit/push`, `handover.py capture`, `harness_coordinator.py heartbeat|status|handover`, `issue_claim.py status|accept`, `token_tracker.py health|budget-check|record`). `TOKEN_GUARD_CHECKPOINT=off` disables only that gate; `TOKEN_GUARD=off` disables the hook.

```bash
echo '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"ls -R"}}' | python3 scripts/token_guard.py --json
python3 -m unittest discover -s tests/token_guard
```

## 5c-2b. Agent Usage Collector (`agent_usage_collector.py`)

- **Executable Script:** [scripts/agent_usage_collector.py](file:///scripts/agent_usage_collector.py)
- **Purpose:** Feeds the Agent Monitor Android app (`apps/agent-monitor`). Reads Claude Code transcripts and Codex session logs (tokens per 5h/24h/7d window, Codex plan rate-limit percentages), Copilot premium requests (GitHub billing API), the DeepSeek balance and an optional Antigravity file, and publishes one JSON snapshot to a secret gist. Only project folder names leave the machine; money stays decimal text.

```bash
python3 scripts/agent_usage_collector.py --json
python3 scripts/agent_usage_collector.py --create-gist
python3 scripts/agent_usage_collector.py --publish-gist <id> --watch 300 --claude-5h-limit 2000000
python3 -m unittest discover -s tests/agent_usage_collector
```

## 5c-3. Issue Claim Labels (`issue_claim.py`)

- **Executable Script:** [scripts/issue_claim.py](file:///scripts/issue_claim.py)
- **Purpose:** Lets different agent harnesses identify each other. A claim is `in progress`, an `agent:<name>` label (see 5c-3a; `claim` needs `--model` or `$AGENT_MODEL`) and one owner label `claim:<harness>/<session-id>` (harness: codex, claude, antigravity, t3), so harness and session can't drift apart. Concurrent claims are settled by GitHub's labeled-event order: the first claim wins and the loser removes only its own label. `claim` refuses an issue owned by another session (or a legacy bare `in progress`), a dirty/already-bound linked worktree, or a second active issue in the same session (`--allow-multi` / `--allow-dirty` opt-ins). `release` only removes the caller's own claim and refuses while uncommitted files, unpushed commits, or commits without a PR remain in the issue's linked worktree (`--handoff` / `--discard-wip` opt-ins). `doctor` scans worktrees, `.agents/local/claims/`, and reservations for orphaned dirty WIP, un-PR'd branches, and stale claims. `status` reports the owner. For a handover, `transfer` adds the incoming claim before removing the outgoing one (no unclaimed gap), records `handover:count-N` and `handover:pending`, and refuses at `MAX_HANDOVERS = 3`; the incoming owner clears `handover:pending` with `accept`. Session id: `--session`, else `$AGENT_SESSION_ID`, else `$<HARNESS>_SESSION_ID`, else generated and printed.

```bash
python3 scripts/issue_claim.py claim 123 --harness claude --session <id> --model claude-sonnet-5-5
python3 scripts/issue_claim.py mark-review-skip 123 # create/apply the review:skip label on an issue or PR
python3 scripts/issue_claim.py sync 123 --pr 130   # copy claim and review-skip labels to its PR
python3 scripts/issue_claim.py claim 123 --harness claude --session <id> --model opus --pr 130   # claim + label PR
python3 scripts/issue_claim.py status 123 --json
python3 scripts/issue_claim.py doctor --json
python3 scripts/issue_claim.py transfer 123 --harness claude --session <old-id> --to-harness t3 \
    --to-session <new-id> --to-model deepseek-flash --pr 130
python3 scripts/issue_claim.py accept 123 --harness t3 --session <new-id> --pr 130
python3 scripts/issue_claim.py release 123 --harness claude --session <id> --pr 130   # clears issue and PR
python3 -m unittest tests/issue_claim/test_issue_claim.py
```

## Issue Priority and Selection (`issue_grade.py`, `issue_select.py`)

- **Executable Scripts:** [scripts/issue_grade.py](file:///scripts/issue_grade.py), [scripts/issue_select.py](file:///scripts/issue_select.py); rubric and agent procedure: [.agents/rules/issue-priority.md](file:///.agents/rules/issue-priority.md).
- **Purpose:** Grade issues consistently from explicit impact, urgency, readiness, and effort factors; apply one `priority:P1|P2|P3` label plus a hidden score marker when requested; list open, unclaimed, unblocked issues in queue order. Selection is advisory and never claims an issue. See the rule for thresholds, tie-breaking, user overrides, and blocked-work handling.

```bash
python3 scripts/issue_grade.py --impact 4 --urgency 3 --readiness 5 --effort 2
python3 scripts/issue_grade.py --issue 123 --impact 4 --urgency 3 --readiness 5 --effort 2 --apply --json
python3 scripts/issue_select.py --limit 10
python3 scripts/issue_select.py --only-graded --json
```

## 5c-3c. Handover Protocol (`handover.py`)

- **Executable Script:** [scripts/handover.py](file:///scripts/handover.py); contract: [token-aware-harness-and-handover-analysis.md §4.3, §4.6](file:///apps/development-time/SitePulse/docs/engineering-process/token-aware-harness-and-handover-analysis.md)
- **Purpose:** Moves work between providers without replaying the transcript. `capture` builds the canonical `<= 64 KiB` envelope (`schema_version: 1`, `from`, `target_constraints`, `git_state`, `progress`, `decisions`, `key_pointers`, `checksum_sha256`) at `.agents/local/handovers/<issue>-<seq>.json`; when the worktree is dirty it commits exactly the safe paths to `wip/handover-<seq>` (pushing when an upstream exists) or, if the commit is refused, saves a replayable `.patch`. Credential-looking paths (`.env`, keys, `.agents/local`, ...) are never committed or referenced. The capture is deterministic: no LLM call, so a hard 429, quota cutoff or crash still checkpoints, and a mid-edit capture records `last_verification.status: unverified`. `validate` checks the schema, checksum and size; `render` prints (or posts with `--post-pr`) the collapsed Draft PR summary; `export-t3` moves a T3 candidate checkout onto the PR branch and refuses until `task_cancel` is confirmed with `--child-cancelled`. `t3.py` accepts the envelope in the incoming prompt context and children may report `handover_requested`.

```bash
python3 scripts/handover.py capture --issue 548 --reason provider_quota_exhausted \
    --from-provider claude --from-harness claude_code --from-model claude-sonnet-5-5 --json
python3 scripts/handover.py validate .agents/local/handovers/548-001.json --json
python3 scripts/handover.py render .agents/local/handovers/548-001.json --post-pr 553
python3 scripts/handover.py export-t3 --candidate /tmp/candidate --branch feature/x \
    --issue 548 --pr 553 --child-cancelled --json
python3 -m unittest discover -s tests/handover
```

## 5c-3d. Harness Coordinator (`harness_coordinator.py`)

- **Executable Script:** [scripts/harness_coordinator.py](file:///scripts/harness_coordinator.py), core [scripts/engineering_harness/coordinator.py](file:///scripts/engineering_harness/coordinator.py), leases [scripts/engineering_harness/leases.py](file:///scripts/engineering_harness/leases.py); contract: [token-aware-harness-and-handover-analysis.md §4.1–4.6](file:///apps/development-time/SitePulse/docs/engineering-process/token-aware-harness-and-handover-analysis.md)
- **Purpose:** Phase 4 Tier 1: routine handovers run with **0 LLM tokens**. `handover` captures or reuses a validated envelope, reads the `handover:count-N` label, selects the next qualified healthy provider from the registry (T3 first, then a headless CLI twin, then DeepSeek overflow; the risk floor is never downgraded), transfers the claim through `issue_claim.py transfer --to-model ...`, and dispatches over one of three transports: `t3` (a `t3-dispatch` payload that requires `task_cancel` of the outgoing child), `cli` (`claude -p`, `codex exec --json`, `gemini -p`, Copilot CLI from [launchers.json](file:///config/engineering-harness/launchers.json) in a fresh detached worktree, wrapped by deterministic capture on 429/crash) or `pickup` (a ready-to-paste brief under `.agents/local/handovers/pickup/`). `serve` is the daemon loop: it runs the watchdog, then dispatches every pending envelope; it also watches open issues labeled `handover:pending`, and a label without a local envelope escalates instead of guessing. `recover` is the Layer-3 watchdog: an expired session lease (twice its TTL) with a dirty worktree is snapshotted by `handover.py capture` and its worktree is **never** removed; an expired T3 attempt escalates because `task_cancel` must happen before candidate export. `heartbeat` writes the shared session lease (`.agents/local/sessions/`, visible to the `token_guard.py` checkpoint gate). Escalations are written to `.agents/local/coordinator/escalations/` only for invalid checkpoints, 2+ handovers or 2+ failed repairs (thrash), the `MAX_HANDOVERS = 3` cap, and no healthy qualified provider; the reviewer is never woken for routine dispatching. `simulate` replays the synthetic 429/context/thrash cases in [coordinator-scenarios.json](file:///config/engineering-harness/coordinator-scenarios.json) and fails on a routing regression. Every command supports `--help` and `--json`; `--dry-run` writes nothing and spawns nothing.

```bash
python3 scripts/harness_coordinator.py heartbeat --harness t3 --session "$AGENT_SESSION_ID" \
    --model deepseek-flash --issue 549 --worktree "$PWD" --context-pct 62 --json
python3 scripts/harness_coordinator.py status --json
python3 scripts/harness_coordinator.py handover --issue 549 --reason context_ceiling \
    --from-harness t3 --from-session "$AGENT_SESSION_ID" --from-provider claudeAgent \
    --envelope .agents/local/handovers/549-001.json --dry-run --json
python3 scripts/harness_coordinator.py provider-failed --provider claude --status EXHAUSTED \
    --reset-at 2026-11-28T02:00:00Z
python3 scripts/harness_coordinator.py recover --dry-run --t3-db .agents/local/runs.sqlite3 --json
python3 scripts/harness_coordinator.py serve --once --json   # daemon loop; --passes/--interval for long runs
python3 scripts/harness_coordinator.py simulate --cases config/engineering-harness/coordinator-scenarios.json
python3 scripts/harness_coordinator.py pr-merge once --json  # eligibility dry-run
python3 scripts/harness_coordinator.py pr-merge once --apply # merge eligible claimed PRs
python3 scripts/harness_stack.py up --service pr_merge_coordinator --json
python3 scripts/ci_watchdog.py --pr 746 --json             # inspect stalled Actions jobs
python3 scripts/ci_watchdog.py --pr 746 --apply --json     # allow cancellation and a targeted rerun
python3 -m unittest discover -s tests/harness_coordinator
```

The CI watchdog automatically recovers only attempt 1 of SitePulse CI for the current head of an open PR. Later rerun attempts are left untouched and need manual intervention. It treats an unchanged active step as stalled after 12 minutes for `Install psql client` and 60 minutes for other steps. It records the first observation when GitHub omits the step start time. Before cancelling, it rechecks the PR head, workflow attempt, and active step, and requires the stalled job to be the only unfinished job. After cancellation finishes, it asks GitHub to rerun that job and its dependents once. Completed-run results use `job_ids` for the complete, sorted set of recovered jobs; the compatibility `job_id` field is the lowest ID in a multi-job result. Persisted cancel-phase state in `ci_watchdog.json` keeps `job_id` from the first stale job in API order and stores the sorted tracked set in `job_ids`; cancel action outputs do not include `job_ids`. Use `job_ids` when all recovered jobs matter. The authenticated CLI needs Actions write access for recovery. Pass the coordinator's `--state-root` for manual recovery calls so both use the same record.

## 5c-3a. Agent Names (`agent_names.py`)

- **Executable Script:** [scripts/agent_names.py](file:///scripts/agent_names.py), roster [config/agent-names.json](file:///config/agent-names.json)
- **Purpose:** Gives each working agent a readable name so the user can tell agents apart. Each model family owns at least five names and no name is shared, so a name identifies the model (first names: Fable = Fatih Sultan Mehmet, Opus = Yavuz Sultan Selim, Sonnet = Alparslan, Haiku = Ulubatlı Hasan, GPT Astra = Metehan, GPT-6.2 Sol = Melikşah, Gemini Neon = Çelebi Mehmet, Gemini Pro = Baybars, Gemini Flash = Kuşçubaşı Eşref; `roster` lists all). Concurrent agents take the family's next free name, numbered only when all are busy; unlisted models are refused until added to the roster. `issue_claim.py claim` calls it and adds the `agent:<name>` label, skipping names used by other sessions on open in-progress issues. Reservations live in the main checkout at `.agents/local/agent-names.json` (self-ignored, shared by worktrees); they expire after 3 idle days without an issue, 14 days with one.

```bash
python3 scripts/agent_names.py list --json     # who is who, on which issue
python3 scripts/agent_names.py roster
python3 scripts/agent_names.py reserve --harness claude --session <id> --model claude-sonnet-5-5
python3 scripts/agent_names.py release --harness claude --session <id>
python3 scripts/agent_names.py release --name "Alparslan 2"
```

## 5c-3b. PR Review Queue (`pr_review_queue.py`)

- **Executable Script:** [scripts/pr_review_queue.py](file:///scripts/pr_review_queue.py)
- **Purpose:** Tells the reviewer agent which open PRs need a review now (AGENTS.md rule 16): not a draft, CI finished, and sent by the author since the bot's last review ([review rounds](file:///.agents/rules/pr-review-rounds.md)). Reasons: `new`, `new_head` (sent again with new commits), `requested` (sent again, same commit), `unfinished` (last bot review was dismissed). PRs still running CI are listed as `waiting_ci`. The bot's review history is the state.

```bash
python3 scripts/pr_review_queue.py             # ready PRs
python3 scripts/pr_review_queue.py --json      # ready / waiting_ci / skipped with reasons
python3 scripts/pr_review_queue.py --all --skip-author my-login
python3 scripts/pr_review_queue.py --any-change  # ignore review rounds: every new head
python3 -m unittest discover -s tests/pr_review_queue
```

## 5c-3c. PR Review Watcher (`pr_review_watch.py`)

- **Executable Script:** [scripts/pr_review_watch.py](file:///scripts/pr_review_watch.py)
- **Purpose:** Blocks in Python until there is actionable GitHub PR activity (AGENTS.md rules 15–16). The reviewer receives PRs sent for a review round (with `--any-change`, also every new head and new comment). The author receives new or edited reviews and comments plus changes to CI or PR state. The harness waits on the process before invoking either agent. GitHub webhook forwarding or read-only `gh` polling supplies the activity.
- **State:** The reviewer keeps `--seen N@SHA[:CI]` and `--seen-activity CURSOR` arguments for handled items. The author keeps the last handled JSON snapshot and passes it to `--after`. Use `--repo owner/name` to scope either mode. Exit 0 returns a wake-up, exit 2 reports an error, and exit 3 ends a bounded wait.

```bash
python3 scripts/pr_review_watch.py --json
python3 scripts/pr_review_watch.py --json --seen 257@ab12cd34ef56:failed --seen-activity <cursor>
python3 scripts/pr_review_watch.py --author-pr 257 --snapshot > "$pr_baseline"
python3 scripts/pr_review_watch.py --author-pr 257 --after "$pr_baseline" --json > "$pr_wake"
python3 -m unittest discover -s tests/pr_review_watch
```

## 5c-3d. Cargo Target Pool (`cargo_target_pool.py`)

- **Executable Script:** [scripts/cargo_target_pool.py](file:///scripts/cargo_target_pool.py)
- **Purpose:** Bounds the disk used by Rust build output when several agents work in separate worktrees. Cargo puts a full `target/` in every worktree, so disk grows with each agent and nothing removes it. The tool keeps build output in a fixed pool of N slots on a cache volume (default `~/.cache/agent-cargo-pool`, override with `--pool-dir` or `$CARGO_TARGET_POOL_DIR`; N from `--slots` or `$CARGO_TARGET_POOL_SLOTS`, default 4, set it to the number of agents that build at once). `run` leases one free slot with `flock`, exports `CARGO_TARGET_DIR` and `CARGO_INCREMENTAL=0` (unless already set), runs the command and releases the slot, so a new worktree starts with registry dependencies already compiled. The lock descriptor is inherited by the command, so a slot stays leased while any process still uses it, even if the tool is killed. A slot is wiped before use when `RUSTFLAGS`, the compiler wrapper or `rustc -vV` differ from what it was built with, so mixed flags cannot pile up stale artifacts. If `status` shows a slot LEASED after `run` returned, a process the command left running in the background (for example a backend server) still holds it: find it with `fuser <pool>/slot-N.lock` and stop it. Disk is bounded by N slots of the size one build needs; `sweep` and `watchdog` keep stale artifacts from growing a slot, and `measure` shows the real size. A single shared `CARGO_TARGET_DIR` was rejected: Cargo locks the build directory, so parallel agents would block each other.
- **When there is no free slot:** `--on-busy wait` (default, `--wait` seconds, then exit 75), `temp` (a throwaway dir that is deleted afterwards) or `fail` (exit 75). `--min-free-gb G` sweeps the least recently used idle slots and refuses to start (exit 3) while free space stays below `G`.
- **Other commands:** `measure` shows where the bytes of a target dir go (deps, incremental, build, number of linked test binaries), `status` shows leases and sizes, `sweep --max-age-days 7` wipes idle slots and orphaned temp dirs, `watchdog --min-free-gb G` is the same disk check on its own, and `clean-worktree <path>` deletes the Cargo `target` directories (recognised by Cargo's `CACHEDIR.TAG`) inside a worktree. Leased slots are never swept. POSIX only.

```bash
python3 scripts/cargo_target_pool.py run -- python3 apps/development-time/SitePulse/scripts/run_tests.py --summary
python3 scripts/cargo_target_pool.py run --min-free-gb 20 -- cargo test --locked
python3 scripts/cargo_target_pool.py measure --target-dir apps/development-time/SitePulse/backend/target --json
python3 scripts/cargo_target_pool.py status
python3 scripts/cargo_target_pool.py sweep --max-age-days 7
python3 scripts/cargo_target_pool.py clean-worktree <worktree-path> --dry-run
python3 -m unittest discover -s tests/cargo_target_pool
```

Use [cargo_target_benchmark.py](scripts/cargo_target_benchmark.py) to compare the former and current
SitePulse profiles at a fixed revision. It builds all backend test executables, samples disk use,
and measures a warm target slot handoff across source trees. See the
[Cargo target benchmark](apps/development-time/SitePulse/docs/engineering-process/cargo-target-benchmark.md)
for results and prerequisites.

## 5c-3e. Unused Worktree Cleanup (`cleanup_unused_worktrees.py`)

- **Executable Script:** [scripts/cleanup_unused_worktrees.py](scripts/cleanup_unused_worktrees.py)
- **Purpose:** Removes linked worktrees that are no longer needed, without losing work. A worktree is removed only if it is not locked, was not touched within `--grace-minutes` (default 60), has no running process inside it (Linux `/proc`), is clean (no modified or untracked files), and is on a branch with a MERGED or CLOSED PR, no open PR and no unpushed commits. Being contained in `origin/master` is not enough (a just-created task worktree is), so detached worktrees are always kept. `--grace-minutes` must be at least 5. Branches are kept; git-ignored files go with the directory. It never uses `--force`. Dry run by default (no prune, no index writes); `--apply` removes and prunes. The in-use check cannot see a session that keeps no process inside its worktree, so the grace period is its only protection.
- **Tests:** `python3 -m unittest discover -s tests/cleanup_unused_worktrees`

```bash
python3 scripts/cleanup_unused_worktrees.py            # dry run
python3 scripts/cleanup_unused_worktrees.py --json     # dry run, JSON
python3 scripts/cleanup_unused_worktrees.py --apply    # remove eligible worktrees
```

## 5c-4. PR Review Bot (`review_bot.py`)

- **Executable Script:** [scripts/review_bot.py](file:///scripts/review_bot.py)
- **Purpose:** Posts PR reviews and comments as the `local-reviewer-agent` GitHub App instead of a personal account (AGENTS.md rule 14). It signs the app JWT with `openssl`, mints and caches an installation token, and submits real reviews. `--commit` refuses to post if the PR head moved after the review was written. Configuration comes from the untracked `.env` (`REVIEW_BOT_APP_ID`, `REVIEW_BOT_INSTALLATION_ID`, `REVIEW_BOT_KEY`, `REVIEW_BOT_REPO`). The worktree's `.env` is read first, then the main checkout's.

```bash
python3 scripts/review_bot.py whoami --json
python3 scripts/review_bot.py review 123 --event APPROVE --body-file review.md --commit <head-sha>
python3 scripts/review_bot.py review 123 --event REQUEST_CHANGES --body-file review.md --commit <head-sha>
python3 scripts/review_bot.py comment 123 --body-file note.md
python3 scripts/review_bot.py gh -- api repos/{owner}/{repo}/pulls/123/reviews   # any gh call as the bot
python3 -m unittest discover -s tests/review_bot
```

## 5d. Harness CLI (`harness/harness_cli.py`)

- **Purpose:** Task DAG scheduler and verification loop. `verify --task <id>` runs the global build gates, the task's `gates` and its named `acceptance_tests` (read-only). `--record` (CI only) writes `.specify/evidence/<task>.json` (git SHA, gate results, timestamps) and updates the status with a retry budget (FAILED, then BLOCKED). `python3 harness/rtm_validator.py` accepts a VERIFIED requirement only with passing evidence from the current commit.

```bash
python3 apps/development-time/SitePulse/harness/harness_cli.py status
python3 apps/development-time/SitePulse/harness/harness_cli.py gates
python3 apps/development-time/SitePulse/harness/harness_cli.py verify --task task-16 --no-global --json
```

## 5e. Password Hash Generator (`hash-password`)

- **Binary:** `apps/development-time/SitePulse/backend/src/bin/hash_password.rs`
- **Purpose:** Prints the argon2id PHC hash of a password read from stdin, for seed files and manual account resets. Plaintext and placeholder hashes are rejected by the backend.

```bash
echo -n 'new-password' | cargo run --quiet --bin hash-password   # from backend/
```

---

## 6. Durable Engineering Harness (`development_harness.py`)

- **Skill:** [.agents/skills/team-orchestration/SKILL.md](.agents/skills/team-orchestration/SKILL.md)
- **Guide:** [apps/development-time/SitePulse/docs/engineering-process/engineering-harness.md](apps/development-time/SitePulse/docs/engineering-process/engineering-harness.md)
- **Runtime:** `scripts/development_harness.py` (Python 3.12+, Docker for execution).
- **Planner compatibility:** `scripts/team_orchestrator.py`; plans only, unresolved model targets without capabilities.
- **Capabilities:** five specialized roles plus conditional Architect, risk floors, live target validation, SQLite scheduling, decimal budgets, per-attempt evidence, cancellation/recovery, container isolation and trusted final-candidate gates.
- **CLI:** `plan`, `create`, `step`, `run`, `status`, `cancel`, `recover`, `events`, `audit`, `evaluate`, `validate-policy`, `sitepulse-policy`, `t3-dispatch`, `t3-submit`, `t3-heartbeat`; `--help` and `--json` supported.
- **T3 transport:** `--t3-catalog` (saved `orchestrator_capabilities` output) routes roles to T3 child-agent models from `config/engineering-harness/t3-registry.json`; the T3 orchestrator sends each `t3-dispatch` payload via `delegate_task` and returns the child's message with `t3-submit`.

```bash
python3 scripts/development_harness.py --json plan --task "Implement payment reconciliation" --financial
python3 scripts/development_harness.py --json evaluate --cases config/engineering-harness/routing-cases.json
python3 -m unittest discover -s tests/engineering_harness -v
```

Execution needs a digest-pinned bridge/toolchain image and operator policy. The bundled gateway bridge uses live `/v1/models` and Chat Completions through an external credential-brokering proxy. Registry tiers/prices require operator evaluation; fixture results do not establish model quality. Existing SitePulse checks are reused through a generated policy. Full setup and protocol schemas are in the guide.

### Structured Engineering Harness CI Evidence (`ci_report.py`)

- **Executable:** `scripts/engineering_harness/ci_report.py`
- **Purpose:** Run the harness unittest, fixture, and Docker gates while preserving named case outcomes, suite completion/counts/durations, and workflow/run/attempt/tested-SHA/catalogue provenance. Reconcile scenario evidence and write the GitHub Actions job summary and report artifact.
- **Usage:** `python3 -m scripts.engineering_harness.ci_report run [--output-dir PATH] [--json]`; validate the final producer result with `python3 -m scripts.engineering_harness.ci_report check [--report PATH] [--json]`.
- **Workflow:** `.github/workflows/engineering-harness-ci.yml`; report schema and mappings: `specs/engineering-harness/`.

### Engineering Harness Pages (`harness_pages.py`)

- **Executable:** `scripts/engineering_harness/harness_pages.py`
- **Purpose:** Project validated harness CI artifacts into public-safe latest, history, and per-run Pages routes; escape catalogue and case labels, preserve run/attempt/SHA provenance, retain out-of-order evidence without promoting stale reports, and scan the complete staged site for private diagnostic markers.
- **Usage:** `python3 scripts/engineering_harness/harness_pages.py build --site PATH --report PATH --catalogue PATH --evidence PATH [--current-sha SHA] [--json]`; use `record-missing`, `verify`, `verify-remote`, `verify-content`, `mark-master`, `placeholder`, and `rerender` (redraws archived pages from stored data with the current template; SitePulse CI runs it on every Pages build) for missing-artifact handling, publication checks, complete staged-site credential scans, and lifecycle handling. All commands support `--help` and `--json`.
- **Workflow:** `.github/workflows/engineering-harness-pages.yml` publishes harness evidence after trusted master runs, while `.github/workflows/sitepulse-ci.yml` publishes SitePulse reports on master pushes. Both publish through the Pages archive and verify the public routes.

### Core Rules:
1. **Notice Repetitive Need:** If an ad-hoc query or multi-step command is executed more than once, extract and structure it.
2. **Author in Python:** Build with `argparse`, type annotations, structured table output, and `--json` support.
3. **Persist & Symlink:** Store in project `scripts/` (with workspace root symlinks where appropriate) and set executable permissions.
4. **Register in Skills:** Keep `skills.md` and `.agents/skills/` up to date so future sessions immediately discover and leverage the tool.
## 5b-5. Person Integrity Baseline (`person_integrity_report.py`)

- **Executable Script:** `apps/development-time/SitePulse/scripts/person_integrity_report.py`
- **Purpose:** Read-only baseline for people without a site, household members without a person link, multiple active logins, primary contacts that do not match a person on their unit, likely duplicate person groups, and unit count.
- **Usage:** `python3 apps/development-time/SitePulse/scripts/person_integrity_report.py [--json]`
- **Database:** Uses `DATABASE_URL` or `DB_HOST`, `DB_PORT`, `DB_USER`, and `DB_PASS`. Requires `psql` on `PATH`.

## 5b-6. Test Strategy Scanner (`test_strategy_scan.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/test_strategy_scan.py](file:///apps/development-time/SitePulse/scripts/test_strategy_scan.py)
- **Strategy:** [apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md](file:///apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md) ("Method and reproduction")
- **Purpose:** Reproduces the current-state assessment of the test strategy. Classifies every Rust, Dart and Python test by how CI runs it (gate, DB gate, conditional, never run, silent skip), flags shortcuts (no or weak assertions, unwrap-only, wait-only GUI checks, fixed sleeps, swallowed results) and joins the result with the Gherkin catalogue to find scenarios covered only on paper (never-run, wrapper-only, file-level or script-only links).

## 5b-6a. Rust Acceptance ID Validator (`validate_rust_acceptance_ids.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/validate_rust_acceptance_ids.py](file:///apps/development-time/SitePulse/scripts/validate_rust_acceptance_ids.py)
- **Purpose:** Checks every `rust:lib::…` acceptance ID in the task DAG against Cargo Nextest's compiled library test inventory, including full module paths. Missing and ignored tests fail validation. The Rust CI job runs it after the Rust gate to reuse the build already performed.
- **Usage:** `python3 apps/development-time/SitePulse/scripts/validate_rust_acceptance_ids.py --test-list <cargo-nextest-json> [--json]`; generate the inventory with `cargo nextest list --locked --profile ci --features e2e --lib --message-format json`.

### Quick Usage Examples:
```bash
cd apps/development-time/SitePulse
python3 -I scripts/test_strategy_scan.py                     # totals, never-run tests, mis-covered scenarios
python3 -I scripts/test_strategy_scan.py --json              # the same summary as JSON
python3 -I scripts/test_strategy_scan.py --output scan.json  # every test and scenario row
```

### Product-owner journey runner

`python3 scripts/po_journey_run.py lint --json` validates the journey catalogue.
Start the PM Workbench with `pm_workbench.py up --e2e-semantics`, use `run --journey J-MGR-01`, followed by
`report <run-id>` to regenerate the HTML. See the
[SitePulse test strategy](apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md#agentic-screen-based-journey-tests).

The journey catalogue and run results are managed with `scripts/po_journey_catalog.py` (`lint`, `render`, `new-run`, `record`, `due`, `compare`; `--help`, `--json`): [layout](apps/development-time/SitePulse/docs/testing/po-journeys/README.md).

Agent-driven runs (no model API key) use `scripts/po_journey_session.py` (`--help`, `--json`): one isolated
database, backend, web app and persistent headless browser per tester (`up N`, `browser N`, `do N <command>`,
`down N`), following [.agents/rules/agentic-journey-testing.md](.agents/rules/agentic-journey-testing.md).

## 5b-7. Product Manager Test Workbench (`pm_workbench.py`)

- **Executable Script:** [apps/development-time/SitePulse/scripts/pm_workbench.py](file:///apps/development-time/SitePulse/scripts/pm_workbench.py) (symlinked to `scripts/pm_workbench.py`)
- **Purpose:** One-command sandbox launcher, scenario preset seeder, and deterministic E2E clock controller for Product Manager and manual verification workflows.
- **Subcommands:**
  - `up`: Starts local PostgreSQL database, Axum Rust backend (with `--features e2e`, `SITEPULSE_E2E=true`, `APP_ENV=development` on `:8080`), Flutter Web client on `:9090`, and the Workbench Web UI on `:9095`, recording runtime PIDs in `~/.sitepulse/workbench.pid`. Notifications are only logged: the Gmail and webhook variables from the shell or `backend/.env` are not passed to the backend unless you add `--allow-real-notifications`.
  - `down`: Cleanly stops all workbench processes recorded in the pidfile, including the Workbench Web UI (`--stop-db` to also stop database containers).
  - `serve`: Runs only the Workbench Web UI in the foreground (`--ui-port`, `--api-url`, `--state-file`).
  - `seed <preset>`: Seeds any canonical preset via `pm_scenarios.seeder` — `F0`–`F7` plus `F8_CAPITAL`, `F9_RECON` and `F10_GOVERNANCE`, with `F8`/`F9`/`F10` accepted as aliases — sets the simulated clock to the preset's reference date, and outputs a formatted Cheat Sheet table or structured JSON.
  - `clock <set|advance|tick|reset|clear|status|get>`: CLI wrapper calling `/api/clock` (`status`/`get` read it with `GET`; `reset`/`clear` return to the real wall clock) for deterministic test time advancement.
  - `status`: Inspects live workbench processes, PID state, backend API health and Workbench UI health.
- **Manual playbook:** [PM_TEST_PLAYBOOK.md](apps/development-time/SitePulse/docs/testing/PM_TEST_PLAYBOOK.md) is the human-facing walkthrough built on this tool: quick start, the six complexity packs A–F with their exact expected balances, the 15-minute release smoke check and the bug-bundle handoff. [TEST_STRATEGY.md](apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md) names it as the manual and exploratory lane.
- **Safety Guardrail:** Strictly refuses execution if `APP_ENV=production` or `ENVIRONMENT=production`.
- **Output:** Supports `--help` and `--json` on all subcommands. Zero floating-point arithmetic for financial figures.

### Workbench Web UI (zero-dependency, `http://localhost:9095`)

- **Modules:** [scripts/pm_workbench_web.py](file:///apps/development-time/SitePulse/scripts/pm_workbench_web.py) (standard-library `http.server`) and [scripts/pm_workbench_ui.html](file:///apps/development-time/SitePulse/scripts/pm_workbench_ui.html) (single page, no external assets or CDN).
- **Scenario Gallery:** Presets grouped into packs A–F with a one-click **Prepare Scenario** button per preset; the button seeds the preset and pins the simulated clock to its reference date.
- **Active Scenario Cheat Sheet:** Site name and ID, simulated reference date, expected site totals, unit-by-unit expected balances, persona credentials and the focused PM checklist.
- **Reset Current Scenario:** Re-provisions the active preset exactly as it was first prepared.
- **Time Machine Bar:** Shows the live simulated clock and advances it without leaving the page (`+1`, `+10`, due-day, month-end, a custom date, and a scheduler tick); reads the clock through `GET /api/clock` and writes through `POST /api/clock`.
- **Persona Quick-Launch Panel:** One-click sign-in as any persona of the active scenario in a new tab. The handoff is a developer-only deep link carrying the persona credentials in the **URL fragment** (`/#/quick-login?...`), so no password reaches a web server, its access log or a `Referer` header; the Flutter app consumes it, replaces the address bar with the clean tab URL, and stays structurally disabled in production/release builds.
- **Verify Ledger Health:** Runs the journey invariants I1–I12 against the active site and renders a green/red scorecard. Automated invariants (I1, I4, I6, I10, I11) execute site-scoped SQL; journey-only invariants (I2, I3, I5, I7, I8, I9, I12) are reported as `MANUAL` with the covered suite named, so the card never claims a pass it did not check. It also lists any site-scoped row in `v_integrity_violations`.
- **Export Bug Bundle:** Produces a redacted Markdown bundle with the preset, simulated clock, site, persona roster (passwords never exported), scorecard, checklist and correlated backend 4xx/5xx request fields, then offers copy-to-clipboard and `.md` download.
- **JSON API:** `GET /api/presets` (gallery), `POST /api/seed` (`{"preset": "F5"}`), `GET /api/active` (cheat sheet or `null`), `POST /api/reset` (re-provision), `GET /api/clock` (simulated clock), `POST /api/clock` (`{"action": "advance", "date": "..."}`), `POST /api/ledger-health` (scorecard), `POST /api/bug-bundle` (`{"notes": "..."}` → `{"markdown": "..."}`), `GET /healthz`.
- **Single source of truth:** Clocks, totals, unit balances and checklists come from `pm_scenarios`, so the UI cannot drift from the seeder the E2E suite uses.
- **Active state:** Stored in `~/.sitepulse/workbench-active.json` so a UI restart keeps showing the last prepared scenario.
- **Same-origin guardrails:** the UI accepts only loopback `Host` headers (so a DNS-rebinding page cannot read the cheat sheet), rejects a foreign `Origin`, and requires `Content-Type: application/json` on `POST` (which forces a CORS preflight this server never approves). It binds to loopback and refuses a non-loopback bind unless `--allow-remote` is given.
- **Redaction:** Every exported value passes through `pm_ledger_health.redact_text` (LOGGING_STANDARDS.md §5): secrets, bearer tokens, e-mails, IBANs and Turkish id numbers are masked; backend log free text and unlisted fields never reach the bundle, only `request_id`, `trace_id`, `method`, `path`, `status` and `latency_ms`.
- **Standalone CLI:** `python3 scripts/pm_ledger_health.py check --site-id 42 [--json]` and `bundle --site-id 42 --preset F5 --output bug.md` work without the UI, using the same SQL checks.
- **Tests:** `python3 -m unittest harness.tests.test_pm_workbench_web harness.tests.test_pm_workbench harness.tests.test_pm_ledger_health`

### Quick Usage Examples:
```bash
# Start local development sandbox with E2E clock and the Workbench Web UI
pm_workbench.py up
# then open http://localhost:9095 and click "Prepare F5"

# Run only the Workbench Web UI against an already-running backend
pm_workbench.py serve

# Seed reference scenario F5 and print Cheat Sheet
pm_workbench.py seed F5

# Output Scenario Manifest as JSON
pm_workbench.py seed F5 --json

# Advance deterministic clock to test overdue dues transitions
pm_workbench.py clock advance 2026-11-29

# Trigger deterministic scheduler tick
pm_workbench.py clock tick

# Shut down workbench processes
pm_workbench.py down
```

## 5b-8. WebKit Load Soak (`webkit_load_soak.py`)

Counts rare WebKit crashes (CanvasKit "Out of bounds memory access", dead renderers) over hundreds of page loads. No backend needed. Use it when upgrading Playwright, or the Flutter SDK that ships CanvasKit, to see whether the launch workarounds in `e2e/conftest.py` are still needed (issue #527).

```bash
python3 apps/development-time/SitePulse/scripts/webkit_load_soak.py --web <built-web-dir> --docker --loads 800
```

`--env KEY=VALUE` overrides a launch variable, `--json` prints the counts. Exit 0 means every load was clean.

---

## 7. Cross-Provider Token Consumption Tracker (`token_tracker.py`)

- **Executable Script:** [scripts/token_tracker.py](file:///scripts/token_tracker.py)
- **Configuration:** [config/provider-quotas.json](file:///config/provider-quotas.json)
- **Database Ledger:** `.agents/local/token_ledger.sqlite3` (SQLite WAL mode `0600`)
- **Purpose:** Standalone, independently verifiable local token and quota tracker providing unified visibility across Claude, Codex, Gemini, Copilot (DeepSeek overflow), and T3 Code child sessions. Implements Track B of the Token-Aware Harness & Handover architecture, exposing the read-only `provider_health` contract consumed by Track A.

### Subcommands & Capabilities:
- `ingest [--provider all|claude|codex|gemini|copilot|harness] [--json]`: Incrementally parses new log lines and `runs.sqlite3` attempts since last cursor; idempotent via `source_event_key`.
- `record --provider ... --model ... --input N --output N [--event 429 --reset-at ...]`: Direct push endpoint for hooks, gateway bridge, or 429/exhaustion events.
- `health [--json]`: Outputs `HEALTHY | THROTTLED | EXHAUSTED`, rolling window burn, and `reset_at`. Single read-only contract consumed by Track A (`routing.py`, `t3.py`, and Coordinator).
- `report --by provider|model|issue|pr|agent|run --since 7d [--json]`: Summarizes tokens, cache hit rate, Copilot premium requests, and `Decimal` estimated cost, explicitly tagging accuracy (`exact`, `request_metered`, `estimated`, `reserved_estimated`).
- `budget-check --provider ... --model ... [--json]`: Fast exit-code gate (`0` OK, `10` WARN/THROTTLED, `20` EXHAUSTED) for hooks, `t3-dispatch`, and pre-dispatch checks.

### Quick Usage Examples:
```bash
# Check provider health and quota burn
python3 scripts/token_tracker.py health
python3 scripts/token_tracker.py health --json

# Run pre-dispatch budget gate
python3 scripts/token_tracker.py budget-check --provider claude --model claude-sonnet-5-5

# Ingest new local logs
python3 scripts/token_tracker.py ingest --provider all

# Generate consumption report
python3 scripts/token_tracker.py report --by provider --since 7d
python3 scripts/token_tracker.py report --by issue --since 7d --json
```

---

## 8. Unified Local Control Console & Desktop MCP Adapter (`harness_console.py` + `harness_mcp.py`)

- **Executable Scripts:** [scripts/harness_console.py](file:///scripts/harness_console.py) (Web + CLI) and [scripts/harness_mcp.py](file:///scripts/harness_mcp.py) (stdio JSON-RPC 2.0 MCP server)
- **Database Queue:** `.agents/local/harness_console.sqlite3` (SQLite WAL mode `0600`, append-only `operator_commands` with SHA-256 hash chain and UPDATE/DELETE triggers)
- **Purpose:** Loopback-only (`127.0.0.1`) live control plane and synchronized CLI/MCP surface for provider health & DeepSeek USD cap visibility, active leases & T3/durable runs (reserved vs. correlated tokens), SSE log/event streaming (`tail`), correlated timelines, IDE pickup briefs, and anytime operator interventions (`dispatch`, `pause`, `resume`, `kill`, `steer`, `handover`, `pin`, `unpin`, `takeover`, `set-budget`, `mark-status`, `set-gate`, `approve`, `pickups`) consumed deterministically by `harness_coordinator.py`.
- **MCP Tools:** `dispatch_task`, `steer_task`, `handover_task`, `pause_task`, `kill_task`, `get_status`, `list_pickups`, `harness` (status/stats/start/stop/restart). Lifecycle attempts are recorded with actor and transport in the append-only command queue and acknowledged with applied/failed outcomes.
- **Cross-client command:** `/harness` is registered as a native agent skill for T3/Codex/Antigravity (`.agents/skills/harness`), Claude (`.claude/skills/harness`), and GitHub Copilot (`.github/skills/harness`). It uses the `harness` MCP tool when configured and otherwise calls the equivalent local CLI.
- **Lifecycle authorization:** `start`, `stop`, and `restart` require local `HARNESS_ALLOW_LIFECYCLE_CONTROL=1` (also accepts `true`, `yes`, or `on`) in the client process environment. `status` and `stats` are read-only and do not require opt-in.
- **Privacy & Security:** Strictly loopback-only with Host/Origin/Referer/Sec-Fetch-Site/JSON Content-Type CSRF protection; never exposes provider/GitHub App keys or raw Track B transcript message content.

### Quick Usage Examples:
```bash
# Phone-friendly shortcuts for the local harness
./h s       # console, coordinator, and review status
./h rr      # restart the review dispatcher
./h up      # start the harness stack

# Single command: ingest telemetry + start loopback web console + start coordinator
python3 scripts/harness_stack.py up
python3 scripts/harness_stack.py watch --once --json   # watchdog check; without --once it loops every 30 s and restarts any service that is down
# user service: cp deploy/systemd/harness-watchdog.service ~/.config/systemd/user/ && systemctl --user enable --now harness-watchdog
python3 scripts/harness_stack.py up --open
python3 scripts/harness_stack.py status --json
python3 scripts/harness_stack.py logs --lines 50
python3 scripts/harness_stack.py down

# Or start individual components manually:
# Start loopback web dashboard (http://127.0.0.1:9096)
python3 scripts/harness_console.py serve

# Inspect unified provider health, active board, and controls
python3 scripts/harness_console.py status --json

# Stream redacted operational logs and correlated timeline
python3 scripts/harness_console.py tail --issue 550 --lines 50
python3 scripts/harness_console.py timeline --issue 550 --json

# Operator interventions
python3 scripts/harness_console.py pause --issue 550 --json
python3 scripts/harness_console.py steer --issue 550 --note "Keep Decimal precision" --json
python3 scripts/harness_console.py handover --issue 550 --to codex --json
python3 scripts/harness_console.py set-budget --provider copilot-deepseek --usd 30.00 --json
python3 scripts/harness_console.py pickups --json

# Inspect or control the stack from any client terminal
python3 scripts/harness_console.py harness status --json
python3 scripts/harness_console.py harness stats --json
python3 scripts/harness_console.py harness restart --json

# Run stdio MCP adapter for Desktop/IDE clients
python3 scripts/harness_mcp.py --list-tools --json
python3 scripts/harness_mcp.py

# Register it with Claude Code, Codex and Antigravity (T3 Code inherits Claude/Codex)
python3 scripts/harness_mcp_register.py register          # or: check | remove, --client, --no-lifecycle, --json

# Cross-agent shared blocker notices
python3 scripts/agent_notify.py post --sender "<name>" --kind blocker --ref "#1118" --message "<summary>" --json
python3 scripts/agent_notify.py list --json
python3 scripts/agent_notify.py resolve --ref "#1118" --by "<name>" --json
python3 scripts/agent_notify.py peers --json
```

## SitePulse Migration Creator (`new_migration.py`)

Never number a migration by hand: `python3 apps/development-time/SitePulse/scripts/new_migration.py <name>` (`--json`) creates `backend/migrations/V<UTC timestamp>__<name>.sql`; `build.rs` registers it.

## Claude cloud setup (`scripts/cloud_setup.sh`)

Installs Flutter, `graphify`, `cargo-nextest` and the SitePulse Python, Flutter and Rust dependencies on a Claude cloud container (run as root: `bash scripts/cloud_setup.sh`). The cloud environment keeps its own copy of these steps in its "Setup script" setting; change both together.
