# J-SAAS-04: delete an inactive site with guardrails

Build `16f3ac15`, SaaS admin, 1280x800 and 375x812, deleting the empty "PO Test Silinecek Sitesi" (manager Ali Veli).

**Goal:** remove a site created by mistake, without risk to live sites.

## Steps
Search; "Sil"; confirm with no name, then a partial name; "Vazgeç"; repeat at 375 px and type the exact name ([1](screens/J-SAAS-04-1.jpg)). 3 clicks on the happy path (card "Sil", field, "Evet, Sil").

**Result:** goal completed unaided ([2](screens/J-SAAS-04-2.jpg)). The site is soft-deleted and the manager account inactive. Sites with flats or records show "İşlemli" instead of "Sil".

## Scores
Execution **100** (goal 40; numbers 30: money totals unchanged; ledger 15; no errors 15).
Experience **93**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | "Sil" on the card |
| efficiency | 5 | One screen |
| form_and_error_prevention | 5 | Impact list, typed name, distinct empty and mismatch messages |
| money_readability | 4 | No money involved |
| feedback_and_states | 5 | Toast and empty search state |
| copy_and_language | 5 | Plain Turkish |
| accessibility_and_layout | 4 | Fits at 375 px; address, date and manager e-mail that would tell two same-named sites apart are not in the dialog |

## Previous findings
- No open findings from the previous run for this journey.

## Findings
- None new.

## Suggestions
- Show address, creation date and manager e-mail in the dialog.

## Ambiguities
- The dialog says the action cannot be undone while the row is soft-deleted. Assumed intended.
