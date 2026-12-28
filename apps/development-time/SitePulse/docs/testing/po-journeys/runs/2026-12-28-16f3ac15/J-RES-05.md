# J-RES-05: Shared unit: each sees the joint balance and who paid what

Build 16f3ac15, preset F8_CAPITAL, persona Can Öztürk (owner, A-5) and Deniz Arslan (tenant, A-5), 375x812.

## Goal

Each sees the joint balance and who paid what.

## Steps

1. Deniz: ₺4.797,50; pays Eylül (₺1.675,00) by card from the statement.
2. Can: home shows ₺5.000,00 own debt and "Müşterek sorumluluk ₺3.122,50"; statement lists Ekim, Kasım and "Eylül 2026, Kiracı ödedi".
3. Can pays Ekim (₺1.600,00) on the tenant's behalf; joint line becomes ₺1.522,50.
4. Deniz: ₺1.522,50 left; both receipts listed; downloads the owner-paid receipt PDF and opens it.
5. Can pays his own ₺5.000,00 capital installment, to see the joint-only state.

Clicks: about 6 per persona.

## Result

Completed unaided. The tenant downloads TAH-2026-000011 ("Ödeyen Can Öztürk", "Adına ödenen Deniz Arslan", 1.500,00 + 100,00). Ledger matches.

Execution score: **100/100**. Experience score: **86/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Joint liability is on the owner's home (J-RES-05-1). |
| efficiency | 4 | Payment from the statement works. |
| form_and_error_prevention | 4 | Joint months are labelled on the checkboxes. |
| money_readability | 5 | Statement says the joint amount is not in the total; joint-only state is explained (J-RES-05-3). |
| feedback_and_states | 5 | Waiting and captured states; tenant receipt downloads (J-RES-05-2). |
| copy_and_language | 4 | "müşterek sorumluluk" explained in the joint-only state (KMK 22), not on the other views. |
| accessibility_and_layout | 4 | Readable at 375px. |

## Against the previous run

Fixed: tenant gets the owner-paid receipt and PDF (T3-07); joint-only owner is no longer told only "Borcunuz yok" (T3-15); waiting state on statement payment (T3-04); no "AÇIK".

## Findings

None.

## Ambiguities

- Owner sees only "Kiracı ödedi" for the tenant's own payment, without the receipt; treated as the intended privacy rule.

## Screenshots

![J-RES-05-1.jpg](screens/J-RES-05-1.jpg)
![J-RES-05-2.jpg](screens/J-RES-05-2.jpg)
![J-RES-05-3.jpg](screens/J-RES-05-3.jpg)
