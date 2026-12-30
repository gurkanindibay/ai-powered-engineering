# J-RES-08: Understand my capital project installments and pay one

Build abfdfb10, preset F8_CAPITAL, persona Ayşe Kaya (owner, A-1), 375x812.

## Goal

Understand my capital project installments and pay one.

## Steps

1. Home: "Demirbaş Toplamı ₺5.000,00", "Detay": budget ₺105.000,00, flat share ₺15.000,00, accrued ₺5.000,00, three installments (two estimated).
2. "Ödeme Yap": the statement opens with the installment already ticked.
3. Pay ₺5.000,00 by card, approve in the sandbox (by HTTP).
4. Project screen.

## Result

Completed unaided. Receipt TAH-2026-000010; project screen shows accrued ₺0,00, "Kalan Payınız ₺10.000,00" and "1. Taksit ... ₺5.000,00 Ödendi"; dues_liabilities 5000.00, paid_principal 5000.00, PAID. The contractor block shows only the name and contract amount.

Execution score: **100/100**. Experience score: **82/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | "Detay" on home. |
| efficiency | 4 | Installment preselected, but the pay row is far down the general statement (J-RES-08-2). |
| form_and_error_prevention | 4 | Amount on the button. |
| money_readability | 5 | Accrued, remaining share and paid instalment amount all read correctly (J-RES-08-3). |
| feedback_and_states | 5 | Waiting and captured states on the statement; schedule updates. |
| copy_and_language | 3 | English project title and text (seed data) (J-RES-08-1). |
| accessibility_and_layout | 4 | Readable at 375px. |

## Against the previous run

Unchanged, no regression.

## Findings

None.

## Ambiguities

- English project name and description come from the seed data.

## Screenshots

![J-RES-08-1.jpg](screens/J-RES-08-1.jpg)
![J-RES-08-2.jpg](screens/J-RES-08-2.jpg)
![J-RES-08-3.jpg](screens/J-RES-08-3.jpg)
