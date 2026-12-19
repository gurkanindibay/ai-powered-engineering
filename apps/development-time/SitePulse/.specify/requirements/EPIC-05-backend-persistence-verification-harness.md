# Epic: Backend Persistence, REST APIs & Verification Harness

> **Epic ID:** EPIC-05  
> **Module:** Core Infrastructure (`backend-db`, `backend-rust`, `harness`)  
> **Status:** COMPLETED (6 / 6 Stories Completed - 100%)  
> **Target Audience:** Engineering Team, Autonomous Agents, CI/CD Pipeline  
> **Business Value:** Guarantees strict financial correctness, zero rounding drift, automated verification gates, and full CMMI-compliant traceability.

---

## 1. Epic Overview

Establishes the enterprise-grade foundation of the SitePulse platform: PostgreSQL relational persistence with SQL migrations, Rust 2021 / Axum 0.8 workspace crates (`sitepulse-domain`, `sitepulse-db`, `sitepulse-http`, `sitepulse-app`) and REST endpoints with strict `rust_decimal::Decimal` precision, and the autonomous Closed-Loop Verification Harness (compiler/clippy/test gates, schema & security lints, and task DAG scheduling).

---

## 2. User Stories & Acceptance Criteria

### STORY-05-01: PostgreSQL Relational Schema & SQL Migrations
- **Status:** `COMPLETED`
- **Task Ref:** `task-05`
- **Description:** Implement PostgreSQL relational schema (`sites`, `blocks`, `units`, `dues_periods`, `dues_liabilities`, `unit_occupancies`, `persons`, `house_types`, and `payment_entries`/`payment_receipts`) using versioned SQL migrations with strict `NUMERIC(15, 2)` monetary columns.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: SQL migrations execute with strict NUMERIC types
    When database migrations execute
    Then tables sites, blocks, units, dues_periods, dues_liabilities are created
    And all monetary balance columns are defined as NUMERIC(15,2)
    And no FLOAT or DOUBLE PRECISION types exist in the schema
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/backend/migrations/V1__init_schema.sql`
  - `apps/development-time/SitePulse/backend/migrations/V5__payment_tracking_and_receipts.sql`
- **Verification & Tests:**
  - `apps/development-time/SitePulse/scripts/schema_integrity_check.py` (`schema-integrity` gate)
  - `apps/development-time/SitePulse/harness/tests/test_migration_numeric_policy.py`

Executable scenarios: [`STORY-05-01-postgresql-schema-migrations.feature`](../features/EPIC-05/STORY-05-01-postgresql-schema-migrations.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-05-02: Rust Domain Models with High-Precision Decimals & Row-Level Locking
- **Status:** `COMPLETED`
- **Task Ref:** `task-06`
- **Description:** Implement Rust domain models using `rust_decimal::Decimal` and enforce concurrency safety on payment and correction transactions via pessimistic row-level locks (`SELECT ... FROM units ... FOR UPDATE`, `FOR UPDATE` / `FOR UPDATE OF d` on `dues_liabilities`, `advance_balances`, and `payment_entries`) rather than optimistic `version` checks.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Prevent concurrent balance modification race conditions
    Given two concurrent requests attempting to update the same unit balance
    When both execute against PostgreSQL concurrently
    Then pessimistic row-level FOR UPDATE locks serialize unit and liability mutations
    And no balance inconsistency or double-settlement occurs
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/backend/src/models/mod.rs`
  - `apps/development-time/SitePulse/backend/src/models/dues.rs`
  - `apps/development-time/SitePulse/backend/src/db/payment_repository.rs`
  - `apps/development-time/SitePulse/backend/src/db/payment_ops_repository.rs`
  - `apps/development-time/SitePulse/backend/src/db/correction_repository.rs`
- **Verification & Tests:**
  - `money-fixtures` gate (`backend/tests/it/financial_fixtures.rs` & `flutter/test/financial_fixture_test.dart`)
  - `rust-test` / `rust-db-test` (`cargo nextest`)
  - `lock-lint` (`apps/development-time/SitePulse/scripts/lock_scope_lint.py`)

