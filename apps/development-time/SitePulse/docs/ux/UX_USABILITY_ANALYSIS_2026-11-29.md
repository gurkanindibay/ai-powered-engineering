# SitePulse UX & Usability Analysis Report (Issue Creation Base)

> **Date:** 2026-11-29  
> **Scope:** SitePulse Flutter Frontend (86 UI files, 38,814 LOC) across all 5 user personas (`HomeOwner`, `Tenant`, `SiteManager`, `Auditor`, `SaasAdmin`)  
> **Normative Standard:** [UX_USABILITY_STANDARDS.md](../standards/UX_USABILITY_STANDARDS.md) (`UX-01` – `UX-12`)  
> **Methodology:** Empirical runtime widget audit (14 screens × 12 viewport/theme/text-scale cells = **168 fresh renders**) + automated static UX audit across all 86 Flutter UI files + manual code inspection of primary journeys.  
> **Purpose:** Baseline assessment of user friendliness and usability, structured as a **ready-to-file GitHub issue backlog** (`UX-ISSUE-01` – `UX-ISSUE-12`).

---

## 1. Executive Summary & Overall Usability Scorecard

SitePulse delivers strong core domain functionality, clean role separation, zero uncaught framework exceptions across 168 rendered test cells, zero sub-12 dp font sizes, and fast 1-tap reach to primary jobs (Resident balance → Pay Now, Manager Cockpit → Dues/Residents/Own Flat).

However, **empirical testing across narrow viewports (320 dp), 200% dynamic text scaling, dark/light themes, touch targets, forms, and production hygiene reveals concrete usability blockers** that will frustrate real residents and site managers on mobile devices:

- **Overall Static UX Health Score:** **63.8 / 100** (86 UI files, 516 static findings)
- **Runtime Matrix Findings (14 screens × 12 cells = 168 fresh renders):**
  - **148 `RenderFlex` layout overflows** affecting **11 of 14 screens** (including standard 390 dp mobile on `LoginScreen` and 320 dp × 1.0× on 5 screens).
  - **302 undersized touch target hits (`< 48 × 48 dp`)** across **8 screens** (down to `17 dp` tall on links/buttons in `DuesManagementView` and `ResidentHome`).
  - **61 live WCAG 2.1 AA text contrast failures** across **8 screens** (ratios as low as `1.23:1`, `1.78:1`, and `2.15:1`).
  - **90 runtime form usability gaps** (and **71 bare `TextField`s**, **25 hint-only inputs**, **77 inputs missing `textInputAction`** statically).
  - **174 non-tabular currency (`₺`) renders** across **6 screens** (misaligned financial columns).
  - **2 critical production-hygiene leaks:** unconditional "Rol Simülasyonu (Hızlı Değiştir)" inside `ProfileRoleSheet` and hardcoded `'admin@sitepulse.io'` prefill in `LoginScreen`.

### 1.1 Static UX Dimension Scorecard (`scripts/ux_usability_audit.py`)

| Dimension | Score (/100) | Primary Driver |
| --- | :---: | --- |
| Responsive Static Risk (`UX-03`) | **97.6** | 3 unwrapped multi-`Text` `Row`s (runtime 200% scale overflows are tracked separately below) |
| Maintainability (`UX-06`) | **88.0** | 8 monolithic UI screen files > 800 lines (`dashboard_screen.dart` at 3,255 LOC) |
| Touch Targets (`UX-02`) | **76.0** | 12 explicit `shrinkWrap` / `VisualDensity.compact` / `<48 dp` constraints |
| Safety & Prod Hygiene (`UX-11`) | **74.0** | 2 unguarded role-simulation sites + 1 hardcoded login email prefill |
| Accessibility (`UX-01`) | **72.0** | 4 non-AA bright accent fills with white text + 16 unlabelled `InkWell`/`GestureDetector` |
| Copy Hygiene (`UX-10`) | **72.0** | 14 technical/English developer jargon strings in Turkish UI |
| Feedback Consistency (`UX-09`) | **71.5** | 57 legacy `appSnackBar(` calls vs semantic `SpToast` / `spSnackBar(kind:)` |
| Design System Adoption (`UX-04`) | **13.6** | `TextTheme` 5.2% (37 vs 669), `AppRadius` 3.4% (18 vs 506), `AppSpacing` 26.9% (226 vs 613), 226 `.withOpacity(` |
| Form Usability (`UX-05`) | **9.3** | 71 bare `TextField`s, 25 hint-only inputs, 77 inputs missing `textInputAction` |
| **Overall Static UX Score** | **63.8** | — |

### 1.2 Runtime Matrix Empirical Results (`flutter/test/ux_usability_audit_test.dart`)

