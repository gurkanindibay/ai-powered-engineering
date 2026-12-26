# J-RES-05: Shared unit: each sees the joint balance and who paid what

Build 5010196d, preset F8_CAPITAL, persona Can Öztürk (owner, A-5) and Deniz Arslan (tenant, A-5), viewports 375x812.

## Goal

Each sees the joint balance and who paid what.

## Steps

1. Deniz: ₺4.797,50 (1.675,00 + 1.600,00 + 1.522,50).
2. Deniz pays Eylül by sandbox card from the statement.
3. Can: home ₺5.000,00 capital; statement shows joint liability ₺3.122,50.
4. Can pays Ekim on the tenant's behalf.
5. Deniz: ₺1.522,50 left; open the list of receipts, open and download the owner's receipt.

Clicks (approximate, includes sign-in): about 7 per persona

## Result

Balances and allocations are correct in the ledger (TAH-000010 by Deniz, TAH-000011 by Can on behalf of Deniz). 'Who paid what' fails: the owner never sees the tenant's payment, and the tenant gets 404 on the receipt the owner paid.

Execution score: **55/100** (goal with recovery not possible for the receipt: 0 to the who-paid part, scored 10/40; amounts 30; ledger 15; errors 0 (two 404 on receipt view and PDF)). Experience score: **61/100**. Quadrant: **Rework**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Joint liability is inside the statement, not on the home card. |
| efficiency | 4 | Payment from the statement works. |
| form_and_error_prevention | 4 | Amounts in the pay button; joint months are labelled. |
| money_readability | 3 | Owner's 'Toplam' excludes the joint ₺3.122,50 (J-RES-05-1). |
| feedback_and_states | 2 | Receipt unavailable for the tenant (J-RES-05-3). |
| copy_and_language | 3 | 'müteselsil sorumluluk (KMK 22)' is legal jargon. |
| accessibility_and_layout | 4 | Readable at 375px. |

## Findings

- High: tenant gets 404 on the receipt the owner paid for her (#1767).
- Medium: joint debt and counterpart payments not visible (#1768).

## Suggestions

- Show the joint amount on the owner's home card.
- Name the payer on each receipt row.

## Ambiguities

- Whether the owner may see that the tenant paid; the privacy rule (#1463) hides tenant data, the charter asks for 'who paid what'. Treated as a product decision.

## Screenshots

![J-RES-05-1.jpg](screens/J-RES-05-1.jpg)
![J-RES-05-2.jpg](screens/J-RES-05-2.jpg)
![J-RES-05-3.jpg](screens/J-RES-05-3.jpg)
