# SitePulse UI-Triggered E2E Coverage Evaluation & Issue Backlog

**Date:** 2026-12-19 · **Code:** `aaee865876` (`origin/master`) · **Live Dashboard:** [Pages `product-status.json`](https://gurkanindibay.github.io/ai-powered-engineering/) (run `20261219T174602Z-1512c80`, Actions `50517708374`, commit `1512c80`, `2026-12-19T17:46:18Z`)

## 1. Status Snapshot

**Playwright infrastructure is solid** (`playwright==1.55.0`, Flutter Web with bundled CanvasKit, 8 duration-balanced CI shards, `hang_guard`, `page_guard`, `v_integrity_violations == 0` teardown oracle, only 2 `wait_for_timeout` calls left).

**The problem is coverage transparency and UI depth, not missing tooling:**

| Signal | Published Headline | Browser-Backed (Playwright) | Key Gap |
| --- | ---: | ---: | --- |
| Live Pages scenarios | **`798 / 815` passing (`97.9%`)** (`16` planned, `1` nightly `no_result`) | **`158 / 815` (`19.4%`)** (`113` bypass/other, `31` UI login, `11` pytest-bdd, `3` fixture-driven) | **`640 / 798` (`80.2%`)** passing scenarios run **no browser** (`406` Rust, `121` Flutter widget, `111` API/SQL, `2` pure math) |
| `@layer:gui` scenarios (`213`) | `204 / 213` passing (`95.8%`) | **`146 / 213` (`68.5%`)** in Playwright | **`58` (`27.2%`)** pass via non-browser tests (`38` Flutter widget, `15` Rust, `5` API/SQL-only) |
| `e2e/tests/` (`294` functions) | `352 / 352` E2E JUnit passed (`2,832.7s`) | **`150` (`51.0%`)** open a browser (`6` request browser fixtures: `3` `saas_ui`, `3` `two_household_members`) | **`144` (`49.0%`)** never open a browser (`117` API/SQL, `21` ignored Cargo wrappers, `6` pure math) |
| Browser auth path (`150` tests) | 18 files use `login_as()` (`90` calls) | **`21`** use `LoginPage.login()` (`14.0%` of browser) | **`95` (`63.3%`)** bypass login via `localStorage` (`88` direct `login_as()` + `7` indirect via `_cockpit_figures` / `two_household_members`) |
| Flutter `testId()` (`420` static) | Defined in `flutter/lib/` | **`217` (`51.7%`)** referenced in `e2e/*.py` | **`203` (`48.3%`)** untouched; **7 screens** with `testId()`s have `0` hits |

> **Classification rule (browser-backed ceiling):** A scenario counts as *Playwright browser-backed* if at least one passing `evidence_cases` entry in `product-status.json` is a `pytest-bdd` scenario or an `e2e/tests/` test that opens Chromium directly (`page`, `login_as`, `login_page`) or transitively through a fixture (`saas_ui` in `test_epic03_saas.py`, `two_household_members` in `test_epic08_occupancy.py`). Mixed-evidence scenarios (e.g. both backend and browser cases) count as browser-backed. Because fixture-driven tests can use the browser only for setup while executing the action under test via API (e.g. `SC-08-02-02` `test_household_members_are_archived_on_move_out`), strict *UI-triggered action* coverage is a subset of this `158 / 815` (`19.4%`) ceiling.

## 2. Why Manual Testing Catches Bugs the Harness Misses

1. **Conflated metrics:** `798/815` passing mixes Rust unit/integration tests, mocked Flutter widget tests, and API-only tests with browser E2E — hiding the `19.4%` browser-backed rate.
2. **Read-heavy UI tests + API seeding:** Most Playwright tests inject sessions via `login_as()` and seed data via `api.*`/`stack.sql`, then only assert a read/filter view (e.g. `test_epic09_payments.py`), skipping form submission, validation, pickers, and session refresh.
3. **Untested & thinly tested screens:** 7 distinct Flutter screens that define `testId()`s have **zero** Playwright references; 4 complex screens have `<30%` `testId()` coverage.
4. **Silent `4xx` responses:** `page_guard` (`e2e/conftest.py:181-203`) fails on `5xx`, JS `pageerror`, and `403 PASSWORD_CHANGE_REQUIRED`, but only logs other `4xx` responses to JUnit `client_errors` so negative tests don't break — allowing accidental `400`/`403`/`404`/`422` regressions to pass silently.
5. **Unenforced `@layer:gui` & stale tracking:** 58 `@layer:gui` scenarios pass with no browser test; 9 of 11 `e2e/steps/epic*_steps.py` files are 52-byte empty stubs; 5 `@pending` scenarios still reference closed issues (`#1247`, `#1003`, `#1009`); `TEST_STRATEGY.md` is stale (`2026-11-24`: 466 scenarios, 41 sleeps). *(Note: the lone live `no_result`, `SC-07-14-09`, is linked to nightly-only `e2e/nightly/test_tenant_contract.py:1281`.)*

## 3. Worst Per-Epic Playwright Gaps (Live Pages)

| Epic | Total | Pass | Playwright | PW % | Primary Non-Browser Backing |
| --- | ---: | ---: | ---: | ---: | --- |
| `EPIC-11` Payments Phase 3 | 64 | 63 | **0** | **0%** | 52 Rust, 11 Flutter widget |
| `EPIC-07` Bank, Recon & Periods | 312 | 307 | **21** | **7%** | 235 Rust, 50 Flutter widget, 1 `no_result` (nightly) |
| `EPIC-08` Occupancy & Transfers | 64 | 64 | **11** | **17%** | 44 Rust, 8 Flutter widget, 1 API/SQL *(2 of 11 via `two_household_members` fixture)* |
| `EPIC-12` People & Unit Directory | 47 | 45 | **8** | **17%** | 19 Flutter widget, 18 Rust |
| `EPIC-13` Cross-Role Journeys | 161 | 159 | **33** | **20%** | 103 API/SQL-only, 16 Rust, 5 Flutter, 2 pure math |
| `EPIC-09` Payments & Receipts | 36 | 35 | **9** | **25%** | 13 Rust, 12 Flutter widget, 1 API/SQL |

*(Other epics: `EPIC-05` 0/7 [backend/DB security], `EPIC-02` 16/31 [52%], `EPIC-03` 8/15 [53%, 1 via `saas_ui` fixture], `EPIC-06` 21/36 [58%], `EPIC-01` 8/13 [62%], `EPIC-10` 14/19 [74%], `EPIC-04` 9/10 [90%].)*

---

## 4. Proposed Issues (Ready to Open)

### Issue 1 (`P1`) — Split UI-Browser vs Non-Browser Metrics in CI & Pages Reports
- **Why:** `product-status.json` and `ci_test_report.py` report `798/815 (97.9%)` passing without distinguishing Playwright (`158`) from Rust (`406`), Flutter widget (`121`), and API/SQL (`111`).
- **Scope:** `scripts/ci_test_report.py`, `scripts/ci_scenario_evidence.py`, `e2e/tests/` markers (`@pytest.mark.layer("gui"|"api")`).
- **Acceptance Criteria:**
  - `product-status.json` and the Pages dashboard display per-layer counts (`Playwright UI`, `Flutter Widget`, `E2E API/SQL`, `Rust Backend`).
  - `e2e/tests/` separates or explicitly labels the 117 API/SQL tests and 6 pure-math tests (`test_journey_reconciliation.py`) apart from browser tests.

### Issue 2 (`P1`) — Fail `page_guard` on Unexpected `4xx` API Responses
- **Why:** `e2e/conftest.py:181-203` logs `400`/`401`/`403`/`404`/`422` to JUnit `client_errors` without failing, masking broken frontend payloads and permission mismatches.
- **Scope:** `e2e/conftest.py`, `e2e/pytest.ini`, negative UI tests that legitimately expect `4xx`.
- **Acceptance Criteria:**
  - Add `@pytest.mark.allow_client_errors(statuses=...)` (or exact expected status) to intentional negative tests.
  - `page_guard` fails any Playwright test that triggers an unallowed `4xx` response from the backend.

### Issue 3 (`P1`) — Add Playwright E2E Flows for Zero-Coverage Governance & Auth Screens
- **Why:** Core user flows have **0** Playwright `testId()` hits: `management_terms_page.dart` (`0/7`), `account_link_screen.dart` (`0/6`), `closed_period_page.dart` (`0/1`), `block_units_create_page.dart` (`0/1`).
- **Scope:** New/extended Playwright tests under `e2e/tests/` using UI form submission (not API-only seeding of the action under test).
- **Acceptance Criteria:**
  - At least one end-to-end UI mutation + persistence assertion per screen (election/assembly schedule/handover, account link, closed-period correction path, block/unit range creation).

### Issue 4 (`P1`) — Add Playwright E2E Flows for Zero-Coverage Resident & People Screens
- **Why:** `person_profile_page.dart` (`0/7`), `person_preferences_page.dart` (`0/5`), `resident_household_member_page.dart` (`0/4`) have **0** Playwright hits; `people_directory_page.dart` has only `2/14` (`14%`).
- **Scope:** `e2e/tests/test_epic12_*.py`, `e2e/pages/person.py`.
- **Acceptance Criteria:**
  - UI-driven Playwright tests cover: edit person & national ID, merge person, update preferences (channel/language/emergency contact), add/edit household member, and `SC-12-04-03`/`SC-12-04-04`.

### Issue 5 (`P1`) — Expand Playwright Coverage for Security Center, Dues Periods & EPIC-11 Payments
- **Why:** `security_center_page.dart` is `2/18` (`11%`, audit filters/export untested in browser), `dues_period_management_page.dart` is `1/7` (`14%`), and `EPIC-11` (64 scenarios) has **0%** Playwright coverage.
- **Scope:** `e2e/tests/` for audit filter/export UI, dues period lifecycle UI, and core EPIC-11 user-triggered payment flows (not read-only API-seeded checks).
- **Acceptance Criteria:**
  - Playwright tests drive audit filters + export states, dues period actions, and at least one UI-triggered payment/disbursement/handover flow per EPIC-11 user journey.

### Issue 6 (`P2`) — Enforce `@layer:gui` Browser Evidence in `feature_traceability.py`
- **Why:** `58 / 213` (`27.2%`) `@layer:gui` scenarios are marked `passing` via Flutter widget (`38`), Rust (`15`), or API/SQL (`5`) with no Playwright test.
- **Scope:** `scripts/feature_traceability.py`, `.specify/features/**/*.feature`.
- **Acceptance Criteria:**
  - Audit the 58 scenarios: either retag truly non-GUI rules to `@layer:flutter`/`@layer:backend` or add Playwright coverage.
  - Add a ratcheting check in `feature_traceability.py check` preventing new `@layer:gui` scenarios from passing without a browser test.

### Issue 7 (`P2`) — Clean Up Stale `@pending` Warnings, Empty BDD Stubs & `TEST_STRATEGY.md`
- **Why:** `feature_traceability.py check` warns on 5 `@pending` scenarios tied to closed issues (`SC-06-04-08` `#1247`; `SC-07-27-01/-02/-04` `#1003`; `SC-07-27-03` `#1009`); 9 of 11 `e2e/steps/epic*_steps.py` files are 52-byte stubs; `docs/testing/TEST_STRATEGY.md` is pinned to `2026-11-24` (466 scenarios, 41 sleeps) and still references `gh-pages` branch behavior.
- **Scope:** `.specify/features/EPIC-06/`, `.specify/features/EPIC-07/`, `e2e/steps/`, `docs/testing/TEST_STRATEGY.md`.
- **Acceptance Criteria:**
  - Zero `feature_traceability.py check` warnings (automate or re-link open blockers for the 5 scenarios).
  - Remove unused 1-line `e2e/steps/epic*_steps.py` stubs (keep `capital_steps.py`, `epic07_steps.py`).
  - Refresh `TEST_STRATEGY.md` assessment section to current `HEAD` counts and `actions/deploy-pages`.

### Issue 8 (`P2`) — Reconcile Nightly-Only `SC-07-14-09` Dashboard Status
- **Why:** `SC-07-14-09` (*"An auditor cannot download another site's closing pack"*) shows `no_result` on live Pages because it is linked only to `e2e/nightly/test_tenant_contract.py:1281`.
- **Scope:** `scripts/ci_scenario_evidence.py` or `e2e/tests/test_ci_nightly_scenarios.py`.
- **Acceptance Criteria:**
  - Either render nightly-only scenarios as `scheduled` (not `no_result`) on Pages, or promote `SC-07-14-09` into `test_ci_nightly_scenarios.py` like `SC-01-04-04` and `SC-10-01-03`.