Every screen below was rendered in a fresh `MaterialApp` across **3 viewports** (`320×640`, `390×844`, `1440×900`) × **2 themes** (`light`, `dark`) × **2 text scales** (`1.0×`, `2.0×`) = **12 cells per screen**:

| Screen / View | Cells | Controls | Overflows (`UX-03`) | Exceptions | `<48 dp` Targets (`UX-02`) | AA Contrast Fails (`UX-01`) | Unlabeled Targets | Form Gaps (`UX-05`) | `<12 dp` Fonts | Non-Tabular `₺` (`UX-08`) |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `LoginScreen` | 12 | 15 | **46** | 0 | 0 | **15** | 0 | **12** | 0 | 0 |
| `ResidentHome(HomeOwner)` | 12 | 17 | **18** | 0 | **28** | **4** | 0 | 0 | 0 | **18** |
| `ResidentMyUnit` | 12 | 10 | **18** | 0 | **24** | **10** | 0 | 0 | 0 | 0 |
| `SiteManagerCockpit` | 12 | 16 | **2** | 0 | **2** | **5** | 0 | 0 | 0 | **18** |
| `DuesManagementView` | 12 | 37 | **12** | 0 | **174** | **9** | 0 | **18** | 0 | **66** |
| `OwnersResidentsModulePage` | 12 | 16 | **20** | 0 | **12** | **4** | 0 | **18** | 0 | 0 |
| `SiteManagerZeroData` | 12 | 10 | **2** | 0 | **2** | **6** | 0 | 0 | 0 | **18** |
| `AuditorFinanceDesk` | 12 | 7 | **2** | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `SaasAdminDashboard` | 12 | 10 | **12** | 0 | **42** | 0 | 0 | 0 | 0 | **6** |
| `PaymentCheckoutDialog` | 12 | 8 | **6** | 0 | **18** | 0 | 0 | **12** | 0 | **48** |
| `ProfileRoleSheet` | 12 | 11 | **10** | 0 | 0 | **8** | 0 | 0 | 0 | 0 |
| `ForcePasswordChangeScreen` | 12 | 3 | 0 | 0 | 0 | 0 | 0 | **18** | 0 | 0 |
| `AnnouncementComposerPage` | 12 | 2 | 0 | 0 | 0 | 0 | 0 | **12** | 0 | 0 |
| `AppFullscreenPage.pushConfirmation` | 12 | 3 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| **TOTAL** | **168** | — | **148** | **0** | **302** | **61** | **0** | **90** | **0** | **174** |

### 1.3 Verified Strengths (Preserve & Protect)
- **Zero framework crashes:** 0 uncaught exceptions across all 168 matrix renders.
- **Strict 12 dp typography floor:** 0 sub-12 dp rendered text elements across all 14 screens (enforced by `ui-style-lint`).
- **Complete `IconButton` tooltips & semantic tap labels:** 0 missing `IconButton` tooltips across all 86 files and 0 `labeledTapTargetGuideline` failures across all 14 screens.
- **Clean modern full-screen flows:** `ForcePasswordChangeScreen`, `AnnouncementComposerPage`, and `AppFullscreenPage.pushConfirmation` render with 0 overflows, 0 touch-target violations, and 0 contrast failures across all 12 viewport/theme/scale cells.
- **Strong click-budget efficiency (`UX-07`):** Residents see exact `Decimal`-formatted debt (`₺1.423,33`) immediately on landing and reach `PaymentCheckoutDialog` in **1 tap**; Site Managers switch between Cockpit, Dues, Residents, and Own Flat in **1 tap** with consistent `SpPageHeader` identity and `NavigationRail` desktop adaptation.

---

## 2. Reusable UX Test Suite & Reproduction Commands

All findings in this report are reproducible on demand using the three-layer reusable UX suite introduced with this assessment:

```bash
# 1. Static UX & usability audit (human scorecard, JSON, Markdown, or CI ratchet)
python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py --details 25
python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py --json
python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py --markdown

# 2. Flutter runtime UX audit suite (runs in CI via flutter-test gate)
(cd apps/development-time/SitePulse/flutter && flutter test test/ux_usability_audit_test.dart)

# 2b. Full empirical JSON dump of all 168 screen × viewport × theme × text-scale cells
(cd apps/development-time/SitePulse/flutter && flutter test --dart-define=UX_AUDIT_DUMP=true test/ux_usability_audit_test.dart)

# 3. Browser E2E UX & usability nightly suite (viewport overflow, keyboard Tab, URL Back, click budgets)
(cd apps/development-time/SitePulse/e2e && python3 -m pytest nightly/test_ux_usability.py)
```

---

## 3. Issue-Ready UX & Usability Backlog

