# J-ACC-08: understand a unit's history using the period timeline

Build 16f3ac15, preset F5 (Eylül closed), ACCOUNTANT, 1280x800 and 375x812. Story 07-21.

## Steps
Closed month, tap the A Blok D:3 row (account statement), then D:1 (receipts, receipt PDF); "Finans Masası > Defter > Yevmiye kayıtları", "Daire filtrele" D:3, expand a late-fee row.

## Result
Completed. D:3 statement: aging 61-90 days 1.500,00, late fee 175,00, total 1.675,00; Ekim and Kasım paid; filtered journal matches. No errors. Execution **100/100**.

## Experience 75/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Flat rows only on a closed month; an open month shows none |
| efficiency | 4 | Two clicks from the site screen |
| form_and_error_prevention | 4 | Date pickers with format hint |
| money_readability | 4 | Journal amounts now say Borç or Alacak; late fee is two rows of the same name, J-ACC-08-2.jpg |
| feedback_and_states | 4 | Clear filter chip with "Temizle" |
| copy_and_language | 3 | Seeded receipts titled "Avans" although they paid monthly dues, J-ACC-08-1.jpg (preset data, T4-05) |
| accessibility_and_layout | 5 | 375 px fits, J-ACC-08-3.jpg |

![receipts](screens/J-ACC-08-1.jpg)
![journal](screens/J-ACC-08-2.jpg)
![mobile](screens/J-ACC-08-3.jpg)

## Earlier findings
T4-08 (#2003): debit/credit direction, sorted flat filter and receipt PDF fixed; late fee still shows as two unexplained rows (2,50 and 172,50). #1742: flat statement reachable from the closed month's flat row and the directory.

## Findings
T4-05 (test tooling) still broken: receipt PDF TAH-2026-000003 lists no settled debt.

## Ambiguities
The two late-fee rows are probably two accrual segments; nothing on screen says so.
