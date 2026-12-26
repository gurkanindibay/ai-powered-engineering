# J-AUD-06: Trace one payment from bank line to allocation to receipt

Build `5010196d`, preset `F10_GOVERNANCE` with two CSV bank lines imported and approved
(₺1.500,00 REF-AUD4-001, ₺500,00 REF-AUD4-002), role AUDITOR, 1280x800 and 375x812.

## Steps
Tahsilat tab, "Ödemeler / Makbuzlar", open the receipt; then Defter, Yevmiye kayıtları, filter
"Tahsilat", expand, open the receipt link; Mizan account 102 muavin.

## Result
The chain can be followed only through the reference number. Receipt split is right
(1.495,00 + 5,00 = 1.500,00; 492,50 + 7,50 = 500,00); Mizan 102 = ₺2.000,00 and balanced
(₺33.223,89 both sides). Ledger health GREEN. The journal link to the receipt returns 403 and
the filtered journal shows rows that do not exist.

**Execution 50/100** (goal with recovery 20, numbers 15 of 30, invariants 15, errors 0: 403).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Ödemeler / Makbuzlar" under Tahsilat (screens/J-AUD-06-3.jpg) |
| efficiency | 3 | long scroll past closed months; two paths, one dead |
| form_and_error_prevention | 4 | read-only |
| money_readability | 3 | allocation clear; receipt screen lacks date and statement line (#1755) |
| feedback_and_states | 2 | 403 with a useless retry (screens/J-AUD-06-2.jpg), ghost rows (screens/J-AUD-06-1.jpg) |
| copy_and_language | 3 | internal entry numbers, ISO dates, "YYYY-AA-GG" |
| accessibility_and_layout | 3 | list rows wrap narrowly at 375 px |

**Experience 54/100. Quadrant: Rework.**

![ghost rows](screens/J-AUD-06-1.jpg)
![403](screens/J-AUD-06-2.jpg)
![mobile](screens/J-AUD-06-3.jpg)

## Earlier findings
Fixed: #1586 (trace list exists), #1588 (Mizan drill-down), #1589 (channel breakdown shown).
Still broken: #1587 (receipt link is there but answers 403), filed as #1754.

## Findings and suggestions
- #1753 (High, fact) duplicated, growing late-fee rows under journal filters.
- #1754 (High, fact) regression: 403 on the receipt link.
- #1755 (Medium, fact) receipt screen omits date, flat, channel, statement line, PDF.

## Ambiguities
- Should the auditor see the raw bank statement text and sender IBAN (personal data), or only a
  masked form? This report assumes they should see the statement line.
