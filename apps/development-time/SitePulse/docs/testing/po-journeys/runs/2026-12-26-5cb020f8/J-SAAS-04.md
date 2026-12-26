# J-SAAS-04: delete an inactive site with guardrails

Build 5cb020f8, SaaS admin, 1280x800 and 375x812, deleting the empty "PO Test Silinecek Sitesi" (manager Deniz Kaya).

**Goal:** remove a site created by mistake, without risk to live sites.

## Steps
Search; "Sil" ([1](screens/J-SAAS-04-1.jpg)); confirm with no name, then a partial name ([2](screens/J-SAAS-04-2.jpg)); "Vazgeç"; repeat at 375 px and type the exact name ([3](screens/J-SAAS-04-3.jpg)). 3 clicks on the happy path (card "Sil", field, "Evet, Sil").

**Result:** goal completed unaided. Site is `DELETED`, the manager account inactive, counters 6 to 5 at once, money totals unchanged. Sites with flats or records show "İşlemli" instead of "Sil".

## Scores
Execution **100** (goal 40; numbers 30: ₺29.250,00 / ₺18.750,00 / ₺10.500,00 unchanged; ledger 15; no errors 15).
Experience **93**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | "Sil" on the card |
| efficiency | 5 | One screen |
| form_and_error_prevention | 5 | Impact list, typed name, distinct empty and mismatch messages |
| money_readability | 4 | No money involved |
| feedback_and_states | 5 | Toast, counters, empty search state |
| copy_and_language | 5 | No doubled "sitesi" any more |
| accessibility_and_layout | 4 | Fits at 375 px; the address, date and manager e-mail that would tell two same-named sites apart are not in the dialog |

## Previous findings
- #1597, #1598, #1600: still fixed.
- #1708 (doubled "sitesi", truncated label at 375 px): fixed.

## Findings
- None new.

## Suggestions
- Show address, creation date and manager e-mail in the dialog.

## Ambiguities
- The dialog says the action cannot be undone while the row is soft-deleted. Assumed intended.
