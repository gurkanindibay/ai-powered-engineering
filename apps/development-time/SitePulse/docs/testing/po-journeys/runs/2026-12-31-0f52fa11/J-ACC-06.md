# J-ACC-06: work the finance desk: payments, exceptions, follow-ups

Build 0f52fa11, preset F5 (Eylül closed), ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Story 11-07.

## Goal
Work the finance desk: today's payments, exceptions, follow-ups.

## Steps
"Finans Masası"; summary, overdue flats, D:5 detail, receipt TAH-2026-000009; "Yeni vazgeçme veya silme talebi" > late fee > D:3 > Eylül: 200,50 with a reason, "Onaya gönder" (refused), field cleared, "Onaya gönder" (full amount).

## Result
Completed. Overdue D:5 4.797,50 + D:2 3.122,50 + D:3 1.675,00 + D:4 1.522,50 = 11.117,50; 0 bank exceptions; 0 payments today; 9 earlier payments; D:5 detail 1.675,00 + 1.600,00 + 1.522,50 = 4.797,50 (principal 4.500,00 + late fee 297,50); receipt 000009 principal 3 x 2.250,00 = 6.750,00 + advance 1.250,00 = 8.000,00. 200,50 refused inline and the error goes when the field is cleared. Waiver ₺175,00 pending, debt preview ₺1.675,00 → ₺1.500,00. No unexpected errors. Execution **100/100**.

## Experience 86/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Finans Masası" in the site header; waivers now at the top of "Tahsilat" |
| efficiency | 5 | Waiver button, summary counts and overdue flats all on the first screen, screenshot 1 |
| form_and_error_prevention | 4 | Over-limit amount is refused only after "Onaya gönder"; there is no preview of the new debt before sending |
| money_readability | 5 | Total, per-flat amounts and receipt lines reconcile |
| feedback_and_states | 4 | The pending card appears on top with old and new debt, screenshot 3; no confirmation message |
| copy_and_language | 4 | The requester's own pending request offers "Reddet" |
| accessibility_and_layout | 4 | 375 px: the seven tab chips take three rows before any content, screenshot 2 of the run notes |

![finance desk](screens/J-ACC-06-1.jpg)
![cleared amount field](screens/J-ACC-06-2.jpg)
![pending waiver](screens/J-ACC-06-3.jpg)

## What would make each score a 5
- form_and_error_prevention (4): Validate the amount while typing and show "Borç: ₺1.675,00 → ₺1.500,00" on the form before submit.
- feedback_and_states (4): Show a toast "Talep onaya gönderildi" naming who must approve.
- copy_and_language (4): Label the requester's own action "Geri çek" and name who approves on the card.
- accessibility_and_layout (4): On a phone make the desk tabs one scrollable row.

## Earlier findings
#2221 G1-2 (over-limit error stays under the cleared field): fixed. #2225 UX4-7 (waivers below the whole payment list): fixed, "Vazgeçme ve silme onayları" is the first block of "Tahsilat". Width change drops finance tab (#2090 H1-3): still fixed.

## Findings
None new.

## Ambiguities
Follow-ups, reminders and plans are manager-only; stated on screen, taken as intended. A reload returns to the sign-in page (seen in earlier runs as well); not counted.
