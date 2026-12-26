# J-SAAS-04: delete an inactive site with guardrails

Build 5010196d, SaaS admin, 1280x800 and 375x812, deleting the empty duplicate "PO Test Çınar Sitesi" (manager Ayla Yıldız). Role issue #1444.

**Goal:** remove a site that was created by mistake, without risk to live sites.

## Steps
Search by manager; "Sil"; confirm without a name, with a wrong name (`Cinar`), "Vazgeç"; repeat at 375 px and type the exact name. 4 clicks on the happy path (card "Sil", field, "Evet, Sil").

**Result:** goal completed unaided. The site is `DELETED`, the manager account is inactive, counters moved to 4 / 4 at once, other sites unchanged. Sites with flats show "İşlemli" with the reason instead of "Sil".

## Scores
Execution **100** (goal 40; numbers 30: totals stay ₺29.250,00 / ₺18.750,00 / ₺10.500,00 and the count drops by one; ledger GREEN 15; no errors 15).
Experience **89**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | "Sil" on the card ([1](screens/J-SAAS-04-1.jpg)) |
| efficiency | 5 | One screen |
| form_and_error_prevention | 5 | Impact list, typed name, clear mismatch message ([2](screens/J-SAAS-04-2.jpg)) |
| money_readability | 4 | No money involved |
| feedback_and_states | 5 | Success toast, counters and empty search state |
| copy_and_language | 4 | "Sitesi sitesi" repeated in the dialog |
| accessibility_and_layout | 4 | Name to type is cut off in the field label at 375 px ([3](screens/J-SAAS-04-3.jpg)); it remains readable in the body text |

## Verified fixes
#1597 typed-name confirmation and impact list: fixed. #1598 stale KPI: fixed. #1600 polish: fixed.

## Findings
- No new issue. Two small points added to #1708 (doubled "sitesi" in the dialog, truncated label).
- The duplicate name (#1707) makes the two cards and dialogs distinguishable only by manager.

## Suggestions
- Show the site's address, creation date and manager e-mail in the dialog.
- Offer restore or a grace period for a deleted site.

## Ambiguities
- Deletion says it cannot be undone while the row is soft-deleted. Assumed intended for the user.
