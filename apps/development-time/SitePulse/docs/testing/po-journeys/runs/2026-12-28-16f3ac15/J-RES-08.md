# J-RES-08: Understand my capital project installments and pay one

Build 16f3ac15, preset F8_CAPITAL, persona Ayşe Kaya (owner, A-1), 375x812.

## Goal

Understand my capital project installments and pay one.

## Steps

1. Home: "Demirbaş Toplamı ₺5.000,00", "Detay": budget ₺105.000,00, flat share ₺15.000,00, accrued ₺5.000,00, remaining share ₺15.000,00, three installments (two estimated).
2. "Ödeme Yap": the statement opens with the installment already ticked.
3. Pay ₺5.000,00 by card, approve in the sandbox provider.
4. Project screen and home.

Clicks: 5.

## Result

Completed unaided. Receipt TAH-2026-000013, dues_liabilities 19 PAID 5.000,00; project screen shows accrued ₺0,00, "Kalan Payınız ₺10.000,00", "Ödendi".

Execution score: **100/100**. Experience score: **79/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | "Detay" on home. |
| efficiency | 4 | Installment preselected, but the pay row is far down the general statement (J-RES-08-2). |
| form_and_error_prevention | 4 | Amount on the button. |
| money_readability | 4 | Accrued and remaining share are now separate; the paid installment row reads ₺0,00 (J-RES-08-3). |
| feedback_and_states | 5 | Waiting and captured card on the statement; schedule updates. |
| copy_and_language | 3 | English project title and text (seed data). |
| accessibility_and_layout | 4 | Readable at 375px. |

## Against the previous run

Fixed: remaining share is shown after paying (T3-08); confirmation card on statement payment (T3-04).

## Findings

New (Low): the paid installment shows ₺0,00 instead of the amount paid.

## Ambiguities

- English project name and description come from the seed data.

## Screenshots

![J-RES-08-1.jpg](screens/J-RES-08-1.jpg)
![J-RES-08-2.jpg](screens/J-RES-08-2.jpg)
![J-RES-08-3.jpg](screens/J-RES-08-3.jpg)
