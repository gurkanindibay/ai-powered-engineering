# J-MGR-08: capital project, installments, contractor payment

**Execution 100/100 · Experience 68/100 · Quadrant: Works but painful**

Build a4fca20a · preset F8_CAPITAL (after the two J-MGR-07 sales) · 1280x800 and 375x812.

## Goal

Start a capital project, schedule installments, and pay a contractor.

## Steps

1. Aidat Yönetimi > Demirbaş & Yatırım > Yeni Proje Başlat (empty submit, then ₺10.000,01 in 3 installments).
2. Accrued installment 1 with its confirmation and result screen.
3. Kat Malikleri > Tahsil Et on D:2 (saved ₺476,19) and D:7 (inspected).
4. Hakedişler > Hakediş Kaydet: short IBAN, then ₺20.000,00 (refused), then ₺476,19.
5. Downloaded the audit CSV of both projects; repeated the view on 375x812.
6. Extra check: flat Tahsilat Gir on D:3 with ₺9.000,00 and with the date moved to 01.11.2026 (not saved).

## Result

Goal completed. Installments 3.333,33 + 3.333,33 + 3.333,35 = 10.000,01; 7 x ₺476,19 = ₺3.333,33; reserve ₺1.726,19 - ₺476,19 = ₺1.250,00; ledger GREEN.
The D:2 collection paid the new owner's own installment. The contractor payment is dated 29.12.2026 (device) although the site date is 19.11.2026.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Shares, receipt, reserve and dues rows equal the database |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | Only the expected 409 over-reserve refusal |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Collect button on each owner row |
| Efficiency (UX-07) | 4 | Short paths |
| Form and error prevention (UX-05, UX-11) | 3 | Contractor payment has no date field and takes the device date (screen 3); no confirmation |
| Money readability (UX-08) | 3 | Reserve card is the total of all projects while the payment limit is per project |
| Feedback and states (UX-09) | 4 | Accrual result lists the advance offset |
| Copy and language (UX-10) | 4 | Turkish; refusal does not state the available amount |
| Accessibility and layout | 4 | All actions reachable at 375 px; contractor form has an empty title bar |

## Since the previous run

- Fixed: owner-row Tahsil Et pays that owner's project installment (#2077); unpaid capital shows "Açık Borç" and totals include it (#2079); project dates default from the site date (#2091 I1-1); flat Tahsilat Gir moves the excess to advance and follows the chosen date (#2080 A4-1, A4-4).
- Still open: none of the old findings reproduced.

## Findings

(Fact, Medium) Contractor payment is dated with the device date (29.12.2026, site date 19.11.2026), on screen and in the audit CSV.

## Suggestions

- Show the available project balance on the payment form and in the refusal; add a payment date field.

## Ambiguities

- The audit CSV header row of the seeded project shows 29.12.2026; decided: seeded data without a start date, not filed.

## Screens

![Allocation preview on D:2](screens/J-MGR-08-1.jpg)

![Owner rows after collection](screens/J-MGR-08-2.jpg)

![Contractor payment dated by the device](screens/J-MGR-08-3.jpg)
