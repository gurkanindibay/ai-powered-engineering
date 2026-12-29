# J-ACC-09: split the heating cost across units with the allocation keys

Build a4fca20a, preset F5, ACCOUNTANT and SITE_MANAGER, 1280x800 and 375x812. Stories 11-01, 11-11.

## Steps
Manager: "Finans Masasi > Finans islemleri > Isinma gideri", period (₺7.000,00, 70%, "Esit"), seven readings (one typed, then all seven sent through the API), "Isinma giderini onayla". D:7 had no owner; one was added through the owner API. Accountant: same path, "Ac".

## Result
Shares 475, 650, 825, 1.000, 1.175, 1.350, 1.525 = 7.000,00 (4.900,00 by consumption, 2.100,00 equal); stored charges match, tenant flats D:2 and D:5 charge the tenant, v_integrity_violations empty. The ownerless flat was named on the split screen and approval was refused (expected 409) with a Turkish reason; the banner cleared on going back and on success. D:3 statement 1.675,00 + 825,00 = 2.500,00. The accountant reads the split but cannot create it. Execution **80/100** (with recovery 20, figures 30, ledger 15, errors 15).

## Experience 75/100 (Looks fine, broken)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Under "Finans islemleri" |
| efficiency | 3 | Each reading is a separate full form |
| form_and_error_prevention | 4 | Missing readings keep approval disabled; with an ownerless flat it stays enabled, J-ACC-09-2.jpg |
| money_readability | 5 | Fixed plus consumption per flat, J-ACC-09-1.jpg |
| feedback_and_states | 4 | "Onay icin okumasi eksik daireler: ..." |
| copy_and_language | 4 | "Tahakkuk ettir (₺7.000,00)" |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-09-3.jpg |

![shares](screens/J-ACC-09-1.jpg)
![refusal](screens/J-ACC-09-2.jpg)
![mobile](screens/J-ACC-09-3.jpg)

## Earlier findings
#2005 (warning on the split screen) and #1990 (overdue order unaffected by a not-yet-due heating charge): still fixed. #2090 H1-1: banner does not survive navigation here.

## Findings
None new.

## Ambiguities
Whether the accountant is meant to run the split; read-only view taken as intended. On the statement the heating line's sub-label reads "Aidat · vade 10.12.2026"; taken as the generic charge type.
