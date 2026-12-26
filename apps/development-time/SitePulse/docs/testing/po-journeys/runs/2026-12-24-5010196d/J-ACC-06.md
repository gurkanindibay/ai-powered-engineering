# J-ACC-06: work the finance desk

Build 5010196d, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 11-07.

## Steps
"Siteyi aç", "Finans Masası" (2 clicks), scroll through payments, exceptions, overdue units, follow-ups, plans, waivers; open a receipt.

## Result
Completed. Overdue units: D:5 4.797,50, D:2 3.122,50, D:3 1.675,00, D:4 1.522,50 = 11.117,50, equal to the database. 0 bank exceptions. Ledger GREEN, no errors. Execution **100/100**.

## Experience 71/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Finans Masası" in the header |
| efficiency | 3 | Payments listed twice, J-ACC-06-1.jpg |
| form_and_error_prevention | 4 | Role limits stated in words |
| money_readability | 4 | Per-unit amounts clear, no total |
| feedback_and_states | 4 | Empty queues say so |
| copy_and_language | 4 | Turkish throughout |
| accessibility_and_layout | 3 | Long scroll on phone, J-ACC-06-3.jpg |

![duplicate](screens/J-ACC-06-1.jpg)
![receipt](screens/J-ACC-06-2.jpg)
![mobile](screens/J-ACC-06-3.jpg)

## Earlier findings
#1606 (daily queues), #1607 (entry button labelled), #1608 (Turkish tags), #1609 (role guidance in empty states), #1578, #1676: fixed or not reproducible.

## Findings
#1769, #1770 (both Medium).

## Ambiguities
Follow-ups, reminders and plans are manager-only; assumed that is intended for the accountant.
