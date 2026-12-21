# Epic: Resident Dues Management & Financial Transparency

> **Epic ID:** EPIC-01  
> **Module:** Resident Domain & UI (`flutter-domain`, `flutter-ui`, `backend-rust`)  
> **Status:** IN PROGRESS (5 / 6 Stories Completed; `STORY-01-04` has 2 `@pending` scenarios: `SC-01-04-05`, `SC-01-04-06`)  
> **Target Audience:** Site Residents (Kat Maliki / Kiracı)  
> **Governing Law:** Kat Mülkiyeti Kanunu (KMK - 634 Sayılı Kanun, Article 20)  

---

## 1. Epic Overview

Provides residents of managed complexes with full transparency into their financial obligations, statutory interest liabilities, payment receipts, and immediate management communication channels without floating-point inaccuracies.

---

## 2. User Stories & Acceptance Criteria

### STORY-01-01: High-Precision Domain Money & Dues Value Objects
- **Status:** `COMPLETED`
- **Task Ref:** `task-01`
- **Description:** Implement immutable domain value objects (`Money`, `DuesLiability`, `Unit`, `Person`) using arbitrary-precision arithmetic (`Decimal` in Dart, `rust_decimal::Decimal` in Rust). Categorize dues liabilities into `OPERATIONAL_DUES` (operational expenses incurred by resident) and `CAPITAL_DUES` (capital improvement expenses incurred by owner). Floating-point types (`float`, `double`, `f32`, `f64`) are strictly prohibited to prevent financial rounding drift.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Preserve kuruş-level precision in dues calculation
    Given a resident dues balance of ₺1.450,00 and statutory interest
    When calculations are performed
    Then all monetary fields maintain 2 decimal places with HALF_EVEN rounding
    And zero floating-point drift occurs across successive operations
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/flutter/packages/sitepulse_domain/lib/domain/models/dues_ledger_models.dart`
  - `apps/development-time/SitePulse/flutter/packages/sitepulse_domain/lib/domain/models/dues_models.dart`
  - `apps/development-time/SitePulse/flutter/packages/sitepulse_domain/lib/domain/models/money.dart`
  - `apps/development-time/SitePulse/backend/src/models/mod.rs`
  - `apps/development-time/SitePulse/backend/src/models/dues.rs`
- **Rounding Implementation:** Rust (`sitepulse_domain::domain::round_money`) and Dart (`roundMoney`) both implement `HALF_EVEN`, held to one midpoint table in `harness/fixtures/financial_cases.json` (resolved under #1316; decision: migrate to `HALF_EVEN`, the spec is unchanged).
- **Verification & Tests:**
  - `apps/development-time/SitePulse/backend/tests/it/money_rules_proptest.rs`
  - `apps/development-time/SitePulse/backend/tests/it/financial_fixtures.rs`
  - `apps/development-time/SitePulse/flutter/test/money_format_test.dart`
  - `apps/development-time/SitePulse/flutter/test/financial_fixture_test.dart`

Executable scenarios: [`STORY-01-01-domain-money-and-dues-value-objects.feature`](../features/EPIC-01/STORY-01-01-domain-money-and-dues-value-objects.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-01-02: KMK Statutory Delay Fee Calculation Engine
- **Status:** `COMPLETED`
- **Task Ref:** `task-02`
- **Description:** Implement the statutory 5% monthly delay penalty calculation engine pro-rated on a daily basis according to Article 20 of Kat Mülkiyeti Kanunu ($\text{Penalty} = \text{Principal} \times 0.05 \times \frac{\text{DaysOverdue}}{30}$).
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Calculate 10-day overdue statutory delay penalty
    Given an unpaid operational dues liability of ₺1.400,00 that is 10 days past due
    When the delay compensation calculator executes
    Then the calculated delay penalty is exactly ₺23,33
    And the total liability displayed is ₺1.423,33
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/flutter/packages/sitepulse_domain/lib/domain/usecases/calculate_dues_usecase.dart`
  - `apps/development-time/SitePulse/backend/src/services/dues/dues_calculation.rs` (re-exported via `backend/src/services/dues_calculation_service.rs` and `backend/src/domain.rs`)
- **Verification & Tests:**
  - `'when dues are overdue by 10 days, calculates exact 5 percent pro-rated KMK penalty'` (`apps/development-time/SitePulse/flutter/test/calculate_dues_usecase_test.dart`)
  - `'when dues are not overdue, penalty remains zero'` (`apps/development-time/SitePulse/flutter/test/calculate_dues_usecase_test.dart`)
  - `apps/development-time/SitePulse/backend/src/services/dues/dues_calculation.rs` unit tests & `apps/development-time/SitePulse/backend/tests/it/late_fee_consistency_tests.rs`

