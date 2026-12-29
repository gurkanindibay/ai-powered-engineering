# J-RES-04: As a tenant, see only what I am responsible for

Build b12422c5, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

See only what I am responsible for, not the owner's share.

## Steps

1. Sign in: ₺3.122,50, 40 days late; capital card "Kat Maliki Sorumluluğunda", nothing for the tenant to pay.
2. Hesap Ekstresi: aging, 1.600,00 + 1.522,50, no capital installment.
3. Dairem tab: household hidden with a reason, IBAN card.
4. Dekontlar.

## Result

Completed unaided. 1.600,00 + 1.522,50 = 3.122,50; the owner's capital installment is not in the tenant's totals or statement, household members are hidden with a reason, only the tenant's own payment is listed.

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

None in the journey itself. Extra check after the walk (#2146): the manager moved Selin out of A-2 and a new tenant in.

- High (fact): the departed tenant's home shows ₺0,00, "Aktif Aidat Borcu Bulunmuyor", while Hesap Ekstresi shows ₺3.122,50 open. GET /api/v1/residents/2/dashboard answers 404.
- High (fact): paying that debt from the statement fails ("İstenen kayıt veya kaynak bulunamadı"; POST /api/v1/residents/2/payment-intents 404).
- Low (fact): the receipts sheet and statement headers still read "Sitemiz • Blok D:0". The Dairem tab no longer does, and the receipt is listed under "Geçmiş dairelerim".

## Ambiguities

- "Kat maliki ile müşterek sorumluluk" shown on tenant dues is taken as intended.

## Screenshots

![J-RES-04-1.jpg](screens/J-RES-04-1.jpg)
![J-RES-04-2.jpg](screens/J-RES-04-2.jpg)
![J-RES-04-3.jpg](screens/J-RES-04-3.jpg)
