# J-CHAIN-01: one new site through all eight stages (cross-role)

Build a4fca20a. New site "Zincir Test Sitesi" (no preset), block A, 5 flats, one owner with two flats, one tenant who is replaced. Desktop 1280x800; resident stages at 375x812. Simulated clock 02.11.2026 - 01.01.2027.

## Goal

A SaaS admin onboards a site; manager, residents, accountant and auditor take it through months and a year on the screens, with ledger health.

## Result

**Rework. Execution 50, experience 64** (previous run: 85 / 64). All eight stages were reached and 2026 ends Kilitli, and most previous findings are fixed. The score drops because two money screens show wrong figures and one exit refund could not be approved by anyone without a test-database step.

Execution: goal 20 of 40 (reached only with recovery), on-screen numbers 15 of 30 (two wrong figures, all other checks exact), ledger invariants 15 of 15, no unexpected errors 0 of 15 (409 on reassignment approval).

| Criterion | Score | Evidence (fact unless said) |
|---|---|---|
| findability | 4 | Year statement is now at the top of Hesap Ekstresi; a moved-out tenant loses her history |
| efficiency | 4 | Cash advance for a debt-free flat, date pickers and site-clock defaults now work (judgment) |
| form_and_error_prevention | 3 | A reassignment that can never be approved is accepted; a short bank reference is dropped silently |
| money_readability | 3 | "BORÇ YOK ₺0,00" for a flat that owes 525,00; year statement shows a paid-out advance |
| feedback_and_states | 3 | Generic 409 on reassignment approval; refund refusal asks for a manager who does not exist |
| copy_and_language | 4 | Clear new messages for Google sign-in and passwords; one ISO date and one "[Uyarı]" tag left |
| accessibility_and_layout | 4 | 375 px screens wrap cleanly; one label overlap on reassignment (judgment) |

Mean 3.57, experience 64.

## Per-stage scorecard (tester's estimate)

| Stage | Result | Execution | Experience | Notes |
|---|---|---|---|---|
| 1 SaaS onboarding | Pass | 100 | 75 | |
| 2 Units, import, opening balances, first accrual | Defect | 85 | 67 | Opening debt shows as zero before first accrual |
| 3 Residents pay | Pass | 100 | 75 | |
| 4 Bank, cash, move, transfer | Defects | 60 | 50 | Exit refund deadlock; reassignment 409 |
| 5 Accountant closes, pack | Pass | 100 | 75 | |
| 6 Auditor review | Pass | 100 | 75 | |
| 7 Year close, audit, assembly | Defect | 70 | 67 | Paid-out advance on D:4; one test step for year start |
| 8 Residents check the year | Pass | 100 | 75 | Ali and Cem statements match what they paid |

## Numbers checked

| Check | Expected | Shown |
|---|---|---|
| November accrual | 6.252,50 | 6.252,50 |
| D:2 debt after opening balances, before accrual | 525,00 (525,88 with fee) | 0,00 "BORÇ YOK" on dues and home; 525,88 on aging |
| Two bank lines 1.000,00 + 500,00 on 1.250,50 | 1.250,50 debt, 249,50 advance | same (confirm dialog; list cards stale) |
| November pack: charged / collected / open | 6.273,23 / 5.475,25 / 797,98 | same; trial balance 26.250,18 both sides |
| Manager and accountant advance total | equal | 1.049,50 both |
| December close: charged / collected / open | 6.353,12 / 2.701,00 / 3.652,12 | same |
| Year income | 12.505,00 dues + 156,04 late fees = 12.661,04 | 12.661,04 |
| Year closing debt | 1.078,51 + 1.850,98 + 1.553,55 = 4.483,04 | 4.483,04 |
| D:3 year statement | paid 2.501,00, advance 1.099,00 | same, staff and resident |
| D:1 (Ali) year statement | paid 1.450,50, closing 1.078,51 | same |
| D:4 year statement advance after 500,00 was paid out | 0,00 | 500,00 |
| Opening balances in year pack | cash 1.100,00, bank 9.000,00, debts 525,00, reserve 2.000,00, bills 300,00 | same |

## Ledger health

`pm_ledger_health.py check --site-id 1` at the end: GREEN, 5 checks pass, 0 fail, 7 invariants need a GUI journey.

## Previous run (16f3ac15)

Fixed on screen: opening wizard refuses before confirm and keeps the checklist, accrual starts at the opening month, not-yet-due dues no longer "Gecikmeli", cash advance for a debt-free flat, fresh debt after approving a bank line, staff year statement shows the advance, equal advance totals, date inputs as GG.AA.YYYY, no false authority warning, Google sign-in message, password rules. Partly fixed: list cards for two lines of one flat, short bank references, two percentages for one figure, "[Uyarı]" tag in the year pack.

## Defects and observations in this run

1. (High) An exit refund cannot be approved on a site with one manager and an accountant with an active data agreement: the manager is told another manager must approve; the accountant has no such permission or screen.
2. (High) D:4 year statement shows "Avans bakiyesi ₺500,00" although 500,00 was refunded to the departed tenant before year end.
3. (Medium) After opening balances and before the first accrual, D:2 owing 525,00 shows "BORÇ YOK ₺0,00".
4. (Medium) A moved-out tenant sees "Tanımlı Daireniz Bulunmuyor"; her receipts are not listed and the header says "Blok D:0".
5. (Medium) A reassignment of a receipt whose advance was already used is accepted, then fails at approval with a generic message.
6. (Medium) With two bank lines for one flat, both cards show "Kısmi ödeme" and the full debt until one is approved.
7. (Low) Pasted headerless reference "REF-XYZ-9" is replaced by an "AUTO-..." reference.
8. (Low) 17,6 % and 18 % for the same collection figure.
9. (Low) Year-end pack still prints "[Uyarı]" after the open finding.
10. (Low) Recorded assembly decision shows "2027-01-01".
11. (Low) Audit rows written by the scheduler show "Bilinmeyen kullanıcı" (others say "Sistem").
12. (Low) "Hedef borçlunun açık borcu" text overlaps the payer-name label on reassignment.
13. (Low) Stale messages: IBAN bank-code error stays after editing, accrual success banner stays across visits, aging tab not refreshed right after accrual.
14. (Low, judgment) "Tüm daireleri indir (PDF)" downloads the whole year-end pack, whose per-flat table has no advance column.

## Test-environment steps

- Activation links: token digests set in the test database.
- Accountant data agreement revoked, refund approved by the manager, agreement restored (defect 1).
- `fiscal_years` 2026 set to CLOSING, then `/api/e2e/reload-state` (tick does not run the year start).
- `units.virtual_iban` of D:5 set to NULL to check the missing-IBAN state.
- One user's e-mail set to the sandbox Google account for one sign-in, then restored.
- Sandbox card checkout approved by posting the local checkout form.

## Not driven

- Exit refund line in the departed tenant's advance movements (A4-5): no reachable screen.
- Accrual past-due warning with a device date different from the site date.

## Ambiguities (tester's decision)

- Refund was stamped with the real clock (29.12.2026), not the site date (03.11): treated as a test-clock effect. It is still before year end, so defect 2 holds.
- Payment plan debt 1.791,30 against aging 1.793,06: late fee as of the last tick, not reported.

## Screenshots

- `screens/J-CHAIN-01-1.jpg`: D:2 "BORÇ YOK ₺0,00" after opening balances.
- `screens/J-CHAIN-01-2.jpg`: second bank line still showing the full debt.
- `screens/J-CHAIN-01-3.jpg`: D:4 year statement with the refunded advance.
