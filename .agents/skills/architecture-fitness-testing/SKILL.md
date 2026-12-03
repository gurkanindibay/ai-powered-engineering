---
name: architecture-fitness-testing
description: >
  Design, write, run, and maintain automated Architecture Fitness Tests for SitePulse's
  Rust backend and Flutter frontend: static import-graph & cycle checks, ratchet baselines,
  compile-time Cargo workspace & Dart package boundaries, OpenAPI-to-Dart contract tests,
  and runtime invariant regression tests. Use whenever adding architectural guardrails,
  preventing layer drift, refactoring God modules, or validating boundary compliance.
license: MIT
metadata:
  author: Antigravity
  version: "1.0.0"
  standard: apps/development-time/SitePulse/docs/standards/ARCHITECTURE_STANDARDS.md v1.0.0
  enforcement: apps/development-time/SitePulse/scripts/architecture_fitness_lint.py
---

# Architecture Fitness Testing (Rust Backend & Flutter Frontend)

Architecture stays intact only when its rules are **executable tests**, not prose in docs. Every SitePulse guardrail backed by an automated gate (`rust-standards-lint`, `lock-lint`, `tenant-lint`, `persistence-lint`, `flutter-reuse`) holds at **0 violations**; unguarded boundaries drift.

This skill guides you in building and maintaining **Architecture Fitness Functions** across four layers.
Flutter package-boundary rules are evaluated over the Pub workspace members, not only the app's `lib/` tree.

---

## 1. The 4-Layer Architecture Fitness Pyramid

| Layer | Feedback Speed | What It Proves | SitePulse Tools |
| :--- | :---: | :--- | :--- |
| **1. Static Boundary & Graph Lints** | ~1 s | Layer imports, domain purity, import cycles, SQL placement, God-file & ratchet ceilings | `scripts/architecture_fitness_lint.py`, `rust_standards_lint.py`, `lock_scope_lint.py`, `tenant_isolation_lint.py`, `flutter_reuse_inventory.py` |
| **2. Compile-Time Boundaries** | Compile time | Impossible-to-violate dependency directions enforced by `cargo` / `dart analyze` | Cargo workspace crates (`sitepulse-domain`, `sitepulse-app`, `sitepulse-db`, `sitepulse-http`), Dart Pub Workspaces, `analysis_options.yaml` |
| **3. Runtime Behavioral Architecture Tests** | Seconds | Tenant isolation under RLS, read-only GETs, multi-instance DB consistency, Flutter rebuild scopes, controller-free components | `backend/tests/it/architecture_flaws_regression_tests.rs`, `db_tenant_isolation_tests.rs`, `flutter/test/reusable_components_test.dart` |
| **4. Cross-Stack Contract Tests** | Seconds | OpenAPI schema matches live router, Flutter endpoints exist in OpenAPI, Rust↔Dart decimal & JSON parity | `backend/tests/it/openapi_tests.rs`, `harness/fixtures/financial_cases.json` (`money-fixtures`) |

---

## 2. Running & Updating the Fitness Lint

```bash
# Check hard rules + ratchets (exit 1 on any violation)
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py

# Inspect exact files contributing to each ratchet metric
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --details

# Machine-readable JSON output for CI or reporting
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --json

# Lock in improvements after paying down architectural debt (refuses to raise limits)
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --update-baseline

# Run self-tests for the fitness linter itself
python3 -m unittest discover -s apps/development-time/SitePulse/harness/tests -p 'test_architecture_fitness_lint.py' -v
```

---

## 3. Hard Rules vs. Ratchets (How to Add New Rules Without Blocking Teams)

When introducing a new architectural constraint on an existing codebase:

1. **Zero current offenders?** Make it a **Hard Rule** (always fails on count > 0).
   - Examples already enforced as Hard Rules:
     - `be-domain-purity`, `be-service-no-transport`
     - `fe-design-system-purity`, `fe-domain-no-ui`, `fe-no-dart-import-cycles`, `fe-ui-no-raw-http`
2. **Existing legacy debt exists?** Make it a **Ratchet Rule** recorded in `scripts/architecture_fitness_baseline.json`:
   - Current debt is frozen at today's count `N`.
   - Any PR adding violation `N + 1` fails immediately.
   - Any PR removing debt runs `--update-baseline` to permanently lower the limit to `N - k`.
   - Once the limit reaches `0`, promote the metric to a **Hard Rule** and remove its baseline key.
