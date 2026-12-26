# SitePulse Requirements Repository

This directory contains the formal requirement specifications for the **SitePulse Residential Management Platform**, structured in a hierarchical **Epic -> User Story** model.

## Requirements Hierarchy

Each Epic represents a core business domain and contains atomic User Stories with unique IDs, Gherkin acceptance criteria, implementation references, test coverage, and lifecycle status.

| Epic ID | Epic Title | Stories | Declared Status | Notes | Specification File |
| :--- | :--- | :---: | :--- | :--- | :--- |
| **EPIC-01** | Resident Dues Management & Financial Transparency | 6 | IN PROGRESS | 5 / 6 completed; `STORY-01-04` has 2 `@pending` scenarios (`SC-01-04-05`, `06`) | [EPIC-01-resident-dues-financial-management.md](EPIC-01-resident-dues-financial-management.md) |
| **EPIC-02** | Site Manager Financial Oversight & Community Operations | 5 | IN PROGRESS | 4 / 5 completed; `STORY-02-04` has `@SC-02-04-07` `@pending` & known UI gaps | [EPIC-02-site-manager-operations.md](EPIC-02-site-manager-operations.md) |
| **EPIC-03** | SaaS Multi-Tenancy & Autonomous Site Onboarding | 8 | IN PROGRESS | 7 / 8 completed; `STORY-03-08` backend RLS implemented with 2 `@pending` scenarios | [EPIC-03-saas-multi-tenancy-onboarding.md](EPIC-03-saas-multi-tenancy-onboarding.md) |
| **EPIC-04** | Digital Resident Self-Registration & Approval Queue | 7 | COMPLETED | 7 / 7 completed | [EPIC-04-invitation-approval-workflow.md](EPIC-04-invitation-approval-workflow.md) |
| **EPIC-05** | Backend Persistence, REST APIs & Verification Harness | 6 | COMPLETED | 6 / 6 completed | [EPIC-05-backend-persistence-verification-harness.md](EPIC-05-backend-persistence-verification-harness.md) |
| **EPIC-06** | Identity, Authentication & Scoped Permission Model | 10 | IN PROGRESS | 4 / 10 completed; `06-02`, `06-04`, `06-07`–`06-10` have 9 `@pending` scenarios | [EPIC-06-identity-access-auth.md](EPIC-06-identity-access-auth.md) |
| **EPIC-07** | Bank Account Integration, Virtual IBAN, Automated Reconciliation & Periodic Dues Accrual | 13 | IN PROGRESS | 13 / 13 implemented in backend (`07-09`–`07-11` backend-only without Flutter UI); `STORY-07-14..27` moved to `EPIC-14` preserving their IDs | [EPIC-07-bank-integration-and-automated-reconciliation.md](EPIC-07-bank-integration-and-automated-reconciliation.md) |
| **EPIC-08** | Unit Occupancy Lifecycle & Dual-Ledger Financial Responsibility | 14 | IN PROGRESS | 11 / 14 completed (`08-01`–`08-10`, `08-12`); `08-11`, `08-13`, `08-14` in progress (2 `@pending` scenarios) | [EPIC-08-occupancy-lifecycle-and-dual-ledger-management.md](EPIC-08-occupancy-lifecycle-and-dual-ledger-management.md) |
| **EPIC-09** | Payment Tracking, Dual-Ledger Treasury & Delinquency Management | 12 | IN PROGRESS | 6 / 12 completed; `09-03` & `09-08`–`09-12` implemented in backend/DB with 8 `@pending` scenarios | [EPIC-09-payment-tracking-and-treasury-management.md](EPIC-09-payment-tracking-and-treasury-management.md) |
| **EPIC-10** | Capital Expenditure & Fixture Dues Management (Demirbaş & Yatırım Projeleri) | 7 | IN PROGRESS | Backend & Flutter workflows live; `@SC-10-05-04` is `@pending`; audit export & auto-accrual open | [EPIC-10-capital-expenditure-and-fixture-dues-management.md](EPIC-10-capital-expenditure-and-fixture-dues-management.md) |
| **EPIC-11** | Payments Phase 3 (Compliance Gates, Collections, Accounting and Governance) | 17 | IN PROGRESS | Backend implemented (sandbox providers); Flutter supports leases, heat-share, bank feeds, assembly voting, and company portfolios; 7 `@pending` scenarios (`11-03`, `11-09`, `11-11`, `11-12`, `11-13`, `11-16`, `11-17`) | [EPIC-11-payments-phase3.md](EPIC-11-payments-phase3.md) |
| **EPIC-12** | Unified People and Unit Directory | 12 | IN PROGRESS | Implemented end-to-end (`12-01`–`12-12`); 1 `@pending` scenario; `DELETE .../login` lacks Flutter UI | [EPIC-12-unified-people-and-unit-directory.md](EPIC-12-unified-people-and-unit-directory.md) |
| **EPIC-13** | Site Admin Journeys | 17 | IN PROGRESS | 15 / 17 completed; `13-04` & `13-08` have 1 `@pending` scenario each (`13-15`–`13-24` unused) | [EPIC-13-site-admin-journeys.md](EPIC-13-site-admin-journeys.md) |
| **EPIC-14** | Fiscal Year Lifecycle, Period Governance, Audit & Professional Roles | 19 | IN PROGRESS | Holds `STORY-07-14..26` & `STORY-14-01..04` (`IMPLEMENTED`) + `STORY-07-27` (`PLANNED`, 4 `@pending` scenarios) + `STORY-07-28` (`DRAFT`, 10 `@pending` scenarios) | [EPIC-14-fiscal-year-governance-and-professional-roles.md](EPIC-14-fiscal-year-governance-and-professional-roles.md) |
| **EPIC-15** | Management Terms, Elections, Assembly Schedule, Adopted Budget & Handovers | 5 | IMPLEMENTED | `V81`–`V85` backend, migrations, and API surface (`STORY-15-01`–`15-05`); `ManagementTermsPage` & `HandoverNotice` in Flutter | [EPIC-15-management-terms-and-handovers.md](EPIC-15-management-terms-and-handovers.md) |
| **Total** | **All Epics (`EPIC-01`–`EPIC-15`)** | **157** | — | **39 `@pending` scenarios across `.specify/features/EPIC-01..13`** | — |

