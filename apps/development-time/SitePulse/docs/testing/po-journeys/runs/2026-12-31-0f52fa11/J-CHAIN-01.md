# J-CHAIN-01: one new site through all eight stages (cross-role)

Build 0f52fa11. New site "Zincir Test Sitesi" (no preset), block A, 5 flats at ₺1.250,50, one owner with two flats, one tenant who is replaced. Desktop 1280x800; resident, join and payment screens at 375x812. Simulated clock 02.11.2026 - 02.01.2027.

## Goal

A SaaS admin onboards a site; manager, residents, accountant and auditor take it through months and a year on the screens, with ledger health.

## Result

**Execution 100, experience 75** (previous run: 90 / 68). Quadrant: ship-ready. All eight stages passed and 2026 is Kilitli. The five defects of the previous run are fixed on screen. Staff and resident year statements match for every flat checked. Left over: a cancelled charge leaves the flat statement without a trace, and a few smaller issues below.

Execution: goal 40 of 40, on-screen numbers 30 of 30, ledger invariants 15 of 15, console and network 15 of 15 (step-up 403s; dev-user 404s on the login page are a harness setting; 401s from the tester's own first activation attempts).

| Criterion | Score | Evidence (fact unless said) |
|---|---|---|
| findability | 4 | Exit refund is now listed on the accountant home; a pending accrual correction is not (judgment) |
| efficiency | 4 | Setup, imports and closes are short (judgment) |
| form_and_error_prevention | 4 | Cancellation preview is complete (screen 2); the approver's confirm dialog shows no amounts |
| money_readability | 4 | Year figures match everywhere (screen 3); December and the ₺500,00 credit are missing from D:5 movements (screen 1) |
| feedback_and_states | 4 | Join card warns about "a registered resident" who is the applicant |
| copy_and_language | 4 | "Tüm daireleri indir" delivers the general assembly file; "Açılış bakiyesi" vs "Devreden bakiye" |
| accessibility_and_layout | 4 | 375 px screens wrap cleanly; long flat statement (judgment) |

## What would make each score a 5

| Criterion | Change |
|---|---|
| findability | List pending accrual corrections under "waiting for your approval" on the accountant home |
| efficiency | Offer the month close and the year close from one accountant task list, with the due step first |
| form_and_error_prevention | Repeat remaining principal, advance credit and cancelled late fee on the pending correction card and in "Düzeltmeyi Onayla" |
| money_readability | Keep the cancelled December line (marked İptal) and the +₺500,00 advance movement on the flat statement; break down "Mutabakat farkı" in the closing pack |
| feedback_and_states | When the applicant is the flat's recorded tenant, say "approval gives this person a login" on the card |
| copy_and_language | Rename "Tüm daireleri indir (PDF)" to what it downloads (or download the statements); use one term for the opening balance |
| accessibility_and_layout | Collapse aging buckets that are ₺0,00 on the 375 px statement |

## Per-stage scorecard (tester's estimate)

| Stage | Result | Execution | Experience | Notes |
|---|---|---|---|---|
| 1 SaaS onboarding | Pass | 100 | 75 | |
| 2 Units, import, opening balances, first accrual, invite | Pass | 100 | 75 | Join application of a manager-added tenant approved; login works |
| 3 Residents pay | Pass | 100 | 75 | |
| 4 Bank, cash, move, refund | Pass | 100 | 75 | |
| 5 Accountant closes, pack | Pass | 100 | 75 | December pack keeps the cancelled charge and its ₺500,00 |
| 6 Auditor review | Pass | 100 | 75 | |
| 7 Year close, audit, assembly | Pass | 100 | 71 | "Tüm daireleri indir" returns the year-end file |
| 8 Residents check the year | Pass | 100 | 71 | Figures match; cancellation not visible in movements |

## Numbers checked

| Check | Expected | Shown |
|---|---|---|
| D:2 opening ₺500,00 + fee ₺25,00, open on 02.11 | 525,83 | same |
| Card part payment D:2 ₺1.000,00 on 1.776,33 | 776,33 left | same |
| Bank lines 1.000,00 + 500,00 on D:3 | debt cleared, 242,82 advance | same, preview and December charge 1.007,68 |
| Tenant exit refund | ₺500,00, account balance 0 | approved by accountant; D:4 advance 0,00 |
| November close: charged / collected / open | 6.316,61 / 5.518,28 / 798,33 | same on dialog, auditor line and pack |
| Cancel December D:5 (₺500,00 paid) | 750,50 → 0, 500,00 to advance, 22,52 fee cancelled | same in preview |
| December pack D:5 | charge 1.250,50, collected 500,00 | same |
| D:1 year statement | 2.501,00 - 1.450,50 = 1.050,50 | same, resident and year file |
| D:2 year statement | 525,00 + 2.501,00 + 22,83 - 1.000,00 = 2.048,83 | same: staff, staff PDF, resident, resident PDF |
| D:3 year statement | 2.501,00 + 6,68 - 1.500,00 = 1.007,68 | same |
| D:5 year statement | 2.501,00 + 35,43 - 1.785,93 = 750,50 | same |
| Sum of year-end debts | 6.108,01 | same on close wizard, file, audit report, statements |

## Ledger health

`pm_ledger_health.py check --site-id 1 --db sitepulse_journey_6`: **GREEN**, 5 pass, 0 fail, 7 need a GUI journey (run after the exit refund stage and again after the year lock).

## Previous run (abfdfb10)

| Item | Verdict |
|---|---|
| #2216 B1-1 December pack drops the cancelled charge | FIXED |
| #2216 B1-2 carry-over and late fee differ staff vs resident | FIXED |
| #2218 D1-1 join application cannot be approved | FIXED |
| #2219 E1-3 cancellation preview | FIXED |
| #2220 F1-2 raw codes "CORRECTION (CANCEL)" | FIXED ("Düzeltme (İptal)") |
| #2225 UX4-1 nothing waiting on accountant home | FIXED for the exit refund |

## Defects and observations in this run

1. (Medium, fact) After the December charge of D:5 is cancelled, "Dönem hareketleri" (resident and staff) shows Kasım and Ocak only, and "Avans hareketleri" shows -₺500,00 without the +₺500,00 credit. The year statement and a receipt still name December (screen 1).
2. (Low, fact) Year page > "Yıllık daire ekstreleri" > "Tüm daireleri indir (PDF)" downloads `yil-sonu-2026.pdf`, the general assembly year-end file, not the flat statements.
3. (Low, judgment) Pending application card of a manager-added tenant warns "Bu dairede kayıtlı sakin var (Selin Yurt) ... önce Kiracı Değişikliği", although the warning names the applicant; the approval dialog then says it links to this person.
4. (Low, judgment) The accountant home and "İşlem bekleyen talepler" do not list a pending accrual correction; the month close only says one is pending.
5. (Low, judgment) The pending correction card and "Düzeltmeyi Onayla" show the charge ₺1.250,50 but not the remaining principal, advance credit or cancelled fee.
6. (Low, fact) Opening a second activation link in the same tab, after one activation succeeded, still shows "Hesabınız hazır"; the new link needs a page reload.

## Test-environment steps

- Activation links: token digests set in the test database (as the e2e support does).
- Sandbox card checkout approved by posting the local checkout form.
- `fiscal_years` 2026 set to CLOSING and reloaded: the e2e stack disables background timers and the clock tick does not start the year close.
- No decision date edit was needed: the real clock was already 01.01.2027.

## Not driven

- Production scheduler loop, a real bank workbook, auditor finding, KVKK, credit note, virman screens, reopening a month, Selin's first password change.

## Ambiguities (tester's decision)

- Refund, decision and correction stamps use the real clock (01.01.2027), not the site date. So the year file and Deniz's 2026 statement still show the ₺500,00 advance that was refunded "after year end": treated as a test-clock effect.
- December close figures "Kalan borç ₺5.309,68" include the later cancelled ₺750,50: taken as the month-end position (#2172, #2216).
- The year-end "Her inceleme döneminin denetçi incelemesi tamamlandı" check passed while December was not yet marked reviewed: assumed the review period is longer than a month.

## Screenshots

- `screens/J-CHAIN-01-1.jpg`: D:5 statement without the December line or the ₺500,00 credit.
- `screens/J-CHAIN-01-2.jpg`: cancellation preview with advance and cancelled late fee.
- `screens/J-CHAIN-01-3.jpg`: resident year statement D:2 matching the staff figures.