Each item below is scoped as a self-contained GitHub issue with suggested title, labels, violated standard, empirical evidence, acceptance criteria, and automated verification.

---

### Priority P0 — Critical (Safety & Production Hygiene)

#### `UX-ISSUE-01`: Hide "Rol Simülasyonu" and remove hardcoded SaaS email prefill in production builds
- **Suggested GitHub Title:** `[UX][P0] Gate role simulation in ProfileRoleSheet behind kShowDevTools and remove hardcoded login email prefill`
- **Labels:** `ux`, `security`, `flutter`, `priority:critical`
- **Standard Violated:** `UX-11` (Safety & Production Hygiene), `UX-10` (Copy Hygiene)
- **Affected Personas:** All production users (`HomeOwner`, `Tenant`, `SiteManager`, `Auditor`, `SaasAdmin`)
- **Empirical Evidence:**
  - `flutter/lib/ui/components/profile_role_sheet.dart:134-164`: Renders `"Rol Simülasyonu (Hızlı Değiştir)"` with `ChoiceChip`s for every `UserRole.values` calling `widget.controller.switchSessionRole(role)` **without** checking `kShowDevTools || widget.controller.isTestMode`. Real residents opening their profile see developer role-simulation controls.
  - `flutter/lib/ui/auth/login_screen.dart:96`: `_saasEmailController = TextEditingController(text: 'admin@sitepulse.io');` pre-populates an admin email address even when `isTest == false`.
- **Acceptance Criteria:**
  - [ ] Wrap the "Rol Simülasyonu" section in `ProfileRoleSheet` inside `if (kShowDevTools || widget.controller.isTestMode)` (matching the existing offline-simulator gate).
  - [ ] Gate `_saasEmailController` initial text behind `isTest ? 'admin@sitepulse.io' : ''`.
  - [ ] Add a widget test asserting `ProfileRoleSheet` hides role-simulation chips when `isTestMode == false` (and `kShowDevTools == false`), and `LoginScreen` starts with empty SaaS email in non-test mode.
  - [ ] `scripts/ux_usability_audit.py` reports `unguarded-role-simulation = 0` and `prefilled-credential = 0`.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py` + `flutter test test/ux_shell_and_navigation_test.dart test/ux_usability_audit_test.dart`

---

### Priority P1 — High (Accessibility, Touch Ergonomics & Mobile Overflow Blockers)

#### `UX-ISSUE-02`: Eliminate RenderFlex overflows on `LoginScreen` at 390 dp and 320 dp (1.0× & 2.0× text scale)
- **Suggested GitHub Title:** `[UX][P1] Fix LoginScreen horizontal RenderFlex overflows at 390 dp and 320 dp (up to 200% text scale)`
- **Labels:** `ux`, `responsive`, `flutter`, `priority:high`
- **Standard Violated:** `UX-03` (Responsive Layout & Text-Scaling Resilience)
- **Affected Personas:** All new and returning users signing in on phones
- **Empirical Evidence:**
  - `LoginScreen` produced **46 overflow hits** across 12 matrix cells, including **standard mobile `390×844` at `1.0×` scale** (`3.3 px` overflow) and `320×640` at `1.0×` scale (`25 px`, `29 px`, `106 px`, `208 px`, `291 px` overflows).
  - Caused by rigid horizontal `Row`s for role tabs, demo/quick-login headers, and buttons inside `flutter/lib/ui/auth/login_screen.dart`.
- **Acceptance Criteria:**
  - [ ] Replace rigid multi-item horizontal rows in `LoginScreen` with `Wrap` or `Expanded`/`Flexible` text with wrapping/ellipsizing.
  - [ ] Lower `_kUxRatchetBaseline['LoginScreen'].overflows` in `flutter/test/ux_usability_audit_test.dart` from `46` to `0`.
  - [ ] Verify zero overflows at `320×640`, `390×844`, and `1440×900` in light & dark themes at `1.0×` and `2.0×` text scale.
- **Verification:** `flutter test test/ux_usability_audit_test.dart`

#### `UX-ISSUE-03`: Fix WCAG 2.1 AA text contrast failures across 8 screens and confirmation buttons
- **Suggested GitHub Title:** `[UX][P1] Fix WCAG 2.1 AA text contrast failures (61 runtime node hits + non-AA white-on-accent fills)`
- **Labels:** `ux`, `accessibility`, `flutter`, `priority:high`
- **Standard Violated:** `UX-01` (Accessibility & WCAG 2.1 AA)
- **Affected Personas:** Users with low vision, bright-sunlight mobile users, dark-mode users
- **Empirical Evidence:**
  - **Static `non-aa-white-fill` (4 hits):**
    - `flutter/lib/ui/components/app_fullscreen_page.dart:97`: `confirmColor = AppColors.accentRed` (`#EF4444` + white = **3.76:1 < 4.5:1**; should be `AppColors.dangerFill` `#B91C1C` = 6.47:1).
    - `flutter/lib/ui/dashboard/dashboard_screen.dart:3145`: `confirmColor: AppColors.accentRed`.
    - `flutter/lib/ui/components/profile_role_sheet.dart:155`: `ChoiceChip(selectedColor: AppColors.accentCyan)` (`#0284C7` + white = **4.1:1 < 4.5:1**; should be `AppColors.primaryFill`).
    - `flutter/lib/ui/dashboard/dashboard_screen.dart:2184`: `ChoiceChip(selectedColor: AppColors.accentCyan)`.
  - **Runtime `textContrastGuideline` failures (61 node hits across 8 screens, parsed per offending semantics node):**
    - `LoginScreen` (15 hits): `"AI-Powered Engineering Demo"` measured **1.78:1** in dark mode; `"SaaS Platform Admin"` / intro subtitle failed contrast.
    - `ProfileRoleSheet` (8 hits): selected `ChoiceChip` and header role badge failed AA in both themes.
    - `DuesManagementView` (9 hits): active segment tab failed AA in both themes across all viewports.
    - `ResidentMyUnit` (10 hits) & `ResidentHome` (4 hits): resident contact metadata (`"+90 532 100 2030 • mehmet.demir@begonya.com"`) failed 4.5:1 on card surface.
    - `OwnersResidentsModulePage` (4 hits): header title and `"Konut Tipleri & Tarifeler"` action button failed contrast.
    - `SiteManagerCockpit` (5 hits) & `SiteManagerZeroData` (6 hits): numeric count badges (`"2"` at **2.15:1**, `"0"` at **1.23:1**) failed 4.5:1.
