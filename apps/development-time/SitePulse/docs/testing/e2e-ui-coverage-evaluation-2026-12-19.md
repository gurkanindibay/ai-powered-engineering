# SitePulse UI-Triggered E2E Test Evaluation (Playwright)

**Date:** 2026-12-19 · **Code assessed:** `aaee865876` (`origin/master`) · **Live dashboard assessed:** [SitePulse Pages Dashboard](https://gurkanindibay.github.io/ai-powered-engineering/) (`product-status.json`, run `20261219T174602Z-1512c80`, Actions run `50517708374`, commit `1512c802b2fafb69a2fc96b949b767e543db0ab3`, `2026-12-19T17:46:18Z`)

## Executive Summary

**Yes, SitePulse has a real, working Playwright E2E infrastructure** — targeting Flutter Web with bundled CanvasKit, 8 duration-balanced CI shards, hang/error guards, and an autouse ledger-integrity check.

**However, manual testing keeps finding bugs because the green dashboard dramatically overstates real browser/UI coverage:**

| Metric | Published Headline | Reality (UI-Triggered Playwright) | Gap |
| --- | ---: | ---: | --- |
| Overall scenario status | **`798 / 815` passing (97.9%)** | **`155 / 815` proven by Playwright (19.0%)** | **643 passing scenarios (80.6%) run NO browser** |
| `@layer:gui` scenarios | **`204 / 213` passing (95.8%)** | **`143 / 213` proven by Playwright (67.1%)** | **61 `@layer:gui` scenarios pass via non-browser tests** |
| `e2e/tests/` suite functions | **`294` functions** | **`146` open a browser (49.7%)** | **148 (50.3%) never open a browser** |
| Browser login coverage | **`146` browser tests** | **`21` use UI login (14.4% of browser, 7.1% of all)** | **88 (60.3% of browser) bypass login via `localStorage`** |
| Flutter `testId()` controls | **`420` static IDs** | **`217` referenced in `e2e/` (51.7%)** | **203 (48.3%) never touched by Playwright** |
| E2E CI JUnit (8 shards) | **`352 / 352` passed (0 skipped)** | **Mixes Playwright + API/SQL + BDD + pure math** | `2,832.7s` (47.2 cumulative shard-minutes) |

```mermaid
flowchart LR
    A["815 Total Scenarios<br/>(Live Pages Dashboard)"] --> B["798 Passing (97.9%)<br/>16 Planned · 1 No Result"]
    B --> C["406 Rust / Backend (49.8%)"]
    B --> D["121 Flutter Widget Mocks (14.8%)"]
    B --> E["114 e2e API/SQL Only (14.0%)"]
    B --> F["2 Pure Python Math (0.2%)"]
    B --> G["155 Playwright Browser (19.0%)"]
    G --> H["113 Bypass/Helper Login (13.9%)"]
    G --> I["31 Real UI Login (3.8%)"]
    G --> J["11 pytest-bdd Gherkin (1.3%)"]
```

---

## 1. Live Published Test Results ([Pages Dashboard](https://gurkanindibay.github.io/ai-powered-engineering/))

From live `https://gurkanindibay.github.io/ai-powered-engineering/product-status.json` (`2026-12-19T17:46:18Z`, commit `1512c80`):

- **Overall status:** `PASS`
- **Totals:** `815` scenarios · `799` automated · `798` passing · `0` failing · `1` `no_result` · `16` planned
- **Stories & Epics:** `132` stories (`121` passing) · `13` epics (`5` verified, `0` failing)
- **E2E JUnit (8 shards combined):** `352` tests · `352` passed · `0` failures · `0` errors · `0` skipped · `2,832.7s` cumulative
- **Historical drift note:** The git branch `origin/gh-pages` froze at `2026-11-25` (run `45681621438-1`, commit `c7e97ad`, `471` scenarios / `242` passing / `324` JUnit tests) because `.github/workflows/sitepulse-ci.yml` now deploys directly via `actions/deploy-pages@v5.0.1`.

### How the `798` Live "Passing" Scenarios Are Actually Proven

Cross-referencing each scenario's `evidence_cases[].test_name` from live `product-status.json` against the actual `e2e/tests/` AST and `@gherkin` definitions:

| Actual Proof Layer | Scenarios | % of Passing (`798`) | % of Total (`815`) |
| --- | ---: | ---: | ---: |
| Rust / backend tests | 406 | 50.9% | 49.8% |
| Flutter widget tests (mocked API) | 121 | 15.2% | 14.8% |
| `e2e/tests/` API / SQL only (no browser) | 114 | 14.3% | 14.0% |
| Playwright browser (login bypass / helper) | 113 | 14.2% | 13.9% |
| Playwright browser (real UI login) | 31 | 3.9% | 3.8% |
| Playwright pytest-bdd (`test_features.py`) | 11 | 1.4% | 1.3% |
| Pure Python math (`test_journey_reconciliation.py`) | 2 | 0.3% | 0.2% |
| *Planned (`@pending`, not run)* | *16* | — | *2.0%* |
| *No result* | *1* | — | *0.1%* |
| **Total Playwright Browser** | **155** | **19.4%** | **19.0%** |
| **Passing with NO Playwright Browser** | **643** | **80.6%** | **78.9%** |

### Per-Epic Reality Table (Live Pages vs Actual Playwright)

| Epic | Total | Published Pass | Actual Playwright | PW % | API/SQL Only | Flutter Widget | Rust Backend | Pure Math | Planned | No Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `EPIC-01` Resident Dues | 13 | 13 | 8 | **62%** | 0 | 3 | 2 | 0 | 0 | 0 |
| `EPIC-02` Manager Cockpit | 31 | 30 | 16 | **52%** | 0 | 6 | 8 | 0 | 1 | 0 |
| `EPIC-03` SaaS Admin | 15 | 15 | 7 | **47%** | 4 | 0 | 4 | 0 | 0 | 0 |
| `EPIC-04` Invitations | 10 | 10 | 9 | **90%** | 1 | 0 | 0 | 0 | 0 | 0 |
| `EPIC-05` Security / Isolation | 7 | 7 | 0 | **0%** | 0 | 0 | 7 | 0 | 0 | 0 |
| `EPIC-06` Auth & Session | 36 | 32 | 21 | **58%** | 0 | 6 | 5 | 0 | 4 | 0 |
| `EPIC-07` Bank, Recon & Periods | 312 | 307 | 21 | **7%** | 1 | 50 | 235 | 0 | 4 | 1 |
| `EPIC-08` Occupancy & Transfers | 64 | 64 | 9 | **14%** | 3 | 8 | 44 | 0 | 0 | 0 |
| `EPIC-09` Payments & Receipts | 36 | 35 | 9 | **25%** | 1 | 12 | 13 | 0 | 1 | 0 |
| `EPIC-10` Capital Projects | 19 | 18 | 14 | **74%** | 1 | 1 | 2 | 0 | 1 | 0 |
| `EPIC-11` Payments Phase 3 | 64 | 63 | 0 | **0%** | 0 | 11 | 52 | 0 | 1 | 0 |
| `EPIC-12` People & Unit Directory | 47 | 45 | 8 | **17%** | 0 | 19 | 18 | 0 | 2 | 0 |
| `EPIC-13` Cross-Role Journeys | 161 | 159 | 33 | **20%** | 103 | 5 | 16 | 2 | 2 | 0 |
| **Total** | **815** | **798** | **155** | **19%** | **114** | **121** | **406** | **2** | **16** | **1** |

### Non-Passing Live Scenarios (`1` No Result + `16` Planned)

- **No result (`1`):** `SC-07-14-09` (`EPIC-07`) — *"An auditor cannot download another site's closing pack"*
- **Planned / `@pending` (`16`):**
  - `EPIC-02`: `SC-02-04-07` (NT-1 remaining fiscal year & audit finding notifications)
  - `EPIC-06`: `SC-06-02-07`, `SC-06-02-08`, `SC-06-04-07`, `SC-06-04-08` *(warns: closed `#1247`)*
  - `EPIC-07`: `SC-07-27-01`, `SC-07-27-02`, `SC-07-27-04` *(warns: closed `#1003`)*, `SC-07-27-03` *(warns: closed `#1009`)*
  - `EPIC-09`: `SC-09-03-03` (payment stream shows allocated billing periods)
  - `EPIC-10`: `SC-10-05-04` (rejected disbursement displays server explanation)
  - `EPIC-11`: `SC-11-12-23` (managers see end date of temporary handover)
  - `EPIC-12`: `SC-12-04-03`, `SC-12-04-04` (opening Kişiler sub-tab & creating standalone person)
  - `EPIC-13`: `SC-13-04-21` (refused manual payment shows reason), `SC-13-08-08` (expired manager term opens resident home)

---

## 2. Playwright Infrastructure Assessment

The underlying Playwright stack in `apps/development-time/SitePulse/e2e/` is solid and well-engineered:

| Component | Status | Evidence |
| --- | --- | --- |
| Browser runner | Present | `e2e/requirements.txt`: `playwright==1.55.0`, `pytest==8.4.2`, `pytest-playwright==0.7.1`, `pytest-bdd==8.1.0`, `pytest-timeout==2.4.0` |
| Flutter Web target | Present | Built with `--no-web-resources-cdn` (CanvasKit bundled locally), isolated throwaway DB + backend + web server (`e2e/conftest.py`) |
| CI execution | Present | `.github/workflows/sitepulse-ci.yml`: `e2e (browser suite, shard 1..8/8)`, JUnit duration-balanced via `scripts/e2e_shard.py` |
| Nightly quality checks | Present | `e2e/nightly/`: `test_accessibility.py`, `test_performance.py`, `test_tenant_contract.py`, `test_ux_usability.py` |
| Flutter text-entry guard | Present | `e2e/support/flutter.py` (`fill()`, `fill_input()`, `track_text_connections()`) ensures Flutter has attached its `input` listener before typing |
| Hang & error guards | Present | `e2e/support/hang_guard.py`, `pytest-timeout` (`300s` per test body), `page_guard` (fails on `pageerror`, renderer crash, `5xx`, `403 PASSWORD_CHANGE_REQUIRED`) |
| DB integrity oracle | Present | Autouse `fresh_data` fixture asserts `SELECT count(*) FROM v_integrity_violations == 0` after every test |
| Page objects | Partial | 7 page objects in `e2e/pages/` (`login.py`, `manager.py`, `onboarding.py`, `person.py`, `resident.py`, `saas.py`, `shell.py`) |
| Fixed-sleep hygiene | Improved | Only **2** `wait_for_timeout` calls remain in `e2e/` (both in `e2e/support/flutter.py:154,175`), down from 41 reported in the older `TEST_STRATEGY.md` |
| BDD step definitions | Mostly empty | **9 of 11** files in `e2e/steps/` (`epic01`–`epic06`, `epic08`, `epic09`, `epic11`) are 52-byte docstring-only stubs. Only `capital_steps.py` (311 lines) and `epic07_steps.py` (86 lines) define steps |

---

## 3. True `e2e/tests/` Breakdown & Layer Drift

### By Function in `e2e/tests/` (53 files, 294 `test_*` functions)

| Category | Functions | Share | Opens Browser? |
| --- | ---: | ---: | :---: |
| Backend API / SQL only (`api`, `builders`, `stack.sql`, `journey*`) | 121 | 41.2% | No |
| Playwright UI with `login_as()` (`localStorage` auth bypass) | 88 | 29.9% | Yes |
| Playwright UI (other: unauthenticated checks, fixture login helpers) | 37 | 12.6% | Yes |
| Playwright UI with real `LoginPage.login()` form submission | 21 | 7.1% | Yes |
| Cargo suite wrappers (`test_linked_backend_suites.py`, ignored in CI) | 21 | 7.1% | No |
| Pure Python math (`test_journey_reconciliation.py`, never calls the product) | 6 | 2.0% | No |
| **Total** | **294** | **100.0%** | **146 Yes (49.7%) / 148 No (50.3%)** |

Notable non-browser files living inside `e2e/tests/`:
- `test_journey_reconciliation.py` (6 tests): pure computation — never starts or calls the product.
- `test_journey_accruals_payments.py` (16/17 API/SQL), `test_journey_occupancy_changes.py` (15/16 API/SQL), `test_journey_liability_changes.py` (10/10 API/SQL), `test_journey_payment_corner_cases.py` (10/10 API/SQL), `test_journey_clock_dates.py` (10/10 API/SQL), `test_journey_accrual_corner_cases.py` (9/9 API/SQL), `test_journey_starting_states.py` (8/8 API/SQL), `test_journey_fixtures.py` (7/7 API/SQL), `test_journey_tenant_isolation.py` (7/7 API/SQL).
- `test_professional_accounts_gui.py`: despite the `_gui` suffix, **5 of 6 tests are API/SQL only**.

### Login Bypass Usage

- `login_as()` (API login + `localStorage["sitepulse.e2e_session"]` injection in `e2e/conftest.py:212-246`): **90 call sites** across 18 test files.
- Real UI sign-in via `LoginPage.login()`: **21** test functions.

### `@layer:gui` Layer Drift (`213` Scenarios)

| Actual Proof Layer for `@layer:gui` Scenarios | Count | Share |
| --- | ---: | ---: |
| Playwright browser (bypass / helper) | 108 | 50.7% |
| Flutter widget test only (no browser) | 38 | 17.8% |
| Playwright browser (real UI login) | 24 | 11.3% |
| Rust backend test only (no browser) | 15 | 7.0% |
| Playwright pytest-bdd (`test_features.py`) | 11 | 5.2% |
| Planned (`@pending`) | 9 | 4.2% |
| E2E API / SQL only (no browser) | 8 | 3.8% |

**61 of 213 `@layer:gui` scenarios (28.6%) are marked `passing` on the live dashboard without any Playwright browser test.**

---

## 4. Flutter Screen & Control Coverage (`testId()`)

Comparing every static `testId('...')` defined in `flutter/lib/` against string references anywhere in `e2e/*.py`:

- **Total static `testId('...')` in `flutter/lib/`:** `420`
- **Referenced in `e2e/*.py`:** `217` (**51.7%**)
- **Never referenced in `e2e/*.py`:** `203` (**48.3%**)

### Screens/Pages with Zero Matched `testId()`s (13 of 31 files)

Excluding 2 re-export files (`ui/components/payment_tracking_page.dart`, `ui/components/bank_statement_reconciliation_page.dart`) and 1 generic wrapper (`ui/components/app_fullscreen_page.dart`):

| File (`flutter/lib/...`) | `testId()`s Defined | E2E Hits | Notes |
| --- | ---: | ---: | --- |
| `ui/components/management/management_terms_page.dart` | 7 | **0** | Elections, assembly schedule, handover |
| `ui/residents/person_profile_page.dart` | 7 | **0** | Edit person, merge person, national ID |
| `ui/auth/account_link_screen.dart` | 6 | **0** | Account linking flow |
| `ui/residents/person_preferences_page.dart` | 5 | **0** | Channel, language, emergency contact |
| `ui/residents/resident_household_member_page.dart` | 4 | **0** | Add/edit household member |
| `ui/components/dues/closed_period_page.dart` | 1 | **0** | Closed-period correction paths |
| `ui/residents/block_units_create_page.dart` | 1 | **0** | Block/unit range preview & creation |
| `ui/components/accountant/accountant_site_page.dart` | 0 | **0** | No `testId()` defined directly in file |
| `ui/features/payments/views/payment_tracking_page.dart` | 0 | **0** | No `testId()` defined directly in file |
| `ui/features/reconciliation/views/bank_statement_reconciliation_page.dart` | 0 | **0** | No `testId()` defined directly in file |

### Thinly Covered High-Risk Screens

| File (`flutter/lib/...`) | `testId()`s Hit / Total | Coverage |
| --- | ---: | ---: |
| `ui/components/security_center_page.dart` | 2 / 18 | 11.1% |
| `ui/residents/people_directory_page.dart` | 2 / 14 | 14.3% |
| `ui/components/dues/dues_period_management_page.dart` | 1 / 7 | 14.3% |
| `ui/components/year_close/fiscal_year_page.dart` | 4 / 14 | 28.6% |
| `ui/components/professionals/professionals_page.dart` | 2 / 6 | 33.3% |

*(Note: `security_center_page.dart` added filter/state `testId()`s in `aaee865876` (#1293); only `security_password` and `security_verify` are referenced in `e2e/`.)*

---

## 5. Why Manual Testing Finds Bugs the Harness Misses

1. **Green dashboard conflates backend & mocked widget tests with real UI tests.** `798/815` (97.9%) counts any passing linked test regardless of layer. In reality only `155/815` (19.0%) run in Playwright.
2. **Half of `e2e/tests/` never opens a browser.** 121 API/SQL tests + 6 pure-math tests + 21 ignored Cargo wrappers inflate the apparent E2E suite size.
3. **API seeding & `login_as()` skip real user flows.** Most Playwright tests bypass authentication via `localStorage` and seed state via API/SQL builders instead of driving forms, dropdowns, date pickers, validation, and session refresh.
4. **Silent `4xx` responses in `page_guard`.** Only `5xx`, JS `pageerror`, and `403 PASSWORD_CHANGE_REQUIRED` fail a test (`e2e/conftest.py:181-203`). Unexpected `400`/`401`/`403`/`404`/`422` errors are only logged to JUnit `client_errors` properties.
5. **Major screens are completely untested in Playwright.** Management terms/elections, person profile/merge, person preferences, household members, account linking, and most of the audit/security center have zero Playwright interaction.
6. **Stale `TEST_STRATEGY.md` metrics.** `docs/testing/TEST_STRATEGY.md` is pinned to `2f16868` (2026-11-24: 466 scenarios, 229 e2e tests, 41 sleeps). Live HEAD has 815 scenarios, 294 `e2e/tests/` functions, and 2 sleeps.

---

## 6. Recommendations (Prioritized)

| Priority | Action | Effort | Impact |
| --- | --- | --- | --- |
| **P1** | **Split UI E2E metrics from API/SQL/backend metrics on the Pages dashboard.** Report `Playwright Browser`, `UI Login`, `API/SQL Only`, `Flutter Widget`, and `Rust Backend` separately in `ci_test_report.py` / `product-status.json`. | S | Eliminates false confidence from "97.9% passing" |
| **P1** | **Add Playwright smoke/core journeys for the 7 zero-coverage screens** (`management_terms_page`, `person_profile_page`, `account_link_screen`, `person_preferences_page`, `resident_household_member_page`, `closed_period_page`, `block_units_create_page`) plus `security_center_page`, `people_directory_page`, and `dues_period_management_page`. | M | Closes the biggest real-user blind spots |
| **P1** | **Investigate `SC-07-14-09` (`no_result`)** — *"An auditor cannot download another site's closing pack"* — and restore CI evidence. | S | Closes the lone missing result on live Pages |
| **P1** | **Tighten `page_guard` on unexpected `4xx`.** Fail on unexpected `400`/`401`/`403`/`404`/`422` responses unless explicitly allowed with `@pytest.mark.allow_client_errors(...)`. | S | Catches broken frontend payloads and permission mismatches |
| **P2** | **Add `testId()`s to `accountant_site_page`, `payment_tracking_page`, and `bank_statement_reconciliation_page`** and assert user-triggered actions + persisted state in Playwright. | S–M | Makes finance/reconciliation UI reliably testable |
| **P2** | **Enforce `@layer:gui` evidence.** Fail `feature_traceability.py check` when a `@layer:gui` scenario has no Playwright browser test (closes the 61-scenario drift). | M | Prevents backend/widget tests from masking missing browser tests |
| **P2** | **Clean up empty BDD step stubs & stale `@pending` warnings.** Remove or populate the 9 empty `e2e/steps/epic*_steps.py` stubs, and resolve the 5 `@pending` warnings on closed issues (`#1247`, `#1003`, `#1009`). | S | Removes dead scaffolding and stale warnings |
| **P3** | **Refresh `docs/testing/TEST_STRATEGY.md`** at current `HEAD` with updated counts (815 scenarios, 294 `e2e/tests/` functions, 2 sleeps, `actions/deploy-pages`). | S | Restores single-source-of-truth accuracy |

---

## 7. Method & Reproduction

All code metrics were gathered statically from `aaee865876` (no local PostgreSQL or browser run); live CI results came from the published GitHub Pages JSON:

1. `curl -fsSL https://gurkanindibay.github.io/ai-powered-engineering/product-status.json` (run `20261219T174602Z-1512c80`, Actions run `50517708374`).
2. `python3 apps/development-time/SitePulse/scripts/feature_traceability.py --json check`.
3. AST classification of every `test_*` function in `apps/development-time/SitePulse/e2e/tests/` (fixtures, `LoginPage.login`/`login_as` calls, `api`/`builders`/`stack.sql` calls, `test_linked_backend_suites.py` wrappers, and `test_journey_reconciliation.py` pure-model tests), cross-referenced against each scenario's `evidence_cases[].test_name` and `@gherkin` IDs.
4. Regex scan of static `testId('...')` declarations in `apps/development-time/SitePulse/flutter/lib/` cross-referenced against string references under `apps/development-time/SitePulse/e2e/*.py`.
5. Inspection of `e2e/conftest.py`, `e2e/pages/login.py`, `e2e/steps/*.py`, `e2e/pytest.ini`, `e2e/requirements.txt`, and `.github/workflows/sitepulse-ci.yml`.
