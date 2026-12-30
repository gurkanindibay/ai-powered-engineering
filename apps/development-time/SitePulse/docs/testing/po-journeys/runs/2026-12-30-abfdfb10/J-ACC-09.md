# J-ACC-09: split the heating cost across units with the allocation keys

Build abfdfb10, preset F5, ACCOUNTANT and SITE_MANAGER, 1280x800 and 375x812. Stories 11-01, 11-11. Run on the stack left by J-ACC-02 to J-ACC-08.

## Steps
Manager: "Finans Masası > Finans işlemleri > Isınma gideri", period (₺7.000,00, 70%, "Eşit", due 10.12.2026), readings in the new table (a current below previous was tried; six flats saved, D:7 left blank). Followed "Malik eklemek için daireye git", set an owner for D:7 (vacant), entered the D:7 reading, "Isınma giderini onayla". Accountant: same path, "Aç".

## Result
Goal completed unaided by the manager. Shares 475, 650, 825, 1.000, 1.175, 1.350, 1.525 = 7.000,00 (4.900,00 by consumption, 2.100,00 equal). With an ownerless flat the screen names it, links straight to it and keeps approval disabled. A lower current index is refused inline. After approval the board total is 18.117,50 (11.117,50 + 7.000,00) and D:3 owes 1.675,00 + 825,00 = 2.500,00; v_integrity_violations 0. The accountant reads the split but cannot create it. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Under "Finans işlemleri" |
| efficiency | 4 | All readings on one screen, J-ACC-09-2.jpg |
| form_and_error_prevention | 5 | Blocker named with a link and disabled approval, J-ACC-09-1.jpg |
| money_readability | 5 | Fixed plus consumption per flat, J-ACC-09-3.jpg |
| feedback_and_states | 4 | "Onay için okuması eksik daireler: ..." |
| copy_and_language | 4 | "Tahakkuk ettir (₺7.000,00)" |
| accessibility_and_layout | 3 | Stacked fields touch with no gap; seven flats need scrolling, J-ACC-09-2.jpg |

![blocker](screens/J-ACC-09-1.jpg)
![readings table on phone](screens/J-ACC-09-2.jpg)
![shares](screens/J-ACC-09-3.jpg)

## Earlier findings
#2184 item 4 (approve stays enabled with an ownerless flat): fixed. #2185 item 1 (one form per reading): fixed. #2005 (warning on the split screen): still fixed.

## Findings
None new.

## Ambiguities
Whether the accountant is meant to run the split; read-only view taken as intended.
