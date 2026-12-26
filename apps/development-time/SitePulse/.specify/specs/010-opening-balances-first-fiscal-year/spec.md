# Specification: Opening Balances and the First Fiscal Year (site that joins mid-year)

> **Feature ID:** SPEC-010
> **Status:** IMPLEMENTED. Built with the recommended answers of §6; see §7.
> **Issue:** #1739 (ambiguity 6 of the 2026-12-24 journey retest report, PR #1693)
> **Story:** STORY-07-28, [scenarios](../../features/EPIC-07/STORY-07-28-opening-balances-first-fiscal-year.feature)
> **Target roles:** Site Manager (enters and confirms); Auditor and Accountant (read)

## 1. Scope

A site that starts using SitePulse mid-year records, once, what it already has and what is already owed, and gets a first fiscal year that starts on that day.

**In:** opening date, short first year, per-flat debts and credits, cash, bank, reserve fund, unpaid vendor bills, corrections, year-end display.
**Out:** importing old income, expense or payment history; sites that have already billed a month in SitePulse (Q7).

## 2. Current behaviour (checked on master `9b27facb1a`)

Paths are relative to `apps/development-time/SitePulse/`.

| Topic | Today | Where |
|---|---|---|
| Onboarding date | A site has no opening or go-live date. | `backend/src/db/sync_loaders_core.rs:20` (site columns) |
| First fiscal year | A new site gets a normal year from the start month (default January). Months before the first billed month are only flagged `before_start`. | `backend/crates/sitepulse-domain/src/domain/fiscal_year.rs:81`, `backend/src/services/fiscal_year_snapshot.rs:352-399` |
| Short year | Exists only after a start-month change. | `fiscal_year.rs:109`, `:213` |
| Opening entry | The manual journal has an `OPENING` kind (screen label "Açılış") and account `500`. | `backend/src/services/accounting_service.rs:1251`, `flutter/lib/ui/payments/finance/ledger_workflows.dart:536`, `backend/migrations/V20__payments_phase3.sql:354` |
| Per-flat opening debt | Not possible. A manual journal line carries no flat, so it cannot reach a flat's debt list or statement. | `accounting_service.rs:133-141` |
| Guards on that entry | Any balanced lines and any date; the service has no closed-month or once-only check. | `accounting_service.rs:1237-1300` |
| Debt import | None. Only people can be imported. | `backend/src/handlers/site_admin.rs:756` |
| Year-end figures | Lines dated before the year start form each flat's opening balance. No cash or bank figure. | `fiscal_year_snapshot.rs:257-263`, `backend/src/models/fiscal_year_close.rs:80-112` |
| Yearly account report | Uses the calendar year (1 January to 31 December), not the fiscal year. | `accounting_service.rs:1477-1479` |
| Permissions | `FinanceManage` (journal entries): Site Manager yes, Accountant no. | `backend/src/models/permissions.rs:205-240` |

## 3. Rules

### Dates and first fiscal year
- **OB-1** The manager picks the **opening date** D: the first day of the first month SitePulse will bill, not later than the first day of next month (Q1). All balances are "as of the end of D-1".
- **OB-2** The first fiscal year runs from D to the day before the next fiscal-year start, and is named for the calendar year it ends in. If D is itself a fiscal-year start, it is a normal 12-month year. Example: start month January, D = 2026-05-01 gives year 2026, 2026-05-01 to 2026-12-31.
- **OB-3** Confirming stores that year as `OPEN` and fixes the fiscal start month for it. No year or billing month before D can be created.

### Amounts
- **OB-4** All amounts are `Decimal` / `NUMERIC(15,2)`, zero or more, at most two decimals. No floating point.
- **OB-5** Nothing entered here is income or expense of the first year. Every line is posted against account `500` (opening balance), dated D, source `OPENING`.

| Entered | Debit | Credit |
|---|---|---|
| Cash, bank | Cash, Bank | 500 |
| Flat debt (principal and earlier late fee) | Dues receivable | 500 |
| Flat credit | 500 | Advances received |
| Reserve fund (part of the cash and bank money) | 500 | Reserve fund |
| Unpaid vendor bills (Q4) | 500 | Vendors payable |

### Per-flat debts and credits
- **OB-6** A debt line has: flat, debtor (owner or tenant), liable person, original month, original due date (before D), remaining principal, late fee earned up to D-1, note. Several lines per flat are allowed (Q5).
- **OB-7** A debt line becomes a normal open liability: it can be paid, waived, dunned and shown on the resident statement, labelled "Devir borcu". It is not billed again and does not block any month close.
- **OB-8** A credit line has: flat, debtor, amount. It becomes that debtor's advance balance. One flat and debtor cannot have both a debt and a credit.

### Late fees
- **OB-9** The entered late fee is kept as given. New late fee starts on D, on the remaining principal only, at the normal KMK 20 rate. Nothing is recalculated for time before D (Q2).

