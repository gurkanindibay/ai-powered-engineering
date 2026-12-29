# J-RES-02: I'm late: understand the delay fee and clear my balance

Build a4fca20a, preset F5, persona Ahmet Yılmaz (owner of late A-4 and rented A-2), 375x812.

## Goal

Understand the delay fee and clear my balance.

## Steps

1. Sign in: home opens on D:4, "Bu Dairenin Hesap Bakiyesi" ₺1.522,50, 9 days late.
2. "Borç Detayı": (1.500,00 x %5 / 30) * 9 = ₺22,50.
3. Hesap Ekstresi (aging 1–30 gün ₺1.500,00): tick the debt, "Seçilenleri öde · ₺1.522,50".
4. Waiting card; approve in the sandbox; statement updates by itself.

## Result

Completed unaided. 1.500,00 + 22,50 = 1.522,50 on home, detail and statement; receipt TAH-2026-000011.

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Home opens on the late flat (J-RES-02-1). |
| efficiency | 5 | Two taps to the debt, pay from the statement. |
| form_and_error_prevention | 4 | Button shows the amount. |
| money_readability | 5 | Fee formula, aging and period table agree. |
| feedback_and_states | 5 | Waiting card, then captured card with receipt and PDF (J-RES-02-3). |
| copy_and_language | 4 | "%5 KMK" shorthand. |
| accessibility_and_layout | 4 | Checkbox and pay button are far below the fold (J-RES-02-2). |

## Against the previous run

Unchanged, no regression. E2-4 (#2087) verified: with Eylül and Ekim closed, the statement's payment rows read "Eylül 2026 · ₺1.675,00" with no KAPALI/KİLİTLİ suffix (seen as Can).

## Findings

None.

## Ambiguities

- The provider tab cannot be driven by the tester browser, so approval was sent by HTTP while the statement stayed open.

## Screenshots

![J-RES-02-1.jpg](screens/J-RES-02-1.jpg)
![J-RES-02-2.jpg](screens/J-RES-02-2.jpg)
![J-RES-02-3.jpg](screens/J-RES-02-3.jpg)
