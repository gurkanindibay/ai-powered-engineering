# J-SAAS-04: delete an inactive site with guardrails

Build `0f52fa11`, SaaS admin, 1280x800 and 375x812, deleting the empty "PO Test Silinecek Sitesi" (manager Ali Veli).

**Goal:** remove a site created by mistake, without risk to live sites.

## Steps
Search; "Sil"; "Vazgeç"; at 375 px confirm with no name, then a partial name ([1](screens/J-SAAS-04-1.jpg)), then the exact name.

**Result:** goal completed unaided ([2](screens/J-SAAS-04-2.jpg)). Site row is DELETED with `deleted_at`, the manager account is inactive. Sites with records show "İşlemli" instead of "Sil". Sites 5 to 4.

## Scores
Execution **100** (goal 40; numbers 30: totals unchanged ₺58.750,00 / ₺20.000,00 / ₺38.750,00, 29 flats; ledger 15; no unexpected errors 15).
Experience **93**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | "Sil" on the card |
| efficiency | 5 | One screen |
| form_and_error_prevention | 5 | Impact list, typed name, distinct empty and mismatch messages |
| money_readability | 4 | No money involved; the dialog does not say the site has no financial records |
| feedback_and_states | 5 | Success toast names the site; list and counters update |
| copy_and_language | 5 | Plain Turkish |
| accessibility_and_layout | 4 | Fits at 375 px; address and manager e-mail are not in the dialog |

## What would make each score a 5
- money_readability (4): Add one line to the dialog: "Bu sitede tahakkuk veya tahsilat kaydı yok".
- accessibility_and_layout (4): Show city, creation date and manager e-mail in the delete dialog so similarly named sites can be told apart.

## Previous findings
- None open for this journey.

## Findings
- None new.

## Ambiguities
- The dialog says the action cannot be undone while the row is soft-deleted. Assumed intended.
