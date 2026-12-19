# Epic: Bank Account Integration, Virtual IBAN, Automated Reconciliation & Periodic Dues Accrual

> **Epic ID:** EPIC-07  
> **Module:** `backend-rust`, `flutter-ui`, `flutter-domain`, `mvp_ux_prototype`  
> **Status:** IN PROGRESS (8 / 13 Stories Completed & Verified; STORY-07-09 to 07-13 planned)  
> **Target Audience:** `SITE_MANAGER`, `HOME_RESIDENT`, `SAAS_ADMIN`, `AUDITOR`, `ACCOUNTANT`  
> **Governance:** Turkish Condominium Law (634 Sayılı KMK Madde 35-f), TCMB Açık Bankacılık & 6493 Sayılı Kanun  
> **Business Value:** Automates dues collection and ledger reconciliation directly with Turkish banks (*Kuveyt Türk Sandbox, Garanti BBVA, İş Bankası, Yapı Kredi, Akbank*) and licensed FinTech payment facilitators. Eliminates manual bank statement tracking, removes human matching errors via flat-specific Virtual IBANs (Sanal IBAN), provides a zero-permission Excel/MT940 parser for individual developers, manages advance balances (avans bakiye), and autonomously runs periodic monthly dues accrual with strict duplicate prevention.

---

## 1. Epic Overview & Architectural Context

In the Turkish property management ecosystem, **KMK Article 35-f** mandates that all dues and contributions must be collected into an official bank account opened in the name of the residential complex (*Site Yönetimi Potansiyel Vergi Numarası*).

