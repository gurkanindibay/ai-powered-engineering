---
name: sitepulse-flutter-architecture
description: >
  SitePulse-specific Flutter frontend architecture workflow: target Clean MVVM + Repository
  layering (data/ vs domain/ vs ui/features/ vs ui/design_system/), freezing and decomposing
  DashboardController, replacing static ApiClient with constructor-injected repositories,
  scoping ListenableBuilder rebuilds, and passing architecture_fitness_lint.py. Use before
  writing, reviewing, or refactoring any non-trivial Flutter feature, controller, model,
  repository, or API client under apps/development-time/SitePulse/flutter.
license: MIT
metadata:
  author: Antigravity
  version: "1.0.0"
  standard: apps/development-time/SitePulse/docs/standards/ARCHITECTURE_STANDARDS.md v1.0.0
  enforcement: apps/development-time/SitePulse/scripts/architecture_fitness_lint.py
---

# SitePulse Flutter Frontend Architecture

[ARCHITECTURE_STANDARDS.md](../../../apps/development-time/SitePulse/docs/standards/ARCHITECTURE_STANDARDS.md) defines **what** the architectural boundaries are, and [FULLSTACK_ARCHITECTURE_EVALUATION_REPORT.md](../../../apps/development-time/SitePulse/docs/architecture/FULLSTACK_ARCHITECTURE_EVALUATION_REPORT.md) documents the current codebase baseline. This skill tells you **how** to apply those boundaries while building or refactoring Flutter features in `apps/development-time/SitePulse/flutter/`.

Use this skill alongside:
- [flutter-reusable-components](../flutter-reusable-components/SKILL.md) for shared `Sp*` UI primitives, tokens, money input, clipboard, selection pages, and `flutter-reuse`.
- [flutter-apply-architecture-best-practices](../flutter-apply-architecture-best-practices/SKILL.md) for general Flutter MVVM + Repository mechanics.

---

## 1. Before Writing Code

1. Check the current architecture fitness state so you do not regress any hard rule or ratchet:
   ```bash
   python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py
   ```
2. Search for an existing repository or feature module before adding new state to `DashboardController`:
   ```bash
   ls apps/development-time/SitePulse/flutter/lib/domain/repositories/
   ```
   Use `PersonRepository` (`lib/domain/repositories/person_repository.dart`) as the reference contract pattern.

---

## 2. Where Does New Code Go?

Paths are relative to `apps/development-time/SitePulse/flutter/lib/`:

| You are writing... | Put it in | Rules |
| :--- | :--- | :--- |
| An HTTP client, endpoint wrapper, or platform adapter | `data/datasources/<area>_remote_datasource.dart` | Never in `domain/services/` or `ui/`; accept `http.Client` / token provider via constructor |
| A concrete repository implementation | `data/repositories/api_<area>_repository.dart` | Implements `domain/repositories/<area>_repository.dart`; parses money with `readDecimal` |
| A repository interface (port) | `domain/repositories/<area>_repository.dart` | `abstract interface class`; imports only `domain/models/` (never `data/` or `*_api.dart`) |
| Domain entities, value objects, enums | `domain/models/<area>_models.dart` | Pure Dart (`Decimal` for money); never add unrelated types to `dues_models.dart` |
| Pure formatting, parsing, or validation | `domain/formatting/` or `domain/validation/` | Zero Flutter widget imports; unit-tested with boundaries |
| Reusable, controller-free UI primitive | `ui/design_system/sp_<name>.dart` | Zero `DashboardController`, `ApiClient`, `repositories/`, or `package:http` imports |
| Feature ViewModel / state notifier | `ui/features/<feature>/view_models/<name>_controller.dart` | Standalone `ChangeNotifier` with constructor-injected repositories; never a `part` of `DashboardController` |
| Feature screen / page | `ui/features/<feature>/views/<name>_page.dart` | Listens only to its own ViewModel; never imports `*_api.dart` or `package:http` |
| Feature-local sub-widget | `ui/features/<feature>/widgets/<name>.dart` | Promote to `ui/design_system/` once a second feature needs it |

---

## 3. Core Architectural Rules & Recipes

### 3.1 Do Not Grow `DashboardController`
`DashboardController` is frozen by the `fe-dashboard-controller-loc` and `fe-dashboard-controller-dependents` ratchets.

- **Never** add a new `part 'dashboard_controller_*.dart'` file.
- **Never** add new domain collections, loading flags, or API methods to `DashboardController`.
- When adding or significantly changing a feature:
  1. Define `abstract interface class <Feature>Repository` in `lib/domain/repositories/`.
  2. Implement `Api<Feature>Repository` in `lib/data/repositories/`.
  3. Create `class <Feature>ViewModel extends ChangeNotifier` in `lib/ui/features/<feature>/view_models/` taking the repository via constructor.
  4. Bind the screen to `<Feature>ViewModel` via `ListenableBuilder`, passing only the primitive IDs (e.g., `siteId`) it needs from the outer shell.
