# J-ACC-06: work the finance desk

Build 16f3ac15, preset F5 (Eylül closed), ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Story 11-07.

## Steps
"Siteyi aç", "Finans Masası" (2 clicks); summary, exceptions, overdue flats, unit debt detail, a receipt, payments, follow-ups, plans, a late-fee waiver request on A Blok D:3.

## Result
Completed. Overdue D:5 4.797,50, D:2 3.122,50, D:3 1.675,00, D:4 1.522,50 = 11.117,50; 0 bank exceptions; 9 payments listed once each; D:5 detail 1.675,00 + 1.600,00 + 1.522,50 = 4.797,50; receipt 000009 6.750,00 + 1.250,00 advance = 8.000,00. The waiver (175,00) was sent and is listed as "Onay bekliyor" with the requester. No errors. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Finans Masası" in the header |
| efficiency | 4 | Summary counts first, J-ACC-06-1.jpg; waivers are below the whole payment list, J-ACC-06-2.jpg |
| form_and_error_prevention | 4 | Role limits stated in words |
| money_readability | 5 | Total and per-flat amounts reconcile |
| feedback_and_states | 4 | "Talep onaya gönderildi."; empty queues say so |
| copy_and_language | 4 | Turkish throughout |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-06-3.jpg |

![desk](screens/J-ACC-06-1.jpg)
![waivers](screens/J-ACC-06-2.jpg)
![mobile](screens/J-ACC-06-3.jpg)

## Earlier findings
T4-11 (#1990, overdue list order): see J-ACC-09, rechecked after a not-yet-due heating charge.

## Findings
None new.

## Ambiguities
Follow-ups, reminders and plans are manager-only; stated on screen, taken as intended.
