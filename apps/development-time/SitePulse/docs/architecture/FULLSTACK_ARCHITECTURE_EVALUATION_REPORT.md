# SitePulse Full-Stack Architecture Evaluation Report (Frontend & Backend)

> **Date:** 2026-12-03  
> **Scope:** `apps/development-time/SitePulse/backend` (Rust 2021 / Axum 0.8 / Tokio / PostgreSQL / `rust_decimal`) & `apps/development-time/SitePulse/flutter` (Flutter / Dart 3.13 / Material 3 / `decimal` / `http`)  
> **Companion Standards:** [ARCHITECTURE_STANDARDS.md](../standards/ARCHITECTURE_STANDARDS.md), [RUST_STANDARDS.md](../standards/RUST_STANDARDS.md), [UX_USABILITY_STANDARDS.md](../standards/UX_USABILITY_STANDARDS.md), [LOGGING_STANDARDS.md](../standards/LOGGING_STANDARDS.md)  
> **Fitness Enforcement Tool:** [`scripts/architecture_fitness_lint.py`](../../scripts/architecture_fitness_lint.py) (baseline: [`scripts/architecture_fitness_baseline.json`](../../scripts/architecture_fitness_baseline.json))

---

## 1. Executive Summary & Architectural Scorecard

SitePulse has matured into a substantial multi-tenant residential & financial platform (**137 Rust files / 70,034 LOC**, **144 Dart files / 49,067 LOC**, **57 SQL migrations**, **47 Rust integration suites**, **56 Flutter test files**, and **13 automated lint/verification gates** in `run_tests.py`).

The project exhibits a striking **architectural duality**:

- **Where automated guardrails exist, architectural discipline is remarkably strong.**
  - Backend `src/domain/` (24 files, 4,964 LOC) is **100% pure and acyclic** (`rust_standards_lint.py`).
  - Backend `src/services/` has **0 imports** of `crate::handlers` or `axum::`.
  - Global lock-across-await (`lock_scope_lint.py`), tenant isolation / RLS (`tenant_isolation_lint.py`), and discarded DB writes (`memory_persistence_lint.py`) all report **0 violations**.
  - Frontend `lib/ui/design_system/` (16 files, 1,242 LOC) has **0 controller or API imports**, **0 Dart file-level import cycles**, and **0 `flutter_reuse_inventory.py --check` findings**.
- **Where structural boundaries were never enforced mechanically, severe architectural erosion accumulated.**
  - **Backend:** The single-crate layout allows **19 bidirectional top-level module cycles** (`db <-> services`, `models <-> services`, `db <-> state`, `services <-> state`, `auth <-> db`, `authorization <-> db`, etc.), **223 raw SQL statements embedded in 17 service files**, **9 handler files calling `crate::db` directly** (plus 19 raw SQL statements in handlers), **200 dual-state `pool-branch` sites** tied to the eager in-memory `AppStateInner` cache, **26 files > 800 LOC**, and request-body JSON rewriting inside `auth.rs` middleware.
  - **Frontend:** There is **no `lib/data/` layer** — HTTP clients live inside `lib/domain/services/`, `ApiClient` is a **static global mutable singleton** blocking dependency injection and parallel test isolation, **`DashboardController` has grown into a 6,678-LOC God Object** (~145 methods, ~303 fields across 6 `part` files) referenced directly by **44 UI files**, **`main.dart` wraps `MaterialApp.router` in a `ListenableBuilder` on `DashboardController`** (amplifying every minor state change into an app-root rebuild), **21 non-controller UI files bypass controllers/repositories to import `*_api.dart` directly** (71 direct API calls), and `lib/ui/components/` conflates reusable primitives with 15,096 LOC of feature screens.

### Architectural Scorecard

| Dimension | Backend (Rust) | Frontend (Flutter) | Key Evidence |
| :--- | :---: | :---: | :--- |
| **Domain Core Purity** | **A** | **C+** | Rust `src/domain/` has 0 outer imports. Flutter `lib/domain/services/` mixes HTTP clients & browser APIs with domain logic. |
| **Layer Separation & Direction** | **C-** | **D+** | Rust has 19 top-level module cycles, 26 reverse edges (`db`/`models` → `services`/`state`), 9 handlers → `db`. Flutter has 21 UI files calling `*Api` directly and bidirectional `ui/dashboard` ↔ `ui/components` ↔ `ui/features`. |
| **State Management & Concurrency** | **C** | **D** | Rust fixed lock-across-await (0 violations) and Argon2 `spawn_blocking`, but retains single-node eager RAM state (`pool-branch`: 200). Flutter centers everything on a 6,685-LOC `DashboardController` + app-root `ListenableBuilder`. |
| **Modularity & Cohesion** | **C-** | **C-** | 26 Rust files > 800 LOC (max 3,729 LOC); 11 Dart files > 800 LOC (max 2,338 LOC; `DashboardController` 6,678 LOC). |
| **Design System & Reuse** | **A-** | **A-** | Shared Rust domain primitives (`apportion`, `TrIban`, `fold_turkish`, `NormalizedEmail`) and Flutter `ui/design_system/` + `Sp*` catalogue are well enforced. |
| **Security & Multi-Tenancy** | **A-** | **B+** | Split-role PostgreSQL RLS, `TenantScope`, `tenant_isolation_lint.py` (0 findings), `security_lint.py`. Middleware body-rewriting in `auth.rs` remains an architectural smell. |
| **Testability & Verification Gates** | **A-** | **B** | 13 fast lint gates, 47 Rust integration suites, 56 Flutter tests, shared `financial_cases.json`. Missing: static import-boundary gate, OpenAPI-to-Dart drift gate, DI for Flutter `ApiClient`. |

