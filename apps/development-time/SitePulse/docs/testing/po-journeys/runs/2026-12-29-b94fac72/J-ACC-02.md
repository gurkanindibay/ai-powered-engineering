# J-ACC-02: close last month with the wizard (starred)

Build b94fac72, preset F5, ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Stories 07-12, 07-15.

## Goal
Close the oldest finished month, including clearing a blocked automatic close.

## Steps
"Ayi kapat", "Devam", "Donemi kapat", download the pack, "Tamam", "Siteyi ac". Eylul 2026 closed; Ekim and Kasim left open.

## Result
Closed unaided; v_integrity_violations empty. Accrued 10.100,00, collected 6.750,00, open 3.350,00, 2 flats. Board then shows 1 waiting month, Ekim 9.950,00 / 6.750,00 / 3.200,00 open, 9 days late, "Otomatik kapanis tamamlanmadi". Only the expected dev-users 404. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Ayi kapat" on the board card and site screen |
| efficiency | 5 | 3 clicks |
| form_and_error_prevention | 4 | Totals and rules before the final button, J-ACC-02-1.jpg |
| money_readability | 5 | 10.100,00 - 6.750,00 = 3.350,00 |
| feedback_and_states | 4 | Attention card moves to Ekim after the manual close, J-ACC-02-2.jpg |
| copy_and_language | 3 | Card gives a relative retry rule, no date and no reason; rules in one dense paragraph |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-02-3.jpg |

![confirm](screens/J-ACC-02-1.jpg)
![after](screens/J-ACC-02-2.jpg)
![mobile](screens/J-ACC-02-3.jpg)

## Earlier findings
Card without month or next step (#1993): still fixed.

## Findings
None new.

## Ambiguities
"Clearing a blocked auto-close" has no accountant control; taken to mean being told why and closing manually.
