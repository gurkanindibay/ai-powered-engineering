# J-RES-03: Pay three months ahead and see where the money went

Build 5010196d, preset F5, persona Ayşe Kaya (owner, A-1), viewports 375x812 (statement also 1280x800).

## Goal

Pay three months ahead and see where the money went.

## Steps

1. Home: ₺0,00, tap 'Avans Yükle'.
2. Check the Sanal IBAN option.
3. Enter 4500 (3 x 1.500), pay by sandbox card, approve.
4. Home shows +₺4.500,00 advance; open the activity row and receipt.
5. Open Hesap Ekstresi: advance ₺4.500,00.
6. Set the clock to 01.12.2026 and accrue Aralık 2026 as the manager (API setup).
7. Sign in again: advance ₺3.000,00; open activity, receipt and statement.

Clicks (approximate, includes sign-in): about 6 from sign-in to captured

## Result

Completed unaided. 4.500,00 - 1.500,00 = 3.000,00 on home, statement and database; pm_ledger_health site 1 GREEN (site 2 check in notes).

Execution score: **100/100** (goal 40, amounts 30, ledger 15, errors 15; only the known dev/users 404 and the sandbox page CSP warning). Experience score: **71/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | 'Avans Yükle' on the first screen. |
| efficiency | 4 | Three months must be calculated by the user; no month chips (J-RES-03-1). |
| form_and_error_prevention | 4 | Preview says the whole amount goes to advance. |
| money_readability | 4 | Balance is clear; advance movements are not listed (J-RES-03-3). |
| feedback_and_states | 3 | Capture is clear; the later offset is shown as a new '+' payment (J-RES-03-2). |
| copy_and_language | 3 | 'Virman', 'cari hesap' jargon. |
| accessibility_and_layout | 4 | Readable at 375px. |

## Findings

- #1751 Medium: advance offset shown as a new incoming payment.
- #1752 Low: month shortcuts and advance wording.

## Suggestions

- Month-based quick amounts.
- Advance movement list with running balance.

## Ambiguities

- The month accrual was done through the manager API as setup, not through the manager screens.

## Screenshots

![J-RES-03-1.jpg](screens/J-RES-03-1.jpg)
![J-RES-03-2.jpg](screens/J-RES-03-2.jpg)
![J-RES-03-3.jpg](screens/J-RES-03-3.jpg)
