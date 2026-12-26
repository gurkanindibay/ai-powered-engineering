# J-AUD-06: Trace one payment from bank line to allocation to receipt

Build `5cb020f8`, preset `F10_GOVERNANCE` with two bank lines imported and approved (₺1.500,00
REF-AUD5-001, ₺500,00 REF-AUD5-002), role AUDITOR, 1280x800.

## Steps (about 14 clicks including the dead journal path)
Tahsilat, "Ödemeler / Makbuzlar", open the receipt, try the PDF; Defter, Yevmiye kayıtları, filter
"Tahsilat", expand, open the receipt link.

## Result
The chain is now complete on the receipt: date, flat, channel, bank reference, allocation
(Kasım 2026: ₺1.480,00 principal + ₺20,00 late fee) and the raw bank statement line. Mizan balanced
at ₺33.242,98 and 102 Bankalar ₺2.000,00, equal to the two lines. Ledger health GREEN. The receipt
PDF (404) and the journal's receipt link (404) both fail.

**Execution 85/100** (goal 40, numbers 30, invariants 15, errors 0).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Ödemeler / Makbuzlar" under Tahsilat, below the closed-month list (screens/J-AUD-06-1.jpg) |
| efficiency | 4 | three clicks to the receipt; journal path dead |
| form_and_error_prevention | 4 | read-only |
| money_readability | 5 | allocation reconciles to the bank line |
| feedback_and_states | 2 | PDF toast and "Veri alınamadı" (screens/J-AUD-06-2.jpg, -3.jpg) |
| copy_and_language | 4 | dates and formats localised |
| accessibility_and_layout | 4 | labelled controls |

**Experience 71/100. Quadrant: Ship-ready** (at the threshold; the two dead actions are High).

## Previous run
Fixed: #1753 (no duplicated rows under the Tahsilat filter), #1755 (receipt detail), ISO dates.
Still broken: #1754 (journal receipt link, now 404). #1587 area: no PDF for the auditor.

## Findings
T5-01 (bank import preview, seen during setup), T5-04, T5-05.

## Ambiguities
- Raw bank text including sender IBAN is shown to the auditor; taken as intended.
