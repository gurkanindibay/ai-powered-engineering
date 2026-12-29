# J-ACC-08: understand a unit's history using the period timeline

Build a4fca20a, preset F5 (Eylul closed), ACCOUNTANT, 1280x800 and 375x812. Story 07-21.

## Steps
Closed month, tap the A Blok D:3 row (account statement), then D:1 (receipts, receipt PDF); "Finans Masasi > Defter > Yevmiye kayitlari", "Daire filtrele" D:3, expand the late-fee row.

## Result
Completed. D:3 statement: aging 61-90 days 1.500,00, late fee 175,00, total 1.675,00; Ekim and Kasim paid. Filtered journal matches: 4.500,00 accrued + 175,00 - 3.000,00 received = 1.675,00. Trial balance 102 20.000,00, 120 net 11.117,50 = desk overdue total. Receipt PDF TAH-2026-000003 lists the settled debt (Kasim 2026, 1.500,00). No errors. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Flat rows only on a closed month; an open month shows none |
| efficiency | 4 | Two clicks from the site screen |
| form_and_error_prevention | 4 | Date pickers with format hint |
| money_readability | 5 | Journal says Borc or Alacak; one late-fee row per debt, J-ACC-08-2.jpg |
| feedback_and_states | 4 | Clear filter chip with "Temizle" |
| copy_and_language | 4 | Receipts titled by month, J-ACC-08-1.jpg |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-08-3.jpg |

![receipts](screens/J-ACC-08-1.jpg)
![journal](screens/J-ACC-08-2.jpg)
![mobile](screens/J-ACC-08-3.jpg)

## Earlier findings
#2088 F1-2 (late fee as two unexplained same-day rows): partial. One row per debt on 19.11 (D:3 Eylul 175,00), but after the clock advance in J-ACC-05 that debt shows 2,50 dated 19.11.2026 and 175,00 dated 15.01.2027 (see J-ACC-05 finding 2). Receipt PDF without settled debt and "Avans" titles (preset data, #2006): fixed.

## Findings
None new.

## Ambiguities
Receipt PDF header says "Site Yonetimi" rather than the site name; taken as acceptable.