Executable scenarios: [`STORY-01-02-kmk-statutory-delay-fee.feature`](../features/EPIC-01/STORY-01-02-kmk-statutory-delay-fee.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-01-03: Reactive Resident Dashboard State Management
- **Status:** `COMPLETED`
- **Task Ref:** `task-03`
- **Description:** Implement `DashboardController` with unidirectional data flow (UDF) using Flutter `ChangeNotifier` to manage loading, loaded, and error states for resident balances.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Emit reactive state on dashboard launch
    Given a logged-in resident (Ahmet Yılmaz - A Blok D:14)
    When DashboardController initializes
    Then it emits state with current balance (₺1.423,33), 10 days overdue badge, and announcements
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dashboard_controller.dart`
- **Verification & Tests:**
  - `apps/development-time/SitePulse/flutter/test/dashboard_controller_test.dart`

Executable scenarios: [`STORY-01-03-reactive-dashboard-state.feature`](../features/EPIC-01/STORY-01-03-reactive-dashboard-state.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-01-04: Material 3 Resident Dashboard UI Screens
- **Status:** `IN PROGRESS` (implemented UI; `@SC-01-04-05` and `@SC-01-04-06` are `@pending`)
- **Task Ref:** `task-04`
- **Description:** Build cross-platform Flutter Material 3 screens including Hero Balance Card with overdue badge, quick action grid (`Aidat Öde`, `Dekontlar`, `Arıza Bildir`, `Yönetim`), and announcement banner.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Render resident hero balance and actions
    When the resident launches the app
    Then the Hero Balance Card displays ₺1.423,33 with "10 Gün Gecikme"
    And all action buttons meet the >=48dp touch target accessibility requirement
    And unapproved sub-meter features ("Sayaç Gir", "Rezervasyon") are hidden
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dashboard_screen.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/views/resident_home_view.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/features/residents/widgets/resident_actions_row.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dialogs/community_dialogs.dart`
  - `apps/development-time/SitePulse/flutter/packages/sitepulse_design_system/lib/ui/theme/app_theme.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/theme/theme_store.dart`
- **Known UI Gaps (tracked in `group:req-audit-ui-stubs-nav`):** `showIssueReportDialog` in `community_dialogs.dart` currently shows a local stub toast (`#TLP-842`) with no API call, `Yönetim` quick action is absent, and `Duyurular` carries a hardcoded `'3 Yeni'` badge in `resident_actions_row.dart`.
- **Verification & Tests:**
  - `apps/development-time/SitePulse/flutter/test/widget_test.dart`
  - `apps/development-time/SitePulse/flutter/test/ux_usability_audit_test.dart`

Executable scenarios: [`STORY-01-04-resident-dashboard-ui.feature`](../features/EPIC-01/STORY-01-04-resident-dashboard-ui.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-01-05: Account Movement Ledger & Payment Receipts
- **Status:** `COMPLETED`
- **Task Ref:** `task-04`
- **Description:** Display an itemized ledger of recent transactions showing accrued monthly dues, statutory interest debits, and paid transaction histories with receipt indicators.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: View recent financial movements
    Given an authenticated resident
    When viewing "Hesap Hareketleri"
    Then display "Eylül 2026 Aidatı (₺1.400,00)" and "KMK Gecikme Tazminatı (+₺23,33)"
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/views/resident_home_view.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/payments/resident_statement_page.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dialogs/resident_receipt_detail_page.dart`
- **Verification & Tests:**
  - Visual verification in Flutter client

Executable scenarios: [`STORY-01-05-account-movement-ledger.feature`](../features/EPIC-01/STORY-01-05-account-movement-ledger.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-01-06: Offline Cache & Synchronization Layer
- **Status:** `COMPLETED`
- **Task Ref:** `task-08`
- **Description:** Implement local caching for resident dashboard statements and balance records, gracefully degrading to cached state when offline.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Display cached dues when network is offline
    Given the device is in airplane mode or disconnected
    When the resident opens the dashboard
    Then show last synchronized financial statement with "Çevrimdışı Mod" banner
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dashboard_controller.dart`
  - `apps/development-time/SitePulse/flutter/packages/sitepulse_data/lib/data/services/resident_dashboard_cache.dart`
  - `apps/development-time/SitePulse/flutter/packages/sitepulse_data/lib/data/services/platform_env_web.dart`
- **Known Platform Gaps (tracked in `group:req-audit-ui-stubs-nav`):** Persistent caching is web-only (`platform_env_stub.dart` uses an in-memory map on non-web platforms), and the offline banner copy in `dashboard_screen.dart` differs from `"Çevrimdışı Mod"`.
- **Verification & Tests:**
  - `apps/development-time/SitePulse/flutter/test/dashboard_controller_test.dart`
  - `apps/development-time/SitePulse/flutter/test/resident_dashboard_load_test.dart`

Executable scenarios: [`STORY-01-06-offline-cache.feature`](../features/EPIC-01/STORY-01-06-offline-cache.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
