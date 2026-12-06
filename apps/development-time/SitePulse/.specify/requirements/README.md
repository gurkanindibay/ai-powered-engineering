# SitePulse Requirements Repository

This directory contains the formal requirement specifications for the **SitePulse Residential Management Platform**, structured in a hierarchical **Epic -> User Story** model.

## Requirements Hierarchy

Each Epic represents a core business domain and contains atomic User Stories with unique IDs, Gherkin acceptance criteria, implementation references, test coverage, and lifecycle status.

| Epic ID | Epic Title | Stories | Declared Status | Specification File |
| :--- | :--- | :--- | :--- | :--- |
| **EPIC-01** | Resident Dues Management & Financial Transparency | 6 | COMPLETED | [EPIC-01-resident-dues-financial-management.md](EPIC-01-resident-dues-financial-management.md) |
| **EPIC-02** | Site Manager Financial Oversight & Community Operations | 5 | COMPLETED | [EPIC-02-site-manager-operations.md](EPIC-02-site-manager-operations.md) |
| **EPIC-03** | SaaS Multi-Tenancy & Autonomous Site Onboarding | 7 | COMPLETED | [EPIC-03-saas-multi-tenancy-onboarding.md](EPIC-03-saas-multi-tenancy-onboarding.md) |
| **EPIC-04** | Digital Resident Self-Registration & Approval Queue | 7 | COMPLETED | [EPIC-04-invitation-approval-workflow.md](EPIC-04-invitation-approval-workflow.md) |
| **EPIC-05** | Backend Persistence, REST APIs & Verification Harness | 6 | COMPLETED | [EPIC-05-backend-persistence-verification-harness.md](EPIC-05-backend-persistence-verification-harness.md) |
| **EPIC-06** | Identity, Authentication & Scoped Permission Model | 6 | COMPLETED | [EPIC-06-identity-access-auth.md](EPIC-06-identity-access-auth.md) |
| **EPIC-07** | Bank Account Integration, Virtual IBAN, Automated Reconciliation & Periodic Dues Accrual | 13 | IN PROGRESS | [EPIC-07-bank-integration-and-automated-reconciliation.md](EPIC-07-bank-integration-and-automated-reconciliation.md) |
| **EPIC-08** | Unit Occupancy Lifecycle & Dual-Ledger Financial Responsibility | 12 | IN PROGRESS | [EPIC-08-occupancy-lifecycle-and-dual-ledger-management.md](EPIC-08-occupancy-lifecycle-and-dual-ledger-management.md) |
| **EPIC-09** | Payment Tracking, Dual-Ledger Treasury & Delinquency Management | 7 | SPECIFIED / IN PROGRESS | [EPIC-09-payment-tracking-and-treasury-management.md](EPIC-09-payment-tracking-and-treasury-management.md) |
| **EPIC-10** | Capital Expenditure & Fixture Dues Management (Demirbaş & Yatırım Projeleri) | 7 | SPECIFIED | [EPIC-10-capital-expenditure-and-fixture-dues-management.md](EPIC-10-capital-expenditure-and-fixture-dues-management.md) |
| **EPIC-11** | Payments Phase 3 (Compliance Gates, Collections, Accounting and Governance) | 14 | IMPLEMENTED | [EPIC-11-payments-phase3.md](EPIC-11-payments-phase3.md) |
| **EPIC-12** | Unified People and Unit Directory | 10 | SPECIFIED | [EPIC-12-unified-people-and-unit-directory.md](EPIC-12-unified-people-and-unit-directory.md) |
| **EPIC-13** | Site Admin Journeys | 17 | IN PROGRESS | [EPIC-13-site-admin-journeys.md](EPIC-13-site-admin-journeys.md) |

**How to read this index.** *Stories* counts the `### STORY-nn-nn` sections in each specification file. *Declared Status* is the status line at the top of that file and records what the authors claim, not a test result. A link to a test is not evidence of a pass. Per-story status and the criteria for it live in each epic file.

Evidence of what passes comes from the CI test report (`test-report` job and `e2e-test-report` artifact of `sitepulse-ci.yml`) and from [COMPLETION_STATUS.md](../../COMPLETION_STATUS.md), which states its own evaluation date. Run `python3 apps/development-time/SitePulse/scripts/feature_traceability.py report` for scenario traceability. Re-check this table against the epic files whenever a story is added or removed.

---

## Global Application Completion Tracking
For the global cross-cutting completion metrics and test coverage matrix, refer to:
- **[COMPLETION_STATUS.md](../../COMPLETION_STATUS.md)**: Full application completion dashboard, gate verification records, and backlog roadmap.

