# J-ACC-08: understand a unit's history using the period timeline

Build 5010196d, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 07-21.

## Steps
Month chips, closed month, tap a flat row, contacts, "Finans Masası", "Defter", "Yevmiye kayıtları".

## Result
Partly reached. The month chips and the closed month show each flat's figures for one month. There is no per-flat view; one flat's history has to be picked out of the whole journal by eye. Late fee for D:3 September (2,50 + 172,50 = 175,00) matches the database. Execution **80/100** (with recovery 20, figures 30, ledger 15, errors 15).

## Experience 43/100 (Rework)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 2 | No unit view found |
| efficiency | 2 | Month by month plus journal scan |
| form_and_error_prevention | 3 | Free-text date filters, J-ACC-08-1.jpg |
| money_readability | 3 | Late fee split into two unexplained rows |
| feedback_and_states | 3 | Rows look plain; tapping does nothing |
| copy_and_language | 2 | ISO dates, internal numbers, J-ACC-08-1.jpg |
| accessibility_and_layout | 4 | 375 px wraps, J-ACC-08-3.jpg |

![journal](screens/J-ACC-08-1.jpg)
![month](screens/J-ACC-08-2.jpg)
![mobile](screens/J-ACC-08-3.jpg)

## Earlier findings
#1626 (unit timeline) covers manager and resident statements, not the accountant. #1608: newest entries, Turkish tags and amounts fixed.

## Findings
#1785 (Medium).

## Ambiguities
Story 07-21 names only manager and resident; whether the accountant should get the flat timeline.