- When moving existing logic *out* of `DashboardController`, lower the ratchet in the same PR:
  ```bash
  python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py --update-baseline
  ```

### 3.2 Never Call HTTP or `*Api` Clients Directly From UI Widgets
- Importing `package:http/http.dart` in `lib/ui/` fails the hard rule `fe-ui-no-raw-http`.
- Importing `api_client.dart` or `*_api.dart` in a new UI file fails the ratchet `fe-ui-direct-api-imports`.
- Widgets trigger commands on their ViewModel; the ViewModel calls its injected `Repository`; the `Repository` calls the datasource.

### 3.3 Avoid Static Global Singletons (`ApiClient._()`)
- Do not add new static mutable state or `static http.Client` fields.
- Accept an injectable HTTP client / request helper in new datasources so unit and widget tests can pass a fake `Repository` or `MockClient` without mutating process-global state.

### 3.4 Scope Rebuilds Tightly
- Never wrap `MaterialApp.router` or an entire dashboard shell in a `ListenableBuilder` listening to a broad multi-domain controller just to read one field (such as `themeMode`).
- Isolate frequently-read shell state (e.g., `ValueNotifier<ThemeMode>`) and guard router listeners so `notifyListeners()` fires only when routing-relevant state actually changes.
- Keep `ListenableBuilder`s close to the leaf subtree that actually renders the changing slice.

### 3.5 Keep `ui/design_system/` and `domain/` Pure
- `ui/design_system/` imports only `package:flutter/material.dart`, `ui/theme/`, `domain/formatting/`, `l10n/`, and `testing/test_id.dart`.
- `domain/` never imports `lib/ui/`.
- Zero circular Dart imports (`fe-no-dart-import-cycles`).

### 3.6 Respect File Size Budgets
- Soft target: ≤ 400 LOC. Hard ceiling for new files: ≤ 800 LOC (`fe-oversized-files` ratchet).
- Do not add new models to `domain/models/dues_models.dart` (already oversized); create focused model files per sub-domain.

---

## 4. Testing Architecture Boundaries in Flutter

| What you built | Test to write | Where |
| :--- | :--- | :--- |
| New `Sp*` design-system widget | Controller-free widget test (light/dark, 2x text scale, callbacks) | `flutter/test/reusable_components_test.dart` |
| New `ViewModel` | Pure unit test with a hand-written `Fake<Feature>Repository` (zero network, zero `DashboardController`) | `flutter/test/<feature>_view_model_test.dart` |
| New feature screen | Widget test injecting `Fake<Feature>Repository` / `<Feature>ViewModel` | `flutter/test/<feature>_page_test.dart` |
| Shell / theme / router change | Rebuild-scope test asserting non-theme changes do not rebuild `MaterialApp` | `flutter/test/` |

---

## 5. Verification Before Delivery

Run from the repository root (or `apps/development-time/SitePulse/`):

```bash
python3 apps/development-time/SitePulse/scripts/architecture_fitness_lint.py
python3 apps/development-time/SitePulse/scripts/flutter_reuse_inventory.py --check
python3 apps/development-time/SitePulse/scripts/ui_style_lint.py
python3 apps/development-time/SitePulse/scripts/testid_lint.py
python3 apps/development-time/SitePulse/scripts/logging_standards_lint.py
(cd apps/development-time/SitePulse/flutter && flutter analyze && flutter test)
```

---

## 6. Review Checklist

- [ ] No new code added to `DashboardController` or its `part` files (`fe-dashboard-controller-loc` unchanged or lower).
- [ ] No new UI file imports `package:http`, `api_client.dart`, or `*_api.dart`.
- [ ] New network/persistence code lives under `lib/data/` behind a `lib/domain/repositories/` interface.
- [ ] `ui/design_system/` remains 100% controller-free and API-free.
- [ ] No Dart import cycles; new files stay under 800 LOC (soft target 400 LOC).
- [ ] Money uses `Decimal`, `MoneyFormatter`, `SpMoneyFormField`, and `readDecimal` (zero `double`).
- [ ] ViewModels and screens are tested with fake repositories without touching global `ApiClient.transport`.
- [ ] `architecture_fitness_lint.py`, `flutter_reuse_inventory.py --check`, `ui_style_lint.py`, `testid_lint.py`, `flutter analyze`, and `flutter test` all pass.
