# Epic: SaaS Multi-Tenancy & Autonomous Site Onboarding

> **Epic ID:** EPIC-03  
> **Module:** SaaS Platform Architecture (`backend-rust`, `flutter-ui`)  
> **Status:** COMPLETED (7 / 7 Stories Completed - 100%)  
> **Target Audience:** SaaS Super Administrator, Sales & Operations Team  
> **Business Value:** Enables SitePulse to scale commercially as a cloud SaaS across hundreds of independent residential complexes.

---

## 1. Epic Overview

Transforms SitePulse from a single-site solution into a multi-tenant SaaS platform where new residential complexes sold to property management companies can be immediately provisioned with tenant data isolation and automated Site Admin credential creation.

---

## 2. User Stories & Acceptance Criteria

### STORY-03-01: Multi-Tenant Architecture & Data Isolation
- **Status:** `COMPLETED`
- **Spec Ref:** `SPEC-002`
- **Description:** Implement logical tenant isolation across all entities (`sites`, `blocks`, `units`, `dues_liabilities`, `payment_entries`, `payment_receipts`) using mandatory `site_id` tenant scoping and PostgreSQL Row-Level Security.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Query operations strictly scoped by tenant
    Given multiple registered sites in the database
    When a Site Manager queries units or finances
    Then queries only return records matching the manager's site_id
    And no cross-tenant data leakage is possible
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/backend/migrations/V1__init_schema.sql`
  - `apps/development-time/SitePulse/backend/migrations/V5__payment_tracking_and_receipts.sql`
  - `apps/development-time/SitePulse/backend/src/models/mod.rs`
- **Verification & Tests:**
  - `apps/development-time/SitePulse/scripts/schema_integrity_check.py` (`schema-integrity` gate)
  - `apps/development-time/SitePulse/scripts/tenant_isolation_lint.py` (`tenant-lint` gate)
  - `apps/development-time/SitePulse/backend/tests/it/db_tenant_isolation_tests.rs`

Executable scenarios: [`STORY-03-01-multi-tenant-data-isolation.feature`](../features/EPIC-03/STORY-03-01-multi-tenant-data-isolation.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-03-02: SaaS Super Admin Management Dashboard
- **Status:** `COMPLETED`
- **Spec Ref:** `SPEC-002`
- **Description:** Provide a specialized cross-platform mobile & web dashboard for SaaS Super Administrators to view total active sites, monthly MRR/ARR dues volume, managed unit count, and portfolio statistics.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: SaaS Admin views portfolio overview
    Given a user with SAAS_ADMIN role
    When accessing the SaaS Super Yönetici dashboard
    Then display active site cards (e.g. Begonya Sitesi, Palmiye Evleri)
    And show cumulative metrics: Total Sites, Total Units, and Monthly Dues volume
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/flutter/lib/ui/components/saas_admin_view.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dashboard_screen.dart`
- **Known UI/Fallback Gaps (tracked in `group:req-audit-ui-stubs-nav`):** `SaasAdminView` still renders hardcoded `'Platform Hacmi'` and `'Uptime'` strings, and the in-memory backend fallback fabricates unit/volume totals when PostgreSQL is absent.
- **Verification & Tests:**
  - Flutter client integration tests & live verification

