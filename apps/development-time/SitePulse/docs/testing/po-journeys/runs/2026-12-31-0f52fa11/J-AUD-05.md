# J-AUD-05: Check unit statements, the year-end pack and the decision book

Build `0f52fa11`, preset `F2` rebuilt without moving the clock backwards; year closed, report signed, meeting planned and decisions 1 and 2 recorded through the manager's API as set-up; role AUDITOR, 1280x800 and 375x812.

**Goal:** check unit statements, the year-end pack and the decision book.

## Steps
Mali yıl, "Yıllık daire ekstreleri" ([1](screens/J-AUD-05-1.jpg)), A Blok D:1 ([2](screens/J-AUD-05-2.jpg)), "Yıl sonu dosyasını indir", "Karar defteri", Karar 2 ([3](screens/J-AUD-05-3.jpg)).

**Result:** goal reached. D:1: billed ₺6.000,00, late fee ₺575,00, paid ₺6.575,00, closing ₺0,00, advance ₺760,95; "Taslak" before the year-end resolution, "Kesinleşti" after. Pack: income ₺42.737,50 (₺39.000,00 dues + ₺3.737,50 late fees), paid ₺13.150,00, closing ₺29.587,50 equal to the statements total, 4 debtor flats.

## Scores
Execution **100** (goal 40; numbers 30: D:3 to D:6 closing balances sum to ₺29.587,50 on screen and in the PDF; ledger 15; no unexpected errors 15).
Experience **79**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 4 | Statements and pack are buttons on the year screen; decision book is a link lower down |
| efficiency | 4 | Back to the year screen between the three items |
| form_and_error_prevention | 5 | Read-only; nothing to mistype |
| money_readability | 4 | Amounts are stacked under labels in the statement; no owner name on it |
| feedback_and_states | 4 | Draft and final states are explained; download shows a toast |
| copy_and_language | 4 | The pack is still titled "Denetim için taslak" after the audit report was signed |
| accessibility_and_layout | 4 | Statement rows are loosely spaced plain text at both widths |

## What would make each score a 5
- findability (4): Put the decision book button beside the statements and pack buttons.
- efficiency (4): Link the decision number from the statement's status line.
- money_readability (4): Right-align amounts in one column and show the holder's name.
- feedback_and_states (4): Name the downloaded file and where it went for each download, and show the decision that made the statement final.
- copy_and_language (4): Say that it is a draft until the assembly decides.
- accessibility_and_layout (4): Group the statement in one card with aligned amounts.

## Previous findings
- None open for this journey.

## Findings
- None new.

## Ambiguities
- Set-up used the API for the year close, signature, meeting and resolutions; the screens for those belong to other journeys.