- **Acceptance Criteria:**
  - [ ] Replace `AppColors.accentRed`/`accentCyan` white-text fills with `AppColors.dangerFill`/`primaryFill` in all 4 static sites.
  - [ ] Fix background/foreground pairings in `LoginScreen`, `DuesManagementView` segment tabs, `ResidentMyUnit`/`ResidentHome` contact row, `OwnersResidentsModulePage`, `SiteManagerCockpit` count badges, and `ProfileRoleSheet`.
  - [ ] Lower `_kUxRatchetBaseline[*].contrast` to `0` across all 14 screens in `ux_usability_audit_test.dart`.
  - [ ] `scripts/ux_usability_audit.py` reports `non-aa-white-fill = 0`.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py` + `flutter test test/ux_usability_audit_test.dart`

#### `UX-ISSUE-04`: Raise undersized interactive touch targets (`< 48 × 48 dp`) across Dues, Resident, Checkout, and Admin screens
- **Suggested GitHub Title:** `[UX][P1] Enforce >= 48x48 dp minimum touch targets across Dues, Resident, Checkout, Clipboard, and Admin controls`
- **Labels:** `ux`, `accessibility`, `mobile`, `flutter`, `priority:high`
- **Standard Violated:** `UX-02` (Touch Targets & Motor Ergonomics)
- **Affected Personas:** All mobile touch users, elderly homeowners, managers doing rapid collections
- **Empirical Evidence:**
  - **302 runtime `< 48 dp` target hits across 8 screens**, including critical daily actions:
    - `DuesManagementView` (174 hits, 25 unique controls): `"Sakin Modülü →"` (`17 dp` tall), `"Tahsilat Gir"` (`25 dp`), filter chips (`31 dp`), prev/next month `IconButton`s (`40×40 dp`).
    - `SaasAdminDashboard` (42 hits): `"Düzenle"`, `"Şifre Yenile"`, `"Sil"` (`29 dp` tall).
    - `ResidentHome` (28 hits) & `ResidentMyUnit` (24 hits): `"Tümü"` (`17 dp`), `"Kopyala"` (`25 dp` & `32 dp` via `sp_clipboard.dart:110` `BoxConstraints(minHeight: 32)`), `"Sakin Ekle"` / `"Davet Linki"` (`29 dp`), Virtual IBAN tap container (`34 dp`).
    - `PaymentCheckoutDialog` (18 hits): quick-amount pills `"Borcun Tamamı"`, `"+₺500 Avans"`, `"+₺1.000 Avans"` (`29 dp` tall).
    - `OwnersResidentsModulePage` (12 hits): sort & page-size dropdowns (`24 dp` tall).
    - `SiteManagerCockpit` (2 hits): `"Detaylı Daire Aidat & Kasa Yönetimi"` CTA (`39 dp` tall).
  - **12 static `compact-touch-target` sites:** `sp_clipboard.dart:110`, `dashboard_screen.dart:1256,1273`, `owners_residents_unit_card.dart:203,574`, `bank_statement_reconciliation_page.dart:1054,1073`, `dues_management_view.dart:958,1008`, `payment_tracking_page.dart:1746`, `unit_matching_criteria_card.dart:681-682`.
- **Acceptance Criteria:**
  - [ ] Raise `SpIbanCopyRow` (`sp_clipboard.dart:110`) outer touch target to `minHeight: 48` (preserving compact inner pill visuals via padding).
  - [ ] Remove `MaterialTapTargetSize.shrinkWrap` and `VisualDensity.compact` from primary action buttons and chips, ensuring ≥ 48 dp hit height and ≥ 8 dp horizontal/vertical separation.
  - [ ] Lower `_kUxRatchetBaseline[*].touchTargets` in `ux_usability_audit_test.dart` from `302` total toward `0` (starting with `ResidentHome`, `ResidentMyUnit`, `PaymentCheckoutDialog`, `DuesManagementView`).
  - [ ] `scripts/ux_usability_audit.py` reports `compact-touch-target = 0`.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py` + `flutter test test/ux_usability_audit_test.dart`

