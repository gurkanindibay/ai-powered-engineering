# Epic: Site Admin Journeys

> **Epic ID:** EPIC-13
> **Module:** E2E verification harness
> **Status:** IN PROGRESS (15 / 17 Stories Completed; `STORY-13-04` and `STORY-13-08` have 1 `@pending` scenario each)

## Overview

The site admin journey suite verifies connected workflows against named starting states, shared ledger invariants, and attempt-scoped test data. Every scenario owns a unique site and manifest so parallel attempts can run without leaking data across sites or touching shared seed records.

*(Story numbering note: `STORY-13-01` through `STORY-13-14` cover the core journey suites and `STORY-13-25` through `STORY-13-27` cover the multi-site reconciliation and back-dated fee additions; IDs `13-15`–`13-24` are reserved/unused.)*

### STORY-13-01: Site admin starting points F0 to F3
- **Status:** `COMPLETED`

As a site manager, I can view and interact with sites in early starting states (zero data, units without people, people without billing, or billing without people) with clear empty states, correct liability generation, unmatched payment handling, and state preservation across restarts.

#### Acceptance criteria

- Starting state F0 rejects accruals when no units exist and records unknown virtual IBAN transfers as unmatched.
- Starting state F1 and F2 reflect unassigned and assigned units, and first accrual on F2 charges correct tariffs and debtor types.
- Starting state F2 accrual separates units without owners from charged units.
- Starting state F3 exposes open periods with zero liabilities before residents arrive.
- Every starting state (F0 to F3) survives backend restart without data loss or balance drift.

