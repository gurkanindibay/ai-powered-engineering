# SitePulse Bidirectional Requirements vs. Implementation Compatibility Audit

> **Author:** `[Çelebi Mehmet]` (Requirements & Implementation Compatibility Auditor)  
> **Evaluated Revision:** `5841a2b823` (`origin/master`)  
> **Evaluation Date:** 2026-12-19  
> **Scope:** `.specify/requirements/EPIC-01..13` (132 stories), `.specify/specs/001..009`, `.specify/features/EPIC-01..13`, `COMPLETION_STATUS.md` vs. Rust backend (`backend/src/`, 326 non-system `/api/v1/*` routes, 92 SQL migrations `V1`–`V92`) and Flutter frontend (`flutter/lib/`, `flutter/packages/`).

---

## 1. Executive Summary

SitePulse has evolved substantially faster in code and database migrations (`V1`–`V92`) than in its formal requirements repository (`.specify/requirements/`). As a result, compatibility gaps exist **in both directions**:

| Dimension | Key Metric | Summary |
| :--- | :--- | :--- |
| **Forward Gaps (Requirements → Implementation)** | 11 behavioral/security contradictions; 6 stubbed/hardcoded UI flows; 130/326 backend routes without Flutter UI | Several stories declared `COMPLETED`/`IMPLEMENTED` have unimplemented security invariants, stubbed UI actions, hardcoded metrics, or missing frontend surfaces. |
| **Backward Gaps (Implementation → Requirements)** | 9+ major backend/DB domains and 8 Flutter screens undocumented in `EPIC-01..13` | Large production subsystems (management terms/handovers, password recovery, advance exit settlements, fail-closed RLS, seller-pays overrides, fiscal-year audit/assembly workflows) were built without formal requirements or were appended as stubs to unrelated epics. |
| **Meta & Traceability Drift** | 15 uncounted stories in `README.md` (117 vs. 132); 17 `@pending` scenarios (6 in `COMPLETED`/`IMPLEMENTED` epics); stale `COMPLETION_STATUS.md` | Index tables, declared statuses, artifact paths, and test counts are out of sync with both the codebase and `.specify/features/`. |

### Top High-Severity Inconsistencies (Actionable First)

