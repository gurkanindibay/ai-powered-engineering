# J-RES-01: See what I owe this month and why, and pay it

Build 0f52fa11, preset F5, persona Ayşe Kaya (owner, A-1) for the view; Selin Demir (tenant, A-2) for the payment, 375x812.

## Goal

See what I owe this month and why, and pay it.

## Steps

1. Sign in as Ayşe: ₺0,00, "Aktif Aidat Borcu Bulunmuyor"; sign out (confirmation).
2. Sign in as Selin: ₺3.122,50, "Ekim–Kasım 2026", 40 days late.
3. "Borç Detayı": both months with the delay fee formula (100,00 and 22,50).
4. "Öde": partial 1000,50 previewed (₺2.122,00 left), then "Borcun Tamamı".
5. Pay by card, approve in the sandbox provider (by HTTP).
6. Success screen, receipt PDF, home, Hesap Ekstresi.

## Result

Completed unaided. 1.600,00 + 1.522,50 = 3.122,50 on home, detail, checkout, receipt TAH-2026-000010 and its PDF (principal ₺3.000,00, fee ₺122,50). Home and statement show ₺0,00 afterwards.

Execution score: **100/100**. Experience score: **93/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Amount and "Hemen Öde" on the first screen (J-RES-01-1). |
| efficiency | 5 | Four taps from home to the provider. |
| form_and_error_prevention | 4 | Partial amount is previewed ("Kalan borç: ₺2.122,00") but not split by month. |
| money_readability | 5 | Principal, delay fee and total are shown together and add up. |
| feedback_and_states | 5 | Waiting state, then success with receipt, PDF and remaining debt (J-RES-01-2). |
| copy_and_language | 4 | "KMK 20 gecikme" and "%5 KMK" shorthand. |
| accessibility_and_layout | 5 | Controls are labelled and fit 375px. |

## What would make each score a 5

- form_and_error_prevention (4): In the partial payment preview, list what the amount closes per month (for example Ekim fee ₺100,00 and Ekim principal ₺900,50).
- copy_and_language (4): Replace "KMK 20" / "%5 KMK" with plain wording such as "Yasal gecikme tazminatı, aylık %5" and keep the law reference as a secondary note.

## Against the previous run

No regression. The statement entry moved to the top of the home screen.

## Findings

None.

## Ambiguities

- Ayşe owes nothing in F5, so payment was walked as the tenant Selin.
- The sandbox provider page logs a CSP console error (inline style refused). It is a non-production test page, so it was not counted.

## Screenshots

![J-RES-01-1.jpg](screens/J-RES-01-1.jpg)
![J-RES-01-2.jpg](screens/J-RES-01-2.jpg)