This epic solves the operational bottleneck of manually matching bank transfers ("A Blok D:14 Aidat", "Mehmet Bey aidat ödemesi") and automating monthly recurring liabilities through three unified tiers:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                        BANK RECONCILIATION & ACCRUAL ARCHITECTURE                      │
├─────────────────────────┬───────────────────────────────┬──────────────────────────────┤
│ Tier / Solution         │ Technical Mechanism           │ Developer / Site Pre-req     │
├─────────────────────────┼───────────────────────────────┼──────────────────────────────┤
│ Tier 1: Sanal IBAN      │ Dedicated IBAN per flat       │ Site Manager bank agreement  │
│ Tier 2: FAST / Karekod  │ Instant payment & UX copy     │ Mobile Banking / Webhook API │
│ Tier 3: Zero-Approval   │ Excel / CSV / MT940 Ingestion │ 0 Permissions, instant start │
│ Tier 4: Auto-Accrual    │ Embedded Tokio Batch Worker   │ Zero manual effort scheduler │
└─────────────────────────┴───────────────────────────────┴──────────────────────────────┘
```

---

## 2. User Stories & Acceptance Criteria

### STORY-07-01: Flat-Specific Virtual IBAN (Sanal IBAN) Allocation
- **Status:** `COMPLETED` (Verified with Kuveyt Türk Sandbox, ISO 7064 MOD-97-10 check digits & E2E suite)
- **Target Role:** Site Manager & System
- **Description:** Automatically provision and bind a unique Virtual IBAN sub-account to each apartment (`unit_id`) under the site's primary commercial collection account.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-01-virtual-iban-allocation.feature`](../features/EPIC-07/STORY-07-01-virtual-iban-allocation.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
- **Implementation Artifacts:**
  - `backend/crates/sitepulse-domain/src/domain/virtual_iban.rs` (re-exported via `backend/src/domain.rs`), `backend/src/services/kuveyt_turk_service.rs`, `backend/src/models/dues.rs`, `backend/src/handlers/reconciliation/sender_accounts.rs` (`get_or_allocate_virtual_iban`)
- **Verification & Tests:**
  - `when_unit_created_then_generates_unique_sanal_iban` (`backend/tests/it/integration_tests.rs`)
  - `when_querying_resident_dashboard_then_includes_allocated_virtual_iban` (`backend/tests/it/integration_tests.rs`)
  - `scripts/test-virtual-iban-e2e.sh`

---

### STORY-07-02: Zero-Approval Bank Statement (Excel / CSV / MT940) Parser
- **Status:** `COMPLETED` (Verified with integration & UI test suite)
- **Target Role:** Site Manager (Individual Developer Friendly)
- **Description:** Allow site managers to upload monthly Excel, CSV, or SWIFT MT940 statements exported from any Turkish bank internet branch. An intelligent regex/NLP matcher parses transfer descriptions, extracts block/flat identifiers and resident names, and proposes batch dues clearances.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-02-bank-statement-parser.feature`](../features/EPIC-07/STORY-07-02-bank-statement-parser.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
- **Implementation Artifacts:**
  - `backend/src/services/bank_statement_parser.rs`, `backend/src/services/mt940_engine.rs`, `backend/src/services/reconciliation_service.rs`, `backend/src/handlers/reconciliation/statement_parser.rs`
- **Verification & Tests:**
  - `when_parsing_turkish_bank_excel_then_matches_flat_and_amount` (`backend/tests/it/integration_tests.rs`)
  - `when_parsing_mt940_statement_then_extracts_transactions_and_matches_due` (`backend/tests/it/integration_tests.rs`)

---

### STORY-07-03: Real-Time Bank Webhook & Payment Notification Listener
- **Status:** `COMPLETED` (Verified with live Sandbox webhook, instant dues clearance & Idempotency Gate)
- **Target Role:** System / Bank Integration
- **Description:** Provide a secure REST webhook endpoint accepting real-time incoming transfer notifications from participating banks (Kuveyt Türk, Garanti BBVA, Yapı Kredi, Akbank) with idempotency keys and automatic settlement to prevent duplicate booking.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-03-bank-webhook-listener.feature`](../features/EPIC-07/STORY-07-03-bank-webhook-listener.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
- **Implementation Artifacts:**
  - `backend/src/handlers/reconciliation/webhook_http.rs` (`handle_bank_incoming_webhook`), `backend/src/handlers/reconciliation/webhook_process.rs`, `backend/src/services/reconciliation_service.rs`
- **Verification & Tests:**
  - `when_bank_webhook_delivers_virtual_iban_payment_then_clears_dues_and_generates_receipt` (`backend/tests/it/integration_tests.rs`)
  - `when_bank_webhook_is_redelivered_then_only_one_receipt_exists` (`backend/tests/it/payment_compliance_tests.rs`)
  - `scripts/test-virtual-iban-e2e.sh`

---

### STORY-07-04: User-Friendly Virtual IBAN & FAST Payment Resident Experience
- **Status:** `COMPLETED` (Verified in Flutter & Prototype)
- **Target Role:** Home Resident
- **Description:** Replace technical banking jargon with clean, user-friendly Turkish fintech terminology on the mobile Resident Dashboard and Payment Checkout dialog ("Sanal IBAN ile FAST Transfer"), offering 1-tap clipboard copying, clear sender explanation instructions, and instant payment guidance.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-04-resident-fast-payment.feature`](../features/EPIC-07/STORY-07-04-resident-fast-payment.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
- **Implementation Artifacts:**
  - `flutter/lib/ui/components/payment_checkout_dialog.dart`, `flutter/lib/ui/components/hero_balance_card.dart`, `flutter/lib/ui/components/virtual_iban_card.dart`, `mvp_ux_prototype.html`
- **Verification & Tests:**
  - Widget tests in `flutter/test/widget_test.dart` and `flutter/test/dashboard_controller_test.dart`

---

### STORY-07-05: Advance Payment Allocation, Dynamic Surplus Balance & Auto-Offset
- **Status:** `COMPLETED` (Verified in Rust Backend, Flutter & E2E)
- **Target Role:** Home Resident & Site Manager
- **Description:** When a resident transfers an amount greater than their outstanding debt (or makes early payments when no debt exists), credit the surplus as an Advance Payment (`advance_payment` / Avans Bakiye). Dynamically render `+₺{amount}` in emerald green on the resident's Hero Balance Card (*"Mevcut Avans Bakiyesi (Alacak)"*) instead of "₺0 ödenecek tutar", record credit movements in the transaction ledger, and automatically deduct future dues using FIFO.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-05-advance-payment-allocation.feature`](../features/EPIC-07/STORY-07-05-advance-payment-allocation.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
- **Implementation Artifacts:**
  - `backend/src/services/advance_offset_service.rs`, `backend/src/services/ledger_application.rs` (`apply_advance_payments_offset`, re-exported via `handlers/mod.rs`), `backend/src/models/dues.rs`, `flutter/lib/ui/components/hero_balance_card.dart`
- **Verification & Tests:**
  - `when_excess_or_multiple_payments_delivered_then_credited_as_advance_payment` (`backend/tests/it/integration_tests.rs`)
  - `when_new_dues_period_accrued_and_resident_has_advance_payment_then_automatically_offsets_debt` (`backend/tests/it/integration_tests.rs`)

---

### STORY-07-06: Site Bank Account Configuration & Statement Format Enforcement
- **Status:** `COMPLETED` (Verified in Rust Backend & Flutter UI)
- **Target Role:** Site Manager
- **Description:** Provide a site banking administration endpoint and UI allowing site managers to configure their official bank account (Kuveyt Türk, Garanti BBVA, İş Bankası, Yapı Kredi, Akbank) and automatically enforce the active statement format (Excel, CSV, MT940). Reject incompatible statement formats during upload.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-06-site-bank-account-configuration.feature`](../features/EPIC-07/STORY-07-06-site-bank-account-configuration.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
- **Implementation Artifacts:**
  - `backend/src/handlers/reconciliation/sender_accounts.rs` (`configure_site_bank_account`), `backend/src/services/site_bank_account_service.rs`, `backend/src/models/dues.rs`, `flutter/lib/ui/components/dues_management_view.dart`, `flutter/lib/ui/features/reconciliation/views/bank_statement_reconciliation_page.dart`
- **Verification & Tests:**
  - `when_site_manager_configures_bank_account_then_format_is_automatically_set_by_bank`
  - `when_parsing_bank_statement_then_enforces_active_bank_format_and_permits_new_format_after_change`

---

### STORY-07-07: Monthly Dues Periodic Accrual & Duplicate Prevention (Tokio Batch Scheduler & Manager UI Action)
- **Status:** `COMPLETED` (Verified in Tokio Backend, Flutter UI & Integration Suite)
- **Target Role:** System & Site Manager
- **Description:** Automate periodic monthly dues accrual across all sites via an embedded Tokio background scheduler (batch job) and empower site managers to manually trigger period accrual from the Aidat Yönetimi view ("Toplu Aidat Tahakkuku"). Enforce a strict duplicate accrual prevention guard (`prevent duplicate accrual`): if dues for a site and period (e.g. `Ekim 2026`) have already been accrued, reject duplicate liability creation, return `already_accrued: true` with an informative warning, and automatically offset any available resident advance balances (`advance_payment`) via FIFO.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-07-monthly-dues-accrual.feature`](../features/EPIC-07/STORY-07-07-monthly-dues-accrual.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
- **Implementation Artifacts:**
  - `backend/src/scheduler.rs`, `backend/src/services/dues_accrual_service.rs`, `backend/src/main.rs`, `backend/src/handlers/dues.rs` (`accrue_monthly_dues`), `flutter/lib/ui/components/dues_management_view.dart`, `flutter/lib/ui/dashboard/dashboard_controller.dart`
- **Verification & Tests:**
  - `when_dues_period_already_accrued_then_duplicate_accrual_is_prevented`
  - `when_scheduler_batch_runs_then_accrues_and_prevents_duplicate_accrual`
  - `DuesManagementView opens Toplu Aidat Tahakkuku confirmation dialog with duplicate prevention note` (Flutter widget test)

---

### Accrual integrity stories (STORY-07-08 to STORY-07-13)

An accrual and collection gap review (2026-11-17) compared SitePulse with the controls a dues
billing system needs. Collection is largely complete. Accrual lacks a canonical period, atomic
batches, proration, catch-up, corrections, period close, and one late-fee figure across reports.
The stories below specify those controls. Their scenarios are `@pending` until implemented.

Decisions still open for the product owner or counsel are marked **(decide)**.

---

### STORY-07-08: Canonical Billing Period & Atomic Accrual Batch
- **Status:** `COMPLETED` (decision: the due date may fall up to 30 days after the period's month, `DUE_DATE_GRACE_DAYS`)
- **Target Role:** System & Site Manager
- **Gap today:** The period is free text. The duplicate guard and the unique index
  `uq_unit_period_expense` compare that text exactly, so "Ekim 2026", "ekim 2026" and "2026-10" are
  three periods. The due date is not checked against the period. Manual accrual inserts one
  liability at a time: a failure partway leaves some rows in PostgreSQL that the in-memory state never
  receives, and the budget basis is a separate write.
- **Requirements:**
  1. A billing period is identified by a canonical key `YYYY-MM`. The Turkish label ("Ekim 2026") is
     derived from the key for display only. The API accepts the key; a label or another spelling of
     the same month resolves to the same key or is rejected with 400.
  2. Duplicate prevention uses the key: one operational liability per unit, period key and expense
     type, enforced by a unique index on the key.
  3. The due date must fall inside the period's month, or within a configured number of days after
     it **(decide)**. Otherwise the request is rejected with 400 and nothing is written.
  4. Every liability is linked to its `dues_periods` row (`dues_period_id`).
  5. A manual or scheduled accrual of one site is one database transaction: the period row, all
     liabilities and their budget basis commit together or not at all. In-memory state is updated only
     from the committed result.
  6. The response lists every skipped unit with its reason (no tariff, zero share, no budget), and the
     scheduler records the same list where the manager can see it, not only in the server log.
  7. Existing liabilities are migrated to the key; rows whose label cannot be parsed are reported, not
     guessed.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-08-canonical-period-and-atomic-batch.feature`](../features/EPIC-07/STORY-07-08-canonical-period-and-atomic-batch.feature).
- **Implementation Artifacts:**
  - `domain/billing_period.rs` (key, label, due-date rule), `db/dues_repository.rs` (`commit_accrual_batch`, `list_accrual_runs`), `handlers/dues.rs`, `scheduler.rs`, migration `V37` (`period_key` columns, unique indexes, `dues_accrual_runs`, `dues_period_migration_issues` for unparseable or duplicate labels), `GET /api/v1/dues/accrual-runs`
- **Verification & Tests:** `backend/tests/it/billing_period_tests.rs`, `backend/tests/it/db_accrual_atomic_tests.rs`

---

### STORY-07-09: Occupancy-Aware Accrual & Proration
- **Status:** `PLANNED`
- **Target Role:** System & Site Manager
- **Gap today:** The debtor (tenant or owner) is decided once, when the liability is created. A unit
  created, moved into or moved out of mid-month is charged the full month to one debtor. Nothing is
  prorated.
- **Requirements:**
  1. Operational dues for a period are split between the occupants of that period by the days each
     one was responsible: the tenant while a lease is active, the owner while the unit is vacant or
     owner-occupied. The split uses the actual number of days in the month and is rounded to kuruş
     half away from zero; the last share absorbs the remainder so the shares add up to the unit's
     monthly amount exactly.
  2. A unit created during a period is charged only from its creation date. Whether this applies or
     the first period is charged in full is a site setting. The implementation defaults proration
     off to preserve the existing full-month behavior until a manager explicitly opts in; this is a
     compatibility assumption pending a product-owner decision, not legal approval.
  3. A move-in, move-out or title transfer recorded after the period was accrued re-splits that
     period's open liability: the shares are re-issued through corrections (STORY-07-11), never by
     editing a liability that has payments.
  4. A share that has already been paid is not reduced below what was paid; any excess is credited to
     that debtor's advance balance.
  5. Whether proration is allowed at all depends on the management plan (yönetim planı) **(verify
     with counsel)**; a site can switch it off, and then the current rule applies (the occupant on the
     accrual date owes the whole month). Default-off and explicit opt-in do not constitute counsel
     verification or approval for any management plan.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-09-occupancy-aware-proration.feature`](../features/EPIC-07/STORY-07-09-occupancy-aware-proration.feature).

---

### STORY-07-10: Accrual Schedule, Catch-Up & Grace Period
- **Status:** `COMPLETED` (Backend API and scheduler; grace period decided as a configurable 0 to 30 days, default 0, still to be verified with counsel; no Flutter screen yet)
- **Target Role:** Site Manager & System
- **Gap today:** The scheduler only accrues the current month, so a month missed while it was off is
  never charged. The due date is fixed to the 15th. Late fees start the day after the due date, with
  no grace period.
- **Requirements:**
  1. Each site configures its accrual day and due day of month (default: accrue on the 1st, due on the
     15th, the current behaviour). A due day beyond the month's last day falls on the last day.
  2. On every run the scheduler accrues every period from the site's first billing period (or its
     go-live date) up to the current one that has not been accrued yet, oldest first. Catch-up never
     goes further back than a configured limit (default 12 months) **(decide)** and reports each period
     it accrued.
  3. A catch-up liability keeps its original period and due date; its late fee follows KMK 20 from that
     due date unless the manager waives it (STORY-07-11).
  4. A site may set a grace period of N days (default 0). No late fee accrues for a payment received
     within the grace period; after it, the fee accrues from the due date as KMK 20 requires
     **(verify with counsel that a grace period is a lawful waiver)**.
  5. Changing the accrual day, due day or grace period affects only periods not yet accrued.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-10-accrual-schedule-catch-up-and-grace.feature`](../features/EPIC-07/STORY-07-10-accrual-schedule-catch-up-and-grace.feature).
- **Implementation Artifacts:**
  - `backend/crates/sitepulse-domain/src/domain/accrual_schedule.rs` (due-day clamp, catch-up plan and limit), `backend/src/scheduler.rs` (`run_accrual_with_report`), `backend/migrations/V42__accrual_schedule.sql`
  - API: `GET/PUT /api/v1/accrual-schedule` (the caller's site; accrual day, due day, grace days, catch-up limit, go-live date; no Flutter UI yet)
  - `backend/src/services/dues/dues_calculation.rs` (re-exported via `services/dues_calculation_service.rs`) and `backend/src/services/late_fee_service.rs` (grace period; `DuesLiability.grace_days` is copied at accrual so later changes touch only new periods)

---

### STORY-07-11: Accrual Corrections (Cancel, Re-issue, Credit Note)
- **Status:** `COMPLETED` (Backend API, ledger, closed-period posting and resident statement; no Flutter UI yet)
- **Target Role:** Site Manager, Second Approver, Auditor
- **Gap today:** `DebtStatus` has only Pending, Overdue and Paid. The only adjustments are a principal
  write-off and a penalty waiver. A liability with the wrong amount, period or debtor can only be
  written off, which reports a loss instead of a correction.
- **Requirements:**
  1. A manager can request one of three corrections on a liability, with a mandatory reason:
     - **Cancel**: the liability should not exist (wrong unit, wrong period, duplicate).
     - **Re-issue**: replace it with a corrected amount, debtor or due date.
     - **Credit note**: reduce the amount by a stated sum (for example a budget revision).
  2. A correction takes effect only after a second user with ledger rights approves it (four eyes),
     like the existing adjustments. **Sole-manager exception (`SM-5`, `V87`):** when the requester is the
     site's sole active manager, self-approval is permitted and recorded with `self_approved = true`
     (subject to auditor precedence when applicable).
  3. The original liability is never edited or deleted. A cancel sets it to `CANCELLED` and posts a
     reversing entry; a re-issue cancels it and creates a new liability linked to the original; a
     credit note posts a credit against it.
  4. Amounts already paid on a cancelled or reduced liability move to the debtor's advance balance and
     are then offset against their other open liabilities (STORY-07-05). A receipt is never altered.
  5. A late fee accrued on the cancelled or reduced amount is reversed in proportion.
  6. Every correction appears in the ledger, the resident statement, and an audit list with requester,
     approver, reason and time.
  7. A correction to a closed period is posted in the current open period (STORY-07-12).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-11-accrual-corrections.feature`](../features/EPIC-07/STORY-07-11-accrual-corrections.feature).
