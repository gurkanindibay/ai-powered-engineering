# J-ACC-06: work the finance desk

Build 5cb020f8, preset F5 (fresh site), ACCOUNTANT, 1280x800 and 375x812. Story 11-07.

## Steps
"Siteyi aç", "Finans Masası" (2 clicks); summary, exceptions, overdue units, unit debt detail, a receipt, payments, follow-ups, plans, waivers.

## Result
Completed. Overdue D:5 4.797,50, D:2 3.122,50, D:3 1.675,00, D:4 1.522,50 = 11.117,50, equal to the database; 0 bank exceptions; 9 payments listed once each. No errors beyond the dev-users 404. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Finans Masası" in the header |
| efficiency | 4 | Summary counts first, J-ACC-06-1.jpg |
| form_and_error_prevention | 4 | Role limits stated in words |
| money_readability | 5 | Total and per-flat amounts reconcile |
| feedback_and_states | 4 | Empty queues say so |
| copy_and_language | 4 | Turkish throughout |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-06-3.jpg |

![desk](screens/J-ACC-06-1.jpg)
![receipt](screens/J-ACC-06-2.jpg)
![mobile](screens/J-ACC-06-3.jpg)

## Earlier findings
#1769 (payments listed twice, exceptions buried) and #1770 (receipt page without date, flat, channel, PDF): fixed.

## Findings
T4-11 (Low, seen later when a not-yet-due heating charge was added).

## Suggestions
Link the overdue unit's debt detail to that flat's statement.

## Ambiguities
Follow-ups, reminders and plans are manager-only; assumed intended.
