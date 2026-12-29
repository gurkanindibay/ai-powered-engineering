# J-ACC-06: work the finance desk

Build a4fca20a, preset F5 (Eylul closed), ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Story 11-07.

## Steps
"Siteyi ac", "Finans Masasi" (2 clicks); summary, overdue flats, D:5 detail, receipt TAH-2026-000009, payments, follow-ups and plans, a late-fee waiver request on A Blok D:3; Duzeltmeler tab across widths 1280, 375, 768.

## Result
Completed. Overdue D:5 4.797,50 + D:2 3.122,50 + D:3 1.675,00 + D:4 1.522,50 = 11.117,50; 0 bank exceptions; 9 payments listed once each; D:5 detail 1.675,00 + 1.600,00 + 1.522,50 = 4.797,50 (principal 4.500,00 + late fee 297,50); receipt 000009 principal 6.750,00 + advance 1.250,00 = 8.000,00. Waiver 175,00 sent, listed "Onay bekliyor" with the requester, debt 1.675,00 -> 1.500,00. No unexpected errors. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Finans Masasi" in the header |
| efficiency | 4 | Summary counts first, J-ACC-06-1.jpg; waivers are below the whole payment list, J-ACC-06-2.jpg |
| form_and_error_prevention | 4 | Role limits stated in words |
| money_readability | 5 | Total and per-flat amounts reconcile |
| feedback_and_states | 4 | "Talep onaya gonderildi."; empty queues say so |
| copy_and_language | 4 | Turkish throughout |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-06-3.jpg |

![desk](screens/J-ACC-06-1.jpg)
![waivers](screens/J-ACC-06-2.jpg)
![mobile](screens/J-ACC-06-3.jpg)

## Earlier findings
#2090 H1-3 (width change drops finance tab): fixed, "Duzeltmeler" stays selected across 1280, 375, 768, 1280.

## Findings
None new.

## Ambiguities
Follow-ups, reminders and plans are manager-only; stated on screen, taken as intended. The requester's own pending waiver offers "Reddet" (not "Geri cek"); taken as the app's withdraw action.
