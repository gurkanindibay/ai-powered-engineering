# J-RES-02: I'm late: understand the delay fee and clear my balance

Build 5010196d, preset F5, persona Ahmet Yılmaz (owner of A-4, late, and of rented A-2); Burak Şahin (A-3) for the single-flat late path, viewports 375x812 and 1280x800.

## Goal

Understand the delay fee and clear my balance.

## Steps

1. Sign in as Ahmet: home shows A Blok D:2 with ₺0,00 and no debt.
2. Try the flat selector, Dairem tab, Hesap Ekstresi and Profile: no way to reach D:4.
3. Sign in as Burak: ₺1.675,00, 70 days late.
4. Open Borç Detayı: (1.500,00 x 5% / 30) x 70 = 175,00.
5. Open Hesap Ekstresi, tick the month, pay by sandbox card.
6. Second seed: repeat and resume the app tab to check the statement reloads.

Clicks (approximate, includes sign-in): Ahmet: blocked. Burak: about 6 from sign-in to paid

## Result

The charter persona is blocked: Ahmet cannot see or pay his overdue flat (#1711, Critical). The single-flat late path works and the figures are exact (1.500,00 + 175,00 = 1.675,00).

Execution score: **30/100** (goal blocked 0, amounts 0 for the persona (shows ₺0,00 instead of ₺1.522,50), ledger 15, errors 15). Experience score: **29/100**. Quadrant: **Rework**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 1 | No entry to the second flat; the selector capsule is decorative (J-RES-02-1). |
| efficiency | 1 | Goal cannot be completed. |
| form_and_error_prevention | 4 | Pay button shows the amount; designated dues are explicit. |
| money_readability | 1 | 'Toplam Hesap Bakiyesi ₺0,00' while ₺1.522,50 is overdue. |
| feedback_and_states | 2 | 'Aktif Aidat Borcu Bulunmuyor' is misleading for this user. |
| copy_and_language | 3 | 'İtiraz et' sits next to the pay checkbox; 'AÇIK' for overdue (J-RES-02-2). |
| accessibility_and_layout | 3 | Checkbox to pay has no own label; dispute action dominates the row. |

## Findings

- #1711 Critical: owner of two flats sees only one and is told there is no debt.
- #1733 Medium: card payment can be started for already paid debts; capture 409, intent left AUTHORIZED.
- Verified fixed: #1669 (statement reloads when the app tab is resumed), #1668 (older-month debt shown on home).

## Suggestions

- A real flat switcher and a total across flats.
- On the statement, label the selection 'Öde' with a visible checkbox per debt and move 'İtiraz et' to a secondary menu.

## Ambiguities

- Whether 'Toplam Hesap Bakiyesi' is meant to be per flat or per person; treated as per person because of the word 'Toplam'.
- Tab visibility was simulated in headless Chromium to verify the resume reload.

## Screenshots

![J-RES-02-1.jpg](screens/J-RES-02-1.jpg)
![J-RES-02-2.jpg](screens/J-RES-02-2.jpg)