- **Implementation Artifacts:**
  - `backend/src/services/correction_service.rs`, `backend/src/db/correction_repository.rs`, `backend/migrations/V38__accrual_corrections.sql`, `backend/migrations/V87__self_approved_corrections_and_adjustments.sql`
  - API: `GET/POST /api/v1/accrual-corrections` and `POST /api/v1/accrual-corrections/{id}/decide` (the audit list is the GET; no Flutter screen yet)
  - `backend/src/services/accounting_service.rs` (reversing entries), `backend/src/services/resident_statement.rs` (`corrections`)

---

### STORY-07-12: Billing Period Lifecycle & Close
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, Accountant, Auditor
- **Gap today:** `DuesPeriodStatus` previously defined `Closed` without lifecycle enforcement, and the
  general ledger was derived from current data on every read, rewriting figures already reported to
  the assembly.
- **Requirements:**
  1. A billing period moves across **5 lifecycle states** (`DRAFT`, `OPEN`, `CLOSED`, `REOPENED`,
     `LOCKED`) and tracks **4 auditor review states** (`AWAITING_REVIEW`, `REVIEWED`, `FINDING_RAISED`,
     `FINDING_RESOLVED`) per `V67__period_lifecycle_states.sql`. Accrual creates or opens it; closing
     shows a summary (accrued, collected, outstanding, corrections).
  2. While a period is closed or locked, nothing may change its accrued amounts, its ledger entries or
     the figures reported for it. Payments are still accepted and allocated to its liabilities (debt
     does not stop being collectable); the payment is booked in the period it was received.
  3. Corrections to a closed period's liabilities are booked in the current open period with a
     reference to the closed one (STORY-07-11).
  4. Closing stores a snapshot of the period's figures (per unit and in total). The account report
     and trial balance for a closed period read that snapshot, so they never change after closing.
  5. Reopening a closed period requires a reason and approval; four-eyes (`decided_by <> requested_by`)
     and auditor precedence (`STORY-07-19`) are enforced, with a **sole-manager exception (`SM-5`,
     `V60`)** permitting `self_approved = true` when the requester is the site's sole manager. All
     decisions are recorded in the audit list.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-12-billing-period-lifecycle-and-close.feature`](../features/EPIC-07/STORY-07-12-billing-period-lifecycle-and-close.feature).
- **Implementation Artifacts:**
  - `backend/migrations/V67__period_lifecycle_states.sql`, `backend/migrations/V60__dues_period_reopen_self_approval.sql`, `backend/crates/sitepulse-domain/src/domain/period_lifecycle.rs`, `backend/src/services/billing_period_service.rs`, `backend/src/db/billing_period_repository.rs`

---

### STORY-07-13: One Late-Fee Figure Across Dashboard, Statement & Ledger
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, Auditor, Resident
- **Gap today:** The dashboard, debt aging and resident statement calculate the KMK 20 late fee up to
  today. The general ledger and trial balance use the stored fee, which is updated only when a payment
  or advance offset touches the liability. The reports therefore understate receivables and penalty
  revenue against the dashboard.
- **Requirements:**
  1. A daily job (in the site's time zone) brings the late fee of every open overdue liability up to
     that day and persists it. It is idempotent: a second run on the same day changes nothing.
     Running daily must give the same fee as one evaluation over the whole interval: within a segment
     of unchanged outstanding principal the fee is computed cumulatively from the segment start and
     rounded once, and the day's entry is the difference from the previous total. Rounding each day's
     fee separately would drift (₺2.33 × 16 days = ₺37.28, not ₺37.33).
  2. The ledger books each day's accrued late fee as an entry dated that day, so penalty revenue falls
     in the period it accrued in.
  3. On any date, a unit's outstanding total on the dashboard, its resident statement, the debt aging
     report and the dues receivable in the trial balance agree to the kuruş.
  4. A reconciliation check reports any site where these figures differ, with the liabilities that
     cause it.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-13-late-fee-consistency.feature`](../features/EPIC-07/STORY-07-13-late-fee-consistency.feature).

