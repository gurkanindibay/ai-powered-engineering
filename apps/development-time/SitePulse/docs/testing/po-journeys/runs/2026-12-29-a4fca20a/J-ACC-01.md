# J-ACC-01: start the day on the accountant board

Build a4fca20a, preset F5, role ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Stories 07-16, 07-18.

## Goal
"Which sites and months need me?"

## Steps
Sign in, read the board, try the "Engelli" chip, open the profile.

## Result
Goal completed unaided on the first screen. Execution **100/100** (goal 40, figures 30, ledger 15, only the expected dev-users 404: 15).

Board: total open debt 11.117,50, 4 flats in debt, September open 3.350,00, September collection 6.750,00 of 10.100,00, advance 1.250,00, waiting months Eylul and Ekim.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | screens/J-ACC-01-1.jpg |
| efficiency | 5 | Waiting months and overdue days named on the card |
| form_and_error_prevention | 4 | Read-only screen |
| money_readability | 4 | Clear figures |
| feedback_and_states | 4 | "Bu filtrede site yok." |
| copy_and_language | 4 | "Eylul 2026 kapanisi 40 gun gecikti (son gun 10.10.2026)" |
| accessibility_and_layout | 4 | 375 px wraps cleanly, J-ACC-01-2.jpg |

![board](screens/J-ACC-01-1.jpg)
![mobile](screens/J-ACC-01-2.jpg)

## Earlier findings
None in #2086, #2088 or #2090 is reached on this screen.

## Findings
None new.

## Ambiguities
"4 daire borclu" and "Toplam acik borc" include months not yet overdue; taken as intended.
