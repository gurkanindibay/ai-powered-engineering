# J-RES-03: Pay three months ahead and see where the money went

Build 5cb020f8, preset F5, persona Ayşe Kaya (owner, A-1), 375x812.

## Goal

Pay three months ahead and see where the money went.

## Steps

1. Home ₺0,00, "Avans Yükle".
2. Chip "3 ay (₺4.500,00)": preview names Aralık 2026 to Şubat 2027.
3. Pay by card, approve in the sandbox provider (approval sent by HTTP).
4. Home +₺4.500,00.
5. As setup, accrue Aralık 2026 through the manager API and set the clock to 02.12.2026.
6. Home +₺3.000,00; activity row, its document, Hesap Ekstresi.

Clicks: 6.

## Result

Completed unaided. 4.500,00 - 1.500,00 = 3.000,00 on home, statement and advance_balances; receipts TAH-2026-000012 (advance) and -000013 (offset).

Execution score: **100/100**. Experience score: **93/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | "Avans Yükle" on the first screen. |
| efficiency | 5 | Month chips (J-RES-03-1). |
| form_and_error_prevention | 5 | Preview names the months covered. |
| money_readability | 5 | Advance movements reconcile with the balance (J-RES-03-3). |
| feedback_and_states | 5 | Offset shown as "Avanstan mahsup ... yeni ödeme değil" with a minus sign (J-RES-03-2). |
| copy_and_language | 4 | Receipt list titles "Avans · ₺1.500,00" versus "Aralık 2026 · ₺1.500,00" differ in style. |
| accessibility_and_layout | 4 | Statement is long on a phone; advance movements are far below the balance (J-RES-03-3). |

## Against the previous run

Fixed: month shortcuts (#1752), advance offset no longer shown as a new incoming payment (#1751), advance movement list exists.

## Findings

None.

## Ambiguities

- The December accrual was run through the manager API as setup, at simulated date 19.11.2026, so the offset is dated 19.11.2026.

## Screenshots

![J-RES-03-1.jpg](screens/J-RES-03-1.jpg)
![J-RES-03-2.jpg](screens/J-RES-03-2.jpg)
![J-RES-03-3.jpg](screens/J-RES-03-3.jpg)
