# SitePulse Application UX & Usability Standards Specification

> **Version:** 1.0.0  
> **Status:** Active Organizational Standard  
> **Scope:** SitePulse Flutter Frontend (Mobile & Web), Design System (`ui/design_system/`), Navigation, Forms, Copy & E2E Usability  
> **Governing Agents:** **Architect Agent**, **Developer Agent (Maker)**, **Tester Agent (Checker)**  
> **Enforcement & Audit Suites:**  
> - Flutter Widget UX Harness & Suite: `flutter/test/support/ux_audit_harness.dart` + `flutter/test/ux_usability_audit_test.dart` (`flutter-test` gate)  
> - Static UX & Usability Audit CLI: `scripts/ux_usability_audit.py`  
> - Design-System & Reuse Lints: `scripts/ui_style_lint.py` (`ui-style-lint`), `scripts/flutter_reuse_inventory.py --check` (`flutter-reuse`), `scripts/testid_lint.py` (`testid-lint`)  
> - Browser Nightly UX & Accessibility Suites: `e2e/nightly/test_ux_usability.py` + `e2e/nightly/test_accessibility.py`

---

## 1. Executive Summary & Purpose

SitePulse serves five distinct user personas—**Homeowners**, **Tenants**, **Site Managers** (often also homeowners in the same site), **Auditors**, and **Platform Administrators**—on mobile phones, tablets, and desktop browsers. Financial clarity, error prevention, accessibility, and effortless task completion directly govern user trust and operational efficiency.

This specification establishes **twelve enforceable application standards (`UX-01` through `UX-12`)** that govern every screen, component, interaction flow, and piece of user-facing copy. It consolidates and elevates the visual direction in [PAPARA_DESIGN_GUIDELINES.md](../ux/PAPARA_DESIGN_GUIDELINES.md), the module structure in [page-layout-standard.md](../ux/page-layout-standard.md), the shared catalogue in [flutter-reusable-components](../../../../../.agents/skills/flutter-reusable-components/SKILL.md), and the empirical findings in [UX_USABILITY_ANALYSIS_2026-11-29.md](../ux/UX_USABILITY_ANALYSIS_2026-11-29.md) into a single normative baseline.

---

## 2. Normative Standards Catalogue (`UX-01` – `UX-12`)

### UX-01 — Accessibility & WCAG 2.1 AA Compliance
- **Contrast ratios:** Normal text (`< 18 pt` or `< 14 pt bold`) MUST achieve at least **4.5:1** contrast against its rendered background in both light and dark themes; large text and non-text UI boundaries MUST achieve at least **3.0:1**.
- **Two-tier colour discipline:**
  - Use `AppColors.*Fill` (`primaryFill`, `successFill`, `warningFill`, `dangerFill`, `infoFill`, `neutralFill`, `purpleFill`) whenever placing white text (`AppColors.onFill` / `Colors.white`) on a solid surface (buttons, selected chips, badges, confirmation CTAs, snackbars).
  - Never place white text on bright accents (`AppColors.accentCyan`, `AppColors.accentGreen`, `AppColors.accentOrange`, `AppColors.accentRed`, `AppColors.primary`), which are reserved strictly for icons, borders, and low-alpha tinted wells.
  - Use `SpTone` (`tone.foreground(context)`) or `AppColors.*Text(context)` for status-coloured text.
- **Screen-reader semantics:**
  - Every `IconButton` MUST define a clear Turkish `tooltip`.
  - Every custom interactive container (`InkWell`, `GestureDetector`) MUST expose an accessible label and state (`Semantics` / `selectableSemantics` / `Tooltip` / `testId`).
  - Purely decorative icons MUST be wrapped in `ExcludeSemantics`.
  - Transient status messages (`SpToast`) and persistent inline notices (offline banner) MUST be announced as semantic live regions.
- **Not colour alone:** Every status indicator (Paid, Overdue, Pending, Partial, Offline, Error) MUST combine text + icon + colour (`SpStatusBadge`, `SpToast`).

