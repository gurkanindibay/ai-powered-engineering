---
description: Mandatory application UX & usability standards for SitePulse Flutter screens, components, forms, accessibility and copy.
globs: apps/development-time/SitePulse/flutter/**, apps/development-time/SitePulse/e2e/nightly/test_ux_usability.py
---

# UX & Usability Standards Directives (All Agents)

When designing, modifying or reviewing Flutter UI code under `apps/development-time/SitePulse/flutter/`:

## 1. Authoritative Reference
- Follow the normative rules `UX-01` through `UX-12` in [UX_USABILITY_STANDARDS.md](file:///apps/development-time/SitePulse/docs/standards/UX_USABILITY_STANDARDS.md).
- Pair with [flutter-components.md](file:///.agents/rules/flutter-components.md) and [page-layout-standard.md](file:///apps/development-time/SitePulse/docs/ux/page-layout-standard.md).
- Track known backlog items in [UX_USABILITY_ANALYSIS_2026-11-29.md](file:///apps/development-time/SitePulse/docs/ux/UX_USABILITY_ANALYSIS_2026-11-29.md).

## 2. Non-Negotiable Rules for New or Modified UI
1. **WCAG AA contrast (`UX-01`):** Always pair white text with `AppColors.*Fill` (`primaryFill`, `dangerFill`, `successFill`, `warningFill`), never bright `AppColors.accent*` fills. Provide a Turkish `tooltip` on every `IconButton` and `Semantics`/`selectableSemantics` on custom interactive containers.
2. **Touch targets (`UX-02`):** Keep interactive hit targets ≥ 48 × 48 dp (`kMinTouchTarget`). Never add `MaterialTapTargetSize.shrinkWrap` or `VisualDensity.compact` to primary or repeated action buttons.
3. **Responsive & 200% text scaling (`UX-03`):** Every screen must render with zero overflows at 320 dp, 390 dp, and 1440 dp in both light and dark themes at 1.0× and 2.0× text scale.
4. **Tokens & full-screen flows (`UX-04`, `UX-06`):** Use `Theme.of(context).textTheme`, `AppSpacing`, `AppRadius`, `SpTone`, and `.withValues(alpha:)`. Never add floating popups or `.withOpacity(`.
5. **Forms (`UX-05`):** Use `TextFormField` / `SpMoneyFormField` / `SpPersonForm` with persistent `labelText`, explicit `textInputAction`, `keyboardType`, and `autofillHints`.
6. **Financial readability (`UX-08`):** Display currency exclusively via `formatTry` / `MoneyFormatter` with `FontFeature.tabularFigures()`.
7. **Copy & production hygiene (`UX-10`, `UX-11`):** Keep user-facing text natural Turkish free of technical/English jargon (`SaaS`, `Multi-Auth`, `Tenant`, `Simülasyonu`, raw `Exception:`). Gate every dev/simulation control behind `kShowDevTools || controller.isTestMode`.

## 3. Automated Verification
Run before concluding any Flutter UI change:
```bash
python3 apps/development-time/SitePulse/scripts/ux_usability_audit.py
python3 apps/development-time/SitePulse/scripts/ui_style_lint.py
python3 apps/development-time/SitePulse/scripts/flutter_reuse_inventory.py --check
(cd apps/development-time/SitePulse/flutter && flutter test test/ux_usability_audit_test.dart)
```
Audit every new screen with `UxAuditRunner.auditScreen(...)` from `flutter/test/support/ux_audit_harness.dart` and never raise a ratchet cap.
