# J-CHAIN-01: one new site through all eight stages (cross-role)

Build b12422c5. New site "Zincir Test Sitesi" (no preset), block A, 5 flats at ₺1.250,50, one owner with two flats, one tenant who is replaced. Desktop 1280x800; resident stages at 375x812. Simulated clock 02.11.2026 - 01.02.2027.

## Goal

A SaaS admin onboards a site; manager, residents, accountant and auditor take it through months and a year on the screens, with ledger health.

## Result

**Execution 50, experience 68** (previous run: 85 / 71). Quadrant: rework. All eight stages were reached and 2026 ends Kilitli. The Critical advance-offset defect is fixed. The score drops because the year close can only be passed with a wrong bank statement figure (approved refund never reaches the books), a cancellation after year end still changes the closed year, and ledger health ends RED.

Execution: goal 20 of 40 (recovery: a wrong bank figure), on-screen numbers 15 of 30, ledger invariants 0 of 15 (I1 fails), console and network 15 of 15 (step-up 403s and expected 409s; dev-user 404s on the login page are a harness setting).

| Criterion | Score | Evidence (fact unless said) |
|---|---|---|
| findability | 4 | Exit refund approval sits under Finans Masası > Finans işlemleri; the accountant home shows nothing waiting (judgment) |
| efficiency | 4 | Wizard, imports and closes are short (judgment) |
| form_and_error_prevention | 4 | Virman over the advance and impossible reassignment are refused with the reason |
| money_readability | 3 | Staff year statement of D:5 closes at -₺500,00, the owner's at ₺0,00 (screen 2); auditor month line does not add up (screen 3) |
| feedback_and_states | 3 | The invite link refuses a new tenant with "an account already exists" although she has none |
| copy_and_language | 4 | "OWNER avansı" in a Turkish receipt note |
| accessibility_and_layout | 4 | 375 px screens wrap cleanly (judgment) |

## Per-stage scorecard (tester's estimate)

| Stage | Result | Execution | Experience | Notes |
|---|---|---|---|---|
| 1 SaaS onboarding | Pass | 100 | 75 | |
| 2 Units, import, opening balances, first accrual, invite | Defect (minor) | 90 | 71 | New tenant invite link dead end |
| 3 Residents pay | Pass | 100 | 75 | |
| 4 Bank, cash, move, refund | Defect | 70 | 71 | Refund approved but not posted to the books |
| 5 Accountant closes, pack | Pass | 100 | 75 | December advance offset applied by the scheduler |
| 6 Auditor review | Defect | 85 | 67 | Month line: charged - collected is not open |
| 7 Year close, audit, assembly | Defect | 50 | 58 | Bank check blocks on the unposted refund; cancelled debt year figures |
| 8 Residents check the year | Defect | 85 | 71 | D:1 to D:4 match staff; D:5 differs |

## Numbers checked

| Check | Expected | Shown |
|---|---|---|
| D:2 opening debt with fee, before accrual | 525,88 | same |
| Bank lines 1.000,00 + 500,00 on 1.250,50 | 250,50 debt + 249,50 advance | same |
| November close: charged / collected / open | 6.288,05 / 5.470,80 / 817,25 | same; trial balance 24.790,26 both sides |
| Auditor's November line on 20.12 and 02.01 | open 817,25 | 842,67, later 860,06, beside 6.288,05 / 5.470,80 |
| D:3 after the December scheduled accrual | advance 0,00, debt 1.001,00 (1.009,34 on 20.12) | same |
| December close: charged / collected / open | | 5.101,20 / 1.710,42 / 3.390,78 (adds up; D:5 cash 500,00 is not counted) |
| Year-end bank balance after the 500,00 refund | 16.461,92 | 16.961,92; account 340 keeps 500,00 |
| D:1 year statement | 2.501,00 + 28,01 - 1.450,50 = 1.078,51 | same, resident and staff |
| D:2 year statement | 525,00 + 2.501,00 + 115,23 - 1.000,00 = 2.141,23 | same |
| D:3 year statement | 2.501,00 + 26,51 - 10,07 - 1.500,00 = 1.017,44 | same, resident, resident PDF and staff |
| D:5 year statement (December debt cancelled on 02.01) | owes 760,92 principal plus late fee on 31.12 | staff -500,00, owner 0,00; December charge missing |

## Ledger health

`pm_ledger_health.py check --site-id 1 --db sitepulse_journey_6`: **RED**, 4 pass, 1 fail, 7 need a GUI journey. I1: liability 11 is CANCELLED and still records paid 500,00 (489,58 + 10,42).

## Previous run (b94fac72)

Fixed on screen: scheduled accrual applies advances, departed tenant's past flat and receipts (no "Blok D:0"), D:3 staff and owner statements match, the two open totals agree and the period card says what it leaves out, "Daire borçları" on the audit report, reassignment refusal with a decimal comma. Not fully fixed: cancellation after year end (#2165).

## Defects and observations in this run

1. (High) An approved exit refund (₺500,00) is never posted to the general ledger: bank stays 16.961,92, account 340 keeps 500,00, and the year-close bank check blocks on the true statement figure.
2. (High, regression of #2165) A December debt with 500,00 paid, cancelled in January, loses its December charge after a state reload from the database (same loader as a restart): the journal dates the accrual 02.01.2027, the year closes at -500,00 for staff and 0,00 for the owner. `db/sync_loaders_ledger.rs` loads no CANCELLED liabilities. The path without a reload was not run.
3. (Medium) The auditor's closed-month line shows a live "Açık" next to frozen "Tahakkuk" and "Tahsil".
4. (Medium) Join link for a tenant the manager added: "Bu e-posta adresi ile zaten kayıtlı bir hesap bulunuyor", but no account exists; the manager has to use "Giriş hesabı aç".
5. (Medium) Ledger health RED (I1) after cancelling a partly paid charge.
6. (Low) Receipt note "Avans mahsubu (otomatik): OWNER avansı açık borca mahsup edildi".

## Test-environment steps

- Activation links: token digests set in the test database.
- `fiscal_years` 2026 set to CLOSING, then `/api/e2e/reload-state`.
- The cancellation's `decided_at` set to 02.01.2027 (the backend stamps decisions with the real clock), before the same reload.
- Sandbox card checkout approved by posting the local checkout form.
- To get past the year-close bank check, 16.961,92 was entered as the statement balance (the true figure is 16.461,92).
- After the year was locked: cash overpayment on D:1, a capital project and a clock tick to 01.02.2027 to reach the virman screens.

## Not driven

- Production scheduler loop (the real clock already has December accrued), bank file upload, auditor finding, KVKK, demirbaş virman success and server-side refusal messages, cancellation after year end without a reload.

## Ambiguities (tester's decision)

- Refund, decision and correction stamps use the real clock (29.12.2026), not the site date: treated as a test-clock effect.
- December close leaves out the 500,00 collected on the debt cancelled before the close: reported inside defect 2, not separately.
- A departed tenant's Dairem asks him to get an invite link, and home says there is no account movement although "Geçmiş dairelerim" has receipts: judged acceptable.

## Screenshots

- `screens/J-CHAIN-01-1.jpg`: year-close bank check, difference -₺500,00 with the true statement figure.
- `screens/J-CHAIN-01-2.jpg`: D:5 year statement closes at -₺500,00.
- `screens/J-CHAIN-01-3.jpg`: auditor month line, 6.288,05 - 5.470,80 shown as 842,67 open.
