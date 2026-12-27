# J-ACC-08: understand a unit's history using the period timeline

Build 5cb020f8, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 07-21.

## Steps
Closed month, tap the A Blok D:3 row (account statement, receipt); "Finans Masası > Defter > Yevmiye kayıtları", "Daire filtrele" D:3.

## Result
Completed. The statement shows aging, debt and each month (Eylül 1.500,00 + 175,00 open, Ekim and Kasım paid); total 1.675,00 equals the database; the filtered journal matches. No errors. Execution **100/100**.

## Experience 75/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Only from a closed month's flat row, J-ACC-08-1.jpg |
| efficiency | 4 | Two clicks from the site screen |
| form_and_error_prevention | 4 | Date pickers with format hint |
| money_readability | 4 | Statement clear; journal amounts carry no direction, J-ACC-08-2.jpg |
| feedback_and_states | 4 | "Salt okunur görünüm" |
| copy_and_language | 4 | TR dates and month names |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-08-3.jpg |

![statement](screens/J-ACC-08-1.jpg)
![journal](screens/J-ACC-08-2.jpg)
![mobile](screens/J-ACC-08-3.jpg)

## Earlier findings
#1785 (no per-flat history, ISO dates, internal numbers): fixed. #1731: the accountant now has the flat statement.

## Findings
T4-08 (Low). The "Avans" label on seeded receipts comes from the preset's empty allocation breakdown (T4-05).

## Suggestions
Offer the flat statement from the directory and the overdue-unit detail as well.

## Ambiguities
None.