### STORY-07-14: Monthly Closing Pack
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager
- **Gap today:** A closed month has an immutable closing record but no document that can be handed over,
  and the written reasons for accepted warnings were not stored in PostgreSQL.
- **Requirements:**
  1. Every closing record has a PDF closing pack with no manual step (T2).
  2. After a re-close the pack is marked as a revision and lists the difference from the previous
     version, with the reopen reason (T6).
  3. Every accepted warning is printed with its written reason (CL-8).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-14-monthly-closing-pack.feature`](../features/EPIC-07/STORY-07-14-monthly-closing-pack.feature).

### STORY-07-15: Month Close Wizard
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager
- **Gap today:** Closing a month was one dialog opened from the period list, with no result screen and
  no way in from the dashboard.
- **Requirements:**
  1. Closing runs through checklist and preview, warning reasons, confirmation and result (UX-4).
  2. A clean month closes in at most three taps from the dashboard (FB-2).
  3. Closing a later month closes earlier open months oldest first (CL-4), and every accepted
     warning carries a reason (CL-8).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-15-month-close-wizard.feature`](../features/EPIC-07/STORY-07-15-month-close-wizard.feature).

### STORY-07-16: Accountant Role, Multi-Site Access & KVKK Contact Grants
- **Status:** `IMPLEMENTED`
- **Target Role:** Accountant / Site Manager
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-16-accountant-role-and-permissions.feature`](../features/EPIC-07/STORY-07-16-accountant-role-and-permissions.feature).

### STORY-07-17: Fiscal Year Close
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager
- **Gap today:** A fiscal year moves to `CLOSING`, but nothing closes it, freezes the year's figures
  or shows the year with its months.
- **Requirements:**
  1. A year page shows the month strip, the year state and the YC1–YC6 status (UX-9, FY-6).
  2. One wizard session closes the remaining months and then the year (FB-4).
  3. The year close (Y2) stores an immutable, versioned snapshot of income, expense, per-unit
     balances, debtors, reserve and project balances.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-17-year-close.feature`](../features/EPIC-07/STORY-07-17-year-close.feature).