1. **Unpersisted / Unvalidated Site Invitation Tokens (`EPIC-04` / `STORY-04-01`, `STORY-04-03`):** `generate_invitation_link` generates `SP-INV-*` tokens with a 7-day expiry and discards them; `submit_self_registration` accepts any site slug with zero token or expiry validation.
2. **Concurrency-Control Spec vs. Mechanism Divergence on Dues Balances (`EPIC-05` / `STORY-05-02`):** Spec mandates optimistic locking on unit/dues balances, whereas `dues_liabilities` updates increment `version = version + 1` without a `WHERE ... AND version = $expected` guard. The payment path actually protects balances with pessimistic row-level locks (`SELECT ... FROM units ... FOR UPDATE` at `payment_repository.rs:340`, liabilities `FOR UPDATE` at `:405`, and `FOR UPDATE OF d` at `:818`), so this is a spec-vs-mechanism divergence rather than an unprotected race (only `persons` enforces optimistic `version` checks).
3. **Financial Rounding Strategy Contradiction (`EPIC-01` / `STORY-01-01`):** Spec mandates `HALF_EVEN` (banker's rounding); both Rust (`MidpointAwayFromZero`) and Dart (`.round()`) implement half away from zero.
4. **Stubbed / Hardcoded UI Flows Declared Complete (`EPIC-01`, `EPIC-02`, `EPIC-03`):** Resident issue reporting (`#TLP-842` toast only), `DebtAgingWidget` payment reminders (toast only), SaaS Admin platform volume (`₺240.000,00 /ay`) and uptime (`%99.98`), and resident announcement fallback (`"Planlı Su Kesintisi Hakkında"` + hardcoded `'3 Yeni'` badge).
5. **Manager Navigation Bug (`Finans Masası` Tab 3):** `dashboard_screen.dart` renders 4 tabs for `siteManager`, but `app_routes.dart` only defines 3 segments (`['home', 'dues', 'residents']`), resetting tab 3 to `/manager/home` on URL sync/reload.
6. **Major Implemented Domains Missing From Formal Requirements:** Management terms/elections/handovers (`V81`–`V85`), self-service password recovery & activation (`V92`), advance exit settlements & person holds (`V39`, `V52`), fail-closed tenant RLS (`V53`–`V56`, `V91`), and payment reassignments/value dates (`V71`).

---

## 2. Direction 1: Requirements → Implementation (Forward Inconsistencies)

All paths below are relative to `apps/development-time/SitePulse/`. Line numbers are anchored to revision `5841a2b823` (approximate ±1–2 lines on surrounding blocks; re-verify before filing code-level issues).

### 2.1 Behavioral Contradictions & Security / Integrity Divergences

| Epic / Story | Requirement Specification | Actual Implementation | Evidence |
| :--- | :--- | :--- | :--- |
| **EPIC-01 / STORY-01-01** | Currency rounding must use `HALF_EVEN` (`EPIC-01:28`). | Both Rust and Dart use **half away from zero** (`RoundingStrategy::MidpointAwayFromZero` across 7 Rust services / Dart `.round()`). | `backend/src/services/dues/dues_calculation.rs:75, 159`, `late_fee_service.rs:32`, `correction_service.rs:29`, `receipt_document.rs:21`, `operating_budget_service.rs:250`, `assembly_budget_service.rs:43`, `billing_period_service.rs:639`, `flutter/packages/sitepulse_domain/lib/domain/usecases/calculate_dues_usecase.dart:35-40` |
| **EPIC-02 / STORY-02-03** | Manual owner registration generates temporary password `SP-SAKIN-XXXX` via `"Kaydet & Şifre Üret"` (`EPIC-02:60-71`). | Creates users with `password_hash: None` and issues one-time activation links (`/api/v1/auth/activate`). Button label is `'Manuel Sakin Ekle'`. | `backend/src/services/site_admin_service/resident_registration.rs:152-248, 533-581`, `flutter/lib/ui/dashboard/views/manager_cockpit_view.dart:547-554` |
| **EPIC-04 / STORY-04-01, 04-03** | Site invitation generates a 7-day token validated on self-registration (`EPIC-04:20-61`). | Token is generated and **never persisted**; `submit_self_registration` never accepts or validates a token or expiry. | `backend/src/services/registration_approval_service.rs:28-120` |
| **EPIC-05 / STORY-05-02** | Optimistic locking prevents concurrent unit balance race conditions (`EPIC-05:44-49`). | Spec-vs-mechanism divergence: `dues_liabilities` updates do `version = version + 1` with no `WHERE version = $expected` check and `DuesLiability`/`IndependentUnit` lack a `version` field; instead, the payment path uses pessimistic row-level locks (`SELECT ... FROM units ... FOR UPDATE` / `FOR UPDATE OF d`). | `backend/src/db/payment_repository.rs:340, 405, 609, 818, 856, 1476`, `payment_ops_repository.rs:20`, `correction_repository.rs:121, 141` |
| **EPIC-06 / STORY-06-02** | Password policy: min 8 chars, 1 number, 1 uppercase; open email/password registration (`EPIC-06:53`). | `MIN_PASSWORD_LENGTH = 10` (no uppercase/digit rule), rejects common/PII passwords; registration **requires `unit_invite_token`**. | `backend/src/auth.rs:36, 293-304, 342-362`, `backend/src/services/auth_service.rs:540-548` |
| **EPIC-06 / STORY-06-03** | Google OAuth2 automatically links existing accounts by email or provisions passwordless user with `auth_provider = "GOOGLE"` (`EPIC-06:72-80`). | **Explicitly refuses** automatic email linking (`IdentityError::Conflict`); requires sign-in + step-up `POST /api/v1/auth/link-google` (sets `AuthProvider::Hybrid`). New Google users also require `unit_invite_token`. | `backend/src/services/auth_service.rs:384-396, 439-466, 630-679`, `backend/src/app.rs:75` |
| **EPIC-06 / STORY-06-04** | JWT carries `sub, email, role, siteId, unitId, permissions` (`EPIC-06:92`). | JWT uses `snake_case` (`site_id`, `unit_id`), **omits `permissions`** (resolved per-request from `role`), and adds session claims (`sid`, `ver`, `iss`, `aud`, `jti`). | `backend/src/auth.rs:39-53, 769` |
| **EPIC-07 / STORY-07-11, 07-12** | Strict four-eyes for accrual corrections and period reopens; period states `DRAFT → OPEN → CLOSED` (`EPIC-07:241-275`). | Permits **sole-manager self-approval** (`SM-5`) and auditor precedence; DB has **5 lifecycle states** (`DRAFT`, `OPEN`, `CLOSED`, `REOPENED`, `LOCKED`) plus 4 `review_status` values. | `backend/migrations/V60__dues_period_reopen_self_approval.sql`, `V67__period_lifecycle_states.sql`, `V87__self_approved_corrections_and_adjustments.sql` |
| **EPIC-09 / STORY-09-02** | Global 4-tier waterfall (all penalties → oldest operational → oldest capital → `units.advance_payment`) (`EPIC-09:141, 201-208`). | Allocates **TBK 101** (payer-designated) → **TBK 102** (oldest open) with **TBK 100** (penalty-then-principal per liability); surplus stored in debtor-scoped `advance_balances` + `advance_ledger_entries` + `person_advance_holds`. | `backend/src/services/payment_tracking_service/payment_recording.rs:6-10`, `V52__person_advance_holds.sql` |
| **EPIC-09 / STORY-09-05, 09-06** | Manual guarantor transfer action on move-out; 1-click tenant inter-ledger virman (`EPIC-09:137-139, 275, 294`). | Joint liability tracked automatically via `dues_liability_joint_owners` (`V47`); inter-ledger virman requires `LedgerManageAll` (Manager only) while tenants submit **virman requests** for manager approval. | `backend/src/app.rs:215, 321, 326`, `flutter/lib/ui/payments/resident_self_service.dart:141, 272`, `backend/src/services/resident_statement.rs:89-98` |
| **EPIC-10 / STORY-10-02, §3.1** | Automatic `CAPITAL_DUES` accrual on installment maturity; `ON DELETE CASCADE` / `SET NULL` FKs; `created_by`/`authorized_by` columns (`EPIC-10:103-167`). | Accrual is **manual-only** (`POST /api/v1/capital-projects/{id}/accrue-installment`; neither scheduler handles capital installments); FKs tightened to `RESTRICT`; `created_by`/`authorized_by` columns do not exist. | `backend/src/app.rs:230`, `backend/migrations/V6__capital_expenditure_and_fixtures.sql`, `V14__referential_ledger_and_vocabulary_integrity.sql:94-95` |

### 2.2 Stubbed, Hardcoded, or Incomplete Features (Declared `COMPLETED`)

| Epic / Story | Issue | Evidence |
| :--- | :--- | :--- |
| **EPIC-01 / STORY-01-04** | **Resident issue reporting is a UI stub:** `Talebi Gönder` makes no API call and shows hardcoded toast `'Talebiniz #TLP-842 numarasıyla site yönetimine iletildi.'`. Quick actions differ from spec (`Yönetim` missing, `Duyurular` has hardcoded `'3 Yeni'` badge, no inline announcement banner). | `flutter/lib/ui/dashboard/dialogs/community_dialogs.dart:56-63`, `flutter/lib/ui/features/residents/widgets/resident_actions_row.dart:28-70` |
| **EPIC-01 / STORY-01-06** | **Offline cache is web-only:** Outside web, `platform_env_stub.dart` uses an in-memory `Map` (lost on restart), `isPlatformOffline()` is always `false`, and `platformOfflineChanges()` is empty. Offline banner text also differs from `"Çevrimdışı Mod"`. | `flutter/packages/sitepulse_data/lib/data/services/resident_dashboard_cache.dart:11-75`, `platform_env_stub.dart:3-21`, `flutter/lib/ui/dashboard/dashboard_screen.dart:363` |
| **EPIC-02 / STORY-02-04** | **Payment reminders stubbed in aging widget; direct messaging & Push/SMS channel picker missing:** `DebtAgingWidget._sendPaymentReminder` and `_sendBatchPaymentReminder` show local `SpToast.success` with zero API call. Real reminders exist only in `CollectionsWorkspacePanel`. | `flutter/lib/ui/features/payments/widgets/debt_aging_widget.dart:238-277`, `collections_workspace_panel.dart:149-168` |
| **EPIC-02 / STORY-02-05** | **Announcements are single-item with fabricated fallback:** `get_resident_dashboard` returns only the latest announcement and fabricates `"Planlı Su Kesintisi Hakkında"` when none exist; `showAnnouncementsDialog` renders a single hardcoded item. | `backend/src/handlers/dashboard.rs:376-394`, `flutter/lib/ui/dashboard/dialogs/community_dialogs.dart:235-248` |
| **EPIC-03 / STORY-03-02** | **SaaS Admin dashboard hardcodes fake metrics:** `SaasAdminView` hardcodes `'Platform Hacmi'` = `₺240.000,00 /ay` and `'Uptime'` = `'%99.98'` (in-memory backend fallback also fabricates `total_sites * 20` units and `80000 * total_sites`). | `flutter/lib/ui/components/saas_admin_view.dart:131-132`, `backend/src/services/saas_tenant_service.rs:334-335` |
| **EPIC-04 / STORY-04-02, 04-06** | **WhatsApp share button & rejection reason missing:** `showInviteDialog` only offers Copy/Close (no WhatsApp share, no bottom sheet). `reject_registration` accepts no rejection reason in backend or Flutter. | `flutter/lib/ui/dashboard/dialogs/community_dialogs.dart:356-468`, `backend/src/handlers/registration.rs:84-93`, `manager_cockpit_view.dart:702` |
| **Navigation Bug** | **Manager Tab 3 (`Finans Masası`) missing from URL routing:** `dashboard_screen.dart:216` renders 4 manager tabs, but `app_routes.dart:35-38` only defines `['home', 'dues', 'residents']`, causing tab 3 to fall back to `/manager/home`. | `flutter/lib/ui/dashboard/dashboard_screen.dart:216, 586`, `flutter/lib/ui/navigation/app_routes.dart:35-38, 69-70` |

### 2.3 Backend-Implemented Features Missing Flutter UI (130 of 326 Non-System Routes)

Cross-referencing all 326 non-system `/api/v1/*` routes in `backend/src/app.rs` against `flutter/lib` and `flutter/packages` shows **130 routes absent from Flutter**. Key stories affected:

- **EPIC-04 (`STORY-04-03`):** Public resident self-registration form (`/api/v1/registration/submit/{slug}`, `/api/v1/home-residents/register`) — no public route or screen in Flutter.
- **EPIC-06 (`STORY-06-05`):** Open email/password registration UI on `login_screen.dart` (sign-in only).
- **EPIC-07 (`STORY-07-09`, `07-10`, `07-11`, `07-20`, `07-24`):** Proration policy (`/api/v1/site-admin/proration-policy`), accrual schedule (`/api/v1/accrual-schedule`), accrual corrections & bulk tariff correction (`/api/v1/accrual-corrections*`, `/api/v1/billing-periods/{id}/bulk-tariff-correction`), Kuveyt Türk config (`/api/v1/bank/kuveyt-turk/*`), and fiscal-year `year-end-pack`, `unit-statements`, and `audit-report` signature endpoints have zero Flutter UI.
- **EPIC-10 (`STORY-10-07`):** Project audit report export missing in both backend (`handlers/capital.rs`) and Flutter (`ui/features/capital_projects/`).
- **EPIC-11 (Declared `IMPLEMENTED` with `flutter-ui` scope, but 8 stories are backend-only or partial):**
  - **Backend-only (0 Flutter UI):** `STORY-11-03` (KMK 22 leases, joint-exposure, rent-deduction certificate), `STORY-11-11` (heat-share billing `/api/v1/heat-share/periods*`), `STORY-11-13` (management company console & fee invoices `/api/v1/saas/companies*`, `/api/v1/portfolio/companies/{id}/summary`).
  - **Partial Flutter UI:** `STORY-11-02` (no KVKK retention/purge UI), `STORY-11-04` (only "run dunning" button; no policy editor, action log, or notice letters), `STORY-11-07` (approve/reject/pay expenses only; no vendor/expense creation, journal, budget-vs-actual, or reserve fund UI), `STORY-11-09` (no bank-matching feeds/suggest/payer-hints UI), `STORY-11-10` (only decide pending adjustments; no waiver/write-off request UI), `STORY-11-12` (read-only decisions list; no assembly meeting creation, attendance/quorum, or voting UI).
- **EPIC-12 (`STORY-12-07`, `12-10`):** `DELETE /api/v1/site-admin/persons/{person_id}/login` (`app.rs:133`) has no Flutter UI in `person_profile_page.dart:351-376`.
- **Other unwired backend routes:** `/api/v1/public/receipts/verify`, `/api/v1/public/collection-cases/pack`, `/api/v1/support/grants*`, `/api/v1/auth/logout-all`, `/api/v1/auth/link-google`, `/api/v1/revaluation-rates`.

### 2.4 API Contract, Schema & Reference Drift

- **Route & payload mismatches:**
  - `EPIC-03` / `EPIC-05` cite `/api/v1/saas/tenants`, `/api/v1/site/home-owners`, `/api/v1/site/registration-requests/*`, `POST /api/v1/site/invitations/site`; actual routes are `/api/v1/saas/sites`, `/api/v1/site-admin/home-owners`, `/api/v1/registration/*`, `GET /api/v1/registration/invite-link`.
  - `SiteRegistrationResponse` (`backend/src/models/dues.rs:740-755`) uses `snake_case` `admin_user_id` (not `siteAdminId`); `ResidentDashboardDto` returns `total_debt` + `dues[]` (not top-level `totalDue`/`penalty`); `SubmitSelfRegistrationRequest` uses `is_resident: bool` (not `OWNER`/`TENANT`).
- **Temporary password format drift:** `EPIC-03` specifies `SP-XXXX-YYYY` / `SP-[A-Z0-9]{4}-PASS` and `EPIC-04` specifies `SP-SAKIN-XXXX`; actual generator (`backend/src/auth.rs:374-396`) produces 14-char `SP-XXXXX-YYYYY` and `SP-RESIDENT-XXXXX-YYYYY`.
- **Obsolete Turkish SQL table names:** `EPIC-03:20` and `EPIC-05:24-27` cite `siteler`, `bloklar`, `bagimsiz_bolumler`, `aidat_borclari`, `tahsilat_hareketleri`; `V1__init_schema.sql` uses English names (`sites`, `blocks`, `units`, `dues_liabilities`, etc.).
- **Removed legacy verification gates (`EPIC-05` / `STORY-05-04`):** `SyntaxGate`, `FinancialIntegrityGate`, `SqlSchemaGate`, `RestEndpointGate` were removed and explicitly rejected in `harness/tests/test_harness.py:136`; `scripts/run-tests.sh` is now a 5-line wrapper around `scripts/run_tests.py`.
- **Broken file/symbol references across `EPIC-01..07`, `11`, `12`:** Legacy paths (`flutter/lib/screens/dashboard_screen.dart`, `flutter/lib/models/manager_models.dart`, `flutter/lib/controllers/dashboard_controller.dart`, `flutter/lib/domain/services/api_client.dart`, `backend/src/services/virtual_iban_service.rs`, `backend/src/services/aidat_calculation_service.rs`, `backend/tests/payments_phase3_tests.rs`, Kotlin `RoomCacheTests` / `DuesCalculatorTests`, root `docs/engineering-process/cmmi-pipeline/traceability-matrix.md`) no longer match the modularized Cargo/Flutter workspace structure.

---

## 3. Direction 2: Implementation → Requirements (Backward Inconsistencies)

### 3.1 Major Implemented Backend & DB Domains With NO Formal Epic/Story in `.specify/requirements/`

| Implemented Domain | Key Migrations & Backend Evidence | `.specify/requirements/` | `.specify/specs/` | `.specify/features/` | `docs/` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Management Terms, Elections, Assembly Schedule, Adopted Budget & Handovers** | `V81`–`V85`; `handlers/management_terms.rs`, `management_handovers.rs`; 9 routes under `/api/v1/management-terms*`, `/api/v1/management-handovers*`, `/api/v1/fiscal-years/{fy}/management` | **Missing** | **Missing** | Incidental (`STORY-11-12`, `13-08`, `07-26`) | `PERIOD_AND_YEAR_CLOSE_ANALYSIS.md` |
| **Self-Service Password Recovery, Account Activation & Email-Change Confirmation** | `V21`, `V92`; `handlers/auth.rs:88-145`; `/api/v1/auth/forgot-password`, `/reset-password`, `/activate`, `/confirm-email`, `/resend-activation` | **Missing** | **Missing** (`008` has 0 mentions) | Partial (`STORY-06-02` `@pending`) | `password-recovery.md` |
| **Advance Exit Settlements & Person-Scoped Advance Holds** | `V39`, `V52`; `advance_exit_settlement_service.rs`; `/api/v1/site-admin/.../advance-exit-settlements*` | **Missing** | **Missing** | **Missing** | `PERIOD_AND_YEAR_CLOSE_ANALYSIS.md` |
| **Payment Reassignments, Reversals, Edit Validation & Value Date** | `V16`–`V18`, `V71`; `handlers/payments.rs`; `/api/v1/payments/reassignments*`, `/reverse`, `/receipts/{id}/validate-edit` | **Missing** | **Missing** (`V71`) | Partial (`07-11/12`, `13-09`) | `PERIOD_AND_YEAR_CLOSE_ANALYSIS.md` |
| **Per-Unit Monthly Tariff Override & Bulk Tariff Correction** | `V51`; `bulk_tariff_correction_service.rs`; `POST /api/v1/billing-periods/{id}/bulk-tariff-correction` | **Missing** | **Missing** | `STORY-07-11` only | `PERIOD_AND_YEAR_CLOSE_ANALYSIS.md` |
| **Unit Responsible Contact Selection** | `V32`; `responsible_contact_service.rs`; `PUT /api/v1/site-admin/units/{id}/responsible-contact` | **Missing** | `001` only | **Missing** | `OWNERS_RESIDENTS_UNIFIED_DESIGN.md` |
| **Reconciliation Queue Manual Assign & Reject** | `V49`, `V88`; `handlers/reconciliation/`; `/api/v1/bank/statements/reconciliation-queue/{id}/assign\|reject` | **Missing** | **Missing** | **Missing** | **Missing** |
| **Fail-Closed Tenant RLS, Child-Table RLS & Platform Guard** | `V25`, `V36`, `V53`–`V56`, `V91`; `TenantScope` extractor; `scripts/tenant_isolation_lint.py` | **Missing** | **Missing** | **Missing** | `tenant-fail-closed-plan.md`, `runtime-role-setup.md` |
| **Multi-Site / Multi-Profile Switching, Step-Up Auth, Refresh Cookies & Support Grants** | `V19`; `profile_switching.rs`, `refresh_cookie.rs`, `authorization.rs`; `/api/v1/auth/sites\|switch-site\|profiles\|switch-profile\|step-up\|refresh\|logout-all`, `/api/v1/support/grants*` | **Missing in `EPIC-06`** | Partial (`008` omits site/profile switching) | `STORY-07-22` only | `ROLE_BASED_AUTH_AND_AUDIT_ARCHITECTURE_REPORT.md` |
| **KMK m.22/1 Tenant Joint-Liability Owner Tracking** | `V47`; `dues_liability_joint_owners`; `payment_intents.pays_tenant_liability` | **Missing in `EPIC-08`/`09`** (`EPIC-13` only) | **Missing** | `STORY-13-03/12` | `PERIOD_AND_YEAR_CLOSE_ANALYSIS.md` |

### 3.2 Implemented Domains Misfiled or Stubbed in Requirements (No Dedicated Epic/Spec)

- **Fiscal Year Lifecycle, Year-End Pack, Audit Reports, Auditor Monthly Review, Audit Board Votes, Assembly Decisions, Accountant Role/Board, Professional Accounts & Site Mode (`V68`, `V73`–`V80`, `V86`, `V88`–`V90`):** Appended onto `EPIC-07-bank-integration-and-automated-reconciliation.md` as `STORY-07-14`..`07-27` despite being unrelated to bank integration. Four stories (`07-16`, `07-19`, `07-20`, `07-24`) are **1-line empty stubs** linking only to `.feature` files; none of `STORY-07-08..27` have a spec under `.specify/specs/`. Features like `reopen-with-later-months` (`V86`), `reopen-impact`, `withdraw`, `change_note` (`V89`), `review_votes` (`V90`), `RESPONSIBILITY_TRANSFER` (`V70`), and `period_notification_categories` (`V72`) are absent from `.specify/requirements/`.
- **Sale Clearance & Four-Eyes Seller-Pays Overrides (`V48`):** SQL header cites `STORY-08-05`, yet `EPIC-08` `STORY-08-05` and `EPIC-10` make no mention of sale clearance or seller-pays overrides (covered only in `EPIC-13` E2E journeys and `STORY-08-05.feature`).
- **Supplementary Charges, Effective Due Date & Backdated Penalty Re-evaluation (`V41`, `V45`, `V46`):** `V46` cites `STORY-07-13`, but `EPIC-07` `STORY-07-13` does not specify supplementary charges or effective due dates.
- **Collections Workspace & Payment Promises (`V64`, `V65`):** Added as `STORY-11-15` in `EPIC-11`, but completely absent from `.specify/specs/009-payments-phase3/spec.md`. Also `POST/DELETE /api/v1/collections/cases/{id}/accountant-contact-access` (`app.rs:357-358`) is undocumented in `EPIC-11` (`ACCOUNTANT` is omitted from `EPIC-11:8`).
- **Undocumented Domain Extensions in Existing Epics:**
  - `EPIC-03`: Site editing (`PUT /api/v1/saas/sites/{id}`), global stats (`GET /api/v1/saas/stats`), deleted-slug reuse (`V29`).
  - `EPIC-04`: Person-card linking on approval (`person_id`), direct household member CRUD, SHA-256 single-use unit invite tokens, standardized relationship codes (`V22`).
  - `EPIC-06`: 6 roles (adds `AUDITOR`, `ACCOUNTANT`) and 37 permissions (vs. 4 roles / 11 permissions in `EPIC-06:19-20`).
  - `EPIC-10`: `'FIRE_SAFETY'` category (`V6:7`), `'DRAFT'`/`'ON_HOLD'` project statuses (`V14:107`).
  - `EPIC-12`: Person card TCKN (`PUT .../national-id`), contact preferences (`PUT .../preferences`), pre-submit duplicate check (`POST .../duplicate-check`), and resend-activation button (`person_profile_page.dart:122-193, 259-277, 447-495`).

### 3.3 Developed Flutter UI Screens/Features Not Documented in Requirements

| Flutter Screen / Component | Path | Gap |
| :--- | :--- | :--- |
| **Developer Quick-Login Handoff (`/quick-login`)** | `flutter/lib/ui/auth/dev_quick_login.dart`, `app_routes.dart:21` | Full fragment-based dev quick-login picker with production guards; zero mentions in `EPIC-01..13`. |
| **Account Link Screen (`/activate`, `/reset-password`, `/confirm-email`)** | `flutter/lib/ui/auth/account_link_screen.dart`, `app_routes.dart:26-29` | Full token-redemption screen absent from `EPIC-06` and `EPIC-12`. |
| **Security & Audit Center (`SecurityCenterPage`)** | `flutter/lib/ui/components/security_center_page.dart` | 5-minute step-up password verification & tenant audit log viewer/JSON export; no requirement story covers this screen. |
| **Unit Matching Criteria Card (`UnitMatchingCriteriaCard`)** | `flutter/lib/ui/components/unit_matching_criteria_card.dart` (836 LOC) | Resident/owner self-service sender IBANs, payer names, and transfer description templates; not in `EPIC-01`, `EPIC-07`, or `EPIC-11`. |
| **House Types & Dues Tariffs Manager (`HouseTypesModal`)** | `flutter/lib/ui/components/house_types_modal.dart` (379 LOC) | Fullscreen CRUD for house types & tariffs; no standalone requirement story. |
| **Bulk Block & Unit Creation (`BlockUnitsCreatePage`)** | `flutter/lib/ui/residents/block_units_create_page.dart` | Dedicated bulk creation UI; only mentioned implicitly in `EPIC-13:182`. |
| **Dark/Light Theme Switcher (`ThemeStore`)** | `flutter/lib/ui/theme/theme_store.dart`, `profile_role_sheet.dart` | Persisted theme preference; zero mentions in `EPIC-01..13`. |
| **Management Terms & Handover UI** | `flutter/lib/ui/components/management/management_terms_page.dart`, `handover_notice.dart` | Built for `V81`–`V85`; undocumented in `EPIC-11` (`STORY-11-12`). |

---

## 4. Internal Documentation, Status & Traceability Inconsistencies

### 4.1 `.specify/requirements/README.md` vs. Individual `EPIC-*.md` Files

- **Story count mismatch:** `README.md` sums to **117 stories**, whereas the 13 `EPIC-*.md` files actually contain **132 `### STORY-nn-nn` sections** (15 uncounted):
  - `EPIC-07`: `README.md:17` lists **13** stories (`IN PROGRESS`); actual file has **27** (`STORY-07-01..27`, out of order after `07-17`). Inside `EPIC-07:5`, the header still says `8 / 13 Stories Completed; STORY-07-09 to 07-13 planned`, contradicting `COMPLETED`/`IMPLEMENTED` markers on `07-10`, `07-11`, and `07-13..26` (and `07-09`/`07-12` remain marked `PLANNED` despite being implemented).
  - `EPIC-11`: `README.md:21` lists **14** stories; actual file has **15** (`STORY-11-15` uncounted).
- **Declared status drift:**
  - `EPIC-09` (`SPECIFIED / IN PROGRESS`, no per-story status lines), `EPIC-10` (`SPECIFIED`), and `EPIC-12` (`SPECIFIED`, while `STORY-12-01..08` say `IN PROGRESS` and `09..10` say `DONE`) are all substantially implemented end-to-end.
  - `EPIC-08` omits `- **Status:**` on `STORY-08-01` and `STORY-08-05` and mixes `DONE` vs. `COMPLETED`.
  - `EPIC-13` has stale `@pending` prose on 5 stories (`STORY-13-03`, `05`, `09`, `11`, `25` — all have 0 `@pending` scenarios in their `.feature` files), skips story numbers `15..24`, lists stories out of numerical order, and omits `Executable scenarios:` links.

### 4.2 `COMPLETION_STATUS.md` Staleness & Self-Contradictions

- **Stale dates:** Line 4 says `Evaluation Date: September 2026`; line 11 says `Corrected on 7 Nov 2026`; outdated relative to Dec 2026 (`V92`).
- **Truncated Section 2 matrix (`L34-79`):** Lists only **41 stories** (`STORY-01-01..07-07`), omitting 91 stories (including `STORY-03-06/07`, `06-06`, `07-08..27`, and all of `EPIC-08..13`).
- **Inconsistent GUI traceability table (`L81-180`):** Summary line (`L86`) claims `91 stories ... 3 without a GUI surface, 24 excluded`, but the table immediately below has **93 rows** (`64 NOT RUN`, `4 GAP`, `25 EXCLUDED`) and omits **39 of 132 stories** (`07-08..27`, `08-12`, `12-10`, all of `EPIC-13`).
- **Conflicting test runner claims (`L16-23` vs. `L217-285`):** Section 1 reports `0` tasks with current evidence under `run_tests.py`, while Section 5 still cites legacy `run-tests.sh` with `8/8` Task DAG gates and `38/38` Rust / `49/49` Flutter tests.
- **Stale Section 6 roadmap (`L289-298`):** Claims `EPIC-07: COMPLETED & VERIFIED` and lists sub-meter heating cost allocation as a future "Version 2.0" item despite backend implementation in `EPIC-11 / STORY-11-11`.

### 4.3 All 17 `@pending` Scenarios in `.specify/features/`

Six of the 17 `@pending` scenarios belong to epics declared `COMPLETED` or `IMPLEMENTED` in `.specify/requirements/README.md`:

| Epic (Declared Status) | Scenario ID | Feature File & Line | Title |
| :--- | :--- | :--- | :--- |
| **EPIC-02** (`COMPLETED` — conflict) | `@SC-02-04-07` | `.specify/features/EPIC-02/STORY-02-04-payment-reminders.feature:43` | NT-1 Remaining fiscal year and audit finding notifications |
| **EPIC-06** (`COMPLETED` — conflict) | `@SC-06-02-07` | `.specify/features/EPIC-06/STORY-06-02-email-password-authentication.feature:42` | A password user recovers access by email |
| **EPIC-06** (`COMPLETED` — conflict) | `@SC-06-02-08` | `.specify/features/EPIC-06/STORY-06-02-email-password-authentication.feature:50` | An invited user sets their first password through recovery |
| **EPIC-06** (`COMPLETED` — conflict) | `@SC-06-04-07` | `.specify/features/EPIC-06/STORY-06-04-jwt-claims-and-profile.feature:6` | Profile and manager view explain their separate controls |
| **EPIC-06** (`COMPLETED` — conflict) | `@SC-06-04-08` | `.specify/features/EPIC-06/STORY-06-04-jwt-claims-and-profile.feature:52` | Browser refresh preserves the session via HttpOnly cookie and logout clears it |
| **EPIC-07** (`IN PROGRESS`) | `@SC-07-27-01..04` | `.specify/features/EPIC-07/STORY-07-27-usability-and-release-gates.feature:8-47` | 4 manager period/year-close usability & auto-close release gates |
| **EPIC-09** (`SPECIFIED / IN PROGRESS`) | `@SC-09-03-03` | `.specify/features/EPIC-09/STORY-09-03-debt-aging-and-sub-ledger.feature:22` | Payment stream shows the billing periods allocated by each receipt |
| **EPIC-10** (`SPECIFIED`) | `@SC-10-05-04` | `.specify/features/EPIC-10/STORY-10-05-contractor-disbursements.feature:25` | A rejected disbursement displays the server explanation |
| **EPIC-11** (`IMPLEMENTED` — conflict) | `@SC-11-12-23` | `.specify/features/EPIC-11/STORY-11-12-assembly-decisions-book.feature:157` | Managers see the end date of a temporary handover |
| **EPIC-12** (`SPECIFIED`) | `@SC-12-04-03..04` | `.specify/features/EPIC-12/STORY-12-04-people-directory.feature:19-26` | Embedded `Kişiler` sub-tab and standalone `Yeni Kişi Ekle` next-step offer |
| **EPIC-13** (`IN PROGRESS`) | `@SC-13-04-21` | `.specify/features/EPIC-13/STORY-13-04-payments-and-allocation.feature:194` | A refused manual payment shows the reason |
| **EPIC-13** (`IN PROGRESS`) | `@SC-13-08-08` | `.specify/features/EPIC-13/STORY-13-08-screen-and-session-states.feature:82` | An expired manager term opens the resident home |
| **EPIC-13** (`IN PROGRESS`) | `@SC-13-25-01` | `.specify/features/EPIC-13/STORY-13-25-debt-and-cash-reconciliation.feature:9` | Posted operating cash equals cumulative gross receipts at every checkpoint |

---

## 5. Prioritized Remediation Roadmap

1. **P0 — Security & Financial Integrity Fixes (Code vs. Spec Decisions Required):**
   - Persist and validate site invitation tokens + 7-day expiry in `registration_approval_service.rs` (`STORY-04-01/03`).
   - Align financial rounding (`HALF_EVEN` vs. `MidpointAwayFromZero`) between `STORY-01-01` and all 7 Rust services (`dues_calculation.rs`, `late_fee_service.rs`, `correction_service.rs`, `receipt_document.rs`, `operating_budget_service.rs`, `assembly_budget_service.rs`, `billing_period_service.rs`) plus the Dart calculator.
2. **P1 — Replace UI Stubs & Fix Navigation Bug:**
   - Add `'finance'` (or `'finance-hub'`) segment for manager tab 3 in `flutter/lib/ui/navigation/app_routes.dart`.
   - Replace hardcoded/stubbed UI in `community_dialogs.dart` (`#TLP-842`, single hardcoded announcement), `debt_aging_widget.dart` (toast-only reminders), `saas_admin_view.dart` (`₺240.000,00 /ay`, `%99.98`), and `resident_actions_row.dart` (`'3 Yeni'` badge).
   - Add `created_by`/`authorized_by` audit columns and automatic installment accrual (or explicitly re-scope `STORY-10-02` to manual accrual).
3. **P2 — Close High-Value Flutter UI Parity Gaps:**
   - Implement Flutter screens for public self-registration (`STORY-04-03`), accrual schedule/corrections/proration (`STORY-07-09..11`), and the unwired `EPIC-11` stories (`STORY-11-02/03/04/07/09/10/11/12/13`), or explicitly mark backend-only stories as `backend-only` in `EPIC-11`.
4. **P3 — Reconcile Requirements, Specs & Status Indexes:**
   - Split fiscal-year governance, professional/accountant roles, and management terms/handovers (`V68`–`V90`) out of `EPIC-07` into dedicated Epic(s) and `.specify/specs/` documents, and document password recovery (`V92`), advance exit settlements (`V39`/`V52`), fail-closed RLS (`V53`–`V56`), and undocumented Flutter screens.
   - Update `EPIC-01..13` to reflect actual contracts (6 roles / 37 permissions, 10-char password policy, explicit Google linking, TBK 100/101/102 waterfall, sole-manager self-approval `SM-5`, pessimistic `FOR UPDATE` row-level locking on `dues_liabilities` for `STORY-05-02`, updated file paths).
   - Regenerate `.specify/requirements/README.md` (132 stories) and `COMPLETION_STATUS.md` from automated traceability output so declared statuses never contradict `@pending` scenarios.
