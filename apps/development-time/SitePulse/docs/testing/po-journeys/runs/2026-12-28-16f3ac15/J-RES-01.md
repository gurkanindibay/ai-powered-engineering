# J-RES-01: See what I owe this month and why, and pay it

Build 16f3ac15, preset F5, persona Ayşe Kaya (owner, A-1) for the view; Selin Demir (tenant, A-2) for the payment, 375x812.

## Goal

See what I owe this month and why, and pay it.

## Steps

1. Sign in as Ayşe: ₺0,00, "Aktif Aidat Borcu Bulunmuyor"; open Hesap Ekstresi.
2. Sign in as Selin: ₺3.122,50, "Ekim–Kasım 2026", 40 days overdue.
3. "Borç Detayı": both months with the delay fee formula.
4. "Öde": partial amount 1000,50 previewed (allocation order, ₺2.122,00 left), then full amount.
5. Pay by card, approve in the sandbox provider (by HTTP).
6. Success screen, receipt PDF, home, Hesap Ekstresi.

Clicks: 7 from signed-in home to paid and back.

## Result

Completed unaided. 1.600,00 + 1.522,50 = 3.122,50 on screen, in dues_liabilities (8 and 14 PAID) and on receipt TAH-2026-000010 and its PDF (principal 3.000,00, fee 122,50).

Execution score: **100/100** (only the expected dev/users 404 and the sandbox page CSP warning). Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Amount and "Hemen Öde" on the first screen (J-RES-01-1). |
| efficiency | 5 | Paid in a few taps. |
| form_and_error_prevention | 4 | Partial amount is previewed with allocation order. |
| money_readability | 4 | Detail is long bullet text per month (J-RES-01-2). |
| feedback_and_states | 5 | Waiting state, then success screen with receipt, PDF and remaining debt (J-RES-01-3). |
| copy_and_language | 4 | Plain Turkish; "KMK 20" legal shorthand. |
| accessibility_and_layout | 5 | One account entry, readable at 375px. |

## Against the previous run (5cb020f8)

Fixed: no "AÇIK" next to dönem names (T3-01); "Hesap Özeti" is gone, one "Hesap Ekstresi" (T3-02).

## Findings

None.

## Ambiguities

- Ayşe owes nothing in F5, so payment was walked as the tenant Selin.

## Screenshots

![J-RES-01-1.jpg](screens/J-RES-01-1.jpg)
![J-RES-01-2.jpg](screens/J-RES-01-2.jpg)
![J-RES-01-3.jpg](screens/J-RES-01-3.jpg)