3. **Never add silent bypasses** or raise a ratchet baseline manually without an approved ADR.

---

## 4. Recipes for Adding Architecture Tests

### 4.1 Add a Static Boundary Rule (`architecture_fitness_lint.py`)
1. Add the detector in `analyze_backend()` or `analyze_frontend()` in `apps/development-time/SitePulse/scripts/architecture_fitness_lint.py`.
2. Strip comments and test modules (`#[cfg(test)]` in Rust) so tests and docs don't cause false positives.
3. Add positive + negative unit tests in `apps/development-time/SitePulse/harness/tests/test_architecture_fitness_lint.py`.
4. Document the rule in `apps/development-time/SitePulse/docs/standards/ARCHITECTURE_STANDARDS.md`.
5. If wiring into the full CI runner, add the gate to `GATES`, `ORDER`, and `GATE_GROUPS["lint"]` in `scripts/run_tests.py` + `harness/loop/verification_gates.py`, and run `test_run_tests_groups.py`.

### 4.2 Add a Rust Runtime Architectural Regression Test
Place in `apps/development-time/SitePulse/backend/tests/it/architecture_flaws_regression_tests.rs`:
- **Cross-tenant BOLA guard:** Authenticate as Site B manager, hit Site A resource ID, assert `403` or `404`.
- **Read-only GET invariant:** Snapshot ledger/advance counts, call `GET`, assert counts are unchanged.
- **Multi-instance DB authority test (`#[ignore]` DB test):** Build two `AppState` instances pointing at the same PostgreSQL pool; write through instance 1, read through instance 2, assert instance 2 sees the committed write without restarting.

### 4.3 Add a Flutter Runtime Architectural Test
Place under `apps/development-time/SitePulse/flutter/test/`:
- **Controller-free design-system test:** Pump every `Sp*` widget inside `MaterialApp` without creating `DashboardController`; verify light/dark themes and `TextScaler.linear(2.0)`.
- **Rebuild-scope test:** Count builds of `MaterialApp` (or a sibling subtree) via a wrapper counter widget; trigger an unrelated state mutation and assert `buildCount == 1`.
- **Repository isolation test:** Instantiate `<Feature>ViewModel` with `Fake<Feature>Repository` (never touching `ApiClient.transport`) and verify state transitions and error handling.

### 4.4 Add a Compile-Time Boundary (Strongest Form)
- **Rust:** Move pure modules into a workspace member crate (e.g., `crates/sitepulse-domain/Cargo.toml`) with zero web/DB dependencies. Verify `cargo check --workspace` and `cargo clippy --workspace --all-targets -- -D warnings`. Optionally add `cargo-deny` (`deny.toml`) to ban forbidden crate edges.
- **Flutter / Dart:** Use Dart Pub Workspaces (`workspace:` in root `pubspec.yaml`, supported in Dart 3.6+) to isolate `packages/sitepulse_domain` (no `flutter`, no `http`) and `packages/sitepulse_design_system` (no `sitepulse_data`).

### 4.5 Add an OpenAPI-to-Flutter Contract Fitness Test
1. Assert committed `docs/api/openapi.json` matches live `/api-docs/openapi.json` from `build_router(AppState::new())`.
2. Extract `/api/v1/...` route templates called by Flutter datasources (`lib/data/datasources/` and `lib/domain/services/*_api.dart`) and assert every path exists in `openapi.json`.
3. Add JSON payload golden fixtures serialized by Rust `serde` and parsed by Dart `fromJson` (mirroring `harness/fixtures/financial_cases.json`).

---

## 5. Checklist When Adding or Changing an Architecture Test

- [ ] Fails reliably when the architectural violation is introduced (verified by a negative unit test).
- [ ] Passes cleanly on the current codebase (`0` hard violations, all ratchets ≤ baseline).
- [ ] Runs in `< 2s` for static checks and has zero network/secret requirements.
- [ ] Supports `--help` and `--json` (for Python fitness scripts, per workspace rule 5 & 6).
- [ ] Documented in `ARCHITECTURE_STANDARDS.md` and registered in `skills.md`.