---

## 2. Codebase Footprint & Live Lint Telemetry

Measured directly on the repository (`2026-12-03`):

### Backend (`apps/development-time/SitePulse/backend/src`) — 137 files, 70,034 LOC

| Layer / Folder | Files | LOC | Share | Largest Files |
| :--- | ---: | ---: | ---: | :--- |
| `src/services/` | 52 | 31,345 | 44.8% | `site_admin_service.rs` (3,729), `payment_tracking_service.rs` (2,823), `accounting_service.rs` (1,287) |
| `src/db/` | 23 | 10,125 | 14.5% | `payment_repository.rs` (1,451), `sync.rs` (1,237), `dues_repository.rs` (1,128), `unit_repository.rs` (1,051) |
| `src/handlers/` | 17 | 9,990 | 14.3% | `reconciliation.rs` (2,358), `payments_phase3.rs` (1,581), `system.rs` (1,219), `site_admin.rs` (976) |
| `src/` (root modules) | 15 | 8,283 | 11.8% | `state.rs` (1,241), `auth.rs` (1,209), `openapi.rs` (1,148), `authorization.rs` (854), `scheduler.rs` (802) |
| `src/models/` | 4 | 5,267 | 7.5% | `models/mod.rs` (2,906), `models/payments_phase3.rs` (1,776) |
| `src/domain/` | 24 | 4,964 | 7.1% | `occupancy_proration.rs` (742), `unit_state.rs` (646) |
| `src/bin/` | 2 | 43 | 0.1% | — |

### Frontend (`apps/development-time/SitePulse/flutter/lib`) — 144 files, 49,067 LOC

| Layer / Folder | Files | LOC | Share | Largest Files |
| :--- | ---: | ---: | ---: | :--- |
| `lib/ui/components/` | 32 | 15,096 | 30.8% | `payment_tracking_page.dart` (1,769), `capital_projects_view.dart` (1,606), `unit_matching_criteria_card.dart` (836) |
| `lib/ui/dashboard/` | 17 | 11,178 | 22.8% | `dashboard_controller.dart` (1,994) + 5 `part` files = **6,678 LOC**; `dashboard_screen.dart` (696) |
| `lib/ui/residents/` | 24 | 8,591 | 17.6% | `owners_residents_registration.dart` (1,040), `owners_residents_unit_card.dart` (823) |
| `lib/domain/models/` | 9 | 3,824 | 7.8% | `dues_models.dart` (2,338), `payments_phase3_models.dart` (531), `payments_phase2_models.dart` (397) |
| `lib/ui/payments/` | 8 | 2,625 | 5.4% | `resident_self_service.dart` (565), `finance_hub_page.dart` (513), `operating_budget_page.dart` (509) |
| `lib/domain/services/` | 14 | 2,423 | 5.0% | `api_client.dart` (470), `person_directory_api.dart` (439), `bank_file_parser.dart` (342), `payments_phase3_api.dart` (334) |
| `lib/ui/auth/` | 9 | 2,073 | 4.2% | `dev_quick_login.dart` (858), `login_screen.dart` (466) |
| `lib/ui/design_system/` | 16 | 1,242 | 2.5% | Clean, isolated reusable widgets (`Sp*`) |
| Other (`theme`, `navigation`, `repositories`, `logging`, `formatting`, `l10n`, `validation`, `errors`, `usecases`, `testing`, `main.dart`) | 14 | 1,788 | 3.7% | `app_theme.dart` (383), `app_logger.dart` (354), `app_router.dart` (185) |

### Existing Lint Gates Snapshot

| Gate Script | Status | Current Ratchet / Debt Counts |
| :--- | :---: | :--- |
| `rust_standards_lint.py --no-fmt` | PASS | `unwrap`: 34, `expect`: 0, `string-error`: 63, `pool-branch`: 200, `unformatted-file`: 0 |
| `lock_scope_lint.py` | PASS | 0 violations (no global lock held across DB/network `.await`) |
| `tenant_isolation_lint.py` | PASS | 0 violations (`TenantScope`, object paths, guessed tenant, tx binding, RLS) |
| `memory_persistence_lint.py` | PASS | 0 violations |
| `flutter_reuse_inventory.py --check` | PASS | 0 reuse rule violations (adoption: `AppSpacing` 371 vs `EdgeInsets` 602; `SpTone` 138 vs raw colors 146) |
| `ui_style_lint.py` | PASS | Baseline: `literal-font-size`: 586, `raw-color`: 30 |
| `logging_standards_lint.py` | PASS | Baseline: `raw-debug-print`: 49 |

---

## 3. Backend Architecture Evaluation (Rust / Axum / PostgreSQL)

### 3.1 Intended vs. Actual Dependency Graph