#### `UX-ISSUE-05`: Fix small-phone (320 dp) and 200% text-scale overflows across Resident, Manager, Checkout, Profile, and Admin screens
- **Suggested GitHub Title:** `[UX][P1] Eliminate 320 dp and 200% text-scale RenderFlex overflows across 10 post-login screens`
- **Labels:** `ux`, `responsive`, `accessibility`, `flutter`, `priority:high`
- **Standard Violated:** `UX-03` (Responsive Layout & Text-Scaling Resilience)
- **Affected Personas:** Users with system font magnification (accessibility) and compact phones (320–360 dp)
- **Empirical Evidence:**
  - **102 runtime overflows outside `LoginScreen`:**
    - `OwnersResidentsModulePage` (**20 hits**, including `107 px` right & `33 px` bottom overflow at `320 dp × 1.0×`).
    - `ResidentHome(HomeOwner)` (**18 hits** at `320 dp × 2.0×`, up to `182 px`).
    - `ResidentMyUnit` (**18 hits**, including `23 px` at `320 dp × 1.0×` and up to `113 px` at `2.0×`).
    - `DuesManagementView` (**12 hits** at `320 dp × 2.0×`, up to `179 px`).
    - `SaasAdminDashboard` (**12 hits** at `320 dp × 2.0×`, up to `143 px`).
    - `ProfileRoleSheet` (**10 hits**, including `66 px` at `320 dp × 1.0×` and `186 px` at `2.0×`).
    - `PaymentCheckoutDialog` (**6 hits**, including `12 px` at `320 dp × 1.0×`).
    - `SiteManagerCockpit` (2), `SiteManagerZeroData` (2), `AuditorFinanceDesk` (2) at `320 dp × 2.0×`.
  - **3 static `unwrapped-row-texts` hotspots:** `components/house_types_modal.dart:113`, `components/manual_unit_assignment_page.dart:211`, `payments/resident_statement_page.dart:285`.
- **Acceptance Criteria:**
  - [ ] Fix every `320 dp × 1.0×` overflow first (`OwnersResidentsModulePage`, `ResidentMyUnit`, `ProfileRoleSheet`, `PaymentCheckoutDialog`), then resolve all `2.0×` text-scale overflows by replacing fixed `Row`s with `Wrap`, `Expanded`/`Flexible`, and responsive stacking.
  - [ ] Fix the 3 static unwrapped `Row` hotspots.
  - [ ] Lower `_kUxRatchetBaseline[*].overflows` to `0` for every audited screen in `ux_usability_audit_test.dart`.
- **Verification:** `flutter test test/ux_usability_audit_test.dart`

---

### Priority P2 — Medium (Form Usability, Financial Readability, Feedback & Copy Polish)

#### `UX-ISSUE-06`: Upgrade forms to validated `TextFormField` with persistent labels and explicit `textInputAction`
- **Suggested GitHub Title:** `[UX][P2] Standardize forms: replace 71 bare TextFields, add persistent labels to 25 hint-only inputs, and set textInputAction`
- **Labels:** `ux`, `forms`, `flutter`, `priority:medium`
- **Standard Violated:** `UX-05` (Form Usability, Validation & Error Prevention)
- **Affected Personas:** Site managers entering dues/bank/resident records, residents editing password/profile/requests
- **Empirical Evidence:**
  - Static audit found **71 bare `TextField`s**, **25 hint-only inputs** (labels vanish while typing), and **77 inputs missing `textInputAction`** (`Form Usability` score: **9.3/100**).
  - Runtime audit confirmed form gaps on `ForcePasswordChangeScreen` (18), `DuesManagementView` (18), `OwnersResidentsModulePage` (18), `LoginScreen` (12), `PaymentCheckoutDialog` (12), and `AnnouncementComposerPage` (12).
  - Top hotspots: `dashboard_screen.dart` (16 bare fields), `login_screen.dart` (8), `bank_statement_reconciliation_page.dart` (5 bare, 5 hint-only), `payment_tracking_page.dart` (4 bare, 5 hint-only), `unit_matching_criteria_card.dart` (4 bare, 4 hint-only), `capital_projects_view.dart` (3 hint-only), `resident_household_member_page.dart` (3 bare, 3 hint-only).
