# J-ACC-09: split the heating cost across units with the allocation keys

Build 16f3ac15, preset F5, ACCOUNTANT and SITE_MANAGER, 1280x800 and 375x812. Stories 11-01, 11-11.

## Steps
Manager: "Finans Masası > Finans işlemleri > Isınma gideri", period (₺7.000,00, 70%, "Eşit"), seven readings (one typed, six via the API), "Isınma giderini onayla". D:7 had no owner; one was added through the owner API. Accountant: same path, "Aç".

## Result
Shares 475, 650, 825, 1.000, 1.175, 1.350, 1.525 = 7.000,00 (4.900,00 by consumption, 2.100,00 equal), stored charges match, tenant flats charge the tenant, v_integrity_violations empty. The ownerless flat was named on the split screen before approval and approval was refused (expected 409). The accountant reads the split but cannot create it. Execution **80/100** (with recovery 20, figures 30, ledger 15, errors 15).

## Experience 75/100 (Looks fine, broken)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Under "Finans işlemleri" |
| efficiency | 3 | Each reading is a separate full form |
| form_and_error_prevention | 4 | Ownerless flat warned early; approval button stays enabled, J-ACC-09-2.jpg |
| money_readability | 5 | Fixed plus consumption per flat, J-ACC-09-1.jpg |
| feedback_and_states | 4 | "7 dairenin okuması gerekli." |
| copy_and_language | 4 | "Tahakkuk ettir (₺7.000,00)" |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-09-3.jpg |

![shares](screens/J-ACC-09-1.jpg)
![refusal](screens/J-ACC-09-2.jpg)
![mobile](screens/J-ACC-09-3.jpg)

## Earlier findings
T4-09 (#2005): fixed, the warning shows on the split screen and no preview 409 for a period without readings. T4-11 (#1990): fixed, overdue rows stay ordered by the shown amount after the not-yet-due heating charge.

## Findings
None new.

## Ambiguities
Whether the accountant is meant to run the split (journey says yes, the app gives it to the manager); read-only view taken as intended.
