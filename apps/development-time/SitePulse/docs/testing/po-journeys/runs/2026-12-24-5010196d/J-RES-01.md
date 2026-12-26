# J-RES-01: See what I owe this month and why, and pay it

Build 5010196d, preset F5, persona Ayşe Kaya (owner, A-1) for the view; Selin Demir (tenant, A-2) for the payment, viewports 375x812 and 1280x800.

## Goal

See what I owe this month and why, and pay it.

## Steps

1. Sign in as Ayşe: home shows ₺0,00 and 'Aktif Aidat Borcu Bulunmuyor' (correct, A-1 is paid).
2. Open Hesap Ekstresi: three settled months and three receipts.
3. Sign out, sign in as Selin: home shows ₺3.122,50 overdue, 40 days.
4. Open Borç Detayı: both months with the late fee formula.
5. Tap Öde: preview of principal ₺3.000,00 and fee ₺122,50.
6. Try partial (₺1.000 and ₺1.000,50) and zero amounts.
7. Start 3D Secure, decline, retry and approve in the sandbox page.
8. Download the receipt PDF, check home and statement.

Clicks (approximate, includes sign-in): about 8 from sign-in to paid (without the validation probes)

## Result

Completed unaided. Totals equal the ledger to the kurus (1.600,00 + 1.522,50 = 3.122,50); the decline kept the debt; receipt TAH-2026-000010 and its PDF are correct; pm_ledger_health is GREEN. Fixed and verified: #1668 (home shows the whole overdue amount), #1669 (statement is up to date after payment).

Execution score: **100/100** (goal 40, amounts 30, ledger 15, errors 15; only the known dev/users 404 and a CSP warning from the sandbox payment page). Experience score: **79/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Balance and pay button on the first screen (J-RES-01-1). |
| efficiency | 5 | Pay in four taps from home. |
| form_and_error_prevention | 4 | Inline partial and zero validation with preview; which debt is paid first is not said. |
| money_readability | 4 | Total is clear; statement rows are run-on lines and all-zero aging boxes come first (J-RES-01-3). |
| feedback_and_states | 4 | Waiting, declined and captured states are explicit; success screen lacks remaining balance and a home button. |
| copy_and_language | 3 | Overdue debt labelled 'AÇIK'; '%5 KMK' jargon (J-RES-01-1). |
| accessibility_and_layout | 4 | Third quick-amount chip cut off at 375px (J-RES-01-2); unlabeled IBAN copy button. |

## Findings

- UX bundle: #1710 (Low).
- Verified fixed: #1668, #1669.

## Suggestions

- One 'Gecikmiş' chip and a plain month range instead of repeated 'AÇIK'.
- Hide zero aging buckets; show statement months as a table.
- Add remaining balance and 'Ana sayfaya dön' on the payment success screen.

## Ambiguities

- The charter persona (Ayşe) owes nothing in preset F5, so the payment half was run as the tenant Selin.
- The seed manifest reports 1522.50 for A-2 while the ledger holds 3122.50 (two open months); the screen was compared with the ledger.

## Screenshots

![J-RES-01-1.jpg](screens/J-RES-01-1.jpg)
![J-RES-01-2.jpg](screens/J-RES-01-2.jpg)
![J-RES-01-3.jpg](screens/J-RES-01-3.jpg)
