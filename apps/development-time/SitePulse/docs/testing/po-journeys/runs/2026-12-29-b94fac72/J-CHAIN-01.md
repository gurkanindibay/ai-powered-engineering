# J-CHAIN-01: one new site through all eight stages (cross-role)

Build b94fac72. New site "Zincir Test Sitesi" (no preset), block A, 5 flats at ₺1.250,50, one owner with two flats, one tenant who is replaced. Desktop 1280x800; resident stages at 375x812. Simulated clock 02.11.2026 - 02.01.2027.

## Goal

A SaaS admin onboards a site; manager, residents, accountant and auditor take it through months and a year on the screens, with ledger health.

## Result

**Execution 85, experience 71** (previous run: 50 / 64). The scores fall in the ship-ready quadrant, but the build is **not shippable**: the scheduled monthly accrual no longer applies advances to new dues (Critical). All eight stages were reached and 2026 ends Kilitli.

Execution: goal 40 of 40, on-screen numbers 15 of 30 (advance not applied, so debt and late fee are wrong), ledger invariants 15 of 15, console and network 15 of 15 (only step-up 403s and the expected 409 refusals).

| Criterion | Score | Evidence (fact unless said) |
|---|---|---|
| findability | 4 | Past flats, year statement and approval queues are easy to reach; moved-out tenant's "Tümü" is empty |
| efficiency | 4 | Wizard, imports and closes are short (judgment) |
| form_and_error_prevention | 4 | An impossible reassignment is refused at request with the reason |
| money_readability | 3 | Debt ₺1.260,92 next to advance +₺249,50 (screen 1); staff and resident year figures differ |
| feedback_and_states | 4 | Clear refusals and notes; aging refreshes at once |
| copy_and_language | 4 | ₺249.50 written with a dot; "Daire alacakları" has two meanings |
| accessibility_and_layout | 4 | 375 px screens wrap cleanly (judgment) |

## Per-stage scorecard (tester's estimate)

| Stage | Result | Execution | Experience | Notes |
|---|---|---|---|---|
| 1 SaaS onboarding | Pass | 100 | 75 | |
| 2 Units, import, opening balances, first accrual | Pass | 100 | 75 | Opening debt now shown before accrual |
| 3 Residents pay | Pass | 100 | 75 | |
| 4 Bank, cash, move, transfer | Defect | 85 | 71 | Moved-out tenant's "Blok D:0"; refusal amount format |
| 5 Accountant closes, pack | Defect | 70 | 71 | Scheduled December accrual left the advance unapplied |
| 6 Auditor review | Pass | 100 | 75 | |
| 7 Year close, audit, assembly | Pass | 85 | 71 | Year start needed a test step |
| 8 Residents check the year | Defect | 85 | 67 | D:3 resident figures differ from the staff statement |

## Numbers checked

| Check | Expected | Shown |
|---|---|---|
| D:2 debt after opening balances, before accrual | 525,00 (525,88 with fee) | Kalan Borç 525,00; D:2 525,88 |
| November accrual / aging total | 6.252,50 / 6.778,38 | same |
| Two bank lines 1.000,00 + 500,00 on 1.250,50 | second card 250,50 debt + 249,50 advance | same |
| November close: charged / collected / open | 6.287,93 / 5.002,00 / 1.285,93 | same; trial balance 24.985,64 both sides |
| D:3 after December scheduled accrual | advance 249,50 applied, debt 1.001,00 before fees | debt 1.250,50 (1.260,92 on 20.12) and advance 249,50 |
| December close: charged / collected / open | | 6.394,57 / 1.819,09 / 4.575,48 (adds up) |
| Year income | 12.505,00 - 10,00 + 256,37 = 12.751,37 | same |
| Year closing debt | 1.078,51 + 1.173,37 + 1.277,72 + 1.283,85 = 4.813,45 | same |
| D:1 year statement | paid 1.450,50, closing 1.078,51 | same, resident and pack |
| D:2 year statement | 525,00 + 2.501,00 + 147,37 - 2.000,00 = 1.173,37 | same |
| D:3 year statement | same lines for staff and resident | staff: 2.501,00 / 37,30 / -10,08; resident: 2.491,00 / 37,22; both close 1.277,72 |
| D:4 advance after 500,00 was paid out | 0,00 | no advance line; pack shows 0,00 |