> **EPIC-07 → EPIC-14 Pointer Note:** Stories `STORY-07-14` through `STORY-07-27` (fiscal-year lifecycle, closing/year-end packs, period timeline & reopen approvals, audit signatures/review, assembly decisions, accountant/auditor roles & board, site mode, and usability gates) were moved from [`EPIC-07`](EPIC-07-bank-integration-and-automated-reconciliation.md) into [`EPIC-14`](EPIC-14-fiscal-year-governance-and-professional-roles.md) while preserving their `STORY-07-xx` identifiers so existing [`.specify/features/EPIC-07/`](../features/EPIC-07/) files and `covers: SC-07-*` test annotations remain valid in `scripts/feature_traceability.py`.

**How to read this index.** *Stories* counts the `### STORY-nn-nn` sections in each specification file. *Declared Status* is the status line at the top of that file and records what the authors claim, not a test result. A link to a test is not evidence of a pass. Per-story status and the criteria for it live in each epic file.

Evidence of what passes comes from the CI test report (`test-report` job and `e2e-test-report` artifact of `sitepulse-ci.yml`) and from [COMPLETION_STATUS.md](../../COMPLETION_STATUS.md), which states its own evaluation date. Run `python3 apps/development-time/SitePulse/scripts/feature_traceability.py report` for scenario traceability. Re-check this table against the epic files whenever a story is added or removed.

---

## Global Application Completion Tracking
For the global cross-cutting completion metrics and test coverage matrix, refer to:
- **[COMPLETION_STATUS.md](../../COMPLETION_STATUS.md)**: Full application completion dashboard, gate verification records, and backlog roadmap.