### STORY-07-21: Period Timeline
- **Status:** `IMPLEMENTED` (debt month state on the resident statement only)
- **Target Role:** Site Manager / Resident
- **Gap today:** A month's row did not say what happens next or who does it, disabled actions gave no
  reason, and a debt did not show whether its month was closed.
- **Requirements:**
  1. Every month shows its state, one next step and its owner (UX-1).
  2. An unavailable action stays visible, disabled, with its rule and the alternative (UX-2).
  3. Manager screens use the simple state labels and hide `DRAFT` (SM-4).
  4. A debt on a statement shows its month and that month's state (UX-8).
  5. With an accountant assigned, the manager sees the accountant as the closer and cannot close (CL-3).
  6. Months are grouped by fiscal year, newest first, under the year's state, next step, owner and
     12-month strip (UX-3, FY-6). The running year is included before it has a stored record.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-21-period-timeline.feature`](../features/EPIC-07/STORY-07-21-period-timeline.feature).

---

### STORY-07-18: Accountant Board Across Sites
- **Status:** `IMPLEMENTED`
- **Target Role:** Accountant
- **Gap today:** An accountant of several sites can close months and years through the API, but cannot
  sign in to the app or see which site needs work.
- **Requirements:**
  1. One row per assigned site: oldest open month, checklist status, automatic close date and days
     past the close day (UX-7).
  2. Filters for blocked, ready to close, waiting for auditor and year-end due.
  3. Opening a row moves the session to that site (RL-1), where the month close wizard and the year
     page are available.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-18-accountant-board.feature`](../features/EPIC-07/STORY-07-18-accountant-board.feature).

