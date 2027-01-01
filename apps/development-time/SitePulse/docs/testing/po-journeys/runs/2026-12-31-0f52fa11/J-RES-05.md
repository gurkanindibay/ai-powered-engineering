# J-RES-05: Shared unit: each sees the joint balance and who paid what

Build 0f52fa11, preset F8_CAPITAL, persona Can Öztürk (owner, A-5) and Deniz Arslan (tenant, A-5), 375x812.

## Goal

Each sees the joint balance and who paid what.

## Steps

1. Deniz: ₺4.797,50; pays Eylül (₺1.675,00) by card from the statement (sandbox approval by HTTP).
2. Can: own debt ₺5.000,00 and "Müşterek sorumluluk ₺3.122,50"; statement lists Ekim, Kasım, and Eylül paid by the tenant.
3. Can pays Ekim (₺1.600,00) for the tenant; joint total becomes ₺1.522,50 and Ekim reads "Siz ödediniz".
4. Can pays his ₺5.000,00 capital instalment and reaches the joint-only home.
5. Deniz: ₺1.522,50 left, both receipts listed; downloads TAH-2026-000011 and opens its detail.

## Result

Completed unaided. 1.675,00 + 1.600,00 + 1.522,50 = 4.797,50 reconciles on both sides; the PDF of TAH-2026-000011 reads "Ödeyen Can Öztürk", "Adına ödenen Deniz Arslan", 1.500,00 + 100,00.

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Joint liability is on the owner's home, also on the statement entry card (J-RES-05-1). |
| efficiency | 4 | Each payment needs a scroll of about two screens to the checkbox and button. |
| form_and_error_prevention | 5 | Joint months are labelled on the checkboxes; button shows the amount. |
| money_readability | 5 | The statement says the joint amount is not in the total; the joint total drops correctly (J-RES-05-2). |
| feedback_and_states | 5 | Captured states; tenant receipt downloads; joint-only state explained (J-RES-05-3). |
| copy_and_language | 4 | The same ₺1.522,50 is called "müteselsil sorumluluk" on the statement entry card and "Müşterek sorumluluk" in the chip below it. |
| accessibility_and_layout | 4 | The statement header truncates the unit ("... • A ...") at 375px. |

## What would make each score a 5

- efficiency (4): Put a sticky pay bar (selected total) at the bottom of Hesap Ekstresi, or the open debts above the period history.
- copy_and_language (4): Use one term, "müşterek sorumluluk", on the entry card, the chip and the statement.
- accessibility_and_layout (4): Put the unit ("A Blok D:5") first or on its own line in the statement header so it is never cut off.

## Against the previous run

No regression. The home entry card now also shows the joint liability.

## Findings

- Low (fact): the new statement entry card says "müteselsil sorumluluk" while the chip on the same screen and the statement say "müşterek sorumluluk".

## Ambiguities

- The owner sees "Kiracı ödedi" for the tenant's payment, without the receipt; taken as the intended privacy rule.

## Screenshots

![J-RES-05-1.jpg](screens/J-RES-05-1.jpg)
![J-RES-05-2.jpg](screens/J-RES-05-2.jpg)
![J-RES-05-3.jpg](screens/J-RES-05-3.jpg)