### Entry, confirmation, corrections
- **OB-10** The manager (`FinanceManage`) saves a draft, sees totals, and confirms once (Q3). A draft affects nothing. Confirming posts everything together or nothing.
- **OB-11** Confirming is refused if any month is already billed. A site that has nothing to carry over may confirm zeros, so it still gets the short year.
- **OB-12** Nothing posted is edited or deleted. A correction needs a reason and posts a reversal plus the new line, with an audit record:
  - first month still open: dated D;
  - a month already closed: dated today, shown as a prior-period adjustment; closed snapshots never change;
  - first year `LOCKED`: the correction belongs to the current year.
  A debt cannot be reduced below what has already been paid on it.
- **OB-13** After this ships, the free manual journal form no longer offers `OPENING`. Existing `OPENING` entries stay as they are.

### Year-end statements
- **OB-14** The year-end pack shows a separate **Opening balances** block: cash, bank, receivables, credits, reserve, vendor bills.
- **OB-15** In a flat statement, opening debt is in the opening balance (never in "accrued" or "adjustments"), although it is dated D. Opening credit is its own line.
- **OB-16** The yearly account report uses the fiscal year's dates. Opening cash plus money in minus money out equals closing cash.

## 4. UI flow

1. Setup steps of a new site show **"Açılış bakiyeleri"** until confirmed; billing the first month is offered after it.
2. Step 1: opening date, with the resulting first year shown ("1 May 2026 – 31 December 2026").
3. Step 2: cash, bank, reserve fund, unpaid vendor bills.
4. Step 3: a table of all flats; add debt lines or a credit. Optional CSV upload with preview and row errors (Q6).
5. Step 4: review totals and confirm. The confirmation says what can only be corrected, not edited.
6. Later, the same page is read-only with a **"Düzeltme ekle"** action and the correction history.

## 5. Data model sketch

```text
site_openings        site_id (unique), opening_date DATE, status DRAFT|CONFIRMED,
                     cash, bank, reserve, vendor_payables NUMERIC(15,2),
                     confirmed_by, confirmed_at
site_opening_lines   id, site_id, unit_id, debtor_type OWNER|TENANT, liable_person_id,
                     kind DEBT|CREDIT, period_key, due_date,
                     principal, late_fee NUMERIC(15,2), note,
                     due_id (created liability), reverses_line_id, reason,
                     created_by, created_at
liabilities          origin = BILLED | OPENING; an opening one has
                     penalty_accrued_through = D-1
fiscal_years         first row: start_date = D
year snapshot        + opening block (OB-14)
```

The postings are derived from these rows, like the rest of the ledger (SPEC-009).

## 6. Open questions for the product owner

| # | Question | Recommended answer |
|---|---|---|
| Q1 | Can the opening date be any day, or only the first of a month? The issue says "the onboarding date". | First of a month, chosen by the manager. Billing is monthly, so a mid-month date makes the first month ambiguous. |
| Q2 | Old debts: enter the late fee, or let SitePulse calculate it from the original due date? | Enter the amount from the old books; SitePulse adds new late fee from D. Recalculating would disagree with what residents were told. |
| Q3 | Is a second person needed to approve? | No. The manager confirms; auditor and accountant can see it, and it appears in the year-end pack for the audit and assembly. The accountant does not enter it. |
| Q4 | Are unpaid vendor bills in the first version? | Yes, as one total. Without it, paying an old bill looks like a first-year expense. It is paid off with a journal entry. |
| Q5 | One total per flat, or month by month? | Month by month when known; one "earlier debt" line with a due date is accepted. |
| Q6 | CSV upload in the first version? | Yes, with preview. Typing a large site flat by flat is error-prone. It can be split into a second PR. |
| Q7 | What about sites that already billed months in SitePulse? | Not in this version. They keep today's behaviour. |

## 7. Implementation status (#1739)

**Built (backend):** OB-1 to OB-11, OB-16, the API (`GET`/`PUT /api/v1/accounting/opening-balances`, `POST .../confirm`), migration V112, and the part of OB-13 and OB-15 noted below.

**Built (screens):** the four-step entry of §4 with CSV preview (Q6), the read-only view for the auditor and accountant, the setup step, the "Devir borcu" label on the flat statement (OB-7), and `OPENING` removed from the manual journal form (OB-13). The API also returns the site's flats and fiscal start month (for the screens) and marks opening debts on statement open items.

**Corrections and year end:** `POST /api/v1/accounting/opening-balances/corrections` (migration `V20261226152754`) replaces one figure with a reason (OB-12); the "Düzeltme ekle" action and the history are on the screen. The year-end pack has the opening balances block (OB-14) and the unit statement shows the opening credit on its own line (OB-15). `GET` returns the figures as corrections left them.

**Departures:**
- `penalty_accrued_through` of an opening debt is D, not D-1: the late fee code counts the days after that date, so D-1 would add one day on D itself, against SC-07-28-03.
- An opening debt cannot be changed with an accrual correction; it is changed with an opening correction. Waiver and write-off work as for any debt.
- A correction changes one figure: a money total, one debt, or one flat's credit. A debt corrected to zero is cancelled. Late fee already accrued since D stays as booked.
- The budget-versus-actual rows of the yearly account report still use the calendar year.
- The setup step is offered before the first accrual but does not block it, since a site with nothing to carry over need not confirm.
