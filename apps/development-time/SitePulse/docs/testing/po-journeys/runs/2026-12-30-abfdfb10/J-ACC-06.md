# J-ACC-06: work the finance desk

Build abfdfb10, preset F5 (Eylül closed), ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Story 11-07.

## Steps
"Finans Masası"; summary, overdue flats, D:5 detail, receipt TAH-2026-000009, a late-fee waiver request on A Blok D:3 (first 200,50, then empty = full amount).

## Result
Completed. Overdue D:5 4.797,50 + D:2 3.122,50 + D:3 1.675,00 + D:4 1.522,50 = 11.117,50; 0 bank exceptions; 9 earlier payments; D:5 detail 1.675,00 + 1.600,00 + 1.522,50 = 4.797,50 (principal 4.500,00 + late fee 297,50); receipt 000009 principal 6.750,00 + advance 1.250,00 = 8.000,00. 200,50 refused inline ("Tutar açık tutarı aşamaz."). Waiver ₺175,00 sent, "Onay bekliyor" with the requester, preview debt ₺1.675,00 → ₺1.500,00. No unexpected errors. Execution **100/100**.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Finans Masası" in the header |
| efficiency | 4 | Summary counts first; waivers are below the whole payment list |
| form_and_error_prevention | 3 | The over-limit error stays under the emptied field until submit, J-ACC-06-3.jpg |
| money_readability | 5 | Total and per-flat amounts reconcile |
| feedback_and_states | 4 | Pending card shows old and new debt, J-ACC-06-1.jpg |
| copy_and_language | 4 | Turkish throughout, comma decimals |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-06-2.jpg |

![waivers](screens/J-ACC-06-1.jpg)
![mobile](screens/J-ACC-06-2.jpg)
![over limit](screens/J-ACC-06-3.jpg)

## Earlier findings
Width change drops finance tab (#2090 H1-3): still fixed.

## Findings
New (Low): on the late-fee waiver form, after 200,50 is refused and the field is cleared, "Tutar açık tutarı aşamaz." stays under the empty (valid, meaning full amount) field until the next submit.

## Ambiguities
Follow-ups, reminders and plans are manager-only; stated on screen, taken as intended. The requester's own pending waiver offers "Reddet" (not "Geri çek"); taken as the app's withdraw action.
