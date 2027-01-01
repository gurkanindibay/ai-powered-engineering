# J-RES-03: Pay three months ahead and see where the money went

Build 0f52fa11, preset F5, persona Ayşe Kaya (owner, A-1), 375x812.

## Goal

Pay three months ahead and see where the money went.

## Steps

1. Home ₺0,00, "Avans Yükle".
2. Chip "3 ay (₺4.500,00)": preview names Aralık 2026–Şubat 2027.
3. Pay by card, approve in the sandbox (by HTTP).
4. Setup: set the clock to 02.12.2026 and accrue Aralık 2026 through the manager API.
5. Reload asks for a new sign-in; home +₺3.000,00 and the offset row; Hesap Ekstresi with advance movements and receipts.

## Result

Completed unaided. 4.500,00 - 1.500,00 = 3.000,00 on home and statement; receipts TAH-2026-000012 (advance) and TAH-2026-000013 (offset).

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | "Avans Yükle" on the first screen. |
| efficiency | 5 | Month chips fill the amount. |
| form_and_error_prevention | 5 | Preview names the months covered (J-RES-03-1). |
| money_readability | 5 | +₺3.000,00 on home; movements +₺4.500,00 and -₺1.500,00 reconcile with the balance. |
| feedback_and_states | 4 | The success screen says the card payment was received but not the new advance balance or months covered. |
| copy_and_language | 4 | Receipt titles "Avans · ₺4.500,00" and "Aralık 2026 · ₺1.500,00" differ in style. |
| accessibility_and_layout | 4 | Advance movements are below four period cards on a phone (J-RES-03-2). |

## What would make each score a 5

- feedback_and_states (4): On "Ödeme Alındı" for an advance, show "Avans bakiyeniz: ₺4.500,00" and the months it covers, as the preview did.
- copy_and_language (4): Title the advance receipt like the others, for example "Avans yükleme · ₺4.500,00", matching the movement name.
- accessibility_and_layout (4): Put "Avans hareketleri" directly under the "Avans bakiyesi" line, above the period history.

## Against the previous run

No regression.

## Findings

None.

## Ambiguities

- The December accrual was run through the manager API as setup.

## Screenshots

![J-RES-03-1.jpg](screens/J-RES-03-1.jpg)
![J-RES-03-2.jpg](screens/J-RES-03-2.jpg)
