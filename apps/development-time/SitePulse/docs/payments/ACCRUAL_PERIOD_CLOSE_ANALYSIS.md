# Accrual Period Close: Usability and Late-Payment Analysis

Date: 2026-12-06 · Scope: STORY-07-12 (billing period lifecycle and close), dues period UI, late payments.

## 1. Question

Residents often pay late. If a period can only be closed once it is collected, a site manager ends up with many open accrual periods. How should the manager handle this, and where does a late payment show up once its period is closed?

## 2. Short answer

**Closing a period and collecting its dues are separate things, and the backend already treats them that way.** A closed period still accepts payments (SC-07-12-02). The payment settles the October liability and is booked in the open month (`booked_on`). Late fees and corrections are booked in the open month too, with a reference back to October (SC-07-12-03/06/07). Nothing forces a manager to keep October open until everyone pays.

**The trouble is in what the manager sees.** The UI shows a status badge and three buttons. It gives no figures and never explains that unpaid dues carry forward. A closed period shows only its close-time snapshot, so a late payment never appears against that period. A manager who cannot see this keeps periods open as a to-do list of debtors, which leads to the "many open periods" problem.

Recommendation: keep the accounting model as it is, close periods on a regular rhythm (manually, or automatically for sites that opt in), and make collection a separate per-period view and workflow (section 6).

## 3. Current structure (as built)

