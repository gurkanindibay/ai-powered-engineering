# J-RES-02: I'm late: understand the delay fee and clear my balance

Build 16f3ac15, preset F5, persona Ahmet Yılmaz (owner of A-4, late, and of rented A-2), 375x812. Same stack as J-RES-01 (A-2 already paid by the tenant there).

## Goal

Understand the delay fee and clear my balance.

## Steps

1. Sign in: home opens on D:4 (the flat with debt), "Bu Dairenin Hesap Bakiyesi" ₺1.522,50, 9 days late.
2. "Borç Detayı": (1.500,00 x %5 / 30) * 9 = ₺22,50.
3. Hesap Ekstresi: tick the debt, "Seçilenleri öde · ₺1.522,50".
4. Waiting card appears; approve in the sandbox provider; the open statement updates by itself.

Clicks: about 6.

## Result

Completed unaided. 1.500,00 + 22,50 = 1.522,50 on home, detail, statement and ledger (dues_liabilities 16 PAID), receipt TAH-2026-000011.

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Home opens on the late flat (J-RES-02-1). |
| efficiency | 5 | Two taps to the debt, pay from the statement. |
| form_and_error_prevention | 4 | Button shows the amount. |
| money_readability | 5 | Fee formula, per-period table and totals agree. |
| feedback_and_states | 5 | Waiting card, then captured card with receipt and PDF (J-RES-02-3). |
| copy_and_language | 4 | "%5 KMK" shorthand. |
| accessibility_and_layout | 4 | "İtiraz et" is now below the pay row (J-RES-02-2). |

## Against the previous run

Fixed: home opens on the flat with debt (T3-05); waiting state after paying from the statement (T3-04); statement refreshes after capture (T5-22); the dispute action no longer leads the debt row (T3-03); no "AÇIK" (T3-01).

## Findings

None.

## Ambiguities

- The provider tab cannot be driven by the tester browser, so approval was sent by HTTP while the statement stayed open.

## Screenshots

![J-RES-02-1.jpg](screens/J-RES-02-1.jpg)
![J-RES-02-2.jpg](screens/J-RES-02-2.jpg)
![J-RES-02-3.jpg](screens/J-RES-02-3.jpg)