## Ledger health

`pm_ledger_health.py check --site-id 1` at the end: GREEN, 5 checks pass, 0 fail, 7 invariants need a GUI journey. It does not check that an advance was applied to new dues.

## Previous run (a4fca20a)

Fixed on screen: opening debt before accrual, one collection rate on home and Aidat, exit refund approval by the accountant, second bank line card, REF-XYZ-9 kept, refusal of an impossible reassignment, refunded advance gone from the year statement, ISO decision date, "[Uyarı]" tag, avans column in the year pack, "Sistem" on scheduler audit rows, stale IBAN error and aging. Partly fixed: moved-out tenant history (past flat readable; "Blok D:0" and empty "Tümü" remain).

## Defects and observations in this run

1. (Critical, regression of #2120) Scheduled accrual cannot apply advances: the backend logs "advance offset incomplete: unit 3 (OWNER): Transfer was not recorded: Scheduler identity cannot perform this action". The flat keeps the advance, owes the full month and is charged a late fee. `scheduler.rs` now runs the accrual, including the offset sweep, as `dues-scheduler`, which the database trigger allows to write only `dues_liabilities`, `dues_periods` and `advance_ledger_entries`.
2. (Medium, regression of #2114) Moved-out tenant: Dairem shows "Hane Sakinleri (Blok D:0)"; home "Tümü" says there is no approved receipt although one exists under "Geçmiş dairelerim".
3. (Medium) D:3 year statement: staff screen and pack show accrual 2.501,00, late fee 37,30, correction -10,08; the owner sees 2.491,00 and 37,22 with no correction line.
4. (Medium, judgment) Aidat page on 20.12 shows two "all periods" open totals: ₺7.994,26 (Toplam Açık Alacak) and ₺7.426,38 (Tüm dönemler bugün açık); the second leaves out the opening debt.
5. (Low) Reassignment refusal writes "₺249.50" and "₺0.00" instead of 249,50 and 0,00.
6. (Low, judgment) "Daire alacakları" means advances in the opening balances and year pack, and debts in the year-end audit report.

## Test-environment steps

- Activation links: token digests set in the test database.
- `fiscal_years` 2026 set to CLOSING, then `/api/e2e/reload-state` (the e2e tick does not run the year start).
- Sandbox card checkout approved by posting the local checkout form.
- A ₺10,00 credit note on D:3 (manager, accountant approves) was used to apply the stuck advance for the reassignment check.

## Not driven

- Manual-accrual advance offset on this build, bank file upload, auditor finding, KVKK, resident year-statement PDF, the new tenant's sign-in.

## Ambiguities (tester's decision)

- The refund is dated 29.12.2026 (real clock), not the site date 10.11.2026: treated as a test-clock effect.
- "Tüm daireleri indir (PDF)" still downloads the year-end pack; its flat table now has an Avans column, so the earlier finding counts as fixed.
- A four-character reference ("AB-7") is replaced by AUTO-...: by the parser's five-character rule, not reported.
- The accrual line "tahakkuku tamam" stays across visits: read as a status line, not a stale banner.

## Screenshots

- `screens/J-CHAIN-01-1.jpg`: D:3 owes ₺1.260,92 with a late fee while holding a ₺249,50 advance.
- `screens/J-CHAIN-01-2.jpg`: moved-out tenant, "Blok D:0".
- `screens/J-CHAIN-01-3.jpg`: reassignment refused with the reason (amounts with a dot).