- **Acceptance Criteria:**
  - [ ] Convert bare `TextField` inputs inside data-entry forms (`ChangePasswordForm`, `LoginScreen`, `HouseTypesModal`, `ResidentHouseholdMemberPage`, `BankStatementReconciliationPage`, `ManualUnitAssignmentPage`) to `TextFormField` (or `SpMoneyFormField` for amounts) with inline Turkish validators.
  - [ ] Add persistent `labelText` to all 25 hint-only inputs (keeping `hintText` for format examples like `TR00 0000 ...`).
  - [ ] Set `textInputAction` (`next` / `done` / `search`) and wire Enter-to-submit on final fields.
  - [ ] Bring static `hint-only-input` to `0` and reduce `bare-text-field` and `input-missing-action` by ≥ 80%.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py` + `flutter test test/ux_usability_audit_test.dart`

#### `UX-ISSUE-07`: Apply `FontFeature.tabularFigures()` to all rendered currency (`₺`) amounts
- **Suggested GitHub Title:** `[UX][P2] Add shared SpMoneyText / tabular figures to 174 non-tabular currency displays`
- **Labels:** `ux`, `finance`, `design-system`, `flutter`, `priority:medium`
- **Standard Violated:** `UX-08` (Financial Readability, Precision & Trust)
- **Affected Personas:** Homeowners comparing monthly dues/penalties, Site Managers scanning unit debt tables
- **Empirical Evidence:**
  - Runtime audit detected **174 non-tabular `₺` renders** across 6 screens: `DuesManagementView` (66), `PaymentCheckoutDialog` (48), `ResidentHome` (18), `SiteManagerCockpit` (18), `SiteManagerZeroData` (18), `SaasAdminDashboard` (6).
  - Digits shift horizontally across rows in debt breakdowns and flat payment tables because inline `TextStyle(fontSize: ...)` drops `FontFeature.tabularFigures()`.
- **Acceptance Criteria:**
  - [ ] Introduce a lightweight shared `SpMoneyText` widget (or `TextStyle` helper in `sp_typography.dart`) built on `formatTry(Decimal)` with `FontFeature.tabularFigures()` enabled by default.
  - [ ] Migrate `DuesManagementView`, `PaymentCheckoutDialog`, `HeroBalanceCard`, `ManagerCockpitView`, and `SaasAdminView` to tabular money styling.
  - [ ] Runtime audit reports `nonTabularMoney == 0` on all 14 audited screens.
- **Verification:** `flutter test --dart-define=UX_AUDIT_DUMP=true test/ux_usability_audit_test.dart`

#### `UX-ISSUE-08`: Remove developer/English technical jargon from Turkish user-facing copy
- **Suggested GitHub Title:** `[UX][P2] Replace leaked technical/English jargon ("SaaS", "Multi-Auth", "Multi-Tenant", "Tenant") with natural Turkish copy`
- **Labels:** `ux`, `copy`, `l10n`, `flutter`, `priority:medium`
- **Standard Violated:** `UX-10` (Copy, Language & Localization Hygiene)
- **Affected Personas:** Non-technical residents, board members, and site managers
- **Empirical Evidence:**
  - 12 user-facing UI strings surfaced by `scripts/ux_usability_audit.py`:
    - `auth/login_screen.dart:517,954,974,1025,1083,1085,1090`: `'SaaS Admin'`, `'SaaS Platform Süper Yönetici'`, `'SaaS Paneline Gir'`, `'SaaS Platform Admin'`.
    - `components/profile_role_sheet.dart:135,175`: `'Rol Simülasyonu (Hızlı Değiştir)'`, `'Kimlik Doğrulama (Multi-Auth)'`.
    - `components/saas_admin_view.dart:72,86`: `'SitePulse Multi-Tenant Platform'`, `'SaaS SuperAdmin'`.
    - `dashboard/dashboard_screen.dart:2631`: `'SaaS tenant kurulumu ve yetkili atama'`.
  - Note: `login_screen.dart` also showed `"AI-Powered Engineering Demo"` in the runtime dark-mode contrast audit (`1.78:1`, tracked in `UX-ISSUE-03`); that string is already gated behind `_shouldShowDemoPersonas` (`isTestMode`) in `login_screen.dart:39,422` and does not appear in non-test builds.
- **Acceptance Criteria:**
  - [ ] Replace technical jargon with natural Turkish equivalents (`Platform Yönetimi`, `Platform Yöneticisi`, `Çoklu Giriş Seçenekleri`, `Yeni Site Kurulumu ve Yönetici Atama`).
  - [ ] Keep `UX-ISSUE-03` contrast fix for the test/demo badge while ensuring no technical jargon remains in production copy.
  - [ ] Centralize shared role and action labels in `AppStrings` (`lib/l10n/app_strings.dart`).
  - [ ] Update any affected E2E/widget label assertions cleanly; `ux_usability_audit.py` reports 0 user-facing `technical-jargon-copy` hits.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py` + `flutter test`

