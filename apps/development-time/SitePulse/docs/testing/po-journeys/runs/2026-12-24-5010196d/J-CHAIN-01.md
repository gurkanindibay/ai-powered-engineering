# J-CHAIN-01: one new site through all eight stages (cross-role)

Role issue: #1445. Build 5010196d. New site "Zincir Test Sitesi" (no preset), 6 flats. Desktop 1280x800; resident stages at 375x812. 24.12.2026 - 21.01.2028 on the simulated clock.

## Goal

A SaaS admin onboards a site; manager, residents, accountant and auditor take it through a month and a year, using the screens, with ledger health after every stage.

## Result

**Rework. Execution 15, experience 50.** The first month works end to end. The year cannot be finished from the screens: the assembly approval is rejected for every answer (#1811), and residents have no year-end statement screen (#1813).

Execution: goal completion 0 of 40 (blocked), on-screen numbers 0 of 30 (#1810, #1814), ledger invariants 15 of 15 (automated ones), no unexpected errors 0 of 15 (400 on year approval, 404 on a receipt).

### Experience

| Criterion | Score | Evidence (fact unless said) |
|---|---|---|
| findability | 3 | No year-end entry for residents (#1813); locked months leave the auditor list (#1815); invite and close actions are easy to find (judgment) |
| efficiency | 3 | Attendance and votes are entered flat by flat, four screens per vote (judgment) |
| form_and_error_prevention | 2 | Past due date accepted by default (#1819); year approval fails with a generic text (#1811) |
| money_readability | 3 | Payment previews are very clear; auditor shows collected above charged (#1810, screenshot 1) |
| feedback_and_states | 3 | Close checks and quorum status are clear; "Taslak" stays after lock (#1812) |
| copy_and_language | 3 | ISO dates and months on year screens (#1765, #1787) |
| accessibility_and_layout | 4 | 375 px screens wrap cleanly (screenshot 3); no problem seen beyond known ones |

Mean 3.0, experience 50.

## Per-stage scorecard

Stage scores use the same formulas; they are the tester's estimate per stage.

| Stage | Result | Execution | Experience | Ledger health | Notes |
|---|---|---|---|---|---|
| 1 SaaS onboarding, manager account | Pass | 100 | 75 | nothing to check yet | #1686, #1685 fixed |
| 2 Units, import, first accrual | Pass with workarounds | 80 | 54 | GREEN | #1687, #1690 fixed; #1688 open; #1816, #1817 |
| 3 Residents pay (on time, advance, for tenant) | Pass with defects | 85 | 58 | GREEN | #1767, #1768, #1711 still broken |
| 4 Cash, bank, move-out/in | Pass with defects | 70 | 58 | GREEN | #1647 fixed; #1776, #1761, #1756, #1730, #1791 open |
| 5 Accountant closes the month, pack | Pass | 100 | 67 | GREEN | pack still does not reconcile (#1721, #1725) |
| 6 Auditor review | Pass, wrong total | 70 | 50 | GREEN (read model wrong) | **first wrong number on screen**: #1810 |
| 7 Year close, audit, assembly | **Blocked** | 15 | 42 | GREEN | #1811, #1812, #1814, #1815; #1771 looks fixed |
| 8 Residents check the year | **Blocked** | 60 | 33 | GREEN | #1813; owner of two flats cannot see the second (#1711) |

Where numbers first went wrong: the ledger tables stayed consistent at every stage (5 automated invariants pass, 0 fail; 7 manual ones were not all checked by hand). The first wrong figure appears at stage 6 (auditor, #1810), produced by stage 4 bank imports plus the stage 5 close. Stage 2 already stored doubtful land shares (#1816).

## Numbers checked

| Check | Expected | Shown |
|---|---|---|
| December accrual | 10.003,50 | 10.003,50 |
| Advance after paying 4.000,00 | 2.499,50 | 2.499,50 |
| December closed: charged / collected / open | 10.045,17 / 10.028,50 / 16,67 | accountant correct; auditor list collected 13.542,25 |
| 2027 income / debt | 120.083,67 / 24.025,67 | same |
| B Blok D:2 year: 2.000,75 + 24.009,00 + 16,67 - 2.000,75 | 24.025,67 | 24.025,67; carried list 26,76 instead of 16,67 |
| Owner A Blok D:2: paid in total | 4.000,00 + 501,50 + 10 x 1.500,50 = 19.506,50 | charges 1.500,50 + 18.006,00 all settled |

## Hand-off findings

1. Accountant to auditor: the same closed month shows two different collected totals (#1810).
2. Manager to residents: invitations exist only as e-mail; a new tenant gets no invitation (#1791); the tenant cannot open a receipt the owner paid (#1767).
3. Accountant and auditor to assembly: the decision recorded in the meeting is not reused by the year approval form, which asks again and then rejects (#1811).
4. Assembly to residents: after the lock nothing reaches them on screen (#1813) and the documents still say draft (#1812).
5. Year lock to auditor: the twelve locked months vanish (#1815).

## Steps and clicks

Clicks were reset per segment and are approximate: onboarding and first sign-in 25; house types, blocks, import 61; resident sign-in and payments 45; accrual 8; cash, assignment, move 20; accountant close and invitations 40; auditor about 10; year wizard and audit signature about 15; meeting, four attendances, four votes, decision about 60; year approval about 6.

## Parts not driven through the screens

- Monthly accrual, cash collection, close and review for January-December 2027 were done through the API (same endpoints as the screens).
- The e2e stack runs no scheduler, so the 2027 year was moved to "closing" with one SQL insert and a state reload.
- Activation links were made usable by setting their token digests in the test database (no e-mail is sent).
- The year approval was completed with an API call naming the manager once (workaround for #1811).
- Fiscal year 2026 (one month only) was not closed (#1739, #1765).
- Card pop-ups are not controllable; the sandbox checkout was opened by its URL.

## Reload observation

"A page reload signs the user out" is a test-environment artefact, not an app defect: the e2e web build skips the cookie session restore (`if (kE2E) return false;` in `flutter/lib/main.dart`). A non-e2e profile build on another localhost port stayed signed in after reload, with `POST /api/v1/auth/refresh` returning 200. Not filed. Open issues #1798 and #1748 should be re-checked against this. The code comment saying the cookie is never sent across ports is inaccurate.

## New issues

High: #1810, #1811, #1812, #1813, #1815. Medium: #1814, #1816, #1817. Low: #1818, #1819.

Known and still broken: #1688, #1711, #1721, #1725, #1756, #1761, #1765, #1766, #1767, #1768, #1776, #1787, #1791. Fixed in this build: #1647, #1685, #1686, #1687, #1690; #1771 (single auditor signature) looks fixed.

## Suggestions

1. One "year" page per resident: opening balance, charges, fees, paid, closing balance, PDF.
2. Compute every closed-month and year figure from one snapshot date and show that date.
3. Carry the meeting decision into the year approval and show the server's reason when it refuses.
4. Keep locked months listed, grouped by year, newest first.
5. Give an owner with several flats one total and a flat switcher that works.

## Ambiguities

- "Shared unit": taken as owner and tenant jointly liable (KMK 22); there is no co-ownership screen.
- "Approve residents": manager-added residents need no approval step.
- Whether an empty land share on an existing flat should apply the usual share.
- Whether late fees charged after 31.12 belong in that year's statement.
- Whether meeting records may be entered before the meeting time.

## Screenshots

- [Auditor: collected above charged](screens/J-CHAIN-01-1.jpg)
- [Year approval: the manager listed twice](screens/J-CHAIN-01-2.jpg)
- [Owner of two flats sees only one](screens/J-CHAIN-01-3.jpg)
