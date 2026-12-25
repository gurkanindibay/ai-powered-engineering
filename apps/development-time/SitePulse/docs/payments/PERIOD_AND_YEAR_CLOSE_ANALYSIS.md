# Billing Period and Fiscal Year Close, Auditor and Accountant Roles

Date: 2026-12-09 · Scope: billing month close, fiscal year close and general assembly, management term handover, auditor and accountant roles. Builds on [ACCRUAL_PERIOD_CLOSE_ANALYSIS.md](ACCRUAL_PERIOD_CLOSE_ANALYSIS.md) (STORY-07-12) and is the reference for the issues listed under Issue breakdown.

## Summary

Closing should become a two-level accounting control: the fiscal year close the general assembly relies on, built from monthly closes that keep each month honest. Today SitePulse locks a closed month correctly, but nobody sees the result, nothing is produced, and the auditor cannot see periods at all.

This analysis proposes:

- **Two linked lifecycles:** a billing month with five states: `DRAFT`, `OPEN`, `CLOSED`, `REOPENED`, and `LOCKED` at fiscal-year end, plus a fiscal year lifecycle (OPEN, CLOSING, CLOSED, AUDITED, LOCKED) that ends with the general assembly's approval, and a reopen request with its own states.
- **Written close rules:** blocking checks, warnings, and an explicit list of what a closed month locks and what it still allows.
- **Two finance roles:** a new **Accountant** (muhasebeci, often an external mali müşavir) who runs the close, and the existing **Auditor** (denetçi, KMK 41) who reviews closed months and approves reopening.
- **Outputs:** a closing pack per month, owner statements, a fiscal-year pack for the general assembly, and a handover pack between outgoing and incoming management.
- **Corrections without reopening** as the default path. Reopening becomes the exception, with auditor approval.
- **Simple mode by default for small sites:** auto-close, three main state labels (plus `Düzeltiliyor` while a month is reopened), the year card as the main screen, and a friction budget every issue must meet. Daily work such as recording payments does not change.

It also defines how debts and payments belong to a period, because a period is nothing more than the debts accrued in it and the payments that settle them.

The decision asked for: approve the lifecycle and rules below as the target, then create the 27 issues in the Issue breakdown section.

**How to use this document.** It is the reference for every issue in this feature. Each rule has a stable ID (listed in the Rule catalogue). An issue cites the IDs it implements, and its Gherkin scenarios carry the same IDs in their names. A change to a rule is made here first, then in the issues.

## Today in SitePulse

The lock itself is solid. What is missing is everything around it: visibility, outputs, roles and a defined path for corrections.

**What works today**

| Area | Behaviour | Where |
| --- | --- | --- |
| States | `DRAFT`, `OPEN`, `CLOSED` | `backend/src/models/mod.rs:381` |
| Close | Oldest month first. Saves a snapshot: accrued, collected, outstanding, corrections, per-unit rows, trial balance, account report, journal entries. Writes `DUES_PERIOD_CLOSED` to the audit log. | `billing_period_repository.rs:80-120` |
| Lock | New or repeated accruals into a closed month are refused. Back-dated accruals before a closed month are refused. | `dues_repository.rs:80, 546, 587` |
| After close | Late fees, supplementary charges and corrections are posted to the current open month, referring to the original month. | `supplementary_charge_service.rs`, `correction_service.rs` |
| Ledger | General ledger, trial balance and KMK 35 annual report read closed months from the snapshot. | `accounting_service.rs:83, 340` |
| Reopen | A request with a reason. Newest month first. The requester cannot approve their own request while the site has another manager. | `billing_period_repository.rs:180-370` |
| Auto-close | Optional. Closes the previous month on day N (default 10, off by default). Reminder 3 days before. Warns when more than N months are open (default 2). | `scheduler.rs:690-760` |

**Gaps**

1. **No visible result.** Closing produces no document and notifies nobody. The month looks the same before and after.
2. **The auditor cannot see periods.** Every period endpoint needs `LedgerManageAll`, which only the site manager has.
3. **Reopening bypasses the auditor.** A second manager approves, or the only manager approves alone.
4. **No close checklist.** A month can close with unmatched bank lines, unallocated payments or expenses still waiting for approval.
5. **No accountant role.** The bookkeeping work sits with the site manager, or with an outside accountant using the manager's login.
6. **No year-end.** Months close, but the fiscal year never does, so a month can be reopened years later.
7. **Corrections have no single path.** Some go to the current month automatically, others need a reopen, and the UI does not say which applies.

## Competitor practice

Competitors make closing part of a monthly routine that produces something, and tie it to whoever reports on the numbers. No Turkish competitor publicly documents a month close.

