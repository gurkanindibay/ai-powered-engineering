# J-RES-04: As a tenant, see only what I am responsible for

Build b94fac72, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

See only what I am responsible for, not the owner's share.

## Steps

1. Sign in: ₺3.122,50, 40 days late; capital card "Kat Maliki Sorumluluğunda", nothing for the tenant to pay.
2. Hesap Ekstresi: aging, 1.600,00 + 1.522,50, no capital installment.
3. Dairem tab: household hidden with a reason, IBAN card.
4. Dekontlar.

## Result

Completed unaided. 1.600,00 + 1.522,50 = 3.122,50; the owner's capital installment is not in the tenant's totals or statement, household members are hidden with a reason, only the tenant's own payment is listed. No console errors.

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Debt on the first screen (J-RES-04-1). |
| efficiency | 5 | No extra steps. |
| form_and_error_prevention | 4 | Nothing destructive. |
| money_readability | 5 | Aging titled "gecikme tazminatı hariç", totals reconcile (J-RES-04-2). |
| feedback_and_states | 5 | Capital card says there is nothing for the tenant to pay. |
| copy_and_language | 4 | Plain; project name is English seed data. |
| accessibility_and_layout | 4 | IBAN fits at 375px (J-RES-04-3); statement entry is far below the fold. |

## Against the previous run

Unchanged, no regression.

## Findings

None.

## Ambiguities

- "Kat maliki ile müşterek sorumluluk" shown on tenant dues is taken as intended.

## Screenshots

![J-RES-04-1.jpg](screens/J-RES-04-1.jpg)
![J-RES-04-2.jpg](screens/J-RES-04-2.jpg)
![J-RES-04-3.jpg](screens/J-RES-04-3.jpg)
