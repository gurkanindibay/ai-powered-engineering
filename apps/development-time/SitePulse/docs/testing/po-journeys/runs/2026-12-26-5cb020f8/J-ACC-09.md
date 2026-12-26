# J-ACC-09: split the heating cost across units with the allocation keys

Build 5cb020f8, preset F5, ACCOUNTANT and SITE_MANAGER, 1280x800 and 375x812. Stories 11-01, 11-11.

## Steps
Manager: "Finans Masası > Finans işlemleri > Isınma gideri", period (₺7.000,00, 70%, "Eşit"), seven readings (six typed via the API to save time), "Isınma giderini onayla". Accountant: same path, "Aç".

## Result
The accountant can now read the split but cannot create or approve it. Shares 475, 650, 825, 1.000, 1.175, 1.350, 1.525 equal the hand calculation (4.900,00 by consumption, 2.100,00 equal) and total 7.000,00; stored debts match and tenant flats charge the tenant. Approval with the ownerless D:7 is now refused and names the flat; after an owner was added (database setup) it posted. Execution **65/100** (with recovery 20, figures 30, ledger GREEN 15, two 409 preview calls on a period without readings: 0).

## Experience 75/100 (Looks fine, broken)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Under "Finans işlemleri" |
| efficiency | 3 | Each reading is a separate full form |
| form_and_error_prevention | 4 | Ownerless flat is only caught at the final step, J-ACC-09-2.jpg |
| money_readability | 5 | Fixed plus consumption per flat, J-ACC-09-1.jpg |
| feedback_and_states | 4 | "7 dairenin okuması gerekli." |
| copy_and_language | 4 | "Tahakkuk ettir (₺7.000,00)" |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-09-3.jpg |

![accountant view](screens/J-ACC-09-1.jpg)
![refusal](screens/J-ACC-09-2.jpg)
![mobile](screens/J-ACC-09-3.jpg)

## Earlier findings
#1795 and #1874 (ownerless flat charged, vague refusal): fixed. #1796 (accountant has no view, ISO dates, vague posting button): fixed.

## Findings
T4-09 (Low).

## Ambiguities
Whether the accountant is meant to run the split (journey says yes, the app gives it to the manager).