| Product | What closing locks | Reopening | Built around |
| --- | --- | --- | --- |
| [Vantaca](https://support.vantaca.com/hc/en-us/articles/360043751852) (US HOA) | New charges, payments and bills for those dates. General-ledger adjustments stay allowed for late corrections. | An admin moves the current-period date back. | A Financial Delivery step that sends the board's monthly package. |
| Yardi Voyager ([Redirect](https://www.redirectconsulting.com/blog/how-to-establish-proper-controls-for-your-month-end-close-process-in-yardi), [JMCO](https://www.jmco.com/articles/real-estate/how-to-run-your-month-end-close-in-yardi/)) | Receivables, payables and journal close separately. Users post only into the current operating month. | Dedicated close and reopen permissions. | A formal month-end checklist with separation of duties. |
| [AppFolio](https://www.appfolio.com/features/accounting) | Back-dated entries into the prior month. Parts of the books close separately. | Not documented. | Moving to a continuous close. |
| [CommunityPay](https://communitypay.us/blog/why-your-hoa-books-change-after-theyre-closed) (vendor view) | Argues most HOA tools only warn. Pushes database-enforced locks and corrections by reversal. | — | Board and auditor trust. |
| [Biyos](https://biyos.net/en/destek/apartman-ve-site-yonetimlerinde-denetim-raporu-nasil-hazirlanir), Apsiyon | No public month close. Biyos sells reporting for auditors. | — | The year-end general assembly. |

General accounting tools add three habits worth copying: a **separate reopen permission** ([ServiceTitan](https://help.servicetitan.com/how-to/use-accounting-periods)), a **written justification that also reopens later months** ([NetSuite](https://docs.oracle.com/en/cloud/saas/netsuite/ns-online-help/section_N1457543.html)), and a **log of every close** ([GrowthZone](https://helpdesk.growthzone.com/hc/en-us/articles/45934852034459)).

SitePulse already has a hard lock and a full snapshot, which is stronger than most. It lacks the routine, the output and the reviewer.

## Debts and payments in a period

A period owns debts, not payments. A debt belongs to the month it was accrued for, forever. A payment belongs to the month it arrived in, and reaches older months only through allocations to their debts.

```mermaid
flowchart TD
  Site["Site<br/>time zone, close policy"] --> Year["Fiscal year<br/>OPEN, CLOSING, CLOSED, AUDITED, LOCKED"]
  Year --> Month["Billing month<br/>DRAFT, OPEN, CLOSED, REOPENED, LOCKED"]
  Month --> Debt["Debt<br/>month, unit, owner or tenant"]
  Unit["Unit<br/>owner and occupant"] -- owed for --> Debt
  Unit -- paid for --> Payment["Payment<br/>dated the day it arrives"]
  Payment -- funds --> Allocation["Allocation<br/>late fee, then principal"]
  Allocation -- settles --> Debt
  Payment -- overpayment --> Advance["Advance balance<br/>per unit and debtor type"]
  Advance -- offset --> Allocation
  Adjustment["Adjustment<br/>credit, cancel, transfer"] -- corrects --> Debt
```

Closing a month freezes the debts under it. Payments, allocations, advances and adjustments keep flowing in the open month and only point back at those debts.

**The objects and how they relate**

| Object | Belongs to | Key facts | Today |
| --- | --- | --- | --- |
| Billing month | Site, fiscal year | One per site and month (`period_key`). Holds the state. | `dues_periods` |
| Debt (borç) | One month, one unit, one responsible person | Expense type (operational or capital), debtor type (owner or tenant), principal, late fee, paid principal, paid late fee, status. | `dues_liabilities` |
| Payment (tahsilat) | Unit and payer, dated the day it arrived | Channel (bank, card, cash, autopay), amount, settlement status. | `payment_entries` |
| Allocation | One payment and one debt | Splits the amount into principal and late fee. A payment can cover many debts. A debt can be paid by many payments. | `payment_allocations` |
| Advance balance (avans) | Unit and debtor type | Money paid beyond what is owed. Offset automatically against that debtor's next debts. | `advance_balances`, `advance_ledger_entries` |
| Adjustment | One debt | Waiver, write-off, cancel, re-issue or credit note. Four-eyes. Never edits the debt in place. | `ledger_adjustments`, `correction_service.rs` |

**Rules that tie them to a period**

1. DP-1 **A debt's month never changes.** Corrections cancel it and re-issue a new debt, or lower it with a credit note. The original row stays.
2. DP-2 **A payment's month is its arrival date** in the site's time zone. For reconciliation in an open month, the bank arrival date remains the payment date even when confirmation happens later. If the bank value date falls in a closed or locked month, the payment is booked on the current open-period date and the bank date is kept as a reference. Penalties are calculated or rewound through the payment's arrival/booking date, never the separate bank value date.
3. DP-3 **Allocation order:** the payer's chosen debts first, if they picked any. Otherwise oldest month first (FIFO), and within a debt the late fee before the principal (TBK 100). Allocations can cross into closed months. That is how old debt is collected.
4. DP-4 **Debtor types never mix.** A tenant's payment settles tenant debts and a tenant advance. An owner's payment settles owner debts and an owner advance. KMK 22 joint liability is the only bridge (see below).
5. DP-5 **Overpayment** goes to the payer's advance, never to another person's debt.
6. DP-6 **Reversing a payment** removes its allocations, dated today. The debts it settled become open again. If they belong to closed months, those months' "collected after close" figure goes down, and the closing snapshot stays as it was.
7. DP-7 **Late fees** accrue daily on unpaid principal in the month they arise. A closed month's debt keeps earning late fees, and they are posted into the current open month.

**What a month shows, at close and afterwards**

| Figure | At close (frozen) | Since close (live) |
| --- | --- | --- |
| Accrued | Principal of debts accrued for the month | Adjustments that refer to the month |
| Collected | Allocations to the month's debts, from payments up to the close | Allocations from later payments, net of reversals |
| Late fees | Charged on the month's debts up to the close | Charged since |
| Outstanding | What was still open at close | What is open today |

## Moves, tenancy and sale

Occupancy events decide who owes each debt. The rule is the same for every event: in an open month the debt is split or moved directly; in a closed month nothing is rewritten, and the difference is posted as a prior-period adjustment in the current open month.

**Who is responsible for which charge**

| Charge | Responsible | Rule |
| --- | --- | --- |
| Operational dues (aidat) | The occupant for the days they live there. Vacant days: the owner. | Split by calendar days when the site enables proration (`occupancy_proration.rs`). One debt per person per month. |
| Capital dues and project installments | The owner on record on the day the installment accrues | A seller-pays override can keep it with the seller for one sale, after four-eyes approval (`sale_clearance.rs`). |
| Late fees | Whoever owes the debt | Follows the debt. |
| Tenant joint liability (KMK 22) | The tenant, for the owner's unpaid share | Capped at the rent the tenant still owes the owner (`joint_liability.rs`). Creates no new debt. It is a collection right on the owner's debt. |

**Unit events and their effect on debts**

OC codes are this document's IDs. In code the same events are commands T1–T6 and C1–C3 in `unit_state.rs`, which are unrelated to the period transitions T1–T7 and close checks C1–C10 used here.

| Event | Ownership / occupancy | Effect in an open month | Effect when the date falls in a closed month |
| --- | --- | --- | --- |
| OC-1 Register first owner | Unowned → Owned | Owner owes from the effective date. | Unbilled days become a supplementary charge in the current month. |
| OC-2 Tenant moves in | Vacant → Tenant-occupied | Owner owes the days before, tenant the days after. | Owner's closed-month debt stays. A responsibility transfer moves the tenant's days: credit to the owner, new debt for the tenant, both in the current month. |
| OC-3 Owner moves in | Vacant → Owner-occupied | No change in who owes operational dues. | None. |
| OC-4 Move-out | → Vacant | Leaver owes up to the move-out date, owner after. Exit balance shown at move-out. | Responsibility transfer for the days after move-out. |
| OC-5 Replace tenant, owner rents out, owner takes back | Two moves in one step | Same as the two moves, in one transaction. | Same as the two moves. |
| OC-6 Sale (title transfer) | Owner A → Owner B | Debt existing at the sale stays with the seller. Operational dues of the sale month are split by days when owner-occupied. Later capital installments go to the buyer unless overridden. | The seller keeps closed-month debts. Only open-month debts are split. |
| OC-7 Sale where the tenant buys | Tenant becomes owner | Tenant debts stay tenant debts. New debts are owner debts. | Same rule. |

**Leaving the site**

1. **Exit statement:** at move-out or sale the system shows the leaver's open debt (principal and late fee apart), their advance and future installments. It moves nothing.
2. **Open debt stays with the leaver.** It is never moved to the next occupant. It stays in collection under the leaver's name.
3. **Advance:** refunded, or transferred to another debtor, with four-eyes approval (`advance_exit_settlement_service.rs`).

**Paying for someone else**

- Each payment is recorded for one debtor account, owner or tenant, whoever physically sent it.
- An owner paying a tenant's dues is recorded on the tenant's account, with the owner as payer.
- The payment then settles that account's debts by the allocation rules above.
- Moving a payment to the other account later is a reversal and a new payment, dated today.

**Responsibility transfer (new, replaces ad-hoc fixes)**

A single four-eyes adjustment for every back-dated occupancy change that touches a closed month:

- It credits the original debtor's closed-month debt for the affected days and creates a debt for the right person.
- Both are dated in the current open month and refer to the closed month.
- Payments already allocated to the credited part move to the original debtor's advance.
- The closed month's snapshot is never changed. Its "since close" view lists the transfer.

## Roles

Three people touch a period: the **site manager** runs operations, the **accountant** keeps the books and closes months, and the **auditor** checks the books and guards changes to closed months. Each person does one job, and nobody approves their own work.

| Role | Who in practice | Job in the period lifecycle | Must not |
| --- | --- | --- | --- |
| Site manager (yönetici) | Elected manager or a management company employee | Accrues dues, records and allocates payments, raises corrections. Closes months only when the site has no accountant. | Approve their own corrections or reopen requests. |
| **Accountant (muhasebeci)**, new | Often an external mali müşavir serving several sites | Bank reconciliation, adjustments, the close checklist, closing months, the closing pack, the fiscal-year pack. | Change site setup, people or tariffs. Reverse payments. |
| Auditor (denetçi, KMK 41) | One owner or a three-person board elected by the assembly | Reviews each closed month, records findings, approves reopen requests and large expenses, signs the year-end audit report. | Post, correct or close anything. |
| Owners and residents | Everyone with a unit | Receive the monthly statement for the debts they owe after close (NT-2), and the year-end pack before the assembly. | — |

**Accountant role in detail**

- **Access:** finance data for each site they are assigned to, through a portfolio switcher like the existing `PortfolioRead`. Resident names and units only (RL-4). Contact data is hidden unless the manager grants a time-limited, per-case permission for debt collection.
- **New permissions:** `PeriodClose`, `AdjustmentPost` (prior-period adjustments), `ReconciliationConfirm`, `FinanceRead`, `FinanceExport`.
- **Workspace:** a cross-site close board showing every site's current month, its checklist status and its next deadline.

**Auditor additions**

- **New permissions:** `PeriodRead`, `PeriodReview` (sign off or raise a finding), `PeriodReopenApprove`, `YearAuditSign` (the year's audit report).
- **Workspace:** an inbox with months waiting for review, open reopen requests, expenses waiting for approval and open findings.

**Small sites.** Many sites have only a manager and an auditor. Then the manager closes months, and the auditor still reviews and approves reopening. A site with no auditor is flagged in the year-end pack as "no independent review".

## Period lifecycle

A billing month moves through five states on one path: `DRAFT → OPEN → CLOSED → LOCKED`, with one detour, `CLOSED → REOPENED → CLOSED`. No other transition exists, and each one has exactly one trigger.

```mermaid
stateDiagram-v2
  [*] --> DRAFT
  DRAFT --> OPEN: T1 accrue
  OPEN --> CLOSED: T2 close (C1-C10)
  CLOSED --> CLOSED: T3 auditor review
  CLOSED --> REOPENED: T4 request, T5 auditor approves
  REOPENED --> CLOSED: T6 re-close (C1-C10)
  CLOSED --> LOCKED: T7 year locked (Y4)
  LOCKED --> [*]
```

The only way back from `CLOSED` is through an approved reopen, and nothing leaves `LOCKED`.

**States**

| State | Badge | Meaning | Allowed in this state | Leaves by |
| --- | --- | --- | --- | --- |
| `DRAFT` | Taslak | The month exists, nothing is charged yet. | Edit due date, delete. | Accrual (T1) |
| `OPEN` | Açık | Debts are charged. Day-to-day work happens here. | Everything: accruals, payments, corrections, journal entries. | Close (T2) |
| `CLOSED` | Kapalı | Frozen by a snapshot. Waiting for or past auditor review. | Collection of its debts, late fees, prior-period adjustments, review. | Reopen approval (T5) or year lock (T7) |
| `REOPENED` | Yeniden açıldı | Open again for one approved reason. Its earlier snapshot stays on record. | Same as `OPEN`. Each change is tagged with the reopen request. | Re-close (T6) |
| `LOCKED` | Kilitli | The assembly approved the year. Final. | Collection of its debts, late fees, adjustments in a later month, reading. | Never |

**Review status of a closed month** (a property, not a state): `Awaiting review` → `Reviewed` or `Finding raised` → `Finding resolved`.

**Reopen request states:** `PENDING` → `APPROVED`, `REJECTED` or `WITHDRAWN`. While a request is `PENDING`, the month stays `CLOSED` and shows "Yeniden açma talebi bekliyor".

**Transitions: what each one checks, creates, reports and announces**

| # | Transition | Trigger and actor | Guards | Records created | Reports produced | Warnings and notifications |
| --- | --- | --- | --- | --- | --- | --- |
| T1 | `DRAFT` → `OPEN` | Accrual: manager, or the scheduler on accrual day | No later month is closed. Tariffs and occupancy exist for every unit. | Accrual run. One debt per responsible person per charge. Accrual journal entries. Audit `DUES_PERIOD_OPENED`. | Accrual summary: units, total, skipped units with reasons. | Warning: units with no tariff or no responsible person. Owners and tenants get their new debt notice. |
| T2 | `OPEN` → `CLOSED` | Close: accountant, manager as fallback, or auto-close | Checks C1–C10. Accepted warnings need a reason. | Snapshot v1. Close record: closer, time, accepted warnings. Audit `DUES_PERIOD_CLOSED`. Review task for the auditor. | Closing pack PDF. Monthly statement per unit. | Auditor: "review November". Owners and tenants: statement. Closer: confirmation. |
| T3 | `CLOSED` review | Auditor marks Reviewed or raises a finding | Month is `CLOSED`. | Review record with comment. Finding, if raised. Audit `DUES_PERIOD_REVIEWED`. | Findings appear in the closing pack and the year-end pack. | Finding: closer and manager are notified. |
| T4 | Reopen requested | Accountant or manager | Month is `CLOSED`, not `LOCKED`. No later month closed. No other pending request. Reason of at least 20 characters. | Reopen request `PENDING`. Audit `DUES_PERIOD_REOPEN_REQUESTED`. | Impact preview: figures and units that would change. | Auditor (or the other manager): approval task. Later months: closing blocked (C4). |
| T5 | `CLOSED` → `REOPENED` | Auditor approves. Without an auditor: another manager with step-up, or the only manager on a site with no accountant and no auditor (SM-5, EC-12). | Approver is not the requester, except in the SM-5 single-manager case, which needs step-up and a reason. Request is `PENDING`. | Decision record. Snapshot v1 marked superseded, kept. Audit `DUES_PERIOD_REOPENED`. Fiscal year back to `OPEN` if it was `CLOSED` or `AUDITED` (Y5). | None. | Requester and closer: approved. Rejection: requester, with the reason, month stays `CLOSED`. |
| T6 | `REOPENED` → `CLOSED` | Re-close: accountant or manager fallback | Checks C1–C10, plus a "what changed" note. | Snapshot v2. Close record. Audit `DUES_PERIOD_CLOSED` with version 2. New review task. | Revised closing pack marked "Revize v2" with a v1-to-v2 diff. Revised statements only for units whose figures changed. | Auditor: re-review. Affected owners and tenants: revised statement. |
| T7 | `CLOSED` → `LOCKED` | Only as part of the year lock Y4 | The month's fiscal year goes from `AUDITED` to `LOCKED`. | Year lock record linked to the decisions book entry. Audit `FISCAL_YEAR_LOCKED`. | Final year-end pack, archived and read-only. | Everyone with finance access: year locked. |

An auto-close that fails a guard creates no records except an audit `DUES_PERIOD_CLOSE_BLOCKED` entry with the failing checks, and notifies the closer.

## Close rules

A month can close only when it has ended, every earlier month is closed, and every blocking check passes. A warning can be accepted with a written reason, which goes into the closing pack.

**Checks before closing**

| # | Check | Severity | Why |
| --- | --- | --- | --- |
| C1 | The month has ended in the site's time zone | Blocking | Payments for the month may still arrive. |
| C2 | Every earlier month is `CLOSED` or `LOCKED` | Blocking | Months close in order, so balances carry forward cleanly. |
| C3 | The accrual run finished for every unit with an active occupancy | Blocking | A missing charge cannot be added after close without an adjustment. |
| C4 | No reopen request is pending on an earlier month | Blocking | Closing would make that request impossible to grant. |
| C5 | Bank lines dated in the month are all matched or explicitly parked | Blocking | Collected figures must agree with the bank. |
| C6 | No payment dated in the month is waiting for allocation | Blocking | An unallocated payment changes outstanding balances after close. |
| C7 | No correction or waiver on the month's debts is waiting for approval | Warning | It will post into a later month. |
| C8 | No expense dated in the month is waiting for approval | Warning | It will post into a later month. |
| C9 | No open dispute on the month's debts | Warning | The outcome becomes a later adjustment. |
| C10 | The trial balance balances | Blocking | A closed month must be internally consistent. |

**What a closed month locks**

- New accruals, re-accruals and back-dated accruals for that month.
- Editing or cancelling the month's debts directly.
- Changing the dates or amounts of payments dated in that month.
- Journal entries dated in that month.
- The closing snapshot. It is never rewritten. A re-close after reopening saves a new version next to it.

**What a closed month still allows**

- **Collecting its unpaid debts.** The payment is dated when it arrives, so it belongs to the current month, and it settles the old debt. The closed month shows it under "collected after close".
- **Late fees on its unpaid debts.** They accrue in the month they arise.
- **Corrections as prior-period adjustments.** They are posted in the current open month, refer to the closed month, and need four-eyes approval (see Corrections and reopening).
- **Reading, exporting and reviewing** everything about the month.

**Who closes and when**

- The accountant closes. Without an accountant, the site manager closes.
- **Close-through:** closing month M also closes every earlier open month, oldest first, but only when each one passes its own checks.
- **Auto-close** runs on day N of the next month (default 10) using the same checks. It is on by default in simple mode (SM-3). If a blocking check fails, it does not close. It notifies the closer with the failing checks and tries again daily.
- **Reminders:** 3 days before day N, and daily once the month is overdue.
- **Open-month limit:** at most N open months (default 2). Above that, new accruals still work, but the dashboard shows the site as overdue for closing.

## Corrections and reopening

A mistake in a closed month is fixed by a prior-period adjustment in the current open month. Reopening is reserved for the case where the closed month's own report must be reissued, and it needs the auditor.

**Which path applies**

| Problem in a closed month | Path | Approval | Records created |
| --- | --- | --- | --- |
| CR-1 One debt is wrong (amount, person, expense type) | Correction: credit note or cancel-and-reissue, posted in the open month | Four-eyes | Adjustment linked to the original debt. Reversing journal entries. |
| CR-2 Late fee should be waived or debt written off | Waiver or write-off, dated today | Four-eyes | `ledger_adjustments` row. |
| CR-3 Days were billed to the wrong person after a back-dated move or sale | Responsibility transfer | Four-eyes | Credit note plus new debt, both linked to the closed month. |
| CR-4 Days were never billed | Supplementary charge in the open month | None (system) | New debt linked to the closed month. |
| CR-5 A payment was allocated to the wrong debt or account | Reversal and new payment, dated today | Four-eyes | Reversal plus new payment and allocations. |
| CR-6 The whole month was charged with the wrong tariff, and the published report must be corrected | **Reopen**, fix, re-close | Auditor | Reopen request, decision, snapshot v2, diff report. |
| CR-7 A month in a `LOCKED` year | Correction in the open month only | Four-eyes | Adjustment, listed in the next year-end pack. |

**Reopen rules**

1. RO-1 Newest first: a month can reopen only when no later month is `CLOSED`. The request form shows those later months and offers to request them together, as one request.
2. RO-2 One pending request per site at a time.
3. RO-3 The reason is mandatory and appears in the closing pack, the year-end pack and the month's history.
4. RO-4 A reopened month must be re-closed before any later month can close. The reopen does not expire. The closer gets a daily reminder.
5. RO-5 Re-closing creates a new snapshot version. Earlier versions stay readable, and the history shows the difference.
6. RO-6 The auditor's earlier review no longer applies after a reopen. The month goes back to `Awaiting review`.
7. RO-7 The reopen request shows an impact preview: units whose already-sent statements would change. Above the site's threshold N (default 10 units) the preview warns, requires a written reason and suggests a prior-period adjustment instead. It never blocks the request. On re-close, corrected statements are regenerated and sent to the affected units automatically (T6).

## Fiscal year close

The year close is the control that matters most to a Turkish site: the ordinary general assembly approves the year's accounts, releases the managers (ibra) and adopts the next budget (KMK). The month close exists to make the year close easy. A site that never closes months still closes its year, because the year close wizard closes all open months in one step (CL-4).

**Month and year, tracked together**

|  | Month close | Year close |
| --- | --- | --- |
| Purpose | Operational control: freeze each month, send statements, catch mistakes early | Legal control: the accounts the assembly approves |
| Cadence | Monthly, manual or auto-close, optional for small sites | Once a year, mandatory |
| Output | Closing pack, monthly statements | Year-end pack, audit report, final statements |
| Reviewer | Auditor, monthly review (recommended) | Auditor, signed audit report (required) |
| Final state | `CLOSED`, can reopen with approval | `LOCKED` after the assembly, never reopens |

Every month shows its year's state, and every year shows its 12 months with their states and review status (FY-6).

```mermaid
stateDiagram-v2
  [*] --> OPEN
  OPEN --> CLOSING: Y1 fiscal year ends
  CLOSING --> CLOSED: Y2 year close (YC1-YC6)
  CLOSED --> AUDITED: Y3 audit report signed
  AUDITED --> LOCKED: Y4 assembly approves (ibra)
  AUDITED --> AUDITED: Y6 assembly rejects
  CLOSED --> OPEN: Y5 a month is reopened
  AUDITED --> OPEN: Y5 a month is reopened
  LOCKED --> [*]
```

Y1 starts automatically when the year ends; every later step needs a named person: the accountant closes, the auditor signs, the manager records the assembly.

**Fiscal year states**

| State | Badge | Meaning | Leaves by |
| --- | --- | --- | --- |
| `OPEN` | Açık | The year is running. | Y1 when the fiscal year ends |
| `CLOSING` | Yıl sonu kapanışı | The year has ended. Months are being closed and checked. | Y2 |
| `CLOSED` | Yıl kapandı | All months closed. Year snapshot and year-end pack generated. Waiting for the audit. | Y3, or Y5 if a month reopens |
| `AUDITED` | Denetlendi | The auditor signed the audit report. Waiting for the assembly. | Y4, Y6, or Y5 if a month reopens |
| `LOCKED` | Kilitli | The assembly approved the accounts. Final. | Never |

**Year transitions: what each one checks, creates, reports and announces**

| # | Transition | Trigger and actor | Guards | Records created | Reports produced | Warnings and notifications |
| --- | --- | --- | --- | --- | --- | --- |
| Y1 | `OPEN` → `CLOSING` | Automatic, the day after the fiscal year ends; a missed run is caught up later, also for a year a reopen (Y5) returned to `OPEN` | None | Year-end task. Audit `FISCAL_YEAR_CLOSING_STARTED`. | Year-end checklist with YC1–YC6 status. | Accountant and manager: "2026 yıl sonu: 3 ay açık, genel kurul tarihi …" |
| Y2 | `CLOSING` → `CLOSED` | Year close wizard: accountant, manager as fallback | YC1–YC6 | Year snapshot v1: income, expense, per-unit balances, debtor list, reserve and project balances. Audit `FISCAL_YEAR_CLOSED`. Audit task. | Year-end pack, marked "Denetim için taslak". | Auditor: "2026 hesapları denetime hazır". Manager: confirmation. |
| Y3 | `CLOSED` → `AUDITED` | Auditor signs the audit report. Without an auditor: manager records "no independent review" (RL-3). | No open finding marked blocking by the auditor | Audit report with findings and signature. Audit `FISCAL_YEAR_AUDITED`. | Audit report PDF, added to the pack. | Manager and accountant: report signed. Manager: "genel kurul daveti hazırlanabilir". |
| Y4 | `AUDITED` → `LOCKED` | Manager records the assembly's approval from the decisions book, with ibra, elections and budget (TM-5) | Assembly decision with date and vote result. Year is `AUDITED`. | Year lock, linked to the decision. New term and role assignments (TM-2). Handover record (TM-6). All 12 months become `LOCKED`. Audit `FISCAL_YEAR_LOCKED`. | Final year-end pack, archived and read-only. Final per-unit year statements. | All owners: final statement and pack. Finance roles: year locked. |
| Y5 | `CLOSED` or `AUDITED` → `OPEN` | Automatic, when a month of the year is reopened (T5) | Year is not `LOCKED` | Year snapshot and audit signature marked void, kept. Audit `FISCAL_YEAR_REOPENED`. | None. | Auditor and accountant: "2026 yeniden açıldı: Kasım düzeltmesi". |
| Y6 | Assembly rejects the accounts | Manager records the rejection from the decisions book | Year is `AUDITED` | Rejection decision. Year stays `AUDITED`, flagged "Genel kurul onaylamadı". Audit `FISCAL_YEAR_REJECTED`. | None. | Manager, accountant, auditor. The next step is a reopen (Y5) or adjustments, then a new assembly. |

**Checks before closing a year**

| # | Check | Severity |
| --- | --- | --- |
| YC1 | Every month of the year is `CLOSED`. The wizard offers to close the open ones (C1–C10 apply to each). | Blocking |
| YC2 | No reopen request is pending for a month of the year. | Blocking |
| YC3 | The year-end bank balance in the ledger equals the bank statement balance for every site account. | Blocking |
| YC4 | Reserve fund and capital project balances agree with the ledger. | Blocking |
| YC5 | Every review interval of the year has an auditor review and no finding is open. The interval is a site setting (RL-6): quarterly by default (KMK 41: every 3 months unless the plan says otherwise), monthly recommended. Each missing review is listed as a finding in the year-end pack. It warns and never blocks, because only the auditor can clear it. | Warning, reason required |
| YC6 | The next year's operating budget (işletme projesi) exists: draft, interim, approved or final. A rejected or superseded budget does not count. | Warning |

**How YC4 ties out (#1113).** The ledger has no account per project and no separate reserve register, so both sides are derived:

- Reserve fund: the balance of account 549 at the year end equals what the reserve allocation, reserve use and opening entries add up to, and is not negative.
- Each active capital project: the collected and paid-out figures of the project record equal what was paid on its installment dues and the contractor payments the ledger posts.
- Capital expenditure (770.90) holds nothing that belongs to no project.
- The trial balance is balanced.

Each difference is named in the check. Project records are cumulative, so they are compared as of the close. Projects with the same title are compared together, and cancelled dues count on neither side.

A month closed before contractor payments were loaded at startup, or a payment recorded with a date in an already closed month, is missing from that month's captured journal. YC4 names it as a payment missing from the ledger. To clear it, reopen that month and close it again.

**Current implementation limits (PR #1124).** YC3 needs a year-end statement balance for every bank account held at the year end, but the ledger keeps one bank balance for the whole site. YC3 therefore compares the sum of the statements with that balance: opposite differences between accounts cancel out, and a mismatch names every one of those accounts. A reconciliation run for one account likewise compares its lines with the whole site's ledger movement. YC3 checks the accounts held at the end of the year-end date: an account replaced after it still takes its year-end statement, and the account that replaced it is first checked the following year (decided for #1128). The date an account is held from is the date it was entered in SitePulse, not the date the bank opened it: a site that enters its first account after the year end has no bank check for that year, even with a nonzero ledger bank balance. The app can configure only one active account per site, so the sum equals that account's balance today; a per-account ledger balance, needed once a second account can exist, stays tracked in #1128.

**Year-end pack (genel kurul dosyası)**

1. Income and expense report for the year, built from the year snapshot.
2. Per-unit statement: opening balance, accrued, paid, late fees, adjustments, closing balance.
3. Debtor list with ageing, ready for collection decisions.
4. Reserve fund and capital project balances.
5. Every prior-period adjustment, responsibility transfer and reopen, with reasons and approvers.
6. The auditor's report and findings, or the "no independent review" flag.
7. The next year's operating budget draft, from the existing budget feature.
8. Month-by-month close history: close date, closer, versions, review status.

**Fiscal year definition.** Calendar year by default. A site whose management plan (yönetim planı) sets another year picks its first month in settings; later changes are allowed only at a fiscal year boundary. Before any billing period exists, the setting is still in setup and can be changed freely. Once a billing period exists, its current fiscal year is treated as active even before Y1 has persisted a year row, so a change must use the boundary flow. Fiscal years are named for the calendar year in which they end. If the start month changes at a year boundary, the interval from that boundary to the next configured start month is the first short year. The settings transaction serializes with Y1: it first starts Y1 for the year ending under the old setting, then saves the new month and effective start date. That ending year may be `OPEN` or `CLOSING` only when it is the year due today; another active year still blocks the change. A change is refused when the first year under the new month would end in the same calendar year as the year ending today: both years would carry the same number, so the short year could never be stored. Changing from April to January at the April boundary is such a case. An effective start date whose first year number is already stored can never be consumed; the scheduler clears it so later years are not blocked.

**Opening balances.** Unpaid debts are never moved or re-created at year end. They stay attached to their original month, so ageing and late fees stay correct. The new year's statement shows them as the opening balance (FY-4).

## Management term and handover

The manager is re-appointed every year at the legal annual meeting (KMK 34: "Yönetici her yıl kat malikleri kurulunun kanuni yıllık toplantısında yeniden atanır; eski yönetici tekrar atanabilir"), so the fiscal year is the management's term. The year close is the outgoing management's final account: the assembly approves it, releases them (ibra), elects the next management and adopts the next budget. SitePulse therefore treats the year close and the handover as one event.

**What the law fixes** (634 sayılı KMK, consolidated text including Law 7579 of 7 May 2026)

| Article | Rule | Effect in SitePulse |
| --- | --- | --- |
| KMK 29 | The owners' assembly meets at least once a year at the time in the management plan, otherwise in the first month of each calendar year. In a toplu yapı the councils meet at least once every two years, otherwise in the first month of the second calendar year. | Default year = calendar year, assembly in January (FY-7, TM-13). Term length is a site setting: 1 year, or up to 2 years for a toplu yapı whose plan says so (TM-12). |
| KMK 30 | Quorum: more than half of owners by number and land share. A failed first meeting is followed by a second within 15 days, decided by simple majority of those present. | Y4 and Y6 record which meeting decided (first or second). |
| KMK 34 | The manager is re-appointed every year at the legal annual meeting and can be re-appointed. Without an appointment, the magistrates' court (sulh mahkemesi) appoints one, who cannot be replaced for 6 months. | TM-2, TM-7, TM-10. A court-appointed manager is recorded with the court decision and a 6-month lock. |
| KMK 36 | The decision book must be closed at a notary within one month after each calendar year ends. | Year-end checklist item and reminder in January. |
| KMK 37 (Law 7579) | The operating budget (işletme projesi) is approved by the assembly. Without one, the manager makes a provisional budget, which must be decided within at most 3 months. With an existing budget, the provisional amount may not exceed the current amount increased by the official revaluation rate (VUK mük. 298) from the start of the calendar year. | TM-11: dues continuity, provisional budget cap, 3-month deadline. |
| KMK 39 | The manager gives account of income and expenses at the times in the plan, otherwise in the first month of each calendar year. | The year-end pack is that account. |
| KMK 41 | Accounts are audited every 3 months unless the plan sets another time. The auditor (or 3-person board) reports to the assembly at plan times, otherwise in the first month of each calendar year. No term length is fixed for the auditor. | Auditor review is at least quarterly (YC5). The audit report (Y3) is due before the January assembly. |

**Term rules**

| ID | Rule |
| --- | --- |
| TM-1 | Every fiscal year records its accountable management: the manager(s) and auditor(s) in office during that year, each with a date range. |
| TM-2 | Manager and auditor roles are time-bound. A role starts on its election date and ends on the next election, both taken from the assembly record. Access changes on those dates, never by hand. |
| TM-3 | The outgoing manager stays responsible for closing their year. Until the year is `LOCKED`, they keep read access and year-close access to that year only, even after the new manager starts. |
| TM-4 | The audit report for a year is signed by the auditor in office for that year. A newly elected auditor cannot sign the previous year. So an outgoing auditor keeps access to that year, and no other, until it is `LOCKED`. |
| TM-5 | The assembly record (Y4 and Y6) captures: approval or rejection of the accounts, ibra per manager, election of the manager and auditor with term dates, and the adopted budget and dues for the new year. A site with no recorded management term records ibra for the managers in office. |
| TM-6 | Y4 generates the handover pack (devir teslim tutanağı): bank and cash balances at the handover date, open debts by unit, advances, pending corrections, disputes, collection cases, payment plans, expenses awaiting approval, and documents. Outgoing and incoming managers each acknowledge it in the app. The handover is recorded with the election: its cash, bank, debt and advance figures are the books on the election date, even when the decision is entered later; the lists of open work are what is open when it is recorded. The outgoing manager keeps access to the handover alone until they have acknowledged it (TM-3): they read only the handovers that name them, and an auditor out of office reads none (TM-4). Advances per unit are worked out from the receipts and offsets up to the handover date. Offsets carry no date, so an advance used after the handover date against a debt due on or before it still lowers that unit's advance, as in the year snapshot. A manager named on both sides acknowledges once for both. A site with no manager before the election has only the incoming side. An election that names no manager (an auditor alone) produces no handover. |
| TM-7 | Re-election of the same person still produces the handover pack and a new term. Access does not change. |
| TM-8 | A mid-term change (resignation, or removal by an extraordinary assembly) creates an interim handover with a snapshot at the change date. It does not close the year. The year then lists two managers with their date ranges, and the year-end pack splits figures by manager: a ninth part lists each stretch of the year with the same managers in office (joint managers share a row), with its dates, income and expense. It appears only in a year in which the managers in office changed: a re-election or managers serving together is not a change. |
| TM-9 | When the assembly refuses ibra (Y6), the outgoing manager is not released. The new management still takes over operations. The year stays `AUDITED` and flagged, and its pack and findings stay available for any legal steps outside SitePulse. |
| TM-10 | If no valid assembly is held, the outgoing management stays in office in SitePulse, and the manager and auditor see a daily "Genel kurul yapılmadı" warning. |
| TM-11 | Until the assembly approves a new budget, dues accrue under a provisional budget (KMK 37). Its amount may not exceed the current budget increased by the official revaluation rate from 1 January; SitePulse refuses a higher provisional amount. The provisional budget shows a 3-month deadline for the assembly decision. The approved budget applies from the month the decision names; earlier months are corrected only if the decision says so, through adjustments in the open month. A draft or provisional budget can be adopted with the assembly record. Months from the named month that already accrued on another amount are adjusted: a higher amount is a new charge in the open month, a lower one a credit note, and an amount paid above the new dues becomes an advance. The replaced provisional budget stays the basis for due dates before the new one applies. Adoption is refused when that year already has an approved budget, or while the current month is closed (RC-3). |
| TM-12 | Term length is a site setting taken from the management plan: 1 year by default (KMK 34), up to 2 years for a toplu yapı whose councils meet every two years (KMK 29), with representatives and managers appointed under KMK 70. The fiscal year stays one year; a 2-year term covers two fiscal years, each closed and audited, and the assembly approves both. |
| TM-13 | The assembly deadline defaults to the KMK rule: the first month after the fiscal year ends, or of the second year for a toplu yapı (KMK 29). A manager can override it with the month the management plan sets, citing the plan article; the legal default applies until they do. Escalation warnings (the second meeting under KMK 29 and 30, the 3-month provisional budget deadline under KMK 37) count from whichever date applies. The provisional budget's three months start on its issue date (KMK 37). Warnings show in the deadline month, for 15 days after a missed deadline (second meeting), and from 30 days before the provisional budget deadline. |

**Year-end calendar** (default: calendar year, assembly in the first month after it when the management plan names no month)

1. **31 December:** the year ends; Y1 moves it to `CLOSING`, and the year-end checklist appears.
2. **Early January:** December closes on the auto-close day; any other open months are closed through the year wizard. By 31 January the decision book must be closed at a notary (KMK 36); the year checklist tracks it.
3. **Year close (Y2):** the outgoing accountant or manager closes the year; the year-end pack is drafted.
4. **Audit (Y3):** the outgoing auditor signs the audit report.
5. **Invitation:** the assembly invitation goes out with the pack, the audit report and the budget draft, naming a second meeting date at least 7 days later in case there is no quorum (KMK 29, 30).
6. **Assembly (Y4 or Y6):** accounts, ibra, elections and budget are recorded; on approval, the year and its months become `LOCKED`.
7. **Handover:** the handover pack is generated and acknowledged; roles switch on the recorded term dates; the new budget drives accruals from the month the decision names.

The manager's dashboard shows the term ("Yönetim dönemi: Oca 2026 – Oca 2027"), the next step in this calendar and the days left to the assembly.

## Permissions

Every action on a period has one role that does it and, where money changes, a different role that approves it. "Fallback" means the manager does it only when the site has no accountant.

| Action | Site manager | Accountant | Auditor | Owner |
| --- | --- | --- | --- | --- |
| See periods, states, checklist, snapshots | Yes | Yes | Yes | Own unit's statement only |
| Run the monthly accrual | Yes | No | No | No |
| Record and allocate a payment | Yes | No | No | Pays online |
| Match bank lines | Yes | Yes | No | No |
| Request a correction | Yes | Yes | No | Opens a dispute |
| Request a waiver/write-off | Fallback | Yes | No | Opens a dispute |
| Request a bulk tariff correction (`FinanceManage`) | Yes | No | No | No |
| Approve a correction or waiver | Yes, not their own | Yes, not their own | No | No |
| Post a prior-period adjustment | Fallback | Yes | No | No |
| Close a month | Fallback | Yes | No | No |
| Accept a warning when closing | Fallback, with reason | Yes, with reason | No | No |
| Review a closed month and raise findings | No | No | Yes | No |
| Request a reopen | Yes | Yes | No | No |
| Approve a reopen | No | No | Yes. Without an auditor: another manager with step-up; with one manager, the manager approves the accountant's request (EC-17) or self-approves when there is no accountant (SM-5) | No |
| Close a year (generates the year-end pack) | Fallback | Yes | No | No |
| Sign the audit report | No | No | Yes | No |
| Record the assembly approval (locks the year) | Yes | No | No | No |
| Change auto-close and open-month limit | Yes | Yes | No | No |
| Switch site mode (simple or standard) | Yes | No | No | No |
| Self-approve a correction, responsibility transfer, waiver, or payment reassignment (one manager, no accountant, SM-5) | Yes, with step-up and reason | No | No | No |
| Self-approve a reopen (one manager, no accountant and no auditor, SM-5, EC-12) | Yes, with step-up and reason | No | No | No |

## UX per role

Every month always shows three things: its state, the one next action, and who owns it. Every unavailable action stays visible, disabled, with the rule that blocks it. Refusal wording comes from the Refusal messages table (RC-1–RC-10), and simple-mode presentation from the Site modes table.

**Period timeline (all finance roles)**

- One row per month, newest first, each with a state badge: `Taslak`, `Açık`, `Kapalı`, `Yeniden açıldı`, `Kilitli`.
- A next-action line on every row, for example "Kapatmaya hazır · Muhasebeci", "2 engel var", "Denetçi incelemesi bekleniyor", "Yeniden açma talebi bekliyor".
- Months grouped under their year. The year header shows the year state, "9/12 ay kapalı", the next year step, its owner and the assembly deadline.

**Year page and year close wizard (UX-9)**

- **Year page:** the 12-month strip with each month's state and review status, the year state, YC1–YC6 status, the year-end pack, the audit report and the assembly decision once recorded.
- **Year close wizard:** 1. checks YC1–YC6, with "close the remaining months now" for YC1; 2. preview of the year-end pack; 3. warnings with reasons; 4. confirm: "2026 kapanacak ve denetime gönderilecek."; 5. result: the pack and the auditor's task.
- **Dashboard card for the manager:** the year's state and the next step until the year is `LOCKED`, for example "2026: denetim bekleniyor · genel kurul 31 Ocak".

**Close wizard (accountant, or manager as fallback)**

1. **Checklist:** each of C1–C10 with pass, warning or block, and a link to the screen that fixes it.
2. **Preview:** the closing figures exactly as they will be frozen, plus the per-unit table.
3. **Warnings:** each accepted warning needs a reason.
4. **Confirm:** a plain sentence: "Kasım 2026 kilitlenecek. Bu aya yeni tahakkuk yapılamaz; düzeltmeler sonraki açık aya düzeltme kaydı olarak girer."
5. **Result:** the closing pack PDF, and confirmation of who was notified.

**Closed month page (everyone with access)**

- **Closing record:** the frozen snapshot, version, closer and time. Never mixed with live numbers.
- **Since close:** collected after close, late fees, adjustments that refer to this month. Each line links to its source record.
- **Review:** the auditor's sign-off or findings.
- **History:** close, reopen request, approval, re-close, with snapshot diffs between versions.

**Auditor inbox**

- Months to review, oldest first, with a one-click "Reviewed" or "Raise finding".
- Reopen requests with the reason, the affected months and the figures that would change.
- Large expenses waiting for approval (existing), and the year-end audit report to sign.

**Accountant board**

- One row per assigned site: current open month, checklist status, auto-close date, days overdue.
- Filters: blocked, ready to close, waiting for auditor.

**Manager and owners**

- Payment and debt screens show the month's state next to every debt. Actions that a closed month forbids appear disabled, with the reason and the allowed alternative, for example "Bu ay kapalı. Düzeltme talebi açın.".
- Owners get the monthly statement after close and see each debt's month on their own statement.

**Notifications**

| Event | Who is notified |
| --- | --- |
| Close deadline in 3 days, or overdue | Closer |
| Auto-close failed, with the failing checks | Closer, manager |
| Month closed | Auditor (to review), owners (statement) |
| Finding raised | Closer, manager |
| Reopen requested | Auditor, or the other manager |
| Reopen approved | Requester, closer |
| Reopen rejected | Requester |

Year notifications follow the Y1–Y6 table under Fiscal year close (`Y2` year-closed carries the year-end pack ready notice to Auditor and manager); together the two tables are the complete list (NT-1).

## Usability and simple mode

The period rules must not make daily work harder. Most of them bind one person, whoever closes the books, once a month and once a year. Everyone else should be able to use SitePulse without knowing which months are closed.

**Who feels the rules**

| Role | Unchanged | New effort | Risk if done badly |
| --- | --- | --- | --- |
| Site manager | Recording payments for any debt, including closed months' debts (CL-2). Monthly accrual. | Back-dated entries are refused with a fix. On a simple-mode site: one year close a year, and acting on the rare blocked auto-close. | Refusals that only say "period closed". Being stuck on four-eyes with no second person. |
| Accountant | Bank matching. | The close wizard each month and the year wizard. | Ten checks that feel bureaucratic when most pass. |
| Auditor | Expense approval. | Reviewing closed months, approving reopening, signing the audit report. | An inbox that grows without limit. |
| Owners and tenants | Paying. | None. They gain a statement after each close. | Revised statements without explanation. |

**Site modes**

Every site runs in one of two modes. The mode changes defaults and presentation only. The accounting rules (locks, checks, correction paths, the year lifecycle) are the same in both, so a site can switch at any time without migrating data.

| | Simple mode | Standard mode |
| --- | --- | --- |
| Default for | Sites without an accountant | Sites with an accountant assigned |
| Monthly close | Auto-close on (day 10). Nobody acts unless it is blocked. | Accountant runs the close wizard; auto-close optional. |
| Warnings C7 and C8 at auto-close | Accepted with a system reason ("posts into the next open month"), printed in the closing pack. | Never accepted automatically (CL-5). |
| Main period screen | The year card on the dashboard and the year page. Months appear as a 12-month strip inside it. | The period timeline and the accountant board. |
| State labels | Three: `Açık`, `Kapalı`, `Kilitli`. `DRAFT` is hidden; `REOPENED` shows as `Düzeltiliyor`. | All five states. |
| Close wizard | Shows only failing and warning checks; passed checks are collapsed into one line. | All checks, with passed ones collapsed by default. |
| Four-eyes with one manager | The manager approves their own correction or waiver with step-up authentication and a reason, flagged in the year-end pack. A reopen still needs the auditor; only a site with no auditor self-approves it (SM-5, EC-12). | A second manager or the accountant approves. |

**Simple mode rules**

| ID | Rule |
| --- | --- |
| SM-1 | A site is in simple mode while it has no accountant assigned, and switches to standard mode when one is assigned. The manager can switch manually either way at any time. Each switch writes audit `SITE_MODE_CHANGED`. |
| SM-2 | The mode never changes a lock, a check result, a correction path or a year transition. It only changes the defaults and presentation listed in the Site modes table. |
| SM-3 | In simple mode auto-close is on by default, and at auto-close C7 and C8 warnings are accepted with the system reason (`"Basit mod otomatik kapanışı: sistem tarafından kabul edildi."`), which the closing pack prints. C9 and every blocking check still stop the close. |
| SM-4 | In simple mode the manager-facing state labels are `Açık`, `Kapalı`, `Kilitli`, with `Düzeltiliyor` for `REOPENED` and `DRAFT` hidden. The underlying states and audit events are unchanged. |
| SM-5 | On a site with exactly one active manager and no accountant, the manager may approve their own correction (including responsibility transfers), waiver/write-off, or payment reassignment with step-up authentication and a written reason. Responsibility transfers use the correction workflow (`EC-7`, `EC-8`) and payment reassignments require `PaymentReverse` (held only by managers), so excluding them would block single-manager sites. Missing step-up on self-approval returns `403 STEP_UP_REQUIRED` (distinct from `409 Conflict` for four-eyes on payment reassignments); `payment_reassignments` currently live in memory, so their `self_approved` flag is in-memory until DB persistence is added. A reopen request can be self-approved only when the site also has no auditor (EC-12); with an auditor, only the auditor approves a reopen. Every self-approval is listed in part 5 of the year-end pack tagged "[kendi onayı]" (self-approved). Part 8 prints the review status of each month as a Turkish label, never a raw status code. |

**Upgrade note for SM-3 (migration V77).** Existing sites with no accountant whose close policy was
never saved as on now close the previous month automatically on the close day, after the reminder sent
three days earlier. This includes a site that turned auto-close on and then off again before the
upgrade. Tell their managers when you deploy, and list them once after the migration with:

```sql
SELECT id, name FROM sites
WHERE deleted_at IS NULL AND site_mode = 'SIMPLE' AND NOT auto_close_chosen;
```

A manager keeps automatic closing off with the switch on the billing period page.

**Friction budget**

Each issue's "Done when" must keep within these limits. A design that exceeds one is changed before it ships, not documented as an exception.

| ID | Limit |
| --- | --- |
| FB-1 | A simple-mode manager's routine month needs no period action. Only a blocked auto-close asks for one. |
| FB-2 | A standard-mode month close takes one wizard session; when every check passes, at most 3 taps from the dashboard to confirmation. |
| FB-3 | Every refusal caused by a period rule offers the allowed alternative, reachable in at most 2 taps, prefilled with the refused input. |
| FB-4 | A year close, including closing any remaining months, fits in one wizard session. |
| FB-5 | The auditor reviews a clean closed month in one tap from the inbox. |
| FB-6 | Users never need to read a state name to know what to do: every month and year shows its next action and its owner (UX-1). |

**Refusal messages**

Each refusal is written once, here, and used by the backend error code and the Flutter message. Developers do not invent new wording; a new refusal is added to this table first.

| ID | Situation | Rule | Message (Turkish UI) | Offered alternative |
| --- | --- | --- | --- | --- |
| RC-1 | Payment dated in a closed month | CL-1 | "Kasım 2026 kapalı. Ödeme bugünün tarihiyle, valör tarihi 28 Kasım olarak kaydedilecek; borcu yine kapatır." | Record today with the value date, prefilled. |
| RC-2 | Expense dated in a closed month | CL-1 | "Kasım 2026 kapalı. Gider açık aya, Kasım'a ait olarak kaydedilebilir." | Post in the open month with a reference to November. |
| RC-3 | Accrual or re-accrual for a closed month | CL-1 | "Kasım 2026 kapalı. Eksik borç ek tahakkuk olarak açık aya eklenir." | Supplementary charge (CR-4). |
| RC-4 | Editing or cancelling a closed month's debt | CL-1 | "Bu borç kapalı bir aya ait. Düzeltme talebi açın; onaylanınca açık aya düzeltme kaydı girer." | Correction request (CR-1, CR-2). |
| RC-5 | Move-out or sale dated in a closed month | CL-1, RT-1 | "Taşınma tarihi kapalı Kasım ayına düşüyor. Sorumluluk devri ile Kasım borçları doğru kişiye aktarılacak." | Responsibility transfer (CR-3), prefilled with the dates. |
| RC-6 | Changing a payment dated in a closed month | CL-1, PY-2 | "Bu ödeme kapalı bir aya ait. Ters kayıt ve bugünün tarihiyle yeni ödeme oluşturulabilir." | Reversal and new payment (CR-5). |
| RC-7 | Reopen when a later month is closed | RO-1 | "Kasım'ı açmak için önce Aralık açılmalı. İkisini tek talepte isteyebilirsiniz." | Request both months together. |
| RC-8 | Reopen in a locked year | FY-5 | "2025 kilitli; genel kurul onayladı. Düzeltme açık aya düzeltme kaydı olarak girer ve sonraki yıl sonu dosyasında listelenir." | Adjustment (CR-7). |
| RC-9 | Close when an earlier month is open | C2 | "Önce Ekim kapanmalı. İkisini birlikte kapatabilirsiniz." | Close-through (CL-4). |
| RC-10 | Close blocked by a failing check | C1–C10 | "{n} engel var: {checks}." Each check links to its fix screen. | The fix screen for each failing check. |

**Usability tests before release**

| ID | Rule |
| --- | --- |
| UT-1 | Before Slice 2 is released, at least three managers of small sites (no accountant) and one accountant run two tasks on a staging site, both built in Slices 1 and 2: record a late cash payment for a closed month (RC-1); resolve a blocked auto-close and close the month through the wizard. |
| UT-2 | Pass: each participant finishes each task without help, within the friction budget. A failed task becomes an issue against the rule or screen that caused it, and the slice under test waits for it. |
| UT-3 | Before Slice 3 is released, the same group closes a year through to the recorded assembly approval. UT-2 applies. |
| UT-4 | Before Slice 6 is released, the same group reports a move-out that happened in a closed month and completes the responsibility transfer (RC-5). UT-2 applies. |

The sessions run from a documented kit: [USABILITY_TEST_PROTOCOL.md](../testing/USABILITY_TEST_PROTOCOL.md) names the participants, the starting state, the task scripts, the pass rule and the finding workflow.

## Edge cases

Each case has exactly one outcome. Where the user is refused, the message names the rule and the allowed alternative.

| Case | Outcome |
| --- | --- |
| EC-1 Bank line arrives today with a value date in a closed month | Recorded today. Value date kept as a reference. Allocated by the normal order, so it can settle the closed month's debt. |
| EC-2 Manager enters a cash payment back-dated into a closed month | Refused with RC-1; the payment is offered with today's date and the value date kept. |
| EC-3 Payment from a closed month is reversed | Reversal dated today. Debts it settled reopen. The closed month's "since close" figure drops. Snapshot unchanged. |
| EC-4 Accrual is run for a closed month | Refused with the month's state and a link to create the missing days as a supplementary charge in the open month (CR-4). |
| EC-5 Accrual is run for a month earlier than a closed month | Refused. Missing charges for earlier months go in as adjustments. |
| EC-6 Wrong tariff was used for a whole closed month | Bulk correction: credit notes plus re-issued debts, posted in the current month, four-eyes. Reopen only if the auditor asks for it. |
| EC-7 Tenant move-in back-dated into a closed month | Responsibility transfer, as defined above. |
| EC-8 Sale recorded late, transfer date in a closed month | The seller keeps closed-month debts. Capital installments accrued after the transfer date and billed to the seller move to the buyer by responsibility transfer, unless a seller-pays override was approved. |
| EC-9 Reopen requested while a later month is closed | A single-month request is refused with RC-7. The form offers one request covering that month and every later closed month. |
| EC-10 Someone tries to close a later month while a reopen request is pending on an earlier one | Refused by check C4. |
| EC-11 Reopen requested on a month in a `LOCKED` year | Refused. Only a prior-period adjustment is possible. |
| EC-12 Site has one manager, no accountant and no auditor | The manager closes. The manager self-approves a reopen with step-up authentication and a reason (SM-5); it is recorded as self-approved and listed in the year-end pack. |
| EC-17 Site has one manager and an accountant, but no auditor | The accountant raises reopen requests and the manager approves them with step-up authentication. The manager cannot raise and approve the same request. |
| EC-13 Auto-close day arrives with a blocking check | Month stays open. Closer is notified daily until resolved. |
| EC-14 A reopened month is not re-closed | It counts as open for the open-month limit and blocks closing later months. Daily reminder to the closer. |
| EC-15 Late fee policy changes after a month closed | Applies from the change date only. Closed snapshots are never recalculated. |
| EC-16 Unit is deleted or merged | Refused while it has debts in any month that is not `LOCKED`. |

## Rule catalogue

Every rule in this document has one ID. Issues and Gherkin scenarios cite these IDs; a rule changes here first.

**IDs defined in earlier sections**

| IDs | Area | Defined in |
| --- | --- | --- |
| T1–T7 | Month transitions: trigger, guards, records, reports, notifications | Period lifecycle |
| Y1–Y6 | Fiscal year transitions | Fiscal year close |
| C1–C10 | Checks before closing a month | Close rules |
| YC1–YC6 | Checks before closing a year | Fiscal year close |
| DP-1–DP-7 | Debt and payment rules | Debts and payments in a period |
| OC-1–OC-7 | Occupancy and sale events | Moves, tenancy and sale |
| CR-1–CR-7 | Correction paths | Corrections and reopening |
| RO-1–RO-7 | Reopen rules | Corrections and reopening |
| EC-1–EC-17 | Edge cases | Edge cases |
| SM-1–SM-5 | Simple mode | Usability and simple mode |
| FB-1–FB-6 | Friction budget | Usability and simple mode |
| RC-1–RC-10 | Refusal messages | Usability and simple mode |
| UT-1–UT-4 | Usability tests | Usability and simple mode |

TM-1–TM-13 (management term and handover) are defined in the Management term and handover section.

**IDs defined here**

| ID | Rule |
| --- | --- |
| LC-1 | A billing month has exactly the states `DRAFT`, `OPEN`, `CLOSED`, `REOPENED`, `LOCKED`. Any transition other than T1–T7 is refused. |
| LC-2 | Review status (`Awaiting review`, `Reviewed`, `Finding raised`, `Finding resolved`) is a property of a `CLOSED` month, not a state. |
| LC-3 | A reopen request has the states `PENDING`, `APPROVED`, `REJECTED`, `WITHDRAWN`. Only the requester withdraws. |
| LC-4 | A failed close, manual or automatic, writes only `DUES_PERIOD_CLOSE_BLOCKED` with the failing checks. |
| CL-1 | A closed month locks: accruals, direct edits of its debts, payment dates and amounts inside it, journal entries dated in it, and its snapshot. |
| CL-2 | A closed month allows: collection of its debts, late fees on them, prior-period adjustments that refer to it, reading and export. |
| CL-3 | The accountant closes. Without an accountant, the site manager closes. |
| CL-4 | Close-through closes every earlier open month oldest first, and stops at the first month that fails a check. |
| CL-5 | Auto-close runs on day N of the next month in the site's time zone, uses C1–C10, and retries daily. It never accepts warnings, except C7 and C8 in simple mode (SM-3). |
| CL-6 | Reminders go 3 days before day N and daily once a month is overdue. |
| CL-7 | Above N open months, the site is shown as overdue for closing. Accruals keep working. |
| CL-8 | An accepted warning needs a reason. The reason is printed in the closing pack. |
| DP-8 | A closed month shows frozen figures and live "since close" figures side by side, never mixed. |
| RS-1 | Operational dues are owed by the occupant for their days. Vacant days are owed by the owner. |
| RS-2 | Capital installments are owed by the owner on record on the accrual day, unless an approved seller-pays override applies. |
| RS-3 | Late fees follow their debt. |
| RS-4 | KMK 22 joint liability lets the site collect the owner's debt from the tenant, capped at unpaid rent. It creates no debt. |
| LV-1 | At move-out or sale the leaver sees an exit statement. It moves nothing. |
| LV-2 | A leaver's open debt stays with the leaver. |
| LV-3 | A leaver's advance is refunded or transferred with four-eyes approval. |
| PY-1 | A payment is recorded for one debtor account, whoever sent it. |
| PY-2 | Moving a payment to another account is a reversal and a new payment, dated today. |
| RT-1 | Responsibility transfer: four-eyes; credit and new debt in the open month, both linked to the closed month; paid parts go to the original debtor's advance. |
| FY-1 | A fiscal year has the states `OPEN`, `CLOSING`, `CLOSED`, `AUDITED`, `LOCKED`. Any transition other than Y1–Y6 is refused. |
| FY-2 | Reopening a month of a year that is `CLOSED` or `AUDITED` returns the year to `OPEN` (Y5) and voids its pack and audit signature. The scheduler moves an ended year back to `CLOSING` on its next run (Y1), reopened years included. A year in `CLOSING` stays `CLOSING`; YC1 fails until the month is re-closed. A `LOCKED` year refuses the reopen (FY-5). |
| FY-3 | The year-end pack holds the parts listed under Fiscal year close. |
| FY-4 | Unpaid debts are never moved at year end. They appear as the new year's opening balance. |
| FY-5 | `LOCKED` is final. Corrections to a locked year are adjustments in an open month. |
| FY-6 | Month and year are tracked together: every month shows its year's state, and the year shows all 12 months. |
| FY-7 | The fiscal year is the calendar year by default. A site can set another start month at setup. An existing setting can change at a year boundary when no other year is `OPEN` or `CLOSING`; the ending year is atomically transitioned to `CLOSING` under the old setting before the change. The first year after a change is a short year. A change is refused when that first year would end in the same calendar year as the year ending today, because a fiscal year is named for the calendar year in which it ends and the number would already be stored; an effective start that no stored year can consume is cleared by the scheduler. The fiscal year is independent of the management term. |
| RL-1 | The accountant role: finance access to assigned sites, `PeriodClose`, `AdjustmentPost`, `ReconciliationConfirm`, `FinanceRead`, `FinanceExport`. |
| RL-2 | The auditor gains `PeriodRead`, `PeriodReview`, `PeriodReopenApprove`, `YearAuditSign`. |
| RL-3 | A site without an auditor is flagged "no independent review" in the year-end pack. |
| RL-4 | An accountant sees resident names and units only (KVKK Art 4, data minimisation) and works under a data processing agreement. The accountant has no access to a site until that agreement is recorded for the accountant and the site. Phone, email, national ID (TCKN) and address are hidden. For legal debt collection (icra) the manager can grant contact-data access per case, time-limited and written to the audit log. |
| RL-5 | A three-person audit board signs off reviews, findings and the year's audit report by majority. Each member's approval or dissent is recorded, and dissent notes are printed in the year-end pack. A site setting can require every member's signature. Concurrent votes on one month are serialized on the period lifecycle lock, so the last transaction sees the earlier votes and applies a majority once; the concurrent test asserts that durable outcome, not which caller wins the race. |
| RL-6 | The auditor review interval is a site setting: quarterly by default (KMK 41), monthly recommended. The inbox shows the recommended monthly review; YC5 checks the configured interval. |
| RL-7 | Accountant and auditor accounts are created by invitation: the site manager for their own site, a SaaS admin for any site. The person sets their own password through the single-use activation link. The answer to an invitation does not say whether the address already had an account. Removing a person ends their access to that site at once, including open sessions, and keeps their history. |
| RL-8 | One account may hold several roles and sites, for example an owner chosen as auditor, or one accountant on many sites. The person switches between them in the app and acts with one role at a time. |
| RL-9 | The same person is never both manager and auditor of one site. The invitation is refused, and so is making a site's auditor its manager. |
| PM-1 | The permissions table is the complete access rule for period and year actions. |
| UX-1 | Every month and every year shows its state, its one next action, and the owner of that action. |
| UX-2 | Unavailable actions stay visible, disabled, with the blocking rule and the allowed alternative. |
| UX-3 | Year overview with a 12-month strip, newest year first. |
| UX-4 | Month close wizard: checklist, preview, warnings, confirm, result. |
| UX-5 | Closed month page: closing record, since close, review, history with version diffs. |
| UX-6 | Auditor inbox. |
| UX-7 | Accountant board across sites. |
| UX-8 | Debt and payment screens show each debt's month and state. |
| UX-9 | Year close wizard and year page. |
| NT-1 | The notifications table is the complete list of period and year notifications. |
| NT-2 | Monthly statements go by default to each debtor: the owner for owner-responsible debts, the tenant for tenant-responsible ones, in the app with a push notification. The owner of a rented unit gets only a short notice when the tenant's debt becomes overdue (KMK 22 joint liability). Email and SMS delivery are opt-in. |

## Issue breakdown

Twenty-seven issues in seven slices. Each slice ships on its own and leaves the feature consistent. Slices 1–3 remove the half-finished feel and deliver the year close; the rest add roles and outputs.

Rules already met by existing behaviour and cited by no issue: DP-1, DP-7, RS-3, RS-4, LV-1, LV-2, OC-1, OC-3, OC-5, OC-7 (`correction_service.rs`, late fee accrual, `occupancy_proration.rs`, `sale_clearance.rs`, `joint_liability.rs`, `advance_exit_settlement_service.rs`). Any issue that changes that code adds Gherkin scenarios for the rules it touches.

Every issue: cites its rule IDs in the description; adds `@SC-xx-yy-nn` Gherkin scenarios whose names start with those IDs (one per transition, check and edge case it covers); updates `TEST_STRATEGY.md` when it adds a test layer; links back to this document.

| # | GitHub | Issue | Slice | Rules | Done when | Starts after | Merges after |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | #984 | Month state model: add `REOPENED`, `LOCKED`, review status, `WITHDRAWN` requests; one transition service for T1–T7 | 1 Foundation | LC-1–LC-4, T1–T7 | Any transition outside T1–T7 is refused by the backend. Each transition writes its audit event. | — | — |
| 2 | #985 | Fiscal year model: states, Y1–Y6 transition service, Y1 scheduler, fiscal year start setting | 1 Foundation | FY-1, FY-2, FY-5, FY-7, Y1–Y6 | Year state follows month states; Y5 fires on every approved reopen. | — | 1 |
| 3 | #986 | Close checks C1–C10 and YC1–YC6 as one evaluation endpoint; accepted warnings with reasons; auto-close on the same checks | 1 Foundation | C1–C10, YC1–YC6, CL-4–CL-8, LC-4, SM-3, EC-10, EC-13, EC-14 | The wizard, auto-close and API return identical check results for the same month. | — | 1, 2 |
| 4 | #987 | Closed-month enforcement for payments and accruals: back-dated payment refusal with value-date reference; refusal messages | 1 Foundation | CL-1, CL-2, DP-2, EC-1, EC-2, EC-4, EC-5, EC-16, RC-1–RC-6, FB-3, EC-15 | Every refused action returns the rule ID and the allowed alternative. Each refusal returns its RC code and the prefilled alternative. | — | 1, 3 |
| 5 | #988 | Period timeline grouped by year, state badges, next action, disabled actions with reasons | 2 Month UX | UX-1–UX-3, UX-8, FY-6, SM-4, FB-6 | Every month and year shows state, next action and owner. Simple-mode sites see the three main labels, plus `Düzeltiliyor` while reopened. | 1, 2 | — |
| 6 | #989 | Month close wizard | 2 Month UX | UX-4, CL-3, CL-4, CL-8, FB-2 | Close and close-through run from the UI with all checks shown. A clean month closes in at most 3 taps from the dashboard. | 3 | 5 |
| 7 | #990 | Closed month page: closing record, since close, review, history with version diff | 2 Month UX | UX-5, DP-8, RO-5 | Frozen and live figures never appear in the same column. | — | 1 |
| 8 | #991 | Year close wizard and year page | 3 Year close | UX-9, Y2, YC1–YC6, FB-4 | A site can close all open months and the year in one session. | 2, 3 | 6 |
| 9 | #992 | Year-end pack PDF (8 parts) and final per-unit year statements | 3 Year close | FY-3, FY-4, Y2, Y4 | The pack is generated from the year snapshot only. It lists every self-approval (SM-5, EC-12). | 2 | 14 |
| 10 | #1006 | Assembly decision capture: approval (Y4) and rejection (Y6), linked to the decisions book; year lock cascades to months | 3 Year close | Y4, Y6, T7, FY-5 | A locked year refuses every reopen; a rejected year stays `AUDITED` with its flag. | 2, 13 | 9 |
| 11 | #993 | Auditor permissions and reopen approval moves to the auditor; manager fallback with step-up | 1 Foundation | RL-2, RL-3, PM-1, T4, T5, RO-1–RO-4, RO-7, EC-9, EC-12, EC-17, SM-5, RC-7, RC-8 | On a site with an auditor, only the auditor can approve a reopen. A one-manager site self-approves with step-up, and the approval is recorded as self-approved. | — | 1 |
| 12 | #995 | Auditor inbox, monthly review and findings | 4 Auditor | UX-6, T3, LC-2, RO-6, RL-6, FB-5 | Every closed month appears in the inbox until reviewed. A clean month is reviewed in one tap. | 11 | — |
| 13 | #1005 | Audit report signature for the year (Y3) | 3 Year close | Y3, YC5, RL-5 | The year cannot reach `AUDITED` without a signature or the "no independent review" flag. | 2, 11 | 9 |
| 14 | #1002 | Closing pack PDF per month, revised pack with v1–v2 diff after re-close | 5 Outputs | T2, T6, CL-8 | Every close produces a pack with no manual step. | — | 1 |
| 15 | #1004 | Monthly per-unit statements, revised only for changed units; notifications for every row of both tables | 5 Outputs | NT-1, NT-2, T2, T6 | Each notification in the tables is sent to exactly the listed roles. | — | 1, 2, 9 |
| 16 | #994 | Responsibility transfer adjustment | 6 Corrections | RT-1, CR-3, OC-2, OC-4, OC-6, EC-7, EC-8, RS-1, RS-2 | Back-dated moves and sales into a closed month never change its snapshot. | — | 1 |
| 17 | #996 | Correction path guidance in the UI and bulk tariff correction | 6 Corrections | CR-1–CR-7, EC-6, RC-5, UT-4 | From any closed-month debt the UI offers only the paths allowed for it. Slice 6 is released after the UT-4 usability test passes. | 16 | 12 |
| 18 | #997 | Payment reversal and reassignment across months | 6 Corrections | DP-3–DP-6, PY-1, PY-2, CR-5, EC-3, LV-3, RC-6 | Reversals reduce "since close" figures and never touch snapshots. | — | 4 |
| 19 | #998 | Accountant role, site assignments, permissions | 7 Accountant | RL-1, RL-4, PM-1, CL-3 | An external accountant closes months and the year on 3 sites without a manager login. | — | 3 |
| 20 | #1000 | Accountant board across sites | 7 Accountant | UX-7 | Filters for blocked, ready to close, waiting for auditor, year-end due. | 19 | — |
| 21 | #1007 | Management terms: time-bound manager and auditor assignments from the assembly record; outgoing manager keeps access to their year | 3 Year close | TM-1–TM-4, TM-7, TM-10, TM-12 | Role access starts and ends on the recorded term dates with no manual step. | 2 | 10, 22 |
| 22 | #1008 | Assembly record extension: ibra per manager, elections, adopted budget and dues continuity | 3 Year close | TM-5, TM-9, TM-11, TM-13, Y4, Y6 | One assembly record drives the year lock, the new term and the new dues. | 10 | — |
| 23 | #1010 | Handover pack, acknowledgements and interim handover | 3 Year close | TM-6, TM-8 | Every term change, at year end or mid-term, produces a handover pack acknowledged by both managers. | 9, 21 | — |
| 24 | #1001 | Site mode: simple and standard, automatic switch on accountant assignment, mode-driven defaults and presentation | 2 Month UX | SM-1–SM-4, FB-1, PM-1 | A simple-mode manager has no period task in a month whose auto-close passes. Switching mode changes no check result. | 5 | 6 |
| 25 | #999 | Refusal message catalogue: RC codes in backend errors, Turkish strings in Flutter, a gate that fails on period refusals without an RC code | 2 Month UX | RC-1–RC-10, UX-2, FB-3 | Every period refusal in the API carries an RC code with a matching UI string and alternative action. | — | 4 |
| 26 | #1003 | Usability test of Slices 1–2 (UT-1) with small-site managers and an accountant | 2 Month UX | UT-1, UT-2, FB-1–FB-3, FB-6 | Three managers and one accountant finish both UT-1 tasks unaided; findings are filed as issues. | 6, 24, 25 | — |
| 27 | #1009 | Usability test of the year close (UT-3) | 3 Year close | UT-2, UT-3, FB-4, FB-6 | The same group closes a year unaided; Slice 3 is released only after it passes. | 10 | — |

**Development order and parallel work**

Each issue has two kinds of dependency:

- **Starts after:** the issue needs that issue's code to be built and cannot start until it is merged. Only these are GitHub "blocked by" links, and only these put the `blocked` label on an issue.
- **Merges after:** the issue can be developed in parallel, but must merge after that issue and rebase on it, because they touch the same code or the second wires into the first. Before then, a developer builds against the existing behaviour on `master` (for example, the existing `CLOSED` state and snapshots) and adds the integration when rebasing.

```mermaid
flowchart LR
  I1[1 Month state model] --> I5[5 Period timeline]
  I2[2 Fiscal year model] --> I5[5 Period timeline]
  I3[3 Close checks] --> I6[6 Month close wizard]
  I2[2 Fiscal year model] --> I8[8 Year close wizard]
  I3[3 Close checks] --> I8[8 Year close wizard]
  I2[2 Fiscal year model] --> I9[9 Year-end pack]
  I2[2 Fiscal year model] --> I10[10 Assembly decision]
  I13[13 Audit report signature] --> I10[10 Assembly decision]
  I11[11 Auditor permissions] --> I12[12 Auditor inbox]
  I2[2 Fiscal year model] --> I13[13 Audit report signature]
  I11[11 Auditor permissions] --> I13[13 Audit report signature]
  I16[16 Responsibility transfer] --> I17[17 Correction guidance]
  I19[19 Accountant role] --> I20[20 Accountant board]
  I2[2 Fiscal year model] --> I21[21 Management terms]
  I10[10 Assembly decision] --> I22[22 Assembly record extension]
  I9[9 Year-end pack] --> I23[23 Handover pack]
  I21[21 Management terms] --> I23[23 Handover pack]
  I5[5 Period timeline] --> I24[24 Site mode]
  I6[6 Month close wizard] --> I26[26 Usability test UT-1]
  I24[24 Site mode] --> I26[26 Usability test UT-1]
  I25[25 Refusal catalogue] --> I26[26 Usability test UT-1]
  I10[10 Assembly decision] --> I27[27 Usability test UT-3]
  I1[1 Month state model] -.-> I2[2 Fiscal year model]
  I1[1 Month state model] -.-> I3[3 Close checks]
  I2[2 Fiscal year model] -.-> I3[3 Close checks]
  I1[1 Month state model] -.-> I4[4 Closed-month enforcement]
  I3[3 Close checks] -.-> I4[4 Closed-month enforcement]
  I5[5 Period timeline] -.-> I6[6 Month close wizard]
  I1[1 Month state model] -.-> I7[7 Closed month page]
  I6[6 Month close wizard] -.-> I8[8 Year close wizard]
  I14[14 Closing pack PDF] -.-> I9[9 Year-end pack]
  I9[9 Year-end pack] -.-> I10[10 Assembly decision]
  I1[1 Month state model] -.-> I11[11 Auditor permissions]
  I9[9 Year-end pack] -.-> I13[13 Audit report signature]
  I1[1 Month state model] -.-> I14[14 Closing pack PDF]
  I1[1 Month state model] -.-> I15[15 Statements and notifications]
  I2[2 Fiscal year model] -.-> I15[15 Statements and notifications]
  I9[9 Year-end pack] -.-> I15[15 Statements and notifications]
  I1[1 Month state model] -.-> I16[16 Responsibility transfer]
  I12[12 Auditor inbox] -.-> I17[17 Correction guidance]
  I4[4 Closed-month enforcement] -.-> I18[18 Payment reversal]
  I3[3 Close checks] -.-> I19[19 Accountant role]
  I10[10 Assembly decision] -.-> I21[21 Management terms]
  I22[22 Assembly record extension] -.-> I21[21 Management terms]
  I6[6 Month close wizard] -.-> I24[24 Site mode]
  I4[4 Closed-month enforcement] -.-> I25[25 Refusal catalogue]
```

Solid arrows: starts after. Dashed arrows: merges after.

**Start waves.** Issues in the same wave can be developed at the same time. The `wave:S0`–`wave:S3` labels on GitHub show the wave.

| Wave | Issues | Can start when |
| --- | --- | --- |
| S0 | 1 (#984, merged), 2 (#985), 3 (#986), 4 (#987), 7 (#990), 11 (#993), 14 (#1002), 15 (#1004), 16 (#994), 18 (#997), 19 (#998), 25 (#999) | — |
| S1 | 5 (#988), 6 (#989), 8 (#991), 9 (#992), 12 (#995), 13 (#1005), 17 (#996), 20 (#1000), 21 (#1007) | Its start dependencies |
| S2 | 10 (#1006), 23 (#1010), 24 (#1001) | Its start dependencies |
| S3 | 22 (#1008), 26 (#1003), 27 (#1009) | Its start dependencies |

**Critical path.** 1 → 2 → 9 → 13 → 10 → 22 → 21 → 23, counting both kinds of dependency. This is the year close: these issues are picked first and never held for side work. Every other issue has slack.

**Keeping the labels current.** When an issue merges, remove `blocked` from every issue whose "Starts after" issues are now all merged. "Merges after" never blocks a start.

**Suggested lanes for a team of three.** Issue 1 is merged. Lane A: 2, 9, 13, 10, 22, 21, 23 (the critical path). Lane B: 3, 4, 25, 6, 5, 24, 8, 14, 15. Lane C: 11, 16, 7, 18, 19, 12, 17, 20. The usability tests 26 and 27 are run by whoever owns product, as soon as their dependencies are merged.

**Decisions (formerly open questions)**

Agreed with the product owner on 2026-12-09.

| # | Question | Decision | Rule |
| --- | --- | --- | --- |
| D-1 | Fiscal year default | Calendar year, with a start-month setting chosen at setup and changeable only at a year boundary. Independent of the management term. | FY-7 |
| D-2 | Owner statements | Sent by default to the debtor of each debt, in the app. Owners of rented units get only an overdue notice for the tenant's debt. Email and SMS are opt-in. | NT-2 |
| D-3 | Accountant firm and KVKK | Names and units only. Contact data by per-case, time-limited grant for debt collection, audit-logged. | RL-4 |
| D-4 | Three-person audit board | Majority, with each member's vote and dissent recorded. Unanimity is a site setting. | RL-5 |
| D-5 | Reopen impact preview | Warns above N units (default 10), requires a reason and suggests an adjustment. Never blocks; corrected statements are resent on re-close. | RO-7 |
| D-6 | Auditor review frequency | Quarterly checked as the default interval, monthly recommended. YC5 stays a warning; missing reviews are listed in the year-end pack. | YC5, RL-6 |
| D-7 | Assembly deadline | KMK default (January after the year, second year for a toplu yapı), overridable from the management plan with the article cited. | TM-13 |

## Implementation changelog

Summary of post-approval edits made during implementation (edits named in #1115 and subsequent updates):

- **FY-7 (#1016):** Fiscal-year definition and boundary-change serialization rules.
- **DP-2, EC-4 (#1017):** Arrival/booking date vs. bank value date enforcement in closed/locked months (DP-2), and refused accrual runs for closed months linking to a supplementary charge in the open month (EC-4, CR-4).
- **YC4, YC5 (#1018):** Added provisional limits note for YC4/YC5; the stale YC4 part was replaced by the tie-out description in #1113, and the stale YC5 part was removed in #1115 once YC5 checked review intervals and raised findings.
- **RL-4, RL-7–RL-9 (#1071):** Accountant and auditor invitation, single-use activation, immediate removal, and manager/auditor role-conflict rules.
- **SM-3 (#1078):** Simple-mode auto-close default, C7/C8 system acceptance (`"Basit mod otomatik kapanışı: sistem tarafından kabul edildi."`), and V77 upgrade note.
- **TM-4 (#1092):** Outgoing auditor retains access to their term's fiscal year until `LOCKED`.
- **TM-5, TM-11, TM-13 (#1098):** Assembly decision ibra per manager, elections, adopted budget and dues continuity, provisional budget cap, and assembly deadline.
- **TM-6, TM-8 (#1103, #1104):** Handover pack figures/acknowledgements and interim handover rules.
- **SM-5 (#1116):** Single-manager self-approval for corrections, responsibility transfers, waivers, and payment reassignments with step-up and reason.
- **#1125:** Period close reminders, closer recipient alignment, failing checks, and year-end pack updates.
- **YC3 (#1124, #1131, #1140, #1141):** Added and refined the YC3 implementation limits note for per-account year-end bank statement reconciliation.
- **RL-5 (#1142):** Monthly period reviews and findings now follow the audit board majority (or unanimity) rule; each member's vote and dissent note are kept in the audit trail, and a one-auditor site keeps the single-signature path. Votes on one round are serialized, and the concurrent PostgreSQL test asserts the durable outcome (both votes stored, round over, month reviewed after a reload) instead of the losing caller's return value.
- **#1115:** Removed stale YC5 limits note; aligned rejected reopen notifications to `Requester` only (matching T5 and the backend); documented SM-3 system reason text and manager-only `FinanceManage` requirement for bulk tariff correction; filed follow-up fixes for RL-5 monthly review board majority (#1142), Y1 scheduler catch-up (#1143), YC6 non-draft operating budgets (#1144), and year-end pack PDF localization (#1145).
- **UT-1, UT-3 (#1003, #1009):** Added the usability test kit ([USABILITY_TEST_PROTOCOL.md](../testing/USABILITY_TEST_PROTOCOL.md)) and the `@pending` scenarios it runs; no rule text changed.

## Sources

- [Vantaca: What does closing the fiscal period do?](https://support.vantaca.com/hc/en-us/articles/360043751852)
- [Redirect Consulting: Month-end close controls in Yardi](https://www.redirectconsulting.com/blog/how-to-establish-proper-controls-for-your-month-end-close-process-in-yardi)
- [JMCO: How to run your month-end close in Yardi](https://www.jmco.com/articles/real-estate/how-to-run-your-month-end-close-in-yardi/)
- [AppFolio accounting](https://www.appfolio.com/features/accounting)
- [CommunityPay: Why your HOA books change after they're closed](https://communitypay.us/blog/why-your-hoa-books-change-after-theyre-closed)
- [Biyos: Audit reports in apartment and site managements](https://biyos.net/en/destek/apartman-ve-site-yonetimlerinde-denetim-raporu-nasil-hazirlanir)
- [ServiceTitan: Accounting periods](https://help.servicetitan.com/how-to/use-accounting-periods)
- [NetSuite: Reopening a closed period](https://docs.oracle.com/en/cloud/saas/netsuite/ns-online-help/section_N1457543.html)
- [GrowthZone: Closed period log](https://helpdesk.growthzone.com/hc/en-us/articles/45934852034459)
- SitePulse code as of master `a338b50f1`: `billing_period_repository.rs`, `dues_repository.rs`, `accounting_service.rs`, `occupancy_service.rs`, `sale_clearance.rs`, `joint_liability.rs`, `occupancy_proration.rs`, `models/mod.rs`.
- [634 sayılı Kat Mülkiyeti Kanunu, consolidated text on mevzuat.gov.tr](https://www.mevzuat.gov.tr/mevzuatmetin/1.5.634.pdf), including Law 7579 (in force 22 May 2026): Articles 29, 30, 34, 36, 37, 39, 41, 70