#### `UX-ISSUE-09`: Migrate remaining 57 legacy `appSnackBar` calls to semantic `SpToast` / `spSnackBar(kind:)`
- **Suggested GitHub Title:** `[UX][P2] Complete migration of 57 legacy appSnackBar() calls to semantic SpToast / spSnackBar(kind:)`
- **Labels:** `ux`, `feedback`, `design-system`, `flutter`, `priority:medium`
- **Standard Violated:** `UX-09` (Feedback, Loading, Empty & Offline States)
- **Affected Personas:** All users receiving error/warning/success feedback
- **Empirical Evidence:**
  - Static audit found **57 remaining `appSnackBar(` calls** across 15 files, led by `owners_residents_occupancy.dart` (15), `bank_statement_reconciliation_page.dart` (7), `capital_projects_view.dart` (5), `login_screen.dart` (4), `dues_management_view.dart` (4), `unit_matching_criteria_card.dart` (4), `dashboard_screen.dart` (4), `receipt_actions.dart` (4).
  - `appSnackBar` guesses severity from message wording/colour instead of explicit `SpToast.success/warning/error/info` with guaranteed persistence for error toasts and live-region semantics.
- **Acceptance Criteria:**
  - [ ] Replace all 57 `appSnackBar(` calls with explicit `SpToast.success`, `SpToast.info`, `SpToast.warning`, or `SpToast.error` (or `spSnackBar(kind: ...)`).
  - [ ] Remove `appSnackBar` from `sp_feedback.dart` and add a hard ban in `flutter_reuse_inventory.py`.
  - [ ] `scripts/ux_usability_audit.py` reports `legacy-snackbar = 0`.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py` + `python3 apps/development-time/SitePulse/scripts/flutter_reuse_inventory.py --check`

#### `UX-ISSUE-10`: Add semantic wrappers to 16 unlabelled `InkWell` / `GestureDetector` interactive containers
- **Suggested GitHub Title:** `[UX][P2] Add Semantics/selectableSemantics labels to 16 unlabelled InkWell/GestureDetector controls`
- **Labels:** `ux`, `accessibility`, `flutter`, `priority:medium`
- **Standard Violated:** `UX-01` (Accessibility & WCAG 2.1 AA)
- **Affected Personas:** Screen-reader (TalkBack/VoiceOver) and keyboard users
- **Empirical Evidence:**
  - `scripts/ux_usability_audit.py` identified **16 custom `InkWell`/`GestureDetector` widgets** without nearby `Semantics`, `selectableSemantics`, `Tooltip`, or `testId` declarations.
- **Acceptance Criteria:**
  - [ ] Audit each of the 16 hits from `ux_usability_audit.py --json` (`rule == "unlabelled-gesture"`) and either wrap in `Semantics(button: true, label: ...)` / `selectableSemantics(...)` or replace with a standard Material button / `ListTile`.
  - [ ] `scripts/ux_usability_audit.py` reports `unlabelled-gesture = 0`.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py`

---

### Priority P3 — Low / Structural (Design-System Consolidation, Icon Unification & Screen Decomposition)

