# J-AUD-06: Trace one payment from bank line to allocation to receipt

Build `0f52fa11`, preset `F10_GOVERNANCE` with a bank account and three pasted lines (₺1.500,00 and ₺500,00 for A Blok D:1, ₺777,77 unmatched), the matched two approved on screen; role AUDITOR, 1280x800 and 375x812.

**Goal:** trace one payment from bank line to allocation to receipt.

## Steps
Auditor: Tahsilat, "Ödemeler / Makbuzlar", open the three receipts ([1](screens/J-AUD-06-1.jpg), 375 px checked), download the PDF; Defter, mizan ([2](screens/J-AUD-06-2.jpg)), "Yevmiye kayıtları", filter "Tahsilat", expand receipt 1, open it ([3](screens/J-AUD-06-3.jpg)).

**Result:** goal reached. Receipt 1: ₺1.487,50 principal + ₺12,50 late fee, raw bank line shown, PDF agrees. Receipt 2: ₺12,50 + ₺0,02 debt and ₺487,48 advance, set off against Eylül (TAH-2026-000003). Journal entry 1: 102 debit ₺1.500,00, 120 credit ₺1.500,00.

## Scores
Execution **100** (goal 40; numbers 30: mizan balanced at ₺44.151,94, 102 Bankalar ₺2.000,00, 120 open ₺39.664,46 equals the database; ledger 15; no unexpected errors 15).
Experience **79**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 4 | "Ödemeler / Makbuzlar" is below the closed-month list, under the Tahsilat tab |
| efficiency | 4 | Scroll, tab, scroll, receipt |
| form_and_error_prevention | 4 | Read-only, nothing to mistype; the journal date filter expects typed dates |
| money_readability | 5 | Allocation reconciles to the bank lines and the mizan |
| feedback_and_states | 4 | PDF downloads, journal entry opens its receipt |
| copy_and_language | 4 | The journal receipt writes "Ana para" and omits flat and bank line; the collections receipt writes "Anapara" and shows both |
| accessibility_and_layout | 4 | Wraps at 375 px; receipt lines are a dense single block |

## What would make each score a 5
- findability (4): Put the finance tabs above the closed-month list on the auditor home.
- efficiency (4): Keep the selected tab's content on the first screen.
- form_and_error_prevention (4): Offer month chips in the journal filter.
- feedback_and_states (4): Link the bank line on the receipt to its journal entry.
- copy_and_language (4): Use one receipt screen for both entries, with flat and raw bank line.
- accessibility_and_layout (4): Group date, flat, channel and allocation with headings.

## Previous findings
- None open in this run's list. #2176 E1-1 (approval preview split) not re-walked line by line: the booked split (₺1.512,52 debt, ₺487,48 advance) matches the approval message.

## Findings
- None new.

## Suggestions
- The receipt opened from the journal should show the flat and the raw bank line.

## Ambiguities
- Raw bank text is shown to the auditor; taken as intended.
