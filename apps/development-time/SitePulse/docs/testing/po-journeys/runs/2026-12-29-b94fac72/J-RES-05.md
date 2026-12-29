# J-RES-05: Shared unit: each sees the joint balance and who paid what

Build b94fac72, preset F8_CAPITAL, persona Can Öztürk (owner, A-5) and Deniz Arslan (tenant, A-5), 375x812.

## Goal

Each sees the joint balance and who paid what.

## Steps

1. Deniz: ₺4.797,50; pays Eylül (₺1.675,00) by card from the statement (sandbox approval by HTTP).
2. Can: ₺5.000,00 own debt and "Müşterek sorumluluk ₺3.122,50"; statement lists Ekim, Kasım and "Eylül 2026, Kiracı ödedi".
3. Can pays Ekim (₺1.600,00) for the tenant; joint line becomes ₺1.522,50 and Ekim reads "Siz ödediniz".
4. Deniz: ₺1.522,50 left, both receipts listed; downloads TAH-2026-000011.
5. Can pays his ₺5.000,00 capital instalment and reaches the joint-only state.

## Result

Completed unaided. 1.675,00 + 1.600,00 + 1.522,50 = 4.797,50 reconciles on both sides; the tenant's PDF of TAH-2026-000011 reads "Ödeyen Can Öztürk", "Adına ödenen Deniz Arslan", 1.500,00 + 100,00.

Execution score: **100/100**. Experience score: **86/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Joint liability is on the owner's home (J-RES-05-1). |
| efficiency | 4 | Payment from the statement works; it is well below the fold. |
| form_and_error_prevention | 4 | Joint months are labelled on the checkboxes. |
| money_readability | 5 | Statement says the joint amount is not in the total; joint-only state explained (J-RES-05-3). |
| feedback_and_states | 5 | Waiting and captured states; tenant receipt downloads (J-RES-05-2). |
| copy_and_language | 4 | "müşterek sorumluluk" is explained in the joint-only state (KMK 22), not on the other views. |
| accessibility_and_layout | 4 | Readable at 375px; long site name is truncated in the statement header. |

## Against the previous run

Unchanged, no regression.

## Findings

None.

## Ambiguities

- The owner sees "Kiracı ödedi" for the tenant's payment, without the receipt; taken as the intended privacy rule.

## Screenshots

![J-RES-05-1.jpg](screens/J-RES-05-1.jpg)
![J-RES-05-2.jpg](screens/J-RES-05-2.jpg)
![J-RES-05-3.jpg](screens/J-RES-05-3.jpg)