```mermaid
flowchart TD
    H["handlers/ (17 files, 9,990 LOC)"]
    S["services/ (52 files, 31,345 LOC)"]
    D["domain/ (24 files, 4,964 LOC) — PURE"]
    M["models/ (4 files, 5,267 LOC)"]
    DB["db/ (23 files, 10,125 LOC)"]
    ST["state.rs + auth.rs + authorization.rs"]

    H -->|"126 refs (OK)"| S
    H -.->|"78 refs in 9 files (BYPASS)"| DB
    S -->|"138 refs (OK)"| D
    S -->|"392 refs (OK)"| DB
    S -->|"68 refs + 200 pool branches"| ST
    DB -.->|"13 reverse refs (CYCLE)"| S
    DB -.->|"9 reverse refs (CYCLE)"| ST
    M -.->|"3 reverse refs (CYCLE)"| S
    M -.->|"1 reverse ref (CYCLE)"| ST
    DB -->|"28 refs (OK)"| D
```

### 3.2 Remediation Status of Prior Nov 2026 Backend Flaws (`AF-01`–`AF-10`)

Comparing against [BACKEND_ARCHITECTURE_FLAWS_REPORT.md](BACKEND_ARCHITECTURE_FLAWS_REPORT.md):

| Prior ID | Topic | Current Status (Dec 2026) | Evidence |
| :--- | :--- | :---: | :--- |
| **AF-01** | In-Memory Dual-State Paradox | **STILL OPEN (Partial Port)** | `AppStateInner` still loads all entities into RAM; `pool-branch`: 200. However, `db/finance_store.rs` (53 service refs) establishes the right persistence-port pattern for SPEC-009. |
| **AF-02** | Holding Global Lock Across `.await` | **FIXED & ENFORCED** | `lock_scope_lint.py` reports **0 violations**; Argon2 hashing now runs inside `tokio::task::spawn_blocking` (`auth.rs:622,638`). |
| **AF-03** | Cross-Tenant BOLA Leaks | **FIXED & ENFORCED** | `TenantScope`, PostgreSQL RLS (`sp_enable_tenant_rls`), split runtime DB role in CI, `tenant_isolation_lint.py` (0 findings), `db_tenant_isolation_tests.rs`, `architecture_flaws_regression_tests.rs`. |
| **AF-04** | Un-namespaced `unit_members` keys | **PARTIALLY MITIGATED** | Scoped lookups added, though `unit_members` map in `AppStateInner` still persists as part of the dual-state cache. |
| **AF-05** | Middleware JSON Body Rewriting | **STILL OPEN** | `auth.rs:1007-1035` still consumes, parses to `serde_json::Value`, mutates `site_id`, and re-serializes every `POST/PUT/PATCH/DELETE` body. |
| **AF-06** | Advance Balance Coalescing | **FIXED** | `state.rs:149-155` splits advances by debtor (`UnitAdvance`) plus `person_advance_holds` and `pending_exit_advance_reservations`. |
| **AF-07** | Destructive Unit Deletion | **FIXED** | Unit occupancy state machine (`domain/unit_state.rs`) and `db_occupancy_transitions_tests.rs` govern transitions without destroying physical units. |
| **AF-08** | String/BIGINT ID Impedance | **STILL OPEN** | `db/base.rs:175` `parse_id_to_i64` still bridges string IDs in models and `BIGINT` in PostgreSQL. |
| **AF-09** | God Modules & Layering Leakage | **IMPROVED, STILL OPEN** | `handlers/mod.rs` was split into 17 files, and `src/domain/` was extracted cleanly. Still 26 files > 800 LOC and 223 raw SQL statements inside `services/`. |
| **AF-10** | Unbounded Queries | **PARTIALLY FIXED** | Pagination added to person directory and payment tracking (`payment_tracking_service.rs`), though several in-memory clones remain unbounded. |

### 3.3 Current Backend Structural Findings

