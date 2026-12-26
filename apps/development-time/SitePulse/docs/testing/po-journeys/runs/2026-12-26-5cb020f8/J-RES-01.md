# J-RES-01: See what I owe this month and why, and pay it

Build 5cb020f8, preset F5, persona Ayşe Kaya (owner, A-1) for the view; Selin Demir (tenant, A-2) for the payment, 375x812 (home also 1280x800).

## Goal

See what I owe this month and why, and pay it.

## Steps

1. Sign in as Ayşe: home ₺0,00, "Aktif Aidat Borcu Bulunmuyor" (A-1 is paid); open Hesap Özeti and Hesap Ekstresi.
2. Sign in as Selin: home ₺3.122,50, "Ekim-Kasım 2026", 40 days overdue.
3. Borç Detayı: both months with the delay fee formula.
4. Öde: preview; try the partial amount 1000,50 (order of allocation and remaining debt are stated).
5. Pay ₺3.122,50 by card, approve in the sandbox provider (approval sent by HTTP, the tester browser cannot drive the popup tab).
6. Success screen, receipt PDF, home, Hesap Özeti.

Clicks: 7 from the signed-in home to paid and back home (includes the partial-amount probe).

## Result

Completed unaided. 1.600,00 + 1.522,50 = 3.122,50 on screen, in dues_liabilities and on receipt TAH-2026-000010 (principal 3.000,00, fee 122,50) and its PDF.

Execution score: **100/100** (goal 40, amounts 30, ledger 15, errors 15; only the expected dev/users 404 and the sandbox page CSP warning). Experience score: **82/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Amount and "Hemen Öde" on the first screen (J-RES-01-1). |
| efficiency | 5 | Paid in a few taps. |
| form_and_error_prevention | 4 | Partial amount is previewed with allocation order. |
| money_readability | 4 | Total is clear; detail is long bullet text per month (J-RES-01-2). |
| feedback_and_states | 5 | Waiting and captured states; success screen shows remaining debt and a home button (J-RES-01-3). |
| copy_and_language | 3 | "Dönem: Ekim 2026 · AÇIK" also on paid periods (T3-01, J-RES-01-2). |
| accessibility_and_layout | 4 | Readable at 375px; two similar entries "Hesap Özeti" and "Hesap Ekstresi" (T3-02). |

## Against the previous run (5010196d)

Fixed: success screen now has remaining balance and "Ana sayfaya dön"; partial payment says which debt is paid first; no quick-amount chip is cut off; IBAN copy button is labelled. Still there: "AÇIK" next to dönem names.

## Findings

T3-01, T3-02.

## Suggestions

- Drop the period state word from resident screens, or write "Kapanmamış dönem" only where it matters.
- Merge "Hesap Özeti" into "Hesap Ekstresi".

## Ambiguities

- The charter persona (Ayşe) owes nothing in F5, so payment was walked as the tenant Selin.
- The seed manifest lists 1522.50 for A-2 (and 0.00 for A-3) while the seeded ledger holds 3122.50 (and 1675.00); screens were compared with the ledger.
- The seeder inserts bank receipts with an empty allocation_breakdown, so seeded receipts read "Ödenen ay: Avans". Test data artefact, not filed; a receipt made by the app carries the months.

## Screenshots

![J-RES-01-1.jpg](screens/J-RES-01-1.jpg)
![J-RES-01-2.jpg](screens/J-RES-01-2.jpg)
![J-RES-01-3.jpg](screens/J-RES-01-3.jpg)