Executable scenarios: [`STORY-05-02-rust-domain-models-decimals.feature`](../features/EPIC-05/STORY-05-02-rust-domain-models-decimals.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-05-03: Rust Axum REST API Handlers & Endpoints
- **Status:** `COMPLETED`
- **Task Ref:** `task-07`
- **Description:** Expose standard REST API handlers for resident dues (`/api/v1/residents/{unit_id}/dashboard`), SaaS onboarding (`/api/v1/saas/sites`), home owner provisioning (`/api/v1/site-admin/home-owners`), and invitation approvals (`/api/v1/registration/*`).
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: REST endpoint provides real-time calculated dues
    When client sends GET request to /api/v1/residents/d-14/dashboard
    Then return 200 OK with snake_case ResidentDashboardDto payload (total_debt = 1423.33, dues[] with delay_penalty = 23.33)
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/backend/src/app.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/mod.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/dashboard.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/saas.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/site_admin.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/registration.rs`
- **Verification & Tests:**
  - `api-system` (`apps/development-time/SitePulse/scripts/api_system_check.py`)
  - `openapi-flutter-contract` (`apps/development-time/SitePulse/scripts/openapi_flutter_contract.py`)
  - `apps/development-time/SitePulse/backend/tests/it/integration_tests.rs`

Executable scenarios: [`STORY-05-03-rest-api-handlers.feature`](../features/EPIC-05/STORY-05-03-rest-api-handlers.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-05-04: Closed-Loop Verification Harness & Gate Enforcement
- **Status:** `COMPLETED`
- **Task Ref:** `task-01`, `task-02`
- **Description:** Implement an automated Maker-Checker verification harness running real toolchains and static/runtime gates (`rust-build`, `rust-clippy`, `rust-test`, `rust-db-test`, `flutter-analyze`, `flutter-test`, `money-fixtures`, `schema-integrity`, `api-system`, `openapi-flutter-contract`, `feature-traceability`, `tenant-lint`, `security-lint`, `architecture-fitness-lint`, `gui-e2e`, etc.) with structured `rust:`, `flutter:`, `system:`, and `scenario:` acceptance IDs (legacy simulated gates `SyntaxGate`, `FinancialIntegrityGate`, `SqlSchemaGate`, and `RestEndpointGate` were removed and are explicitly rejected).
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Verification harness enforces real toolchain and precision gates
    Given a task in task-dag.json with configured verification gates and acceptance IDs
    When the verification harness executes
    Then every configured gate runs its real compiler, linter, or test suite without simulation
    And invalid or legacy gate/acceptance IDs are rejected with actionable diagnostics
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/harness/loop/verification_gates.py`
  - `apps/development-time/SitePulse/harness/loop/loop_runner.py`
  - `apps/development-time/SitePulse/harness/harness_cli.py`
- **Verification & Tests:**
  - `apps/development-time/SitePulse/harness/tests/test_harness.py`
  - `apps/development-time/SitePulse/harness/tests/test_validate_rust_acceptance_ids.py`

Executable scenarios: [`STORY-05-04-verification-harness-gates.feature`](../features/EPIC-05/STORY-05-04-verification-harness-gates.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-05-05: Unified Automated Test Runner (`run_tests.py` / `run-tests.sh`)
- **Status:** `COMPLETED`
- **Description:** Provide a Python test orchestrator (`scripts/run_tests.py`, wrapped by `scripts/run-tests.sh`) that runs Python harness self-tests, static lints, Rust cargo nextest suites, and Flutter client tests with change-scoped (`--changed --base ...`) and summary (`--summary`, `--json`) support.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Run all system verification tests in one command
    When engineer or CI pipeline runs python3 apps/development-time/SitePulse/scripts/run_tests.py (or ./apps/development-time/SitePulse/scripts/run-tests.sh)
    Then execute harness tests, static lints, Rust cargo tests, and Flutter client tests
    And output green exit code 0 when all tests pass
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/scripts/run_tests.py`
  - `apps/development-time/SitePulse/scripts/run-tests.sh`
- **Verification & Tests:**
  - `apps/development-time/SitePulse/harness/tests/test_run_tests_groups.py`

Executable scenarios: [`STORY-05-05-unified-test-runner.feature`](../features/EPIC-05/STORY-05-05-unified-test-runner.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-05-06: CMMI Bidirectional Requirements Traceability Matrix & Validator
- **Status:** `COMPLETED`
- **Description:** Implement an automated bi-directional traceability validator (`rtm_validator.py`) ensuring every business requirement traces down to code and test cases, and every code artifact traces back to a requirement.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Validate bidirectional traceability
    When running python3 apps/development-time/SitePulse/harness/rtm_validator.py and python3 apps/development-time/SitePulse/scripts/feature_traceability.py check
    Then verify that all requirements in apps/development-time/SitePulse/docs/engineering-process/cmmi-pipeline/traceability-matrix.md have active task DAG links, existing source files, and test coverage
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/harness/rtm_validator.py`
  - `apps/development-time/SitePulse/scripts/feature_traceability.py`
  - `apps/development-time/SitePulse/docs/engineering-process/cmmi-pipeline/traceability-matrix.md`
- **Verification & Tests:**
  - `apps/development-time/SitePulse/harness/tests/test_harness.py`
  - `apps/development-time/SitePulse/harness/tests/test_feature_traceability.py`

Executable scenarios: [`STORY-05-06-requirements-traceability-validator.feature`](../features/EPIC-05/STORY-05-06-requirements-traceability-validator.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