| ID | Severity | Finding | Empirical Evidence | Recommended Direction |
| :--- | :---: | :--- | :--- | :--- |
| **BE-ARCH-01** | **CRITICAL** | **Single-Node Dual-State Cache (`AppStateInner`)** | 200 `pool-branch` sites; `state.rs` (1,241 LOC) & `db/sync.rs` (1,237 LOC) duplicate PostgreSQL tables in RAM behind `Arc<RwLock<AppStateInner>>`. Blocks horizontal scaling and causes dual-write complexity. | Expand the `FinanceStore` persistence-port pattern (`db/finance_store.rs`) to domain repositories (`UnitRepository`, `DuesRepository`, `AuthRepository`) backed by traits; make PostgreSQL the sole read/write authority in DB mode and keep in-memory implementations strictly behind the same trait for fast unit tests. |
| **BE-ARCH-02** | **HIGH** | **19 Top-Level Module Cycles & 26 Reverse Layer Imports** | Single Cargo crate allows `db <-> services` (13 reverse edges incl. `billing_period_repository`), `models <-> services` (3), `db <-> state` (9 incl. `security_repository`, `billing_period_repository`), `auth <-> db/models/state/authorization/security`, `authorization <-> db`, `error <-> services`. | Break reverse edges first (move shared DTOs/value types like `ActivationDelivery`, `DuplicateReason`, `same_id`, `dues_ledger::refresh` into `domain/` or `models/`), then split into a **Cargo Workspace** (`sitepulse-domain`, `sitepulse-app`, `sitepulse-db`, `sitepulse-http`) so cycles become compile-time errors. |
| **BE-ARCH-03** | **HIGH** | **223 Raw SQL Statements Embedded in Services & 19 in Handlers** | 17 services run raw SQL directly (`site_admin_service.rs`: 67, `advance_exit_settlement_service.rs`: 25, `person_merge_service.rs`: 20, `auth_service.rs`: 15, `capital_project_service.rs`: 15, `registration_approval_service.rs`: 14, `person_import_service.rs`: 4). `handlers/system.rs` executes 18 SQL queries directly. | Move SQL exclusively to `src/db/*_repository.rs` behind repository methods; enforce via `be-service-raw-sql` and `be-handler-raw-sql` ratchets. |
| **BE-ARCH-04** | **HIGH** | **9 Handlers Bypass Services into `crate::db`** | `reconciliation.rs` (23 refs), `system.rs` (22), `dues.rs` (16), `dashboard.rs` (5), `payments.rs` (4), `site_admin.rs` (4), `residents.rs` (2), `accrual_schedule.rs` (1), `payments_phase2.rs` (1). | Keep handlers strictly thin: extract HTTP params + `TenantScope`/`AuthzContext`, delegate to service, map typed error to HTTP. |
| **BE-ARCH-05** | **HIGH (Resolved in issue #716 / PR #723, follow-up #728 / PR #731)** | **Middleware Wire-Tampering (`auth.rs:1007-1035`)** | Every write request was buffered (`to_bytes`), JSON-parsed, mutated to inject `site_id`, and re-serialized before Axum's `Json<T>` parses it a second time. Breaks multipart/streaming and hides tenancy semantics in middleware. | Retired middleware body rewriting in issue #716 / PR #723 (follow-up #728 / PR #731); `site_id`, `unit_id`, and receipt ownership checks all live explicitly in handlers and services via `TenantScope` / `AuthzContext`, guarded by `tenant_isolation_lint.py` (`unscoped-site-input`, `unscoped-unit-input`, `unscoped-object-path`). |
| **BE-ARCH-06** | **MEDIUM** | **God Modules (26 Rust Files > 800 LOC)** | `site_admin_service.rs` (3,729 LOC), `models/mod.rs` (2,906 LOC), `payment_tracking_service.rs` (2,823 LOC), `handlers/reconciliation.rs` (2,358 LOC), `models/payments_phase3.rs` (1,776 LOC). | Decompose by bounded sub-domain (e.g., split `site_admin_service` into `unit_admin_service`, `resident_admin_service`, `site_settings_service`; split `models/mod.rs` into feature model submodules). |
| **BE-ARCH-07** | **MEDIUM** | **Untyped `Result<_, String>` Errors (63 Sites)** | Tracked in `rust_standards_baseline.json` (`string-error`: 63, `unwrap`: 34). Forces handlers to guess HTTP status codes from error strings. | Require typed `thiserror` error enums on every new/modified service method and steadily lower the `string-error` ratchet. |

---

## 4. Frontend Architecture Evaluation (Flutter / Dart)

### 4.1 Intended vs. Actual Dependency Graph

```mermaid
flowchart TD
    APP["main.dart (ListenableBuilder -> MaterialApp.router)"]
    RT["ui/navigation/app_router.dart"]
    DS["ui/design_system/ (16 files, 1,242 LOC) — PURE"]
    COMP["ui/components/ (32 files, 15,096 LOC) — Mixed Primitives & Features"]
    FEAT["ui/residents + ui/payments + ui/auth (41 files, 13,289 LOC)"]
    DC["DashboardController (6 part files, 6,678 LOC, ~145 methods)"]
    REPO["domain/repositories/ (2 files, 204 LOC)"]
    API["domain/services/*_api.dart + static ApiClient (14 files, 2,423 LOC)"]
    MOD["domain/models/ (9 files, 3,824 LOC; dues_models.dart = 2,338)"]

    APP -->|"rebuilds entire MaterialApp on ANY notify()"| DC
    RT -->|"unconditional notifyListeners()"| DC
    COMP <-->|"24 vs 20 edges (BIDIRECTIONAL)"| DC
    FEAT <-->|"11 vs 9 edges (BIDIRECTIONAL)"| DC
    FEAT -->|"28 edges"| COMP
    COMP -.->|"7 reverse edges"| FEAT
    FEAT -.->|"21 UI files / 71 direct calls (BYPASS)"| API
    COMP -.->|"direct API calls"| API
    DC -->|"imports package:http + APIs"| API
    FEAT -->|"7 edges (GOOD EXEMPLAR)"| REPO
    REPO -->|"depends on API DTOs"| API
    COMP -->|"92 edges (CLEAN)"| DS
    FEAT -->|"96 edges (CLEAN)"| DS
    DC --> MOD
```

### 4.2 Frontend Strengths (Keep & Replicate)

1. **`lib/ui/design_system/` is architecturally clean:** 16 files (1,242 LOC), **0** imports of `DashboardController`, `ApiClient`, repositories, or `package:http`. Backed by `flutter_reuse_inventory.py --check`, `ui_style_lint.py`, and controller-free widget tests in `test/reusable_components_test.dart`.
2. **Zero Dart file-level import cycles:** Verified across all 143 Dart files via Tarjan SCC analysis.
3. **`PersonRepository` (`domain/repositories/person_repository.dart`) is the right template:** Abstract interface boundary (`abstract interface class PersonRepository`) enabling fake-repository widget tests without touching network state.
4. **Deep-linkable Navigator 2.0 routing (`AppRouterDelegate` / `AppRoutes`):** Supports URL-synced role tabs, forced password change gating, activation links, and post-login deep-link restoration.
5. **Strict monetary & automation discipline:** `Decimal` + `MoneyFormatter` + `readDecimal`, zero `double` in money, `testId` enforcement (`testid_lint.py`), and structured `AppLogger`.

### 4.3 Current Frontend Structural Findings

| ID | Severity | Finding | Empirical Evidence | Recommended Direction |
| :--- | :---: | :--- | :--- | :--- |
| **FE-ARCH-01** | **CRITICAL** | **God Controller (`DashboardController`)** | **6,678 LOC** across 6 `part` files (`dashboard_controller.dart` 1,994 + `residents` 1,579 + `auth` 1,142 + `reconciliation` 870 + `capital` 621 + `payments` 472), ~145 methods, ~303 fields. Referenced directly by **44 of 109 UI files**; imports `package:http/http.dart` directly. Using `part` splits files physically while keeping one giant shared mutable namespace. | Freeze growth (`fe-dashboard-controller-loc` ratchet). Extract cohesive, standalone `ChangeNotifier` ViewModels per feature (`AuthSessionStore`, `ThemeStore`, `ResidentsController`, `ReconciliationController`, `CapitalProjectsController`, `PaymentsController`) injected via `InheritedNotifier` / `Provider`. |
| **FE-ARCH-02** | **CRITICAL** | **App-Root Rebuild Amplification** | `main.dart:76-91` wraps `MaterialApp.router` in `ListenableBuilder(listenable: widget.controller)` solely to read `isDarkMode`. Simultaneously, `app_router.dart:62-86` calls `notifyListeners()` unconditionally on every `DashboardController` notification (even when auth/role/tab didn't change). Every search keystroke or loading toggle anywhere triggers root-level router & `MaterialApp` rebuilds. | Split `ThemeMode` into a dedicated `ValueNotifier<ThemeMode>` and only notify `AppRouterDelegate` when `(isAuthenticated, requiresPasswordChange, userRole, siteAdminPath)` actually changes. |
| **FE-ARCH-03** | **HIGH** | **Static Global Singleton `ApiClient` & Missing DI** | `domain/services/api_client.dart` has a private constructor (`ApiClient._()`) and holds `_accessToken`, `_refreshToken`, `_sessionEpoch`, `_renewal`, and `static http.Client transport` as process-global mutable statics. All 56 tests share global transport state; DI and parallel isolated testing are hindered. | Introduce an instantiable `SitePulseApiClient` (implementing an interface or taking `http.Client` + `SessionTokenStore` via constructor) and inject it into Repositories. Keep a thin transitional facade only while migrating callers. |
| **FE-ARCH-04** | **HIGH** | **Missing `lib/data/` Layer & UI Bypassing Repositories** | HTTP clients (`api_client.dart`, `payments_phase2_api.dart`, `payments_phase3_api.dart`, `person_directory_api.dart`) and browser interop (`platform_env_web.dart`, `bank_file_picker_web.dart`) live inside `lib/domain/services/`. Worse, **21 non-controller UI files** import `*_api.dart` directly (**71 direct calls**), e.g., `finance_hub_page.dart`, `operating_budget_page.dart`, `resident_self_service.dart`, `people_directory_page.dart`, `security_center_page.dart`. | Create `lib/data/` (`datasources/`, `dtos/`, `repositories/`) per Clean Architecture / `flutter-apply-architecture-best-practices`. Move HTTP clients out of `lib/domain/`; route all new feature screens through injected Repositories + ViewModels (ratchet: `fe-ui-direct-api-imports`). |
| **FE-ARCH-05** | **HIGH** | **`ui/components/` Conflates Shared Primitives with Feature Views** | `lib/ui/components/` has **32 files / 15,096 LOC** (30.9% of the entire Flutter app!), mixing tiny page hosts (`app_fullscreen_page.dart`) with massive feature screens (`payment_tracking_page.dart` 1,769 LOC, `capital_projects_view.dart` 1,606 LOC, `manager_cockpit_view.dart` 699 LOC, `reconciliation/*`). This creates bidirectional layer coupling (`ui/dashboard` ↔ `ui/components` ↔ `ui/features`). | Reserve `lib/ui/design_system/` and `lib/ui/core/` strictly for controller-free shared widgets. Place feature views under `lib/ui/features/<feature>/{view_models,views,widgets}/` and disallow `ui/core` or `ui/design_system` from importing feature modules. |
| **FE-ARCH-06** | **MEDIUM** | **Monolithic Model File & Domain/DTO Conflation** | `domain/models/dues_models.dart` is **2,338 LOC** combining dozens of unrelated models and JSON parsers. Even the exemplar `PersonRepository` (`domain/repositories/person_repository.dart:2`) imports `../services/person_directory_api.dart` because DTOs and domain models share the same classes. | Split `dues_models.dart` by domain (`unit_models.dart`, `dues_ledger_models.dart`, `reconciliation_models.dart`, `capital_project_models.dart`). Keep repository interfaces dependent only on `domain/models/`, never on `services/` or `data/dtos/`. |
| **FE-ARCH-07** | **MEDIUM** | **Minimal Dart Static Analysis Configuration** | `flutter/analysis_options.yaml` includes only baseline `package:flutter_lints/flutter.yaml` with zero custom architectural rules (`strict-casts`, `strict-raw-types`, `unawaited_futures`, `cancel_subscriptions`, `close_sinks`, `avoid_dynamic_calls`). | Harden `analysis_options.yaml` incrementally (enable `strict-inference`, `unawaited_futures`, `cancel_subscriptions`, `close_sinks`) and add `architecture_fitness_lint.py` to the `lint` CI group. |

---

## 5. Cross-Stack & Contract Architecture Evaluation

1. **API Contract Sync (OpenAPI → Dart):**
   - Backend generates OpenAPI 3.1 (`backend/src/openapi.rs`, 1,148 LOC) and verifies spec structure in `tests/it/openapi_tests.rs`, with a committed snapshot at `docs/api/openapi.json`.
   - **Gap:** Flutter models (`dues_models.dart`, `payments_phase2_models.dart`, `payments_phase3_models.dart`) are **hand-written** with manual `fromJson`/`toJson`. There is no automated contract test asserting that every endpoint path/field Flutter calls exists in `openapi.json` with matching JSON field names and types (such as decimal-as-string).
2. **Financial Calculation Parity (Strong Pattern):**
   - `harness/fixtures/financial_cases.json` is executed by **both** Rust (`tests/it/financial_fixtures.rs`) and Dart (`flutter/test/`) in the `money-fixtures` gate. Extending this golden-fixture pattern to API JSON envelopes would immediately close cross-stack drift.
3. **End-to-End Observability:**
   - Correlation via `x-request-id` and `trace_id` is standardized (`LOGGING_STANDARDS.md`) and enforced via `logging_standards_lint.py`, though 49 legacy `debugPrint` sites remain in Flutter (`logging_standards_baseline.json`).

---

## 6. How to Verify and Keep the Architecture Intact (Architecture Fitness Testing)

**Yes — architecture can and should be verified continuously with automated Architecture Fitness Tests** (the architectural equivalent of unit tests, popularized by *Building Evolutionary Architectures* and ArchUnit). SitePulse already proves this works: every rule backed by a fast script in `run_tests.py` (`domain-purity`, `lock-lint`, `tenant-lint`, `flutter-reuse`) sits at **0 violations**.

To keep **both** frontend and backend architecture intact permanently, combine **four complementary test layers**:

### Layer 1: Fast Static Dependency & Coupling Fitness Tests (Immediate — Runs in ~1s)
Check import graphs, layer boundaries, cycles, raw SQL placement, and God-object size ratchets on every PR — no compiler or database needed.

- **Implemented right now in [`scripts/architecture_fitness_lint.py`](../../scripts/architecture_fitness_lint.py)** (tested by [`harness/tests/test_architecture_fitness_lint.py`](../../harness/tests/test_architecture_fitness_lint.py)):
  - **Hard Rules (0 allowed, immediate CI failure):**
    1. `be-domain-purity`: `backend/src/domain/` cannot import `db`, `handlers`, `services`, `state`, `auth`, `authorization`, `app`, `scheduler`, `axum`, `tokio_postgres`, `deadpool_postgres`, `reqwest`, or `std::env`.
    2. `be-service-no-transport`: `backend/src/services/` cannot import `crate::handlers` or `axum::`.
    3. `fe-design-system-purity`: `flutter/lib/ui/design_system/` cannot import `dashboard_controller`, `*_api.dart`, `api_client.dart`, `repositories/`, or `package:http`.
    4. `fe-domain-no-ui`: `flutter/lib/domain/` cannot import `ui/`.
    5. `fe-no-dart-import-cycles`: Tarjan SCC verifies **0** circular file imports across `flutter/lib/`.
    6. `fe-ui-no-raw-http`: No new UI file imports `package:http/http.dart`.
  - **Ratchet Rules (`scripts/architecture_fitness_baseline.json` — counts can only go DOWN):**
    - Backend: `be-handler-db-import` (9), `be-service-raw-sql` (223), `be-handler-raw-sql` (19), `be-reverse-layer-import` (26), `be-module-cycles` (19), `be-oversized-files` (26).
    - Frontend: `fe-dashboard-controller-loc` (6,678), `fe-dashboard-controller-dependents` (44), `fe-ui-direct-api-imports` (21), `fe-oversized-files` (11).
- **Wiring into CI:** Add `"architecture-fitness-lint"` to `GATES`, `ORDER`, and `GATE_GROUPS["lint"]` in `scripts/run_tests.py` (and `harness/loop/verification_gates.py`).

### Layer 2: Compile-Time Structural Enforcement (Strongest Guarantee)
Make forbidden dependencies **impossible to compile**:

- **Rust (Cargo Workspace Crates):**
  - Split `backend` into a workspace with unidirectional `Cargo.toml` dependencies:
    - `sitepulse-domain` (zero framework/DB deps; pure domain + `rust_decimal` + `chrono` + `thiserror`)
    - `sitepulse-ports` (or inside `domain` / `app`: repository traits + domain DTOs)
    - `sitepulse-db` (depends on `sitepulse-domain` + `tokio-postgres`; **cannot** depend on `sitepulse-app` or `sitepulse-http`)
    - `sitepulse-app` (application services; depends on `sitepulse-domain` + traits; **cannot** depend on `axum` or `tokio-postgres`)
    - `sitepulse-http` (Axum routers, handlers, middleware; wires `sitepulse-app` + `sitepulse-db`)
  - In Rust, crate dependency cycles are rejected by `cargo` itself, and you can additionally run `cargo-deny` (`bans.deny` / `bans.skip`) or `cargo-modules structure --acyclic` in CI.
- **Flutter / Dart (Package Boundaries & Custom Lints):**
  - **Multi-package Dart workspace (Pub Workspaces, supported natively in Dart 3.6+ / SitePulse uses Dart 3.13!):** Split `flutter/` into local packages (`packages/sitepulse_domain`, `packages/sitepulse_design_system`, `packages/sitepulse_data`, `apps/sitepulse_app`). `sitepulse_domain` has no `flutter` or `http` dependency in `pubspec.yaml`; `sitepulse_design_system` has no `sitepulse_data` dependency — enforced by `dart analyze`!
  - **`import_lint` / `custom_lint` / `dcm` (or `dart_test` Reflection/AST test):** A pure Dart unit test under `flutter/test/architecture_fitness_test.dart` can also parse imports via `package:analyzer` (or lexical rules) and run automatically under `flutter test`, so IDE developers see failures inside their standard test runner.

### Layer 3: Runtime & Behavioral Architecture Tests
Static checks verify *structure*; runtime tests verify *architectural properties*:

- **Backend (Rust):**
  - `tests/it/architecture_flaws_regression_tests.rs`: Keep adding regression tests for every architectural invariant (cross-tenant isolation, GET handlers strictly read-only, no stale cache reads in DB mode, pagination ceilings enforced).
  - `tests/it/db_tenant_isolation_tests.rs` (gate `rust-db-test`): Verifies fail-closed PostgreSQL RLS under the non-owner runtime role.
  - **New recommended runtime tests:**
    - *Zero-DB-Mutation-on-GET test*: Assert every `GET` endpoint leaves ledger/advance rows untouched.
    - *Multi-instance consistency test*: Spin up two `AppState` instances sharing one PostgreSQL DB; write via Instance A and verify Instance B observes the change without restart (tracks progress on `BE-ARCH-01`).
- **Frontend (Flutter):**
  - **Rebuild-Scope Test (`flutter/test/architecture_rebuild_scope_test.dart`):** Pump `SitePulseApp`, trigger a non-theme state mutation on `DashboardController` (e.g., changing a filter or loading flag), and assert `MaterialApp.router` did **not** rebuild (catches `FE-ARCH-02`).
  - **Controller-Free Design System Test (`flutter/test/reusable_components_test.dart`):** Already enforces that `Sp*` components render without `DashboardController` across light/dark themes and 2x text scale.
  - **Fake-Repository Isolation Test:** Every new feature ViewModel test injects a `Fake*Repository` without touching `ApiClient.transport`.

### Layer 4: Cross-Stack Contract Fitness Tests
- **OpenAPI Snapshot + Flutter Endpoint Coverage Test:**
  - Compare `docs/api/openapi.json` against live `/api-docs/openapi.json` (fail if backend routes/DTOs changed without updating the committed spec).
  - Scan Flutter API clients (`lib/data/datasources/*` / `lib/domain/services/*_api.dart`) for `/api/v1/...` literals and verify every called path+method exists in `openapi.json`.
  - Add JSON round-trip golden fixtures (like `financial_cases.json`) for critical financial/occupancy payloads serialized by Rust `serde` and parsed by Dart `fromJson`.

---

## 7. Prioritized Remediation Roadmap

### Phase 0 — Freeze Architectural Erosion (1–2 Days, Lowest Risk)
1. Wire `scripts/architecture_fitness_lint.py` into `scripts/run_tests.py` (`ORDER` + `GATE_GROUPS["lint"]`) using `architecture_fitness_baseline.json`.
2. Adopt [ARCHITECTURE_STANDARDS.md](../standards/ARCHITECTURE_STANDARDS.md) alongside `RUST_STANDARDS.md` and `UX_USABILITY_STANDARDS.md`.
3. Activate `.agents/skills/sitepulse-flutter-architecture/SKILL.md` and `.agents/skills/architecture-fitness-testing/SKILL.md` for all future feature work.

### Phase 1 — High-Leverage Decoupling (1–2 Weeks, Zero Breaking API Changes)
- **Frontend:**
  1. Fix `FE-ARCH-02` first (1-hour win): decouple `ThemeMode` into a `ValueNotifier<ThemeMode>` so `MaterialApp.router` stops rebuilding on every `DashboardController` notification; guard `AppRouterDelegate._onControllerChanged` to notify only when auth/role/password-gate state changes.
  2. Introduce instantiable `SitePulseApiClient` (`FE-ARCH-03`) and create `lib/data/` (`datasources/`, `repositories/`).
  3. Extract the first two independent feature controllers out of `DashboardController` (`CapitalProjectsController` and `ReconciliationController`) and migrate their views out of `ui/components/` into `ui/features/`.
  4. Split `dues_models.dart` (2,338 LOC) into cohesive domain model files (`FE-ARCH-06`).
- **Backend:**
  1. Break the 4 `models -> services/auth` reverse imports and 22 `db -> services/state` reverse imports (pure refactoring: move shared value types/helpers into `domain/`).
  2. Eliminate the 19 raw SQL queries in `handlers/` (`system.rs`, `dashboard.rs`) and move the 9 `handler -> crate::db` bypasses behind services.
  3. Replace middleware JSON body mutation (`auth.rs:1007-1035`) with pure `TenantScope` / `AuthzContext` extraction.

### Phase 2 — Compile-Time Boundaries & Horizontal Scale (3–6 Weeks)
- **Backend:**
  1. Generalize `FinanceStore` into typed repository traits across all aggregates; retire `AppStateInner` eager full-DB RAM caching in PostgreSQL mode so multiple stateless replicas can run behind a load balancer (`BE-ARCH-01`).
  2. Split `backend/` into a Cargo workspace (`sitepulse-domain`, `sitepulse-app`, `sitepulse-db`, `sitepulse-http`) so layer violations fail at `cargo check`.
- **Frontend:**
  1. Complete `DashboardController` decomposition into scoped feature ViewModels; delete the `part` monolith.
  2. Adopt Dart Pub Workspace packages (`sitepulse_domain`, `sitepulse_design_system`, `sitepulse_data`) and add OpenAPI-to-Dart contract verification.

---

## 8. Existing & New Workspace Skills Inventory

### Backend (Rust & PostgreSQL)
| Skill | Status | When to Use |
| :--- | :---: | :--- |
| [`sitepulse-rust-backend`](../../../../.agents/skills/sitepulse-rust-backend/SKILL.md) | Existing | Primary SitePulse Rust backend workflow: module placement, shared domain primitives, multi-tenancy, persisted contracts, gates. |
| [`rust-skills`](../../../../.agents/skills/rust-skills/SKILL.md) | Existing | 265 generic Rust best-practice rules (ownership, async, errors, numeric safety, performance, testing). |
| [`database-schema-designer`](../../../../.agents/skills/database-schema-designer/SKILL.md) | Existing | Designing PostgreSQL tables, indexes, constraints, RLS, and reversible migrations. |
| [`database-verification`](../../../../.agents/skills/database-verification/SKILL.md) | Existing | Inspecting PostgreSQL schema, row counts, and data integrity during development/testing. |
| [`architecture-fitness-testing`](../../../../.agents/skills/architecture-fitness-testing/SKILL.md) | **New** | Writing and maintaining Rust/Flutter boundary lints, Cargo workspace crate rules, ratchets, and contract tests. |

### Frontend (Flutter & Dart)
| Skill | Status | When to Use |
| :--- | :---: | :--- |
| [`sitepulse-flutter-architecture`](../../../../.agents/skills/sitepulse-flutter-architecture/SKILL.md) | **New** | Primary SitePulse Flutter architecture workflow: `data/` vs `domain/` vs `ui/features/` vs `ui/design_system/`, stopping `DashboardController` growth, DI over static `ApiClient`, rebuild scoping. |
| [`flutter-reusable-components`](../../../../.agents/skills/flutter-reusable-components/SKILL.md) | Existing | SitePulse UI design-system catalogue (`Sp*` widgets, `SpTone`, `MoneyInput`, `readDecimal`, `sp_clipboard`, `SpPersonField`) and `flutter-reuse` gate rules. |
| [`flutter-apply-architecture-best-practices`](../../../../.agents/skills/flutter-apply-architecture-best-practices/SKILL.md) | Existing | General Flutter MVVM + Repository layered architecture patterns (use together with `sitepulse-flutter-architecture` for SitePulse specifics). |
| [`flutter-build-responsive-layout`](../../../../.agents/skills/flutter-build-responsive-layout/SKILL.md) | Existing | Adaptive mobile/tablet/desktop layouts (`LayoutBuilder`, `MediaQuery`, `AppBreakpoints`). |
| [`flutter-add-widget-test`](../../../../.agents/skills/flutter-add-widget-test/SKILL.md) & [`flutter-add-integration-test`](../../../../.agents/skills/flutter-add-integration-test/SKILL.md) | Existing | Component-level `WidgetTester` tests and integration flows. |
| [`dart-run-static-analysis`](../../../../.agents/skills/dart-run-static-analysis/SKILL.md), [`dart-add-unit-test`](../../../../.agents/skills/dart-add-unit-test/SKILL.md), [`dart-generate-test-mocks`](../../../../.agents/skills/dart-generate-test-mocks/SKILL.md), [`dart-use-pattern-matching`](../../../../.agents/skills/dart-use-pattern-matching/SKILL.md) | Existing | Dart static analysis, unit testing, mocks, and exhaustive pattern matching for sealed states/errors. |
| [`flutter-setup-declarative-routing`](../../../../.agents/skills/flutter-setup-declarative-routing/SKILL.md), [`flutter-setup-localization`](../../../../.agents/skills/flutter-setup-localization/SKILL.md), [`flutter-implement-json-serialization`](../../../../.agents/skills/flutter-implement-json-serialization/SKILL.md) | Existing | Routing, localization, and JSON serialization conventions. |
| [`architecture-fitness-testing`](../../../../.agents/skills/architecture-fitness-testing/SKILL.md) | **New** | Protecting Flutter layer boundaries, import-cycle freedom, rebuild scopes, and OpenAPI contract parity. |
