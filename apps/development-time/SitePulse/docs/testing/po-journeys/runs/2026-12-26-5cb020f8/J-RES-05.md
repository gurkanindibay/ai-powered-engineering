# J-RES-05: Shared unit: each sees the joint balance and who paid what

Build 5cb020f8, preset F8_CAPITAL, persona Can Öztürk (owner, A-5) and Deniz Arslan (tenant, A-5), 375x812.

## Goal

Each sees the joint balance and who paid what.

## Steps

1. Deniz: ₺4.797,50; pays Eylül (₺1.675,00) by card from the statement.
2. Can: home shows ₺5.000,00 own debt and "Müşterek sorumluluk ₺3.122,50"; statement lists Ekim, Kasım and "Eylül 2026, Kiracı ödedi".
3. Can pays Ekim (₺1.600,00) on the tenant's behalf; joint line becomes ₺1.522,50.
4. Deniz: ₺1.522,50 left; both receipts listed; press PDF, then open the owner's receipt.

Clicks: about 6 per persona.

## Result

Balances and "who paid" are now right for both (ledger: TAH-2026-000010 by Deniz, -000011 by Can). The tenant still cannot download the receipt the owner paid for her: PDF and receipt API answer 404 and the screen says "Makbuz PDF alınamadı: İstenen kayıt veya kaynak bulunamadı." (T3-07).

Execution score: **65/100** (goal 20, amounts 30, ledger 15, errors 0 for the 404). Experience score: **68/100**. Quadrant: **Rework**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Joint liability is on the owner's home (J-RES-05-1). |
| efficiency | 4 | Payment from the statement works. |
| form_and_error_prevention | 4 | Joint months are labelled on the checkboxes. |
| money_readability | 4 | "Ödenecek Toplam Tutar ₺5.000,00" does not include the joint amount shown under it. |
| feedback_and_states | 2 | Receipt unavailable for the tenant (J-RES-05-3). |
| copy_and_language | 3 | "müşterek sorumluluk" without explanation; "AÇIK". |
| accessibility_and_layout | 4 | Readable at 375px. |

## Against the previous run

Fixed: owner sees the joint debt on home and the tenant's payments against it (#1768). Still broken: #1767, tenant 404 on the owner-paid receipt (regression).

## Findings

T3-07 (High), T3-04, T3-01.

## Ambiguities

- Owner gets 404 on the tenant's own receipt and sees only "Kiracı ödedi" with the amount; treated as the intended privacy rule.

## Screenshots

![J-RES-05-1.jpg](screens/J-RES-05-1.jpg)
![J-RES-05-2.jpg](screens/J-RES-05-2.jpg)
![J-RES-05-3.jpg](screens/J-RES-05-3.jpg)
