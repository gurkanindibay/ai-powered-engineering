# J-MGR-08: capital project, installments, contractor payment

**Execution 85/100 · Experience 57/100 · Quadrant: Works but painful**

Build 16f3ac15 · preset F8_CAPITAL (after the two J-MGR-07 sales) · 1280x800 and 375x812.

## Goal

Start a capital project, schedule installments, and pay a contractor.

## Steps

1. Aidat Yönetimi > Demirbaş & Yatırım > Yeni Proje Başlat (empty submit, then ₺10.000,01 in 3 installments).
2. Accrued installment 1 with its confirmation and result screen.
3. Kat Malikleri > Tahsil Et on A Blok D:7 (inspected) and D:2 (saved ₺476,19).
4. Hakedişler > Hakediş Kaydet: short IBAN, then ₺20.000,00 (refused), then ₺1.000,50.
5. Downloaded the audit CSV; repeated the view on 375x812.

## Result

Goal completed. 1.428,58 x 2 + 1.428,57 x 5 = 10.000,01; installment 1 = ₺3.333,33; reserve ₺1.726,19 - ₺1.000,50 = ₺725,69; ledger GREEN.
The D:2 collection taken on the new owner's row paid the former owner's installment.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 15 / 30 | D:2 payment booked against the other person's debt; dues rows show "Borç yok" beside open capital debt |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | Only the expected 409 over-reserve refusal |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Collect button on each owner row |
| Efficiency (UX-07) | 4 | Short paths |
| Form and error prevention (UX-05, UX-11) | 2 | Owner-row collection pays another owner's debt (screen 1) |
| Money readability (UX-08) | 2 | "Borç yok" next to ₺5.000,00 (screen 2) |
| Feedback and states (UX-09) | 4 | Accrual result lists the advance offset (screen 3); tab stays |
| Copy and language (UX-10) | 4 | Turkish; refusal does not state the available amount |
| Accessibility and layout | 4 | All actions reachable at 375 px |

## Since the previous run

- Fixed: owner-row Tahsil Et no longer pre-fills the whole share or pushes money to advance (#1987); CSV splits "Eski malik" lines (T2-09); accrual lists offset advances (T2-07); project stays selected (T2-08).
- Still open: none of the old findings reproduced.

## Findings

New: owner-row Tahsil Et allocates to another person's older debt; dues rows say "Borç yok" while showing open capital debt; flat Tahsilat Gir refuses any overpayment although it promises an advance; capital form dates default to the device date.

## Suggestions

- State the available reserve in the refusal and on the payment form.
- Ask to confirm a contractor payment before recording it.

## Ambiguities

- Should Tahsil Et on a project row pay that project and owner only, or the flat's oldest debt? Decided: at least never another person's debt.

## Screens

![Receipt on D:2](screens/J-MGR-08-1.jpg)

![Dues rows](screens/J-MGR-08-2.jpg)

![Advance offset result](screens/J-MGR-08-3.jpg)