### UX-02 — Touch Targets & Motor Ergonomics
- **Minimum hit target:** Every interactive control (buttons, icon buttons, filter chips, tabs, list actions, copy pills, inline links) MUST occupy at least **48 × 48 dp** (`kMinTouchTarget`) on mobile and tablet viewports (WCAG 2.5.5 / Material 3).
- **Adjacent target spacing:** Interactive controls placed next to one another MUST maintain at least **8 dp** (`AppSpacing.sm`) spacing to prevent mis-taps, especially near destructive actions.
- **No intentional shrinking:** `MaterialTapTargetSize.shrinkWrap`, `VisualDensity.compact`, and `BoxConstraints(minHeight: <48)` MUST NOT be applied to primary or repeated action controls. Visual compactness may be achieved via visual inner padding while keeping the outer hit area ≥ 48 dp.

### UX-03 — Responsive Layout & Text-Scaling Resilience
- **Supported viewport range:** Every screen MUST render with **zero `RenderFlex` overflows** and **zero framework exceptions** across:
  - Small mobile: **320 × 640 dp**
  - Standard mobile: **390 × 844 dp**
  - Tablet / medium: **768 × 1024 dp**
  - Desktop / expanded: **1440 × 900 dp**
- **200% dynamic text scaling:** Every screen MUST remain readable, scrollable, and overflow-free at **`1.0×`, `1.5×`, and `2.0×`** text scale factors in both light and dark themes.
- **Adaptive shell & width cap:**
  - `< 600 dp` (compact): `BottomNavigationBar` / `NavigationBar`, `16 dp` gutters.
  - `600 – 839 dp` (medium) & `≥ 840 dp` (expanded): `NavigationRail`, `24 dp` wide gutters, content capped at `AppBreakpoints.maxContentWidth` (`1200 dp`).
- **Safe horizontal layout:** Any `Row` containing two or more `Text` children or dynamic text + buttons MUST wrap text in `Expanded`/`Flexible` or use `Wrap` so long names, numbers, or scaled text never clip or overflow.

### UX-04 — Design-System Tokens, Typography & Icon Discipline
- **Minimum font size:** **12 dp** is the strict floor across the entire application (`ui-style-lint` `font-floor`).
- **Theme-driven typography:** New and refactored screens MUST read text styles from `Theme.of(context).textTheme` (`displaySmall`, `titleLarge`, `titleMedium`, `titleSmall`, `bodyLarge`, `bodyMedium`, `bodySmall`, `labelLarge`, `labelMedium`) instead of literal `TextStyle(fontSize: ...)`.
- **Spacing & corner radius tokens:**
  - Use `AppSpacing` (`xs=4`, `sm=8`, `md=12`, `lg=16`, `xl=24`, `xxl=32`, `xxxl=48`, `screenGutter=16`, `sectionGap=24`) over raw `EdgeInsets` literals.
  - Use `AppRadius` (`chip=8`, `control=12`, `card=20`, `sheet=28`) over arbitrary `BorderRadius.circular(...)` numbers.
- **Color API hygiene:** Use `.withValues(alpha: ...)` exclusively; deprecated `.withOpacity(...)` is prohibited in new or modified code.
- **Full-screen interaction model:** Floating center popups and partial sheets (`showDialog`, `AlertDialog`, `showModalBottomSheet`, `SimpleDialog`) are prohibited (`ui-style-lint` `no-popup`). All secondary tasks, selections, and confirmations use `AppFullscreenPage`, `showSpPage`, `showSpSelection`, or `AppFullscreenPage.pushConfirmation`.
- **Icon consistency:** Prefer one consistent Material style (`*_rounded` for active/accent surfaces, `*_outlined` for inactive navigation), map each domain concept to a single canonical glyph (never mix `close`/`clear`, `delete_outline`/`delete_forever`, or 4 variants of `person_add`), and never use emoji or stand-in icons (`Icons.g_mobiledata`).