---

### STORY-07-19: Period Reopen Approvals & Auditor Precedence
- **Status:** `IMPLEMENTED`
- **Target Role:** Auditor / Site Manager
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-19-period-reopen-approvals.feature`](../features/EPIC-07/STORY-07-19-period-reopen-approvals.feature).

### STORY-07-20: Year-End Pack PDF (8 Parts) & Final Per-Unit Year Statements
- **Status:** `IMPLEMENTED`
- **Target Role:** Accountant / Site Manager / Resident
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-20-year-end-pack-and-statements.feature`](../features/EPIC-07/STORY-07-20-year-end-pack-and-statements.feature).

### STORY-07-24: Audit Report Signature for the Year (Y3)
- **Status:** `IMPLEMENTED`
- **Target Role:** Auditor / Site Manager
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-24-audit-report-signature.feature`](../features/EPIC-07/STORY-07-24-audit-report-signature.feature).

---

### STORY-07-22: Accountant and Auditor Accounts
- **Status:** `IMPLEMENTED`
- **Target Role:** Site manager, SaaS admin, accountant, auditor
- **Gap today:** The accountant and auditor roles exist, but accounts with them can only be created with SQL.
- **Requirements:**
  1. A manager (or a SaaS admin, for any site) invites by e-mail; the person sets their own password
     through the single-use link, and the answer does not reveal an existing account (RL-7).
  2. One account holds several roles and sites and switches between them (RL-8).
  3. The same person is never manager and auditor of one site (RL-9).
  4. An accountant has no access to a site until the data processing agreement is recorded (RL-4).
  5. Removing someone ends access to the site at once and keeps the history (RL-7).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-22-accountant-auditor-accounts.feature`](../features/EPIC-07/STORY-07-22-accountant-auditor-accounts.feature).