Executable scenarios: [`STORY-03-02-saas-admin-dashboard.feature`](../features/EPIC-03/STORY-03-02-saas-admin-dashboard.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-03-03: New Site Onboarding & Tenant Provisioning Workflow
- **Status:** `COMPLETED`
- **Spec Ref:** `SPEC-002`
- **Description:** Implement the onboarding workflow for freshly signed residential sites, capturing both Site parameters (Name, City, Unit Count, Plan Tier) and the Primary Site Admin details (Name, Email, Phone) in a unified registration flow.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: SaaS Admin creates new site and provisions first Site Admin
    Given SaaS Admin fills onboarding form for "Palmiye Evleri Sitesi" (Kadıköy, İstanbul, 40 Daire, Pro Paket)
    And provides Primary Site Admin details ("Murat Yıldırım", "murat@palmiyesitesi.com", "0532 444 55 66")
    When submitting the registration
    Then a new site record is created with active status and unique slug "palmiye-evleri-sitesi"
    And a new user is created with role "SITE_MANAGER" bound to this site_id
    And the new site card appears in the SaaS admin portfolio list
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/flutter/lib/ui/components/saas_admin_view.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dialogs/add_site_dialog.dart`
  - `apps/development-time/SitePulse/backend/src/services/saas_tenant_service.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/saas.rs`
- **Verification & Tests:**
  - `when_registering_new_site_then_provisions_site_and_manager_with_temporary_password` (Rust)
  - Flutter client unit tests

Executable scenarios: [`STORY-03-03-site-onboarding.feature`](../features/EPIC-03/STORY-03-03-site-onboarding.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-03-04: Automated Site Manager Account Creation & Credential Provisioning
- **Status:** `COMPLETED`
- **Spec Ref:** `SPEC-002`
- **Description:** Automatically provision the primary Site Manager user account during site onboarding and generate a cryptographically strong temporary password (`SP-XXXXX-YYYYY`, `TemporaryPasswordScope::SiteAdmin`) with a single-tap copy dialog and automated dispatch.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Generate temporary password for newly registered Site Admin
    When a new site is registered with admin email "murat@palmiyesitesi.com"
    Then generate a 14-character temporary password in format "SP-XXXXX-YYYYY"
    And return response with must_change_password = true
    And display a modal with instant copy-to-clipboard functionality
    And trigger SMS credential alert to the manager's mobile number
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/backend/src/services/saas_tenant_service.rs`
  - `apps/development-time/SitePulse/backend/src/auth.rs`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dialogs/provisioning_dialogs.dart` (`showSiteProvisionedDialog`)
  - `apps/development-time/SitePulse/flutter/lib/ui/components/saas_admin_view.dart`
- **Verification & Tests:**
  - `when_registering_new_site_then_provisions_site_and_manager_with_temporary_password` (Rust)
  - `when_duplicate_email_then_throws_exception` (Rust)

Executable scenarios: [`STORY-03-04-manager-credential-provisioning.feature`](../features/EPIC-03/STORY-03-04-manager-credential-provisioning.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-03-05: Multi-Tenant REST API Endpoints
- **Status:** `COMPLETED`
- **Spec Ref:** `SPEC-002`
- **Description:** Expose standard REST endpoints for registering new sites and querying/managing the portfolio: `POST /api/v1/saas/sites`, `GET /api/v1/saas/sites`, `PUT /api/v1/saas/sites/{id}`, `DELETE /api/v1/saas/sites/{id}`, and `POST /api/v1/saas/sites/{id}/reset-admin-password`.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: REST endpoint returns 201 Created on valid site onboarding
    When sending POST request to /api/v1/saas/sites with valid payload
    Then the HTTP status code is 201 Created
    And response includes site_id, slug, admin_user_id, and temporary_password
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/backend/src/app.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/saas.rs`
  - `apps/development-time/SitePulse/backend/src/models/dues.rs` (`SiteRegistrationResponse`)
- **Verification & Tests:**
  - Rust Axum integration tests in `apps/development-time/SitePulse/backend/tests/it/integration_tests.rs`

Executable scenarios: [`STORY-03-05-multi-tenant-rest-api.feature`](../features/EPIC-03/STORY-03-05-multi-tenant-rest-api.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-03-06: Deletion of Inactive / Action-Free Sites
- **Status:** `COMPLETED`
- **Spec Ref:** `SPEC-002 (Section 3.3)`
- **Description:** Allow SaaS Admins to delete a site if and only if no actions (units, dues liabilities, resident registrations) exist for that site. Attempting to delete a site with existing records is strictly blocked.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Delete site without any related actions
    Given a site has zero units, zero dues collection, and zero registration requests
    When SaaS Admin confirms deletion of the site
    Then the site is permanently removed from the system
    And the tenant portfolio is updated

  Scenario: Invariant prevents deletion of active site with transactions
    Given a site has active units or dues records
    When SaaS Admin attempts to delete the site
    Then the deletion request is blocked
    And an explanatory invariant violation error is returned
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/backend/src/services/saas_tenant_service.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/saas.rs`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dashboard_controller.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/components/saas_admin_view.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dashboard_screen.dart`
- **Verification & Tests:**
  - `apps/development-time/SitePulse/flutter/test/dashboard_controller_test.dart`
  - `apps/development-time/SitePulse/flutter/test/widget_test.dart`
  - `apps/development-time/SitePulse/backend/tests/it/integration_tests.rs`

Executable scenarios: [`STORY-03-06-inactive-site-deletion.feature`](../features/EPIC-03/STORY-03-06-inactive-site-deletion.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-03-07: Temporary Password Renewal & Recovery for Site Managers
- **Status:** `COMPLETED`
- **Spec Ref:** `SPEC-002 (Section 3.4)`
- **Description:** Allow SaaS Super Admins to generate or renew/reissue a temporary management password (`Geçici Yönetim Şifresi`) for any registered site manager who has forgotten or lost their credentials. The renewed credentials enforce password change on first login.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: SaaS Admin renews temporary password for a site manager
    Given a registered site with a site manager
    When SaaS Admin triggers "Şifre Yenile" for the site
    Then a new cryptographically secure temporary password (pattern: SP-[A-HJ-NP-Z2-9]{5}-[A-HJ-NP-Z2-9]{5}, format SP-XXXXX-YYYYY) is generated
    And the site admin record is updated with must_change_password = true
    And the credentials dialog is presented to the SaaS Admin for delivery to the site manager

  Scenario: Password renewal fails for non-existent site
    When SaaS Admin requests password renewal for an invalid site_id
    Then the request fails with 404 Not Found
  ```
- **Implementation Artifacts:**
  - `apps/development-time/SitePulse/backend/src/models/dues.rs` (`SiteAdminPasswordResetResponse`)
  - `apps/development-time/SitePulse/backend/src/services/saas_tenant_service.rs`
  - `apps/development-time/SitePulse/backend/src/handlers/saas.rs`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dashboard_controller.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/components/saas_admin_view.dart`
  - `apps/development-time/SitePulse/flutter/lib/ui/dashboard/dashboard_screen.dart`
- **Verification & Tests:**
  - `apps/development-time/SitePulse/flutter/test/dashboard_controller_test.dart`
  - `apps/development-time/SitePulse/flutter/test/widget_test.dart`
  - `apps/development-time/SitePulse/backend/tests/it/integration_tests.rs`

Executable scenarios: [`STORY-03-07-temporary-password-renewal.feature`](../features/EPIC-03/STORY-03-07-temporary-password-renewal.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
