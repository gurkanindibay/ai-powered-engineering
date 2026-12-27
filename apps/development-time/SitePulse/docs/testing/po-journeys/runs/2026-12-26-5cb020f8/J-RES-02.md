# J-RES-02: I'm late: understand the delay fee and clear my balance

Build 5cb020f8, preset F5, persona Ahmet Yılmaz (owner of A-4, late, and of rented A-2), 375x812. Same stack as J-RES-01 (A-2 already paid by the tenant there).

## Goal

Understand the delay fee and clear my balance.

## Steps

1. Sign in: home opens on D:2 with ₺0,00 and says "Tüm dairelerinizin açık borcu: ₺1.522,50", "A Blok D:4: ₺1.522,50 borç".
2. Tap the D:4 chip: ₺1.522,50, 9 days late.
3. Borç Detayı: (1.500,00 x %5 / 30) * 9 = ₺22,50.
4. Hesap Ekstresi: aging, totals, months; tick the debt, pay by card, approve in the sandbox provider.
5. Probe: tick the (stale) paid debt and pay again; return home.

Clicks: 9 including sign-in buttons of the reused session and the double-pay probe; the plain path is about 6.

## Result

Completed unaided. 1.500,00 + 22,50 = 1.522,50 on home, detail, statement and ledger (dues_liabilities 16 PAID), receipt TAH-2026-000011. The second attempt was refused with "Seçilen borç zaten ödenmiş." and the statement then showed "Borcunuz yok".

Execution score: **100/100** (goal 40, amounts 30, ledger 15, errors 15; the one 409 is the deliberate probe). Experience score: **75/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Other flat's debt and total on the first screen (J-RES-02-1). |
| efficiency | 5 | Two taps to the debt, pay from the statement. |
| form_and_error_prevention | 4 | Button shows the amount; double payment refused with the reason. |
| money_readability | 4 | Home opens on the debt-free flat, so the big figure is ₺0,00 (T3-05). |
| feedback_and_states | 3 | After starting the payment from the statement no waiting state appears; the debt stays listed until reload (T3-04). |
| copy_and_language | 3 | "Kasım 2026 · AÇIK", "%5 KMK" (T3-01). |
| accessibility_and_layout | 4 | "İtiraz et" sits left of the pay label and is the most prominent control on the debt row (J-RES-02-2, T3-03). |

## Against the previous run

Fixed: the second flat is visible and selectable (#1711, was Critical, blocked the journey); a paid debt can no longer be paid again (#1733, 409 with clear Turkish message). Still there: "İtiraz et" next to the pay checkbox.

## Findings

T3-01, T3-03, T3-04, T3-05.

## Suggestions

- Open the home on the flat that has debt.
- Show the same "Ödeme sayfası yeni sekmede açıldı" card on the statement as on the checkout screen.

## Ambiguities

- Return from the provider tab could not be simulated in the headless browser, so the resume reload of the statement (#1669) was not re-verified.

## Screenshots

![J-RES-02-1.jpg](screens/J-RES-02-1.jpg)
![J-RES-02-2.jpg](screens/J-RES-02-2.jpg)
![J-RES-02-3.jpg](screens/J-RES-02-3.jpg)
