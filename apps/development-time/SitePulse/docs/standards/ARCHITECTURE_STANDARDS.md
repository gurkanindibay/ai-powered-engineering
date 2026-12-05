# SitePulse Full-Stack Architecture Standards Specification

> **Version:** 1.0.0  
> **Status:** Active Architectural Standard  
> **Applies To:** `apps/development-time/SitePulse/backend` (Rust/Axum/PostgreSQL) and `apps/development-time/SitePulse/flutter` (Flutter/Dart)  
> **Companion Standards:** [RUST_STANDARDS.md](RUST_STANDARDS.md) · [UX_USABILITY_STANDARDS.md](UX_USABILITY_STANDARDS.md) · [LOGGING_STANDARDS.md](LOGGING_STANDARDS.md) · [TEST_STRATEGY.md](../testing/TEST_STRATEGY.md)  
> **Companion Skills:** [sitepulse-rust-backend](../../../../.agents/skills/sitepulse-rust-backend/SKILL.md) · [sitepulse-flutter-architecture](../../../../.agents/skills/sitepulse-flutter-architecture/SKILL.md) · [flutter-reusable-components](../../../../.agents/skills/flutter-reusable-components/SKILL.md) · [architecture-fitness-testing](../../../../.agents/skills/architecture-fitness-testing/SKILL.md)  
> **Automated Fitness Gate:** `scripts/architecture_fitness_lint.py` (ratchet baseline: `scripts/architecture_fitness_baseline.json`)

---

## 1. Purpose & Core Principles

This specification defines the **non-negotiable structural boundaries** for SitePulse's backend and frontend codebases so features scale without degenerating into God objects, layer leaks, or single-node bottlenecks.

1. **Dependencies Point Inward:** Outer layers (HTTP transport, SQL repositories, UI widgets) may depend on inner layers (pure domain models and rules); inner layers **never** depend on outer layers.
2. **Acyclic Module Graphs:** Circular dependencies between architectural layers or files are forbidden (enforced strictly in Dart; ratcheted toward zero and enforced via Cargo workspace crates in Rust).
3. **One Rule, One Home:** Business invariants (money apportionment, Turkish folding, IBAN/email normalization, occupancy transitions, financial formatting) live in one pure domain module and are reused everywhere.
4. **Explicit Dependency Injection:** Avoid global mutable singletons and hidden environment reads. Pass repositories, clocks, settings, and HTTP transports explicitly so components are unit-testable in isolation.
5. **Mechanical Enforcement Over Convention:** Every structural rule must be backed by either a compile-time boundary (crate/package), a fast static fitness lint (`architecture_fitness_lint.py`), or a runtime regression test. Legacy debt is frozen with a **ratchet baseline** that may only decrease.

---

## 2. Backend Architecture Standards (Rust / Axum / PostgreSQL)

### 2.1 Layer Dependency Matrix

| From \ To | `domain` | `models` | `db` | `services` | `handlers` | `axum` / HTTP | `tokio_postgres` / SQL | `std::env` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`domain/`** | ✅ | ⚠️ pure only | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |
| **`models/`** | ✅ | ✅ | ❌ | ❌ (ratchet) | ❌ | ❌ | ❌ | ❌ |
| **`db/`** | ✅ | ✅ | ✅ | ❌ (ratchet) | ❌ | ❌ | ✅ | ❌ |
| **`services/`** | ✅ | ✅ | ✅ (via ports) | ✅ | ❌ | ❌ | ❌ (ratchet) | ❌ (use `AppSettings`) |
| **`handlers/`** | ✅ | ✅ | ❌ (ratchet) | ✅ | ✅ | ✅ | ❌ (ratchet) | ❌ (use `AppSettings`) |

### 2.2 Mandatory Backend Rules

1. **Pure Domain (`be-domain-purity` — Hard Rule):**
   - `backend/crates/sitepulse-domain/src/domain/` contains deterministic value objects, state machines, parsers, and financial rules (`rust_decimal::Decimal` only).
   - Zero I/O, zero `AppState`, zero `std::env`, zero `Utc::now()` (accept clocks/dates as parameters), typed `thiserror` errors, and `rustfmt`-clean.
2. **Transport Isolation (`be-service-no-transport` — Hard Rule):**
   - `src/services/` must never import `crate::handlers` or `axum::`. Services operate on domain inputs, `TenantScope`/caller context, and typed domain/service errors—never HTTP status codes or request extractors.
3. **Thin Handlers (`be-handler-db-import`, `be-handler-raw-sql` — Ratcheted to 0):**
   - New handlers must not import `crate::db` or contain SQL strings. Handlers only extract validated inputs + `TenantScope`/`AuthzContext`, call one application service, and map errors via `AppError` (`IntoResponse`).
