# J-MGR-08: capital project, installments, contractor payment

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

Build b94fac72 · preset F8_CAPITAL (after the J-MGR-07 sales) · 1280x800 and 375x812.

## Goal

Start a capital project, schedule installments, and pay a contractor.

## Steps

1. Aidat Yönetimi > Demirbaş & Yatırım > Yeni Proje Başlat (empty submit, then ₺10.000,01 in 3 installments).
2. Accrued installment 1 with its confirmation.
3. Kat Malikleri > Tahsil Et on D:2, saved ₺476,19.
4. Hakedişler > Hakediş Kaydet: short IBAN, then ₺20.000,00 (refused), then ₺476,19.
5. Downloaded the audit CSV; repeated the view on 375x812.
6. Extra check: flat Tahsilat Gir on D:3 with ₺9.000,00, date moved to 01.11.2026 (not saved).

## Result

Goal completed. Installments 3.333,33 + 3.333,33 + 3.333,35 = 10.000,01; 7 x ₺476,19 = ₺3.333,33; collected ₺476,19, paid ₺476,19, reserve ₺0,00.
The contractor payment defaults to and is saved with the site date 19.11.2026. D:3 preview: 1.675,00 + 5.000,00 + 476,19 + advance 1.848,81 = 9.000,00 (at 01.11.2026: 1.630,00 and 1.893,81).

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Shares, receipt and disbursement equal the database |
| Ledger invariants | 15 / 15 | No automated check failed |
| Console and network | 15 / 15 | Only the expected 409 over-reserve refusal |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Collect button on each owner row |
| Efficiency (UX-07) | 4 | Short paths |
| Form and error prevention (UX-05, UX-11) | 4 | Payment form has a date field with the site date (screen 2) |
| Money readability (UX-08) | 3 | Reserve card is the total of all projects while the payment limit is per project; the split preview says "Taksit tutarı ₺3.333,33" although the third is ₺3.333,35 |
| Feedback and states (UX-09) | 4 | Clear toasts |
| Copy and language (UX-10) | 4 | Turkish; refusal does not state the available amount |
| Accessibility and layout | 4 | Actions reachable at 375 px; the "Müteahhit / Tedarikçi Hakediş Ödemeleri" title is cut off |

## Since the previous run

- Fixed: contractor payment has a date field and uses the site date (#2119 G1-1), also in the audit CSV.
- Still open: none.

## Findings

(Judgment, Low) At 375 px the Hakedişler section title is truncated ("Müteahhit / Tedarikçi Ha...").

## Suggestions

- Show the available project balance on the payment form and in the refusal.

## Ambiguities

- Project start date defaults to the first due date (19.12.2026), not the site date; decided: intended.

## Screens

![Allocation preview on D:2](screens/J-MGR-08-1.jpg)

![Payment form with site date](screens/J-MGR-08-2.jpg)
