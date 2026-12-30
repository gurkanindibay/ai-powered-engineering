# J-RES-04: As a tenant, see only what I am responsible for

Build abfdfb10, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

See only what I am responsible for, not the owner's share.

## Steps

1. Sign in: ₺3.122,50, 40 days late; capital card "Kat Maliki Sorumluluğunda", nothing for the tenant to pay.
2. Hesap Ekstresi: aging, 1.600,00 + 1.522,50, no capital installment.
3. Dairem tab: household hidden with a reason, IBAN card.
4. Dekontlar: only the tenant's own payment.
5. Extra check (#2173): the manager replaced the tenant (API, setup); sign in again as Selin; home, statement, pay, Dekontlar, receipt detail, Dairem, Profile.

## Result

Journey completed unaided. 1.600,00 + 1.522,50 = 3.122,50; the owner's capital installment is not in the tenant's totals or statement, household members are hidden with a reason.

Extra check: the moved-out tenant now sees ₺3.122,50 with "Geçmiş Daire Borcu (A Blok D:2)", but cannot pay it (J-RES-04-3).

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready** (the journey itself; the moved-out payment failure is a High finding).

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Debt on the first screen (J-RES-04-1). |
| efficiency | 5 | No extra steps. |
| form_and_error_prevention | 4 | Nothing destructive. |
| money_readability | 5 | Aging titled "gecikme tazminatı hariç", totals reconcile. |
| feedback_and_states | 5 | Capital card says there is nothing for the tenant to pay; past-debt banner (J-RES-04-2). |
| copy_and_language | 4 | Plain; project name is English seed data. |
| accessibility_and_layout | 4 | Statement entry is far below the fold. |

## Against the previous run

Fixed: the departed tenant's home shows the debt (no more ₺0,00 / "no active debt"), and no "D:0" label remains. Still broken: paying that debt fails.

## Findings

- High (fact), regression of #2173: the moved-out tenant ticks "Ekim 2026" and presses "Seçilenleri öde · ₺1.600,00": toast "İşlem gerçekleştirilemedi. Bilgileri kontrol edip tekrar deneyin." POST /api/v1/residents/2/payment-intents answers 400 "Select the debts to pay" (the app sends the due ids without `exact`). The same request sent with `exact: true` answers 503: the database trigger `sp_audit_domain_change` raises "Unit relationship no longer authorized".

## Ambiguities

- "Kat maliki ile müşterek sorumluluk" shown on tenant dues is taken as intended.
- The move-out was made as a REPLACE_TENANT through the manager API dated 19.11.2026.

## Screenshots

![J-RES-04-1.jpg](screens/J-RES-04-1.jpg)
![J-RES-04-2.jpg](screens/J-RES-04-2.jpg)
![J-RES-04-3.jpg](screens/J-RES-04-3.jpg)
