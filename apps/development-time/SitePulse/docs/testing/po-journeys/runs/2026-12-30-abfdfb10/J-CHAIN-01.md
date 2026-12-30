# J-CHAIN-01: one new site through all eight stages (cross-role)

Build abfdfb10. New site "Zincir Test Sitesi" (no preset), block A, 5 flats at ₺1.250,50, one owner with two flats, one tenant who is replaced. Desktop 1280x800; resident stages at 375x812. Simulated clock 02.11.2026 - 02.01.2027.

## Goal

A SaaS admin onboards a site; manager, residents, accountant and auditor take it through months and a year on the screens, with ledger health.

## Result

**Execution 90, experience 68** (previous run: 50 / 68). Quadrant: works but painful. All eight stages were reached and 2026 is Kilitli. The year closes with the true bank figure, the closed year keeps the cancelled December charge, and ledger health is GREEN. Left over: the December closing pack still drops that charge, a manager-added tenant's join application is accepted but cannot be approved, and the resident and staff year statements split D:2 differently.

Execution: goal 40 of 40, on-screen numbers 20 of 30, ledger invariants 15 of 15, console and network 15 of 15 (step-up 403s and expected 409s; dev-user 404s on the login page are a harness setting).

| Criterion | Score | Evidence (fact unless said) |
|---|---|---|
| findability | 4 | Exit refund approval is under Finans Masası > Finans işlemleri; the accountant home shows nothing waiting (judgment) |
| efficiency | 4 | Wizard, imports and closes are short (judgment) |
| form_and_error_prevention | 4 | Duplicate flat refusal names the number; wrong-bank IBAN is refused inline |
| money_readability | 3 | December pack says "Tahakkuk yok" for D:5 (screen 3); D:2 carry-over and late fee differ between staff and resident |
| feedback_and_states | 3 | Tenant application cannot be approved (screen 2), while the list card says approval may update the record |
| copy_and_language | 4 | "CORRECTION (CANCEL)" in the Turkish year-end pack; receipt notes now read "Kat maliki avansı" |
| accessibility_and_layout | 4 | 375 px screens wrap cleanly (judgment) |

## Per-stage scorecard (tester's estimate)

| Stage | Result | Execution | Experience | Notes |
|---|---|---|---|---|
| 1 SaaS onboarding | Pass | 100 | 75 | |
| 2 Units, import, opening balances, first accrual, invite | Defect | 85 | 67 | Join application accepted, approval impossible |
| 3 Residents pay | Pass | 100 | 75 | |
| 4 Bank, cash, move, refund | Pass | 100 | 75 | Refund reaches the books |
| 5 Accountant closes, pack | Defect | 85 | 67 | December pack omits the cancelled charge and its ₺500,00 |
| 6 Auditor review | Pass | 100 | 75 | Frozen open amounts |
| 7 Year close, audit, assembly | Pass | 100 | 71 | |
| 8 Residents check the year | Defect | 85 | 71 | D:1, D:3, D:5 match staff; D:2 closing matches, its parts do not |

## Numbers checked

| Check | Expected | Shown |
|---|---|---|
| D:2 opening ₺500,00 + fee ₺25,00, open on 02.11 | 525,83 | same |
| Bank lines 1.000,00 + 500,00 on 1.250,50 | 250,50 debt + 249,50 advance | same, preview and booking |
| November close: charged / collected / open | 6.273,20 / 5.476,17 / 797,03 | same; trial balance 23.749,24 both sides |
| Auditor's November line on 20.12 and 02.01 | open 797,03 | same |
| Bank after the ₺500,00 refund | 15.201,00 | 15.201,00; year-end bank check passes; account 340 balance 0,00 |
| D:1 year statement | 2.501,00 + 28,01 - 1.450,50 = 1.078,51 | same, resident and staff |
| D:2 year statement | 525,00 + 2.501,00 + 93,70 - 1.000,00 = 2.119,70 | staff and PDF same; resident and its PDF: 500,00 + 2.501,00 + 118,70 - 1.000,00 = 2.119,70 |
| D:3 year statement | 2.501,00 + 26,69 - 1.500,00 = 1.027,69 | same |
| D:5 year statement (December debt cancelled on 02.01) | 760,92 principal + 13,95 late fee = 774,87 | 774,87, staff and owner |
| Sum of year-end debts | 6.284,62 | same on pack, audit report and statements |

## Ledger health

`pm_ledger_health.py check --site-id 1 --db sitepulse_journey_6`: **GREEN**, 5 pass, 0 fail, 7 need a GUI journey (run after the cancellation and again after the year lock).

## Previous run (b12422c5)

Fixed on screen: exit refund posted (#2172 A1-1), I1 after cancelling a partly paid charge (A1-3), auditor month line (#2176 E1-2), join link no longer claims an account exists (#2177 F1-2), receipt note role name (#2179 H1-2). Also seen fixed: year-end PDF 642 line (E1-4), household invite on an empty flat (F1-1), duplicate flat message (H1-3). Partly fixed: cancellation after year end (A1-2).

## Defects and observations in this run

1. (Medium, partly fixed #2172) The December closing pack, closed after a cancellation decided in January, shows "Tahakkuk yok" for D:5 and leaves its ₺500,00 out of Tahsilat (449,50), while the year-end pack keeps the charge (2.501,00) and counts the payment (1.750,50).
2. (Medium, follow-on of #2177) Tenant change with a new person, app invite from the success screen, tenant applies: accepted, but "Onayla" is disabled because the flat already has a tenant (that same person). The person stays "Giriş hesabı yok"; the advice on screen is to run another tenant change.
3. (Medium) D:2 year statement: staff show opening 525,00 and late fee 93,70; the resident screen and PDF show carried-over 500,00 and late fee 118,70.
4. (Low) Cancellation preview shows only "Kalan anapara 760,92 → 0,00". It omits the ₺500,00 that moves to advance and the ₺26,91 late fee that is cancelled.
5. (Low) Year-end pack PDF section 5 prints "CORRECTION (CANCEL)".

## Test-environment steps

- Activation links: token digests set in the test database, then `/api/e2e/reload-state`.
- `fiscal_years` 2026 set to CLOSING and reloaded (the year-close button follows the device clock).
- The cancellation's `decided_at` set to 02.01.2027 (the backend stamps decisions with the real clock), then reloaded before the December close.
- Sandbox card checkout approved by posting the local checkout form.

## Not driven

- Production scheduler loop, bank file upload of a real bank workbook, auditor finding, KVKK, D:3 credit note, virman screens, cancellation after year end without a reload.

## Ambiguities (tester's decision)

- Refund, decision and correction stamps use the real clock (30.12.2026), not the site date: treated as a test-clock effect.
- Whether a month closed after a later-dated cancellation should still list the charge: taken from the #2172 expectation ("2026 keeps the December charge").

## Screenshots

- `screens/J-CHAIN-01-1.jpg`: year-end bank check passes with the true statement figure.
- `screens/J-CHAIN-01-2.jpg`: tenant application that cannot be approved.
- `screens/J-CHAIN-01-3.jpg`: December closing pack, "Tahakkuk yok" for D:5.