### UX-05 — Form Usability, Validation & Error Prevention
- **Validated fields by default:** Data-entry forms MUST use `TextFormField` inside a `Form` (or `SpMoneyFormField` / `SpPersonForm` for domain fields) rather than bare `TextField` widgets.
- **Persistent visible labels:** Every input MUST provide a persistent `labelText` or `label`. Placeholder-only inputs (`hintText` without `labelText`) are prohibited except for clearly labelled standalone search bars carrying a leading search icon and semantic label.
- **Keyboard & autofill ergonomics:**
  - Every field MUST set an explicit `textInputAction` (`next`, `done`, `search`, `newline`) and appropriate `keyboardType` (`emailAddress`, `phone`, `numberWithOptions(decimal: true)`).
  - Final form fields MUST wire `onFieldSubmitted` / `onSubmitted` so pressing Enter/Done submits the form.
  - Credential, contact, and identity fields MUST declare `autofillHints` inside an `AutofillGroup`.
- **Early, actionable validation:** Validate formats (email, Turkish phone, Turkish IBAN mod-97, positive `Decimal` money) inline with plain Turkish recovery guidance, never waiting for a generic server error.
- **Prevent duplicate submission:** Disable submit buttons and replace the label with an inline spinner while an asynchronous request is in flight.

### UX-06 — Navigation, Information Architecture & Page Layout Contract
- **URL-backed destinations:** Every top-level role and tab MUST map to a deterministic route in `AppRoutes` (`/resident/home`, `/manager/dues`, `/manager/residents`, `/manager/my-flat/home`, `/admin/sites`, `/auditor/home`, `/login`, `/change-password`) so browser Back, reload, and deep links work reliably.
- **Module page sequence** (per [page-layout-standard.md](../ux/page-layout-standard.md)):
  1. Shell-owned context switcher (e.g., Manager Cockpit ↔ Own Flat).
  2. `SpPageHeader` (bordered identity surface with wrapping title, icon, subtitle, and wrapping actions — identical across populated, loading, and empty states).
  3. Section navigation (before KPIs so users do not scroll past summaries to switch sub-views).
  4. Period selector and summary metrics.
  5. Search/filters followed by results, `SpSkeletonList`, or `SpGuidanceCard`.
- **Full-screen page contract:** `AppFullscreenPage` owns the page title in its AppBar, top-aligns the body inside its width cap, and pins Commit/Cancel controls in the sticky bottom bar. Never duplicate the title card inside the body.
- **Screen modularity:** UI screen files MUST stay focused and maintainable (**≤ 800 lines** target). Screens exceeding this threshold should decompose tabs, dialogs, and sub-cards into dedicated feature widgets.

### UX-07 — Task Efficiency & Click-Budget Standards
Primary user jobs MUST be achievable within explicit interaction budgets from the role's landing screen (excluding external bank/3DS redirects):

| Persona | Primary User Job | Max Taps / Steps | Visibility Requirement |
| --- | --- | :---: | --- |
| Homeowner / Tenant | Check current balance & overdue status | **0** | Visible above fold on `/resident/home` |
| Homeowner / Tenant | Copy Virtual IBAN for transfer | **1** | One tap on hero card or unit card with toast confirmation |
| Homeowner / Tenant | Open payment checkout (`Aidat Öde`) | **1** | Single primary CTA on hero card |
| Homeowner / Tenant | View full account statement | **1–2** | Direct quick-action / "Tümü" action |
| Site Manager | Navigate to Dues or Residents module | **1** | Top-level nav tab with unmatched badge |
| Site Manager | Switch between Site Management and Own Flat | **1** | Persistent shell context switcher |
| Site Manager | Start bank statement upload / reconciliation | **2** | Dues tab → Import / Reconciliation action |
| Site Manager | Record manual payment for a unit | **2–3** | Dues / Unit row → Record payment → Save |
| Auditor | Open financial summary & exportable ledger | **0–1** | Landing on `/auditor/home` |
| Platform Admin | Inspect sites & provision a new site | **1–2** | `/admin/sites` → Create site |

