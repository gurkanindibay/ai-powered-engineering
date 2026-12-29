# J-RES-03: Pay three months ahead and see where the money went

Build a4fca20a, preset F5, persona Ayşe Kaya (owner, A-1), 375x812.

## Goal

Pay three months ahead and see where the money went.

## Steps

1. Home ₺0,00, "Avans Yükle".
2. Chip "3 ay (₺4.500,00)": preview names Aralık 2026–Şubat 2027.
3. Pay by card, approve in the sandbox.
4. As setup, accrue Aralık 2026 through the manager API and set the clock to 02.12.2026.
5. Reload asks for a new sign-in; home +₺3.000,00, activity row, Hesap Ekstresi.

## Result

Completed unaided. 4.500,00 - 1.500,00 = 3.000,00 on home, statement and advance_balances; receipts TAH-2026-000012 (advance) and -000013 (offset).

Execution score: **100/100**. Experience score: **93/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | "Avans Yükle" on the first screen. |
| efficiency | 5 | Month chips (J-RES-03-1). |
| form_and_error_prevention | 5 | Preview names the months covered. |
| money_readability | 5 | Statement shows "Avans bakiyesi ₺3.000,00" and the movements that make it. |
| feedback_and_states | 5 | Offset shown as "Avanstan mahsup ... yeni ödeme değil" with a minus sign (J-RES-03-2). |
| copy_and_language | 4 | Receipt titles "Avans · ₺4.500,00" versus "Aralık 2026 · ₺1.500,00" differ in style. |
| accessibility_and_layout | 4 | Advance movements are far below the balance on a phone (J-RES-03-3). |

## Against the previous run

Unchanged, no regression.

## Findings

None.

## Ambiguities

- The December accrual was run through the manager API as setup at simulated date 19.11.2026, so the offset is dated 19.11.2026.

## Screenshots

![J-RES-03-1.jpg](screens/J-RES-03-1.jpg)
![J-RES-03-2.jpg](screens/J-RES-03-2.jpg)
![J-RES-03-3.jpg](screens/J-RES-03-3.jpg)
