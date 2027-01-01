# J-RES-02: I'm late: understand the delay fee and clear my balance

Build 0f52fa11, preset F5, persona Ahmet Yılmaz (owner of late A-4 and rented A-2), 375x812.

## Goal

Understand the delay fee and clear my balance.

## Steps

1. Sign in: home opens on D:4, "Bu Dairenin Hesap Bakiyesi" ₺1.522,50, 9 days late.
2. "Borç Detayı": (₺1.500,00 × %5 / 30) * 9 = ₺22,50.
3. "Hesap Ekstresi" (aging 1–30 gün ₺1.500,00): tick the debt, "Seçilenleri öde · ₺1.522,50".
4. Waiting notice; approve in the sandbox (by HTTP); the statement updates by itself.
5. Home unit selector: A-2 and A-4 both ₺0,00.

## Result

Completed unaided. 1.500,00 + 22,50 = 1.522,50 on home, detail and statement; receipt TAH-2026-000011.

Execution score: **100/100**. Experience score: **93/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Home opens on the late flat (J-RES-02-1). |
| efficiency | 5 | Two taps to the debt, then pay from the statement. |
| form_and_error_prevention | 5 | Pay button is disabled until a debt is ticked and then shows the exact amount. |
| money_readability | 5 | Fee formula, aging and period table agree. |
| feedback_and_states | 5 | Waiting notice, then captured card payment with receipt and PDF (J-RES-02-2). |
| copy_and_language | 4 | "%5 KMK" and "(KMK 20)" shorthand. |
| accessibility_and_layout | 4 | The checkbox and pay button are several screens below the fold on a phone. |

## What would make each score a 5

- copy_and_language (4): Replace "%5 KMK" with "aylık %5 gecikme tazminatı" and keep the law article as a secondary note.
- accessibility_and_layout (4): Keep a sticky pay bar at the bottom of Hesap Ekstresi, or put the open debts with their checkboxes above the period history.

## Against the previous run

No regression.

## Findings

None.

## Ambiguities

- The provider tab cannot be driven by the tester browser, so approval was sent by HTTP while the statement stayed open.

## Screenshots

![J-RES-02-1.jpg](screens/J-RES-02-1.jpg)
![J-RES-02-2.jpg](screens/J-RES-02-2.jpg)
