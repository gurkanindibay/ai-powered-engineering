# J-ACC-09: split the heating cost across units with the allocation keys

Build 0f52fa11, preset F5, ACCOUNTANT and SITE_MANAGER, 1280x800 and 375x812. Stories 11-01, 11-11. Run on the stack left by J-ACC-02 to J-ACC-08.

## Goal
Split the heating cost across units with the allocation keys.

## Steps
Manager: "Finans Masası > Finans işlemleri > Isınma gideri", period (₺7.000,00, consumption share 150 refused, then 70, "Eşit", due 10.12.2026), readings in the table (current 90 below previous 100 tried; six flats saved, D:7 left blank). Followed "Malik eklemek için daireye git", set Can Öztürk as owner of the vacant D:7, entered the D:7 reading, "Isınma giderini onayla", "Tahakkuk ettir". Accountant: same path, "Aç".

## Result
Goal completed unaided by the manager. Shares 475,00 + 650,00 + 825,00 + 1.000,00 + 1.175,00 + 1.350,00 + 1.525,00 = 7.000,00 (4.900,00 by consumption, 2.100,00 equal). With an ownerless flat the screen names it, links to it and keeps approval disabled. A lower current index is refused inline. After approval the board total is 18.117,50 (11.117,50 + 7.000,00) and 7 flats in debt; v_integrity_violations 0. The accountant reads the split but cannot create it. Execution **100/100**.

## Experience 75/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Under "Finans işlemleri", the last tab of the desk |
| efficiency | 4 | All readings on one screen; the accountant cannot enter them |
| form_and_error_prevention | 5 | Blocker named with a link and disabled approval; lower index refused inline; confirm list with total, screenshot 1 |
| money_readability | 5 | Fixed plus consumption per flat and total 7.000,00 |
| feedback_and_states | 3 | After giving D:7 an existing owner the result page says "Hesap oluşturuldu" and "Etkinleştirme bekliyor", although Can Öztürk already has an active account |
| copy_and_language | 4 | "Tahakkuk ettir (₺7.000,00)"; the split explanation is one long legal paragraph |
| accessibility_and_layout | 3 | 375 px: stacked reading fields touch with no gap and labels sit on the border above, screenshot 2 |

![confirm shares](screens/J-ACC-09-1.jpg)
![readings table on phone](screens/J-ACC-09-2.jpg)
![accountant view](screens/J-ACC-09-3.jpg)

## What would make each score a 5
- findability (4): Show a "Isınma gideri" entry on the accountant site screen, with the period status.
- efficiency (4): Pre-fill "Önceki endeks" from the last period and hide the optional area weight behind a toggle when the key is "Eşit".
- feedback_and_states (3): Say "Daire atandı" for an existing person and show the activation card only when an account was created; then return to the heating period.
- copy_and_language (4): Shorten the explanation to two lines with a "Mevzuat" expander.
- accessibility_and_layout (3): Add 12 px spacing between the three fields of a flat.

## Earlier findings
#2184 item 4 (approve stays enabled with an ownerless flat): still fixed. #2185 item 1 (one form per reading): still fixed. #2005 (warning on the split screen): still fixed.

## Findings
New (Low, fact): assigning an existing, active person to a flat reports "Hesap oluşturuldu / Etkinleştirme bekliyor" although no account was created (users table still has 10 rows). After the detour the manager must navigate back to the heating period by hand.

## Ambiguities
Whether the accountant is meant to run the split; read-only view taken as intended.
