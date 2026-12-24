# J-RES-08: Understand my capital project installments and pay one

Build 5010196d, preset F8_CAPITAL, persona Ayşe Kaya (owner, A-1), viewports 375x812.

## Goal

Understand my capital project installments and pay one.

## Steps

1. Home: 'Demirbaş Toplamı ₺5.000,00', press 'Detay'.
2. Read the installment schedule.
3. Press 'Ödeme Yap', tick the installment on the statement, pay by sandbox card.
4. Download the receipt, go back, check project screen and home.

Clicks (approximate, includes sign-in): about 6 from home to captured

## Result

Completed unaided. Receipt TAH-2026-000012 ₺5.000,00 allocated to 'Demirbaş / yatırım'; liability PAID. Afterwards the project screen is stale and the project disappears from home. Fixed and verified: #1671, #1672.

Execution score: **100/100** (goal 40, amounts 30, ledger 15, errors 15 (the statement running balance order is scored under experience)). Experience score: **57/100**. Quadrant: **Works but painful**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | 'Detay' on home; gone after paying. |
| efficiency | 3 | Pay goes through the general statement (J-RES-08-1). |
| form_and_error_prevention | 4 | Explicit selection with amount. |
| money_readability | 3 | Future amounts missing; running balance order wrong (J-RES-08-2). |
| feedback_and_states | 2 | Project screen stale after payment (J-RES-08-3). |
| copy_and_language | 3 | Seeded project title and text are English (seed data); 'Demirbaş' jargon. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Findings

- Medium: project disappears from home and is stale after paying (#1782).
- Medium: statement order makes the running balance wrong (#1783).
- Low: future installment amounts and direct pay (#1784).

## Suggestions

- Keep the project visible with paid and coming installments.
- Preselect the installment in the payment step.

## Ambiguities

- English project name and description come from the seed data and were not treated as a defect.

## Screenshots

![J-RES-08-1.jpg](screens/J-RES-08-1.jpg)
![J-RES-08-2.jpg](screens/J-RES-08-2.jpg)
![J-RES-08-3.jpg](screens/J-RES-08-3.jpg)
