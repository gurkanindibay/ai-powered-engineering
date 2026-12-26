# J-RES-07: Find my account history and download a receipt

Build 5010196d, preset F8_CAPITAL, persona Ayşe Kaya (owner, A-1), viewports 375x812 and 1280x800.

## Goal

Find my account history and download a receipt.

## Steps

1. Home: open 'Hesap Ekstresi' (below the hero card).
2. Scroll to 'Makbuzlar', press 'PDF indir' on TAH-2026-000002.
3. Open the verification address printed on the PDF.
4. Open 'Dekontlar' from home.

Clicks (approximate, includes sign-in): 2 from home to the downloaded PDF

## Result

Completed unaided. Three receipts of ₺1.500,00 match the ledger; PDF downloads; verification page says 'Makbuz geçerli'. Fixed and verified: #1670, #1448 (card receipts seen in J-RES-03/05).

Execution score: **100/100** (goal 40, amounts 30, ledger 15, errors 15). Experience score: **68/100**. Quadrant: **Works but painful**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Entry is below the fold on a 375px screen for an owner with a capital debt. |
| efficiency | 4 | Two taps. |
| form_and_error_prevention | 4 | Read-only. |
| money_readability | 4 | Amounts clear. |
| feedback_and_states | 4 | Download works; no visible confirmation besides the browser download. |
| copy_and_language | 3 | Receipt rows lack the paid month (J-RES-07-1). |
| accessibility_and_layout | 3 | PDF icon target and unlabeled rows. |

## Findings

- #1772 Low: no statement export; receipt rows lack the month.

## Suggestions

- Show the paid month on each receipt row and add 'Ekstreyi indir'.

## Ambiguities

- Seeded receipts have no allocation lines and issuer 'Site Yönetimi' in their PDF; app-generated receipts are complete, so this was treated as seed data.

## Screenshots

![J-RES-07-1.jpg](screens/J-RES-07-1.jpg)
![J-RES-07-2.jpg](screens/J-RES-07-2.jpg)
![J-RES-07-3.jpg](screens/J-RES-07-3.jpg)
