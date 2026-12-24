# J-ACC-01: start the day on the accountant board

Build 5010196d, preset F5, role ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Stories 07-16, 07-18.

## Goal
"Which sites and months need me?"

## Steps
Sign in, read the board, try a filter chip, open the profile, open the site. 4 clicks after sign-in.

## Result
Goal completed unaided on the first screen. Execution **100/100** (goal 40, figures 30, ledger GREEN 15, only the expected dev-users 404: 15).

Checked against the database: total open debt 11.117,50, 4 flats in debt, September open 3.350,00, September collection 6.750,00 of 10.100,00, advance 1.250,00.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | screens/J-ACC-01-1.jpg |
| efficiency | 4 | Second waiting month is not named on the card |
| form_and_error_prevention | 4 | Read-only screen; "Ayı kapat" leads to a wizard |
| money_readability | 4 | Clear figures, J-ACC-01-1.jpg |
| feedback_and_states | 4 | Empty filter says "Bu filtrede site yok." |
| copy_and_language | 4 | "Tüm siteler" floating label |
| accessibility_and_layout | 4 | 375 px wraps cleanly, J-ACC-01-2.jpg |

![board](screens/J-ACC-01-1.jpg)
![mobile](screens/J-ACC-01-2.jpg)

## Earlier findings
- #1603 (blank closing screen): fixed.
- #1605 (month overdue and advance on the card, profile scope text): fixed; profile reads "Görevli olduğunuz site".
- #1604 (auditor finding on the board): checked after J-ACC-02, see the addendum below.

## Findings
- #1709 (Low, enhancement): only one waiting month named; site opens on an uncloseable month; stray "Tüm siteler".

## Suggestions
Name every waiting month; open the oldest closable month by default.

## Ambiguities
- "4 daire borçlu" and "Toplam açık borç" include the current month (due 10.11). The preset's expected `amount_due` lists only the latest month per flat, so "overdue" can be read either way. Treated the database open total as correct.

## Addendum: #1604 verification (after J-ACC-02)
With one auditor on the site, "Bulgu bildir" (confirmed as irreversible) returned 200 but the month stayed "İnceleme bekliyor", and the accountant board kept "Bulgu (0)". The board's finding card could therefore not be verified. Filed #1717 (Critical). "Denetçi bekliyor (1)" does appear after the close.
