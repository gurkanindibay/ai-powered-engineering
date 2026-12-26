# J-ACC-09: split the heating cost across units with the allocation keys

Build 5010196d, preset F5, ACCOUNTANT then SITE_MANAGER, 1280x800 and 375x812. Stories 11-01, 11-11.

## Steps
Looked for the split as accountant (no entry). As manager: "Finans Masası", "Finans işlemleri", "Isınma gideri", add a period (₺7.000,00, 70%, key "Eşit"), seven readings, "Isınma giderini onayla", "Devam et".

## Result
Done only as the manager. Shares 475, 650, 825, 1.000, 1.175, 1.350, 1.525 equal the hand calculation (4.900,00 by consumption, 2.100,00 equal) and total 7.000,00; the seven debts are stored with the same amounts. The empty flat D:7 was charged with no debtor. Execution **50/100** (with recovery 20, figures 30, ledger RED on I6: 0, two 409: 0).

## Experience 61/100 (Rework)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 2 | No accountant entry |
| efficiency | 3 | Each reading is a separate full form |
| form_and_error_prevention | 4 | Range and index checks, J-ACC-09-2.jpg; empty flat not flagged |
| money_readability | 5 | Fixed plus consumption per flat, total reconciles, J-ACC-09-1.jpg |
| feedback_and_states | 3 | Empty state does not say what is missing before the first reading |
| copy_and_language | 3 | ISO dates, "Devam et" posts debts |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-09-3.jpg |

![confirmation](screens/J-ACC-09-1.jpg)
![validation](screens/J-ACC-09-2.jpg)
![mobile](screens/J-ACC-09-3.jpg)

## Earlier findings
#1632, #1633, #1679, #1680, #1681: fixed.

## Findings
#1795 (High), #1796 (Low).

## Ambiguities
Whether the accountant is meant to run the heating split (journey says yes, the app gives it to the manager).
