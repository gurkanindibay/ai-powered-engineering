# J-MGR-08: capital project, installments, contractor payment

**Execution 100/100 · Experience 61/100 · Quadrant: Works but painful**

Build 5cb020f8 · preset F8_CAPITAL (after the two J-MGR-07 sales) · 1280x800 and 375x812.

## Goal

Start a capital project, schedule installments, and pay a contractor.

## Steps

1. Aidat Yönetimi > Demirbaş & Yatırım > Yeni Proje Başlat (empty submit, then ₺10.000,01 in 3 installments).
2. Accrued installment 1 with its confirmation.
3. Kat Malikleri > Tahsil Et on D:7; reduced the prefilled amount to ₺5.000,00.
4. Hakedişler > Hakediş Kaydet: short IBAN, then ₺20.000,00 (refused), then ₺4.000,50.
5. Downloaded the audit CSV; repeated the view on 375x812.

Clicks: about 6 for the project and accrual, 6 to pay the contractor.

## Result

Goal completed. 3.333,33 + 3.333,33 + 3.333,35 = 10.000,01; 7 x ₺476,19 = ₺3.333,33; reserve ₺6.250,00 - ₺4.000,50 = ₺2.249,50; ledger GREEN.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Screen equals database |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | Only the expected 409 over-reserve refusal |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Collect button now on each owner row |
| Efficiency (UX-07) | 4 | Short paths |
| Form and error prevention (UX-05, UX-11) | 2 | Prefilled amount would mostly become advance (screen 1) |
| Money readability (UX-08) | 3 | Four clear totals; CSV owner attribution wrong |
| Feedback and states (UX-09) | 3 | Tab jumps to another project (screen 2); silent advance offset |
| Copy and language (UX-10) | 4 | Turkish; refusal does not state the available amount |
| Accessibility and layout | 4 | All actions reachable at 375 px |

## Since the previous run

- Fixed: owner-row collection exists and payer role defaults to owner (#1800); "Yeni Proje Başlat" visible on phones (#1856); capital content is at the top (#1801); Turkish CSV.
- Still open: none of the old findings reproduced.

## Findings

T2-06, T2-07, T2-08, T2-09.

## Suggestions

- State the available reserve in the refusal and on the payment form.
- Ask to confirm a contractor payment (amount, firm, IBAN) before recording it.

## Ambiguities

- Contractor payment needs no password or second approver. Decided: not a defect without a stated rule.
- Rounding remainder sits wholly on the last installment (₺3.333,35). Accepted.

## Screens

![Prefilled collection](screens/J-MGR-08-1.jpg)

![Project tab after accrual](screens/J-MGR-08-2.jpg)