### UX-08 — Financial Readability, Precision & Trust
- **Single formatter & exact precision:** All currency values MUST be represented as `Decimal` and formatted exclusively via `formatTry` / `MoneyFormatter` (`₺1.423,33` in `tr_TR`). Floating-point `double` formatting or string interpolation (`₺$x`) is forbidden (`ui-style-lint` `money-format`).
- **Tabular numerals:** Every rendered currency figure (`₺...`) MUST specify `FontFeature.tabularFigures()` (inherited from `AppTheme`, or `SpTypography.tabularFigures` on a style that does not inherit) so vertical columns of amounts align cleanly.
- **Explicit polarity & breakdown:** Overdue balances MUST clearly separate principal (`Ana Para`) from statutory KMK 5% delay penalty (`Gecikme Tazminatı`) and days overdue; credits/advances MUST carry `+` and `SpTone.success`.

### UX-09 — Feedback, Loading, Empty & Offline States
- **Semantic feedback:** All toast notifications MUST use `SpToast.success`, `SpToast.info`, `SpToast.warning`, or `SpToast.error` (or `spSnackBar(kind:)`). The legacy `appSnackBar(...)` helper was removed, and the `flutter-reuse` gate rejects it.
- **Persistence by severity:** Success/info toasts auto-dismiss (~4 s); error toasts remain visible until dismissed and offer recovery guidance (including `trace_id` when backed by an API error).
- **Skeletons over blank spinners:** List and dashboard initial loads MUST render `SpSkeletonList`; spinners belong inside in-flight action buttons only.
- **Actionable empty states:** Zero-data and filtered-empty views MUST render `SpGuidanceCard` with an icon, clear title, one-line explanation, and next-step CTA.
- **Graceful offline mode:** Going offline MUST display a persistent live-region banner (`AppStrings.offlineBanner`) while preserving already-loaded financial figures read-only.

### UX-10 — Copy, Language & Localization Hygiene
- **Natural Turkish user copy:** End-user text MUST be clear, polite, domain-appropriate Turkish (`Yönetici`, `Platform Yönetimi`, `Çoklu Giriş`, `Hesap Değiştir`), free of leaked engineering or English jargon (`SaaS`, `Multi-Tenant`, `Multi-Auth`, `Tenant`, `Simülasyonu`, `Exception`, `SQL`, `JWT`, `HTTP`, `API`).
- **Friendly error mapping:** Backend error codes and technical messages MUST pass through `AppStrings.localizedErrorMessage(...)` before reaching the UI; raw `Exception:` strings must never be displayed to users.
- **Shared vocabulary:** Repeated labels (`Vazgeç`, `Kaydet`, `Sil`, `Geri Dön`, `Kopyala`, `Kalan Borç`, etc.) MUST be imported from `AppStrings` (`lib/l10n/app_strings.dart`) to keep terminology uniform and prepare for ARB localization.

### UX-11 — Safety, Destructive Action Guardrails & Production Hygiene
- **Confirmed destructive actions:** Logout, deletion, occupancy move-out, payment reversal, and role/site archival MUST pass through `AppFullscreenPage.pushConfirmation` (or `showSpConfirmDialog`) naming the affected object and consequence, with Cancel on the left and an AA-compliant `AppColors.dangerFill` confirmation button on the right.
- **Zero dev/simulation controls in production:** Role simulators (`switchSessionRole` chips) MUST be gated by `controller.isTestMode` alone so they cannot replace an authenticated server profile. Quick-login tabs, demo personas, and offline simulators MUST be gated behind `kShowDevTools || controller.isTestMode`. These controls MUST NEVER render in release/production builds.
- **No hardcoded prefilled credentials:** Production login forms MUST start empty (or use OS/browser autofill); test credentials may populate only when `isTestMode` is true.

### UX-12 — Automated UX Verification & Quality Gates
Every UI PR MUST satisfy the multi-layer UX verification matrix:

