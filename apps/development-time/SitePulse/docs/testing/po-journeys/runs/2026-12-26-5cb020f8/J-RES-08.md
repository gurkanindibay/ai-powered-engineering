# J-RES-08: Understand my capital project installments and pay one

Build 5cb020f8, preset F8_CAPITAL, persona Ayşe Kaya (owner, A-1), 375x812.

## Goal

Understand my capital project installments and pay one.

## Steps

1. Home: "Demirbaş Toplamı ₺5.000,00", "Detay": budget ₺105.000,00, flat share ₺15.000,00, three installments (two estimated).
2. "Ödeme Yap": the statement opens with the installment already ticked.
3. Pay ₺5.000,00 by card, approve in the sandbox provider.
4. Project screen and home.

Clicks: 5.

## Result

Completed unaided. Receipt TAH-2026-000012, dues_liabilities 19 PAID 5.000,00; project screen shows "Ödendi", home keeps the project.

Execution score: **100/100**. Experience score: **75/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | "Detay" on home. |
| efficiency | 4 | Installment preselected, but the payment sits far down the general statement (J-RES-08-2). |
| form_and_error_prevention | 4 | Amount on the button. |
| money_readability | 4 | "Dairenizin Kalan Borcu ₺0,00" while ₺10.000,00 is still to be charged (T3-08). |
| feedback_and_states | 4 | Schedule updates; no confirmation screen for the statement payment (T3-04). |
| copy_and_language | 3 | English project title and text (seed data). |
| accessibility_and_layout | 4 | Back control on the project screen is small text "Geri". |

## Against the previous run

Fixed: project stays on home and is current after paying (#1782), statement order is chronological (#1783), future amounts and flat share are shown and the installment is preselected (#1784).

## Findings

T3-08, T3-04.

## Ambiguities

- English project name and description come from the seed data.

## Screenshots

![J-RES-08-1.jpg](screens/J-RES-08-1.jpg)
![J-RES-08-2.jpg](screens/J-RES-08-2.jpg)