---

### STORY-07-23: Site Mode
- **Status:** `IMPLEMENTED`
- **Target Role:** Site manager, accountant
- **Gap today:** Every site is shown the accountant's period workflow, and nothing closes by itself unless
  somebody turns it on.
- **Requirements:**
  1. A site is in simple mode while no accountant is assigned and in standard mode while one is; the manager
     can switch either way, and every switch writes `SITE_MODE_CHANGED` (SM-1, PM-1).
  2. The mode never changes a lock, a check result, a correction path or a year transition (SM-2).
  3. In simple mode auto-close is on until the close policy is saved, and the automatic close accepts C7 and
     C8 with the system reason; C9 and every blocking check still stop it (SM-3).
  4. A simple-mode manager has no period task until a month's auto-close date has passed with the month still
     open; the dashboard shows the year card and the close wizard lists only failing and warning checks
     (SM-4, FB-1).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-23-site-mode.feature`](../features/EPIC-07/STORY-07-23-site-mode.feature).

---

### STORY-07-25: Auditor Monthly Review
- **Status:** `IMPLEMENTED`
- **Target Role:** Auditor, site manager
- **Requirements:** Closed months await auditor review; findings are recorded and reported, and a reopened month requires a new review. The site configures the review interval, quarterly by default (UX-6, T3, LC-2, RO-6, RL-6, FB-5).
- **Acceptance Criteria:** [`STORY-07-25-auditor-monthly-review.feature`](../features/EPIC-07/STORY-07-25-auditor-monthly-review.feature).

---

### STORY-07-26: Fiscal Year Assembly Decision Capture (Y4, Y6, T7, FY-5)
- **Status:** `IMPLEMENTED`
- **Target Role:** Site manager
- **Requirements:** Records the general assembly's approval (Y4, locking the year and cascading `LOCKED` via T7 to all months, refusing reopens via FY-5 / RC-8) or rejection (Y6, keeping the year `AUDITED` with `rejection_flag` and "Genel kurul onaylamadı"), linked to the decisions book.
- **Acceptance Criteria:** [`STORY-07-26-assembly-decision.feature`](../features/EPIC-07/STORY-07-26-assembly-decision.feature).

---

### STORY-07-27: Usability Release Gates (UT-1–UT-4)
- **Status:** `PLANNED`
- **Target Role:** Small-site manager, accountant
- **Requirements:** Three small-site managers and one accountant who were not trained on SitePulse finish the slice's tasks unaided, inside the friction budget (UT-1, UT-2, UT-3; UT-4 before Slice 6). Each participant does the parts their role allows: an accountant closes months and a year but never records the manager-only assembly decision. A failed task becomes an issue against the rule or screen that caused it and the slice under test waits for it. The sessions run from [USABILITY_TEST_PROTOCOL.md](../../docs/testing/USABILITY_TEST_PROTOCOL.md), and a pass releases the slice without ever marking a scenario verified.
- **Acceptance Criteria:** [`STORY-07-27-usability-and-release-gates.feature`](../features/EPIC-07/STORY-07-27-usability-and-release-gates.feature).

---

## 3. Harness Verification Gates

To ensure financial and security integrity, all code generated for EPIC-07 passes:
1. **Financial Precision Gate:** Exact `rust_decimal::Decimal` and `Decimal` reconciliation down to ₺0.01 (zero kuruş discrepancy).
2. **Idempotency Gate:** Duplicate webhook deliveries and duplicate accrual requests for the same period are rejected safely with HTTP 200 without double-crediting or duplicate liabilities.
3. **Security Gate:** Plaintext bank credentials must never be written to logs or transmitted unencrypted.
4. **Automated Verification:** 38 Rust tests and 49 Flutter tests running 100% green.