#### `UX-ISSUE-11`: Consolidate design-system tokens (`TextTheme`, `AppSpacing`, `AppRadius`), remove 226 `.withOpacity()`, and unify icons
- **Suggested GitHub Title:** `[UX][P3] Pay down design-system drift: migrate literal styles/radii/withOpacity and unify icon vocabulary`
- **Labels:** `ux`, `design-system`, `tech-debt`, `flutter`, `priority:low`
- **Standard Violated:** `UX-04` (Design-System Tokens, Typography & Icon Discipline)
- **Affected Personas:** All users (visual coherence, dark/light polish) and developers (velocity)
- **Empirical Evidence:**
  - `TextTheme` adoption: **37** refs vs **669** literal `fontSize:` (5.2%).
  - `AppRadius` adoption: **18** refs vs **506** `BorderRadius.circular(` (3.4%).
  - `AppSpacing` adoption: **226** refs vs **613** `EdgeInsets.` (26.9%).
  - **226** deprecated `.withOpacity(` calls (Flutter 3.27+ deprecation; violates `flutter-reusable-components` §4.3).
  - **212 unique Material icons** fragmented across 3 styles (`374` filled, `204` outlined, `50` rounded) with 6 duplicate semantic concepts (`close`/`clear`, `delete_outline`/`delete_forever`, `person_add`/`person_add_alt`/`person_add_alt_1`/`person_add_outlined`, `key`/`vpn_key`/`vpn_key_outlined`, `edit`/`edit_outlined`, `info_outline`/`info_rounded`).
- **Acceptance Criteria:**
  - [ ] Replace all 226 `.withOpacity(` calls with `.withValues(alpha:)` (mechanical PR #1).
  - [ ] Introduce semantic `SpIcons` catalogue (`ui/design_system/sp_icons.dart`) resolving the 6 duplicate icon concepts (PR #2).
  - [ ] Incrementally replace literal `fontSize:`, `BorderRadius.circular`, and `EdgeInsets` in top hotspot screens and tighten `scripts/ui_style_baseline.json`.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ui_style_lint.py` + `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py`

#### `UX-ISSUE-12`: Simplify `LoginScreen` (2,000 LOC) and decompose monolithic screens (> 800 LOC)
- **Suggested GitHub Title:** `[UX][P3] Simplify multi-tab LoginScreen into unified role-detecting sign-in and split monolithic UI screens (>800 LOC)`
- **Labels:** `ux`, `architecture`, `refactor`, `flutter`, `priority:low`
- **Standard Violated:** `UX-06` (Navigation, Information Architecture & Screen Modularity)
- **Affected Personas:** All users (reduced login decision fatigue) and frontend maintainers
- **Empirical Evidence:**
  - 8 UI screens exceed the 800-line complexity threshold:
    1. `dashboard/dashboard_screen.dart` — **3,255 lines**
    2. `components/bank_statement_reconciliation_page.dart` — **2,005 lines**
    3. `auth/login_screen.dart` — **2,000 lines** (forces users to choose between 4 login tabs before entering email & password)
    4. `components/dues_management_view.dart` — **1,871 lines**
    5. `components/payment_tracking_page.dart` — **1,764 lines**
    6. `components/capital_projects_view.dart` — **1,613 lines**
    7. `residents/owners_residents_registration.dart` — **1,006 lines**
    8. `residents/owners_residents_unit_card.dart` — **814 lines**
- **Acceptance Criteria:**
  - [ ] Unify `LoginScreen` into a single email+password form (plus Google sign-in) with backend-driven role detection; keep quick-login/demo personas in `dev_quick_login.dart` gated behind `kShowDevTools || isTestMode`.
  - [ ] Extract remaining inline tabs/dialogs out of `dashboard_screen.dart` into dedicated feature widgets so `dashboard_screen.dart` owns only the responsive shell and tab wiring (< 800 LOC).
  - [ ] Split `dues_management_view.dart` and `bank_statement_reconciliation_page.dart` by sub-tab/workflow.
- **Verification:** `python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py` + `flutter test`

---

## 4. Recommended Remediation Roadmap

| Sprint | Issues | Expected Impact | Target UX Score |
| --- | --- | --- | :---: |
| **Sprint 1 — Critical Hygiene & A11y Blockers** | `UX-ISSUE-01`, `UX-ISSUE-02`, `UX-ISSUE-03` | Zero dev leaks in production, zero `LoginScreen` mobile overflows, zero WCAG AA contrast failures (61 → 0) | ~76 / 100 |
| **Sprint 2 — Mobile Ergonomics & 200% Text Scaling** | `UX-ISSUE-04`, `UX-ISSUE-05` | Zero `< 48 dp` touch targets (302 → 0), zero overflows across all 168 matrix renders (148 → 0) | ~84 / 100 |
| **Sprint 3 — Forms, Financial Alignment & Polish** | `UX-ISSUE-06`, `UX-ISSUE-07`, `UX-ISSUE-08`, `UX-ISSUE-09`, `UX-ISSUE-10` | Validated forms with persistent labels, 100% tabular currency figures, natural Turkish copy, 100% semantic `SpToast` & `Semantics` | ~94 / 100 |
| **Sprint 4 — Design-System & IA Scale** | `UX-ISSUE-11`, `UX-ISSUE-12` | Unified `SpIcons`, zero `.withOpacity()`, unified single-form login, modular screens ≤ 800 LOC | **98+ / 100** |
