# J-ACC-02: close last month with the wizard (starred)

Build 5cb020f8, preset F5, ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Stories 07-12, 07-15.

## Goal
Close the oldest finished month, including clearing a blocked automatic close.

## Steps
"Ayı kapat", "Devam", "Dönemi kapat", download the pack. 3 clicks to close. Eylül 2026 was closed; Ekim 2026 left open.

## Result
Closed unaided; database status CLOSED. Accrued 10.100,00, collected 6.750,00, open 3.350,00, 2 flats, all equal to the database. No errors. Execution **100/100**.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Ayı kapat" on the board card and site screen |
| efficiency | 5 | 3 clicks |
| form_and_error_prevention | 4 | Totals and rules before the final button, J-ACC-02-1.jpg |
| money_readability | 5 | 10.100 - 6.750 = 3.350 |
| feedback_and_states | 3 | Attention card stays after a manual close and names no month, J-ACC-02-2.jpg |
| copy_and_language | 3 | Card reason is a rule, not a next step; rules in one dense paragraph |
| accessibility_and_layout | 4 | 375 px fits and shows the site name, J-ACC-02-3.jpg |

![confirm](screens/J-ACC-02-1.jpg)
![after](screens/J-ACC-02-2.jpg)
![mobile](screens/J-ACC-02-3.jpg)

## Earlier findings
#1718 (missed auto-close not explained): the card is now shown to the accountant (fixed, see T4-01 for what remains). #1719 (checks without pass/fail, header truncated at 375 px): fixed.

## Findings
T4-01 (Low).

## Ambiguities
"Clearing a blocked auto-close" has no accountant control; taken to mean being told why and closing manually.