4. **Repository Ports & SQL Containment (`be-service-raw-sql`, `pool-branch` — Ratcheted to 0):**
   - All SQL queries and transactions belong exclusively in `src/db/*_repository.rs` or persistence ports (following the `FinanceStore` pattern in `src/db/finance_store.rs`).
   - New services must not add `if let Some(pool)` dual-state branches or embed raw SQL strings.
   - PostgreSQL is the system of record in DB mode; never rely on eager whole-DB RAM state (`AppStateInner`) for new features.
5. **No Reverse Layer Imports (`be-reverse-layer-import`, `be-module-cycles` — Ratcheted to 0):**
   - `src/db/` must not import `crate::services` or `crate::state`.
   - `src/models/` must not import `crate::services` or `crate::auth`.
   - Shared types needed by both `db` and `services` belong in `backend/crates/sitepulse-domain/src/domain/` or `backend/src/models/`.
6. **Tenant & Concurrency Invariants (Hard Rules):**
   - Never hold `AppState.inner` read/write guards across `.await` (`lock_scope_lint.py`).
   - Pin tenant scope via `TenantScope` / `AuthzContext`, bind every tenant DB transaction with `tx_bind_tenant`, and cover every tenant-keyed table with `sp_enable_tenant_rls` (`tenant_isolation_lint.py`).
   - Do not add new middleware request-body JSON rewriting; validate/pin tenancy through typed extractors.
   - Offload CPU-heavy operations (Argon2, bulk PDF/XLSX) via `tokio::task::spawn_blocking`.
7. **Target Compile-Time Topology (Cargo Workspace):**
   - `backend/Cargo.toml` is a workspace. Pure domain rules compile in `crates/sitepulse-domain`; the backend re-exports that public module for source compatibility.
   - `sitepulse-app` depends on `sitepulse-domain` and currently owns the pure virtual-IBAN application service. Most application services still live in the compatibility backend crate; extracting them requires the reverse-import and persistence-port work tracked in #715 and #717.
   - The Cargo workspace enforces `sitepulse-domain` ← `sitepulse-app` ← `sitepulse-db` and `sitepulse-domain` ← `sitepulse-app` ← `sitepulse-http`; `sitepulse-http` also depends directly on domain types. `sitepulse-backend` remains the compatibility/composition package and currently depends on all four crates. Shared repository error/pool contracts and HTTP error/route contracts are exposed by their adapter crates. The architecture fitness lint checks workspace membership and dependency direction so reverse edges fail CI.

---

## 3. Frontend Architecture Standards (Flutter / Dart)

### 3.1 Target Layer Layout & Dependency Matrix

New and refactored Flutter features follow **Clean MVVM + Repository**:

```text
flutter/
├── packages/sitepulse_domain/lib/domain/            # Pure models, formatting, use cases, ports, validation
├── packages/sitepulse_data/lib/data/                # HTTP clients, endpoint wrappers, repository implementations
├── packages/sitepulse_design_system/lib/ui/         # Theme tokens and reusable Sp* widgets
└── lib/                                             # App shell, navigation, feature views, compatibility exports
```

The Flutter root is a Pub workspace. `sitepulse_domain` has no Flutter or HTTP dependency;
`sitepulse_data` depends on the domain package; `sitepulse_design_system` depends on domain
formatting and has no data-package edge. The app package depends on these workspace packages.
`architecture_fitness_lint.py` scans package sources as well as the app's compatibility exports.

| From \ To | `domain/models` & `formatting` | `domain/repositories` (interfaces) | `data/` & `*_api.dart` | `ui/design_system` & `ui/theme` | `ui/features` | `DashboardController` | `package:http` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`domain/` (pure)** | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| **`data/`** | ✅ | ✅ (implements) | ✅ | ❌ | ❌ | ❌ | ✅ |
| **`ui/design_system/`** | ✅ (formatting only) | ❌ | ❌ | ✅ | ❌ | ❌ | ❌ |
| **`ui/features/*/view_models/`** | ✅ | ✅ (injected) | ❌ (inject interface) | ❌ | ❌ | ❌ (no new coupling) | ❌ |
| **`ui/features/*/views/`** | ✅ | ❌ | ❌ (ratchet) | ✅ | own feature only | ❌ (ratchet) | ❌ |

### 3.2 Mandatory Frontend Rules

1. **Design System Purity (`fe-design-system-purity` — Hard Rule):**
   - `packages/sitepulse_design_system/lib/ui/design_system/` and app compatibility widgets must never import `DashboardController`, `ApiClient`, `*_api.dart`, repositories, `sitepulse_data`, or `package:http`. Widgets receive plain data, `SpTone`, callbacks, and optional automation `id`.
2. **Domain Purity (`fe-domain-purity` — Hard Rule):**
   - `packages/sitepulse_domain/lib/domain/` must never import Flutter, HTTP, or data packages. Compatibility code under `flutter/lib/domain/` must not import Flutter or HTTP. New network/platform adapters go under `sitepulse_data`, never the domain package.
