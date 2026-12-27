# J-CHAIN-01: one new site through all eight stages (cross-role)

Build 5cb020f8. New site "Zincir Test Sitesi" (no preset), block A, 5 flats, one owner with two flats, one tenant. Desktop 1280x800; resident stages at 375x812. Simulated clock 02.11.2026 - 05.01.2027. 340 recorded clicks.

## Goal

A SaaS admin onboards a site; manager, residents, accountant and auditor take it through months and a year on the screens, with ledger health.

## Result

**Rework. Execution 35, experience 50.** All eight stages were reached and the year ends Kilitli, but money can be booked to the wrong flat (T5-15) and a tenant cannot open a receipt (T5-10).

Execution: goal 20 of 40 (reached with recovery), on-screen numbers 0 of 30 (T5-11, T5-15, T5-20), ledger invariants 15 of 15, no unexpected errors 0 of 15 (404 receipt PDF, 403 year close).

| Criterion | Score | Evidence (fact unless said) |
|---|---|---|
| findability | 3 | No way to bill the next month by hand (T5-14); close blocker names no line (T5-21) |
| efficiency | 3 | Manager fills the whole year wizard and is then refused (T5-19) |
| form_and_error_prevention | 3 | Duplicate detection blocks valid transfers (T5-16); invented reason needed for a false warning (T5-18) |
| money_readability | 3 | Payment and debt previews are clear; year statement hides the advance (T5-20) |
| feedback_and_states | 2 | Reassignment silently ignored (T5-15); "borç kapatıldı" on a partial payment (T5-11); error beside a working invite (T5-13) |
| copy_and_language | 3 | ISO dates on cash receipt and decision (T5-12) |
| accessibility_and_layout | 4 | 375 px resident screens wrap cleanly (judgment) |

Mean 3.0, experience 50.

## Per-stage scorecard (tester's estimate)

| Stage | Result | Execution | Experience | Notes |
|---|---|---|---|---|
| 1 SaaS onboarding | Pass | 100 | 75 | |
| 2 Units, import, first accrual | Pass | 100 | 67 | #1816, #1817 fixed |
| 3 Residents pay | Defects | 70 | 58 | T5-10 (#1767), T5-22 |
| 4 Bank, cash, move | Defects | 35 | 42 | T5-11, T5-13, T5-15, T5-16, T5-17 |
| 5 Accountant closes, pack | Pass | 100 | 75 | Both packs balance; differences explained |
| 6 Auditor review | Pass | 100 | 75 | Locked months stay listed (#1815 fixed) |
| 7 Year close, audit, assembly | Pass with defects | 70 | 58 | #1811 fixed; T5-07, T5-18, T5-19 |
| 8 Residents check the year | Defects | 70 | 58 | #1813, #1711 fixed; T5-20 |

Ledger health (checked after the year, and it was GREEN before the auditor stage): 5 automated invariants pass, 0 fail, 7 need a GUI journey.

First wrong figure: stage 4, the bank approval toast (T5-11) and the misbooked transfer (T5-15). The ledger stays internally consistent, so automated checks do not see it.

## Numbers checked

| Check | Expected | Shown |
|---|---|---|
| November accrual | 6.252,50 | 6.252,50 |
| November pack: charged / collected / open | 6.378,55 / 5.022,84 / 1.355,71 | same |
| December pack: charged / collected / open | 6.252,50 / 2.501,00 / 3.751,50 | same |
| Year income / debt | 12.631,05 / 5.107,21 | same |
| Flat D:5 year closing | 2.586,45 | 2.586,45 |
| Flat D:4 owner paid 3.857,79 | advance 1.335,95 visible on the year statement | missing (T5-20) |

## Previous run (5010196d)

Fixed: #1811 (assembly approval), #1812 (statements show Kesinleşti), #1813 (resident year statement and PDF), #1815 (locked months listed), #1810 (closed-month totals), #1816, #1817, #1711 (owner sees both flats' debt and switches). Still or again broken: #1767 (tenant receipt, T5-10); #1791 improved but the invite shows an error (T5-13).

## Test-environment steps

- Activation links: token digests set in the test database. Login as each role after a reload (a reload signs out in the e2e build).
- December accrual came from the scheduler tick; the simulated clock was moved forward.
- The e2e build does not run the fiscal-year start step: one SQL insert (fiscal_years CLOSING) and a restart of this tester's own backend process.

## Not driven

No expense, late-fee waiver, or meeting attendance and votes (decision recorded directly). #1776, #1814 not re-checked (tenant moved out with zero debt).

## Ambiguities

- A moved-out tenant keeps no access to own receipts or year statement; unclear if intended.
- Auditor cards for locked months include late fees booked after the close, so they differ from the frozen pack.
- The pasted bank line format (IBAN column) is not documented on screen.

## Screenshots

- [Valid transfers rejected as duplicates](screens/J-CHAIN-01-1.jpg)
- [Invite link with an error toast](screens/J-CHAIN-01-2.jpg)
