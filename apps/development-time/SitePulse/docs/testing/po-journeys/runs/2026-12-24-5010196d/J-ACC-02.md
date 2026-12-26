# J-ACC-02: close last month with the wizard (starred)

Build 5010196d, preset F5, ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Stories 07-12, 07-15.

## Goal
Close the oldest finished month, including clearing a blocked automatic close.

## Steps
Board "Ayı kapat", "Devam", "Dönemi kapat", download the pack. 3 clicks to close. Eylül 2026 was closed; Ekim 2026 was left open for later journeys.

## Result
Closed unaided; database status CLOSED. Accrued 10.100,00, collected 6.750,00, open 3.350,00, 2 flats all match the database. Ledger GREEN, no errors. Execution **100/100**.

## Experience 75/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Ayı kapat" on the board card |
| efficiency | 5 | 3 clicks |
| form_and_error_prevention | 4 | Totals and rules on the confirmation, J-ACC-02-1.jpg |
| money_readability | 5 | Totals reconcile (10.100 - 6.750 = 3.350) |
| feedback_and_states | 3 | Missed auto-close not explained, J-ACC-02-2.jpg |
| copy_and_language | 3 | Past-date "Otomatik kapanış" chip; rules in one dense paragraph |
| accessibility_and_layout | 3 | No pass/fail state on checks; header truncated, J-ACC-02-3.jpg |

![confirm](screens/J-ACC-02-1.jpg)
![board](screens/J-ACC-02-2.jpg)
![mobile site](screens/J-ACC-02-3.jpg)

## Earlier findings
- #1557 (pack download 400): fixed. #1559 (check count): fixed. #1560 (totals on confirmation): fixed.
- #1558 (blocked auto-close reason): still not visible to the accountant, see #1718.

## Findings
- #1718 (Medium): missed auto-close not explained to the accountant.
- #1719 (Medium): checks without pass/fail state; 375 px header hides the site name.

## Suggestions
Show the attention card to the accountant; label each check; offer "Sonraki ayı kapat" on the result screen.

## Ambiguities
- "Clearing a blocked auto-close" has no accountant control; took it to mean being told why and closing manually.
