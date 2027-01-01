# J-RES-04: As a tenant, see only what I am responsible for

Build 0f52fa11, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

See only what I am responsible for, not the owner's share.

## Steps

1. Sign in: ₺3.122,50, 40 days late; capital project card "Kat Maliki Sorumluluğunda", nothing for the tenant to pay.
2. Hesap Ekstresi: aging, 1.600,00 + 1.522,50, no capital installment.
3. Dairem tab: household hidden with a reason, IBAN card.
4. Dekontlar: only the tenant's own payment.
5. Extra check (#2215): the manager replaced the tenant (API, setup); sign in again as Selin; tick Ekim 2026, pay ₺1.600,00 by card, approve in the sandbox; home, Dairem, past-unit statement.

## Result

Completed unaided. 1.600,00 + 1.522,50 = 3.122,50; the owner's ₺5.000,00 capital installment is not in the tenant's totals or statement. Extra check: the moved-out tenant now pays the past-unit debt (receipt TAH-2026-000010), the debt drops to ₺1.522,50 and the database shows the liability PAID (principal 1500.00, fee 100.00).

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Debt on the first screen (J-RES-04-1). |
| efficiency | 5 | No extra steps; past-unit debt is paid from the statement. |
| form_and_error_prevention | 5 | Pay button is disabled until a debt is ticked and then shows the amount. |
| money_readability | 4 | On the home activity list the delay fee reads "+₺100,00" (plus sign, like the payment) while the principal reads "₺1.500,00". |
| feedback_and_states | 5 | Capital card says there is nothing to pay; past-debt banner (J-RES-04-2); payment captured with receipt (J-RES-04-3). |
| copy_and_language | 4 | "Kat maliki ile müşterek sorumluluk" is not explained to the tenant; project name is English seed data. |
| accessibility_and_layout | 4 | The two IBAN boxes on Dairem are exposed as unlabelled text areas and repeat the same IBAN block. |

## What would make each score a 5

- money_readability (4): In "Hesap Hareketleri" show debts (principal and delay fee) with one sign or none, and keep "+" only for money received.
- copy_and_language (4): Add one line under tenant debts explaining "müşterek sorumluluk" (the owner is also liable if unpaid, KMK 22).
- accessibility_and_layout (4): Show one labelled IBAN block on Dairem, as static text with a named copy button, not two text areas.

## Against the previous run

Fixed: the moved-out tenant can now pay the past-unit debt (#2215 A1-1).

## Findings

- Low (judgment): on the home "Hesap Hareketleri" list a delay fee is shown as "+₺100,00" like money received, while the principal debt has no sign.
- Low (fact): signing in as the moved-out tenant logs GET /api/v1/residents/2/dashboard 404 (console error); the screen is correct.

## Ambiguities

- "Kat maliki ile müşterek sorumluluk" shown on tenant dues is taken as intended.
- The move-out was made as a REPLACE_TENANT through the manager API dated 19.11.2026.

## Screenshots

![J-RES-04-1.jpg](screens/J-RES-04-1.jpg)
![J-RES-04-2.jpg](screens/J-RES-04-2.jpg)
![J-RES-04-3.jpg](screens/J-RES-04-3.jpg)