Executable scenarios: [`STORY-13-01-starting-states.feature`](../features/EPIC-13/STORY-13-01-starting-states.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-02: Accrual histories F4, F5 and F7
- **Status:** `COMPLETED`

As a site manager, I need accruals across one, multiple and closed periods with accurate KMK late fees and aging buckets so debts are properly tracked and displayed to admins and residents.

#### Acceptance criteria

- Residents with a single accrual period (F4) show one debt each matching the reference catalogue.
- Late fees follow the clock day by day for overdue liabilities.
- Multiple periods with mixed debts (F5) add up correctly per unit and per site.
- Aging buckets correctly categorize debts according to days overdue.
- Closed periods (F7) accept no new accruals while preserving open debts.

Executable scenarios: [`STORY-13-02-accrual-histories.feature`](../features/EPIC-13/STORY-13-02-accrual-histories.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-03: Residents and owners change after periods were accrued
- **Status:** `COMPLETED`

As a site manager, I need old liabilities to stay with whoever was responsible at the time, and new residents or owners to be charged only from their start date, so that mid-period occupancy changes never move debt between people.

#### Acceptance criteria

- A mid-month move-in splits the period between owner and tenant by days, and the shares add up to the tariff.
- A resident added after accruals is charged from their start residing date and does not owe earlier periods.
- Proration follows month length and edge days, and switching it off charges the tenant the whole period.
- A unit created mid-month is billed for its chargeable days only.
- All 22 scenarios covering occupancy changes, per-person splits, seller-pays overrides, joint owner liability, and E2E clock verification are linked and automated.

Executable scenarios: [`STORY-13-03-occupancy-changes.feature`](../features/EPIC-13/STORY-13-03-occupancy-changes.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-04: Paying, allocation and advance across periods
- **Status:** `IN PROGRESS` (20 `@linked` scenarios; `@SC-13-04-21` is `@pending`)

As a site manager, I need payments to allocate FIFO across periods and bank webhooks to match transfers so unit balances are settled accurately.

#### Acceptance criteria

- Payments clear oldest period first (FIFO) with late fee settled before principal.
- Exact payments settle debts with zero remaining and no advance.
- Overpayments become advance balances that offset subsequent accruals.
- Invalid payment amounts are rejected without side effects.
- Bank webhooks match virtual IBANs and allocate transfers to open liabilities.

Executable scenarios: [`STORY-13-04-payments-and-allocation.feature`](../features/EPIC-13/STORY-13-04-payments-and-allocation.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-05: Corner cases around accrual, occupancy, access and time
- **Status:** `COMPLETED`

As a site administrator, I need edge cases around billing, occupancy, access and local time to
preserve the ledger and reject invalid state changes without side effects.

#### Acceptance criteria

- Corner-case scenarios use the documented named states and assert ledger invariants after each stage.
- All 19 corner-case scenarios are linked and automated against the documented named states and invariants.

Executable scenarios: [`STORY-13-05-corner-cases.feature`](../features/EPIC-13/STORY-13-05-corner-cases.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-06: One site from zero to a closed period (interconnected lifecycle chain)
- **Status:** `COMPLETED`

As a site manager, I need an end-to-end interconnected lifecycle journey that walks a new site from zero to a closed accounting period with ledger invariants preserved at every checkpoint.

#### Acceptance criteria

- Checkpoint 1: Site setup and block/unit creation moves site from state F0 to F1 with ledger invariants held.
- Checkpoint 2: Adding initial owners and tenants establishes state F2 with zero initial debt.
- Checkpoint 3: Creating and accruing the first billing period generates exact liabilities and balances.
- Checkpoint 4: Manual payments settle dues or create advance balances with receipts issued.
- Checkpoint 5: Subsequent monthly accruals and payments advance the site to state F5.
- Checkpoint 6: Closing a billing period creates an immutable closed snapshot, prevents duplicate accrual, and retains collectability.
- Checkpoint 7: Replacing tenants and transferring unit titles preserves historical liabilities and attaches debt strictly to responsible parties.
- Checkpoint 8: Server restarts verify state persistence, tenant isolation, and absence of cross-site leakage.

Executable scenarios: [`STORY-13-06-lifecycle-chain.feature`](../features/EPIC-13/STORY-13-06-lifecycle-chain.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-07: Journey setup, teardown and isolation
- **Status:** `COMPLETED`

As a test author, I need named site fixtures, reusable ledger invariant checks, and retryable site-scoped teardown so journeys start from known balances and leave the E2E database safe for other attempts.

#### Acceptance criteria

- `site_in_state(F0..F7)` creates an isolated site from the reference catalogue and exposes its IDs through an attempt manifest.
- `ledger_invariants()` reports the stage and invariant that failed, and is callable after each journey stage.
- SQL test-support teardown deletes only resources recorded for that attempt, is safe to retry, and runs after evidence capture even when capture fails.
- Failures retain redacted site and network evidence; stale-run reclamation only removes confirmed inactive attempts.
- File 07 scenarios automate the backend boundaries and leave no rows belonging to completed attempts.

Executable scenarios: [`STORY-13-07-teardown-and-isolation.feature`](../features/EPIC-13/STORY-13-07-teardown-and-isolation.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-08: Manager screen and session states
- **Status:** `IN PROGRESS` (7 `@linked` scenarios; `@SC-13-08-08` is `@pending`)

As a site manager, I need predictable screen behaviors during first sign-in, loading, network failures, retry, search recovery, session expiry, and concurrent occupancy mutations.

#### Acceptance criteria

- The first manager sign-in unlocks a populated site only after the provisioning password is changed.
- Loading states, network errors, and retry recovery are clearly distinguishable from empty site results.
- A search with zero matches is easily recoverable without altering site data.
- An expired manager session redirects to sign-in and conceals prior site balances from other users on the same browser.
- Cancelling an accrual confirmation modal makes no financial mutations and leaves liabilities clean.
- Refreshing a payment stream after a lost confirmation response displays the committed payment and prevents duplicate submissions.
- Stale unit action forms safely refresh and prompt the user when another manager has modified unit occupancy.

Executable scenarios: [`STORY-13-08-screen-and-session-states.feature`](../features/EPIC-13/STORY-13-08-screen-and-session-states.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-09: Financial transitions across periods and ledgers
- **Status:** `COMPLETED`

As a site manager, I need targeted, partial and backdated payments and period corrections to keep
live balances, closed snapshots and operational/capital ledgers consistent.

#### Acceptance criteria

- Financial scenarios assert exact Decimal balances and ledger invariants after every state change.
- All 9 financial state-transition scenarios are linked and automated.

Executable scenarios: [`STORY-13-09-financial-state-transitions.feature`](../features/EPIC-13/STORY-13-09-financial-state-transitions.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-10: Tenant data isolation across sites and resident accounts
- **Status:** `COMPLETED`

As a tenant and property manager, I need strict data isolation across sites and accounts so that managers cannot view or mutate another site's data and residents cannot view another resident's private transactions.

#### Acceptance criteria

- Manager lists, searches and aggregates are strictly scoped to the authenticated site.
- Direct reads and downloads require access to the requested site (403 or 404).
- A site parameter cannot widen manager collection or export permissions.
- A manager cannot mutate another site's records.
- A resident cannot read another unit's financial records.
- A tenant statement excludes the owner's private transactions for the same unit.
- Replacing a tenant keeps each occupant's history and receipts private.
- Late browser responses cannot repopulate the next tenant's session.

Executable scenarios: [`STORY-13-10-tenant-data-isolation.feature`](../features/EPIC-13/STORY-13-10-tenant-data-isolation.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-11: Billing state machines
- **Status:** `COMPLETED`

As a site manager, I need each liability, period, reconciliation and occupancy status to allow only
valid commands and preserve all rows when a command is refused.

#### Acceptance criteria

- State-machine scenarios cover each status transition and refusal at the backend or GUI layer named by the feature.
- All 8 state-machine scenarios are linked and automated.

Executable scenarios: [`STORY-13-11-state-machines.feature`](../features/EPIC-13/STORY-13-11-state-machines.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-12: Multi-depth chains across the decided responsibility rules
- **Status:** `COMPLETED`

As a site administrator, I need multi-stage operational journeys (combining unit sales, tenant departures, capital projects, back-dated assignments, catch-up schedules, payment reversals, and unmatched multi-debtor transfers) to maintain ledger invariants and exact Decimal balances at every checkpoint.

#### Acceptance criteria

- A unit sold with a tenant who then departs late without notice splits the vacated month between tenant and buyer, preserves seller joint liability for prior months, and allows the former owner to pay toward the tenant's debt with receipt identities preserved.
- A capital project running across a sale accurately itemizes outstanding and upcoming installments on the clearance statement, and bills post-sale installments to the buyer by default or to the seller under an approved seller-pays override.
- An owner back-dated into a closed month receives supplementary charges in the current open period with effective due dates set to the creation date, leaving the closed month snapshot untouched, with late fees accruing strictly from creation.
- Catch-up accrual across multiple months honors the grace period for timely payments, computes daily KMK late fees once grace expires, cleanly restores debt upon payment reversal with contra entries, and settles in full upon final payment.
- An unmatched bank transfer to a unit with multiple open debtors is held in the reconciliation queue without reducing balances until assigned to a specific debtor, and duplicate deliveries are processed idempotently.

Executable scenarios: [`STORY-13-12-multi-depth-chains.feature`](../features/EPIC-13/STORY-13-12-multi-depth-chains.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-13: Zero to multi-site financial journey
- **Status:** `COMPLETED`

As a residential site operator, I can onboard multiple residential sites from zero, create all units and residents, accrue multiple periods with fixed tariffs and zero grace days, and track payment histories across mixed settlements, designated later payments, occupancy departures, title transfers, and vacancies.

#### Acceptance criteria

- Two residential sites (Site A with 24 units, Site B with 64 units across two blocks) are onboarded from an empty state with zero initial liabilities.
- Accruals across January through April 2027 charge 24 units at TRY 1,000.00 in Site A (TRY 24,000.00/month) and 64 units at TRY 750.00 in Site B (TRY 48,000.00/month) on the first of each month under zero grace days.
- Monthly receipts on the 10th allocate payments fee-first and oldest-principal-first within the applicable debtor's charges, or settle designated later periods while leaving intervening unpaid months with their own late fees.
- Units with consecutive unpaid periods (A-03, B2-01) maintain the paid → unpaid → unpaid → paid history after designated later payments.
- Checkpoint balances preserve debtor scoping across transitions, with intermediate histories clearly distinguishing paid, partial, and unpaid charges before and after designated later settlements (occupancy isolation is specified in STORY-13-14; cash reconciliation in STORY-13-25).

Executable scenarios: [`STORY-13-13-zero-to-multi-site-journey.feature`](../features/EPIC-13/STORY-13-13-zero-to-multi-site-journey.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-14: Liability follows titles, vacancies and move-ins
- **Status:** `COMPLETED`

As a site manager, I need historical debt to stay with whoever was responsible and new charges to go to the current owner or tenant when units are sold, vacated or occupied, so that collections and site cash stay reconcilable across periods.

#### Acceptance criteria

- Title transfers, move-outs and move-ins take effect on their dates, with current rosters limited to the current occupant's household and the former occupant's household archived under the closed occupancy.
- Each accrual bills the owner of record (including for vacant units) or the tenant in residence, and earlier charges keep their original debtor and amount.
- Former owners' and tenants' open charges stay visible and keep accruing their late fees next to their successors' charges.
- A receipt from a new owner or tenant settles only that person's own charges and leaves other debtors' principal, fees and payment history unchanged; this includes successive debtors with the same role (defect #255).
- A designated receipt has exactly one allocation to the designated period and leaves other open periods unpaid.
- Title changes, vacancies and accruals move no cash, and a receipt of one site never changes another site's cash.

Executable scenarios: [`STORY-13-14-liability-through-sales-vacancies.feature`](../features/EPIC-13/STORY-13-14-liability-through-sales-vacancies.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-25: Reconcile homeowner debt and operating cash by site
- **Status:** `COMPLETED`

As a site manager, I need each outstanding amount traced to a site, unit, primary debtor and period, and each site's posted operating cash reconciled to its own receipts after four periods, so that no amount is lost, double counted or posted to another site.

#### Acceptance criteria

- Posted operating cash equals cumulative gross receipts, including paid fees, at every checkpoint, and accruals, occupancy changes and title transfers add no cash.
- On April 10, 2027 (Europe/Istanbul) exactly eleven rows are open, matched by site, unit, primary debtor and period with principal and fee; every other accrued charge is settled.
- Current and former owner totals are asserted separately from a jointly liable owner's exposure.
- Site A shows cash 90,658.50 and open primary debt 5,804.09; Site B shows cash 189,538.75 and open primary debt 2,661.67, reconciled independently from fixture inputs with a jointly liable receivable counted once.
- All 7 scenarios are linked and automated: `SC-13-25-01..05` verify the independent model (`e2e/support/journey_reconciliation.py`), and `SC-13-25-06..07` compare a running backend/site against that model.

Executable scenarios: [`STORY-13-25-debt-and-cash-reconciliation.feature`](../features/EPIC-13/STORY-13-25-debt-and-cash-reconciliation.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-26: Two-site journey from onboarding to reconciliation
- **Status:** `COMPLETED`

As a SaaS administrator and site manager, I need one isolated attempt to carry two sites from onboarding through 88 unit creations, occupancy changes, four billing periods and financial reconciliation, so the whole residential workflow is verified with stable site and unit identities.

#### Acceptance criteria

- The attempt begins in its own empty E2E database with system configuration and a SaaS administrator; it does not reset the developer or production database.
- It creates both sites, all three blocks and 88 units through supported product flows, then registers the five detailed households and the 83 owner-occupants.
- The same returned site and unit identifiers flow through onboarding evidence, owner/tenant transitions, accruals, receipts, statements and site-scoped cash checks.
- Manager browser evidence uses the unit workspace statement for period/debtor/receipt details and Dues Management → Tahsilat & Kasa Takibi for posted receipt totals and receipt records. Under the approved collections-only fixture, gross posted receipts equal operating cash.
- Final site-scoped manager results agree with the independently calculated balances, and a Site A payment does not change Site B's totals.

Executable scenarios: [`STORY-13-26-stateful-multi-site-journey.feature`](../features/EPIC-13/STORY-13-26-stateful-multi-site-journey.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

### STORY-13-27: Back-dated start residing date and late fees
- **Status:** `COMPLETED`

As a manager, I need the supplementary charge created for a back-dated start residing date to count its late fee from the day it was created, so a resident owes no fee for days before the charge existed.

#### Acceptance criteria

- The supplementary charge keeps the referred month's period due date and stores the creation date as its effective due date.
- The late fee is 0.00 at creation and counts from the effective due date afterwards (16.94 ten days later for the 1016.13 charge).

Executable scenarios: [`STORY-13-27-backdated-start-late-fee.feature`](../features/EPIC-13/STORY-13-27-backdated-start-late-fee.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).