3. **Domain/UI Separation (`fe-domain-no-ui` — Hard Rule):**
   - Domain code must not import `ui/` modules. Keep user-facing messages and presentation behavior in the application UI layer.
4. **Zero Circular Imports (`fe-no-dart-import-cycles` — Hard Rule):**
   - `flutter/lib/` must maintain **0** file-level import cycles.
5. **No Raw HTTP or Direct API Calls in UI (`fe-ui-no-raw-http` Hard Rule; `fe-ui-direct-api-imports` Ratchet):**
   - UI views/widgets must never import `package:http/http.dart` or call `ApiClient` / `*_api.dart` directly.
   - All data fetching goes through an injected `Repository` interface called by a feature ViewModel.
6. **Freeze & Decompose `DashboardController` (`fe-dashboard-controller-loc`, `fe-dashboard-controller-dependents` — Ratcheted):**
   - Do **not** add new fields, methods, `part` files, or new UI dependents to `DashboardController`.
   - New features must create a dedicated scoped `ChangeNotifier` ViewModel with constructor-injected repositories (following the `PersonRepository` pattern).
   - **Bug-fix workflow:** If fixing a bug in `dashboard_controller*.dart` would add lines and exceed `fe-dashboard-controller-loc`, extract the touched method or sub-domain slice into a dedicated feature helper/ViewModel file instead of raising the baseline.
6. **Scoped Rebuilds & Router Hygiene:**
   - Never bind `MaterialApp.router` directly to a multi-domain `ChangeNotifier`. Theme state belongs in an isolated `ValueNotifier<ThemeMode>`.
   - `AppRouterDelegate` must only call `notifyListeners()` when routing-relevant state (auth status, password-change gate, role, active tab, or deep-link overlay) actually changes.
7. **Dependency Injection Over Static Singletons:**
   - Do not add new static mutable singletons like `ApiClient._()`. New API clients must accept their `http.Client` and token provider via constructor injection so widget and unit tests run cleanly in parallel.
8. **Design System & UX Reuse:**
   - All reusable UI primitives, money inputs, clipboard helpers, toasts, selection pages, and person pickers must follow [flutter-reusable-components](../../../../.agents/skills/flutter-reusable-components/SKILL.md) and pass `flutter-reuse`, `ui-style-lint`, and `testid-lint`.

---

## 4. Module Size & Cohesion Budgets

- **Soft Target:** ≤ 400 LOC per source file (Rust or Dart).
- **Hard Ceiling (New Files):** ≤ 800 LOC per production file (`be-oversized-files` and `fe-oversized-files` ratchets).
- If a file approaches 500 LOC, split by cohesive domain responsibility **before** adding another feature — never use Dart `part` files solely to hide a God class.

---

## 5. Cross-Stack Contract Standards

1. **Money Wire Format:** Always serialize and parse `Decimal` as canonical decimal strings (`"1423.33"`), never JSON numbers (`f64`/`double`). Use `rust_decimal` (`serde-str`) on backend and `readDecimal` / `readDecimalOrNull` on frontend.
2. **OpenAPI Single Source of Truth:** Every backend route change must keep `/api-docs/openapi.json` and `docs/api/openapi.json` synchronized (`tests/it/openapi_tests.rs`).
3. **Cross-Language Golden Fixtures:** Financial calculations shared across Rust and Dart must be pinned in `harness/fixtures/financial_cases.json` and pass the `money-fixtures` gate.
4. **Error Envelope & Correlation:** Backend returns `ErrorEnvelope` with `code`, `message`, and `trace_id`; frontend maps error codes via `AppStrings.localizedErrorMessage` and logs `trace_id` via `AppLogger`.
5. **OpenAPI and Flutter Route Fitness:** `openapi_tests.rs` compares the live router document with `docs/api/openapi.json`; the `openapi-flutter-contract` lint gate checks that every literal `/api/v1/...` route used by Flutter is declared in that document.
6. **DTO Golden Parity:** Critical financial and occupancy DTO examples are serialized from Rust types and parsed by Flutter `fromJson` tests from the same committed golden fixture.

---

## 6. Architecture Fitness Governance & Ratchet Protocol

Run before submitting any architectural or feature change:

```bash
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --details
```

- **Hard rules** must always be **0 violations**.
- **Ratchet metrics** in `apps/development-time/SitePulse/scripts/architecture_fitness_baseline.json` must **never increase**.
- Whenever a refactoring reduces a ratchet count, lock in the improvement in the same PR:
  ```bash
  python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --update-baseline
  ```
- `--update-baseline` refuses to raise any existing limit. Never manually edit baseline JSON upward without an explicit architectural ADR approved by the user/architect.