| Aspect | Behaviour | Source |
|---|---|---|
| Statuses | `DRAFT`, `OPEN`, `CLOSED` (DB check also allows `ACTIVE`/`ACCRUED`, which have no enum variant) | `backend/src/models/mod.rs:379`, `migrations/V43` |
| Close | Manual, one period at a time, manager only, `OPEN` only. Freezes summary, per-unit figures, trial balance and journal into `dues_period_snapshots` | `billing_period_service.rs:39` |
| Ordering | None. Any number of periods can be `OPEN` at once, and a later month can be closed before an earlier one | `billing_period_service.rs:39-120` |
| Accrual into closed period | Refused with 409 | `ensure_open_for_accrual`, SC-07-12-04 |
| Late payment for a closed period | Accepted; allocated to the oldest open liabilities first (TBK 102); booked in the open month | SC-07-12-02, `payment_recording.rs:8` |
| Corrections, late fees, penalty re-evaluation after close | Booked in the open month with a reference to the closed period; the closed trial balance does not change | SC-07-12-03/06/07, `booked_on` columns |
| Closed period summary | Returns the **latest snapshot**, so post-close collections are not visible on it | `summary_for`, `billing_period_service.rs:296` |
| Reopen | Request needs a reason of at least 5 characters, and a second manager must approve it (four-eyes rule enforced in the DB) | `V43`, `request_reopen` / `decide_reopen` |
| Flutter UI | `DuesPeriodMatrix`: name, status badge, buttons "Tahakkuk et", "Dönemi kapat", "Yeniden açma iste" | `dues_period_matrix.dart` |
| Close dialog | Generic confirm: "Kapanış anlık finansal özeti sabitler." It shows no figures | `dues_period_matrix.dart:125` |
| Summary endpoint | `GET /dues/periods/{id}/summary` exists but **Flutter never calls it** | `app.rs:174` |
| Reopen approval | `POST /dues/period-reopen-requests/{id}/decide` exists, but there is *(before #926)* there was no Flutter client and no screen, and no endpoint listed pending requests | `app.rs:177` |
| Debt aging | `DebtAgingWidget` buckets: current / 1-30 / 31-60 / 60+, on payment tracking and dues management | `debt_aging_widget.dart` |

## 4. Evaluation

### 4.1 What works (keep)

- **The accounting model is correct.** It is the standard "closed books, open receivables" approach: the closed period stays immutable, and later events land in the open month with a back-reference. This is how ERP and accounting tools behave (section 5).
- Snapshots are versioned, so reopening and closing again keeps a history.
- The four-eyes rule on reopen is enforced in the database, not only in the UI.
- Payments are allocated oldest-first, as Turkish law requires (TBK 102), so a late payer clears October before November without manual work.

### 4.2 Usability problems

| # | Problem | Effect on the manager | Severity |
|---|---|---|---|
| U1 | The period list shows no figures (accrued, collected, outstanding) | The manager cannot decide whether a period is ready to close | High |
| U2 | The close dialog does not say that unpaid dues carry forward and late payments are still accepted | The manager assumes closing writes off or freezes debt, so periods stay open "until collected" | **High (root cause of many open periods)** |
| U3 | A closed period shows only its close-time snapshot | Late payments are invisible per period; "how much of October is still unpaid today?" has no answer on screen | High |
| U4 | No close policy (order, deadline, reminder, batch close) | Open periods pile up; a later month can be closed while an earlier one stays open, which reads as inconsistent | Medium |
| U5 | Reopen requests cannot be approved or seen in the app | A request stays `PENDING` forever; the only way out is the API | High (functional gap) |
| U6 | The four-eyes rule needs a second manager | Single-manager sites can never reopen a period | Medium |
| U7 | "Yeniden açma iste" sits next to "Dönemi kapat" with no guidance | Invites reopening to fix things that should be corrections in the open month | Low |
| U8 | Enum/DB status drift (`ACCRUED` is allowed in the DB but has no enum variant) | Small risk of a deserialisation error if a row ever holds `ACCRUED` | Low |
| U9 | Expenses and expense payments are journaled on `invoice_date` / `paid_on` with no closed-period handling. The closed month's journal is replaced by its snapshot (`derive_entries` in `accounting_service.rs`), so an expense dated in a closed month and approved or paid after close **drops out of the journal and the trial balance**, and nothing shows the omission | Books silently understate expenses and payables; bank and cash no longer reconcile | **High (correctness)** |

### 4.3 Late-payment walkthrough today

October: accrued 16,800.00, collected 14,000.00. Closed on 2026-11-05 with 2,800.00 outstanding. Unit B-3 pays 1,400.00 on 2026-11-20.

| View | Shows today | Expected by the manager |
|---|---|---|
| October summary | Outstanding 2,800.00 (snapshot) | "2,800 at close, 1,400 collected since, **1,400 still open**" |
| November cash and ledger | +1,400.00 collection | Same ✔ |
| B-3 statement and aging | October liability paid ✔ | Same ✔ |
| Period list | `KAPALI` only | Collection progress for October |

The numbers are right; the manager just cannot see them in one place.

## 5. Similar products

| Product | Period/lock mechanism | Late payments after lock | Collection tracking |
|---|---|---|---|
| Xero | Lock dates (period lock and end-of-year lock); no posting before the lock date | Payment dated after the lock settles an older invoice. Some cross-lock allocations (credit notes, overpayments) are blocked, and users report unlocking periods to work around this. SitePulse already avoids that pain | AR aging |
| QuickBooks Online | Closing date with optional password; edits before it need the password | Payment dated in the open period settles an older invoice | AR aging, statements |
| NetSuite | Period close checklist; locks A/R, A/P and payroll separately before full close | Posted in the open period | AR aging, dunning |
| AppFolio (incl. HOA) | Closed periods per section: receivables, payables and journal entries locked separately | Posted in the open period | Delinquency reports, automated collections workflows |
| Buildium (HOA) | Accounting close date/lock (help documentation not confirmed by this search) | Posted in the open period | Delinquency report by homeowner and aging period |
| Guesty | Periods end monthly; transactions **lock automatically on a set day of the next month (default: the 10th)**; only admins can change locked data | Posted in the open period | — |
| Aplos | Close a date range (admin/manager roles) | Posted in the open period | — |
| Turkish site tools (e.g. Apsiyon) | No public documentation of an explicit period close found; these tools work on a running per-unit balance with automatic *gecikme tazminatı* | Running balance | Debtor lists, reminders, enforcement (*icra*) tracking |

**Common pattern:** no mature product ties period close to full collection. Every one of them:
1. closes or locks periods on a **date rule** (often automatic, a few days into the next month);
2. tracks unpaid dues through **AR aging and a delinquency or collections workflow**, independent of period status;
3. books late events in the open period, and allows unlocking only as a privileged, audited exception.

SitePulse's accounting model already follows this pattern. What it lacks is points 1 and 2 in the UI.

## 6. Proposed solution

### 6.1 Principle

> **A period answers "what did we bill and what was the position at month end?" Collections answer "who still owes what, today?"** They are two views, and neither waits on the other.

### 6.2 Changes

**S1 – Period table with live collection figures (fixes U1 and U3).** Replace the status-only matrix with a table, one row per period:

| Period | Status | Accrued | Collected by close | Collected after close | Corrections after close | **Open today** | % collected | Units owing |
|---|---|---|---|---|---|---|---|---|
| 2026-10 | KAPALI | 16,800 | 14,000 | 1,400 | 0 | **1,400** | 91.7% | 1 |

- The snapshot columns stay immutable. The "after close" and "open today" columns are computed live from liabilities and from postings that reference the period.
- Backend: extend `DuesPeriodSummary` with `post_close` (collected, corrections, late fees) and `current_outstanding`, or add `GET /dues/periods/{id}/collection`. Do **not** change the snapshot.
- Tapping "Units owing" opens the collections view (S4), filtered to that period.

**S2 – An informative close dialog (fixes U2).** Call the existing `/summary` endpoint and show:
"Ekim 2026: Tahakkuk 16.800,00 · Tahsil 14.000,00 · Açık 2.800,00 (3 daire). Kapanıştan sonra bu borçlar silinmez; geç ödemeler kabul edilir ve açık döneme (Kasım) kaydedilir. Kapanış yalnızca Ekim raporunu sabitler."

**S3 – Close policy (fixes U4).** Add a site setting `period_close_policy`:
- `auto_close_enabled` (**default off**, decided 2026-12-06) and `auto_close_day` (default 10 when enabled): a daily job closes period *M* on day *N* of month *M+1*, after a reminder on day *N-3*. It does what the manual close does and records `closed_by = system`. Sites opt in; it follows the Guesty pattern, but opt-in rather than on by default.
- `max_open_periods` (default 2: the current month plus the previous month for late adjustments). Accruing a new month while over the limit prompts a batch close.
- **Sequential close:** period *M* can only close when every earlier period is closed. Add a "Close through ⟨month⟩" batch action.
- Manual close stays available.

**S4 – Collections workspace (separate from periods).** Build on `DebtAgingWidget`:
- Per-unit debtor list with columns per period, aging bucket, accrued *gecikme tazminatı* and last reminder.
- Actions: send reminder, record a promise to pay, set up an installment plan, mark as legal (*icra*).
- Filters: period, block, aging bucket.

This is where late payers are managed. Period status plays no part.

**S5 – Reopen workflow completion (fixes U5, U6 and U7).** *Status: implemented (#926): list endpoint, finance-hub inbox, period-row badge, dialog hint, sole-manager self-approval (`V60`, `self_approved`); stable requester and decider identities (`V61`).*
- Add `GET /dues/period-reopen-requests?status=PENDING` and an approvals inbox. The finance hub already has an approve/reject pattern for adjustments.
- Show "Yeniden açma bekliyor" on the period row.
- Approver (decided 2026-12-06): **a manager can reopen.** If the site has another manager, a second manager approves (four-eyes, as today). If the requester is the site's only manager, they may approve their own request. The required reason and the audit record stay. This needs a migration that relaxes `chk_dues_period_reopen_four_eyes` for that case, and the service checks the "only manager" condition when the decision is made.
- Before submitting a reopen, the dialog says: "Geç ödeme veya düzeltme için yeniden açmaya gerek yok; bunlar açık döneme kaydedilir."

**S6 – Housekeeping (fixes U8).** Align the DB status check with the enum: drop `ACTIVE`/`ACCRUED` in a migration, or add an `Accrued` variant if the state is meant to exist.

**S7 – Expenses dated in a closed month (fixes U9).** Use the same model as dues. The document keeps its own date, but the posting lands in the first open month.
- Add `booked_on` to expense invoices and expense payments, and to any other journal source without it (capital project postings, manual entries). It is set with the existing `open_period_booking_date` helper when the expense is approved or paid. The journal uses `booked_on`; reports and the invoice view keep `invoice_date` / `paid_on`.
- Never refuse the entry. Utility and service invoices often arrive after month end, so a hard lock would push managers to fake dates. Instead, the expense form shows: "Ekim dönemi kapalı; bu gider Kasım dönemine kaydedilecek (belge tarihi: 28.10.2026)."
- To have the expense in October's report itself, the manager reopens October (S5), enters it, and closes again. The snapshot version increases, so history is kept.
- Rejected alternatives: a hard 409 lock (blocks real late invoices) and an AppFolio-style split lock per ledger section (too complex for a residential site with one bookkeeper).

### 6.3 What does not change

- Snapshot immutability, the `booked_on` placement of late postings, oldest-first allocation, and the 409 on accruing into a closed period.
- The resident view: residents keep seeing per-liability paid/unpaid status whatever the period status is.

## 7. Delivery plan

| Phase | Items | Size | Value |
|---|---|---|---|
| 1 | S2 (close dialog with summary), S5 (reopen inbox and approval) | S | Removes the main misconception; closes the functional gap |
| 1 | S7 (expense `booked_on`) | S | Fixes a correctness bug (U9) |
| 2 | S1 (period table with live post-close figures) | M | Answers "where did the late payment go?" |
| 3 | S3 (auto-close, sequential and batch close, max open periods) | M | Stops open periods piling up |
| 4 | S4 (collections workspace) | L | Day-to-day work with late payers |
| — | S6 | XS | Any phase |

New Gherkin scenarios to add under `EPIC-07/STORY-07-12` (tagged `@pending` until automated):
- Closed period shows post-close collections and current outstanding, while the snapshot stays unchanged.
- Close dialog shows the period summary and the carry-forward notice.
- Auto-close is off by default; when a site enables it, the period closes on the configured day and a reminder is sent beforehand.
- Closing period M is refused while an earlier period is still open; "close through" closes them in order.
- A pending reopen request is listed and approved by a second manager; the requester cannot approve it while another manager exists.
- A site's only manager can approve their own reopen request, and the approval is audited.
- An expense dated in a closed month is booked in the open month; the closed trial balance stays equal to its snapshot, and the current trial balance includes the expense.

## 8. Decisions and open items

| # | Question | Decision (2026-12-06) |
|---|---|---|
| 1 | Auto-close on by default? | **Optional, off by default.** Sites opt in. |
| 2 | Who approves a reopen on a single-manager site? | **The manager can reopen.** A second manager approves when one exists; a sole manager approves their own request, with reason and audit kept. |
| 3 | Should closing also lock expenses dated in that month? | **Recommendation (S7): no hard lock.** Book them in the first open month with `booked_on`, as dues postings already are, and show a notice on the form. This also fixes U9, where such expenses currently drop out of the books. Confirmed by the product owner (2026-12-06). |

## Sources

- [Guesty – Locking accounting periods and transactions](https://help.guesty.com/hc/en-gb/articles/11010984102685)
- [NetSuite – Locking and unlocking accounting periods](https://docs.oracle.com/en/cloud/saas/netsuite/ns-online-help/section_N1451780.html)
- [Aplos – Period close](https://aplos.com/support/articles/period-close)
- [AppFolio – Community association financials](https://www.appfolio.com/hoa/community-association-financials)
- [Buildium – Accounting for HOA management operations](https://www.buildium.com/blog/accounting-for-hoa-management-operations/)
- [ApprovalMax – Xero lock dates and batch payments](https://support.approvalmax.com/en/articles/414207-how-is-a-lock-date-handled-for-xero-batch-payments)
- [Xero idea forum – Allocate overpayments before lock date](https://productideas.xero.com/forums/967139-purchase-orders-bills-inventory/suggestions/45481948-lock-dates-allocate-overpayments-to-bills-before?category_id=524126)
- [Chargebee – Understanding lock dates in Xero](https://www.chargebee.com/docs/1.0/integrations/articles-and-faq/understanding-lock-dates-in-xero.html)