| Standard Rule | Static Layer (`scripts/`) | Flutter Widget Layer (`flutter/test/`) | Browser Nightly Layer (`e2e/nightly/`) |
| --- | --- | --- | --- |
| `UX-01` Contrast & Semantics | `ux_usability_audit.py` (`non-aa-white-fill`, `icon-missing-tooltip`, `unlabelled-gesture`) | `UxAuditRunner` (`textContrastGuideline`, `labeledTapTargetGuideline`, `IconButton` tooltip check) + `design_system_test.dart` | `test_accessibility.py` (axe-core on 10 screens) + `test_ux_usability.py` (semantic tree check) |
| `UX-02` Touch Targets ≥ 48 dp | `ux_usability_audit.py` (`compact-touch-target`) | `UxAuditRunner` (`UX-02-TOUCH-TARGET` bounding-box audit across all interactive controls) | `mobile-smoke` (375 px) |
| `UX-03` Responsive & 200% Scale | `ux_usability_audit.py` (`unwrapped-row-texts`) | `UxAuditRunner` (320 / 390 / 1440 dp × light / dark × 1.0× / 2.0×) + `page_layout_test.dart` | `test_ux_usability.py` (`audit_viewport_overflow` at 1440 & 375 px) |
| `UX-04` Design System & Icons | `ui_style_lint.py` + `flutter_reuse_inventory.py --check` + `ux_usability_audit.py` | `UxAuditRunner` (`UX-04-FONT-FLOOR`) + `reusable_components_test.dart` | — |
| `UX-05` Form Usability | `ux_usability_audit.py` (`bare-text-field`, `hint-only-input`, `input-missing-action`) | `UxAuditRunner` (`UX-05-*`) + `ux_shell_and_navigation_test.dart` (autofill & Enter submit) | `test_ux_usability.py` (keyboard Tab reachability) |
| `UX-06` Navigation & Layout | `ux_usability_audit.py` (`oversized-screen-file`) | `ux_shell_and_navigation_test.dart` + `page_layout_test.dart` | `test_ux_usability.py` (URL sync & browser Back) |
| `UX-07` Task Click Budgets | — | `ux_usability_audit_test.dart` (resident & manager tap budgets) | `test_ux_usability.py` (`measure_task_flow`) |
| `UX-08` Financial Readability | `ui_style_lint.py` (`money-format`) + `flutter_reuse_inventory.py` (`money-parse`, `json-decimal`) | `UxAuditRunner` (`UX-08-TABULAR-MONEY`) + `design_system_test.dart` + `financial_fixture_test.dart` | E2E financial journeys |
| `UX-09` Feedback & States | `ux_usability_audit.py` (`legacy-snackbar`) + `flutter_reuse_inventory.py` (`raw-snackbar`) | `zero_data_guidance_test.dart` + `ux_shell_and_navigation_test.dart` (offline banner) | E2E journeys |
| `UX-10` Copy Hygiene | `ux_usability_audit.py` (`technical-jargon-copy`) + `ui_style_lint.py` (`emoji-icon`) | `standardized_error_management_test.dart` | — |
| `UX-11` Safety & Prod Hygiene | `ux_usability_audit.py` (`unguarded-role-simulation`, `prefilled-credential`) | `ux_shell_and_navigation_test.dart` (logout confirm, dev tools gating) | `test_epic06_auth.py` |

---

## 3. Developer & Reviewer UX Definition of Done

Before opening or approving any PR touching `apps/development-time/SitePulse/flutter/lib/ui/`:

1. **Run the reusable UX checks locally:**
   ```bash
   python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py
   python3 apps/development-time/SitePulse/scripts/ui_style_lint.py
   python3 apps/development-time/SitePulse/scripts/flutter_reuse_inventory.py --check
   python3 apps/development-time/SitePulse/scripts/testid_lint.py
   (cd apps/development-time/SitePulse/flutter && flutter analyze && flutter test test/ux_usability_audit_test.dart)
   ```
2. **Audit every new screen with `UxAuditRunner`:** Add a test case in `flutter/test/ux_usability_audit_test.dart` (or the screen's dedicated widget test importing `test/support/ux_audit_harness.dart`) asserting **0 overflows, 0 contrast failures, 0 unlabeled targets, 0 sub-12dp text, and 0 new `< 48 dp` touch targets** across `UxMatrixConfig.standard()`.
3. **Never increase any ratchet baseline:** If a PR fixes a known UX issue, lower the corresponding cap in `ux_usability_audit_test.dart` and `ui_style_baseline.json` in the same PR.
