# J-AUD-05: Check year-end statements against the assembly decisions book

Build `16f3ac15`, preset `F2`, role AUDITOR, 1280x800. Closed and signed 2026 as in J-AUD-02, plus a ₺7.335,95 bank payment on D:1 (₺1.335,95 advance) and a December due date of 20.01.2027; the manager recorded decision 1 through the API.

## Steps (7 clicks)
Mali yıl, Yıllık daire ekstreleri, flat D:1, year-end pack download, Karar defteri, Karar 1.

## Result
Goal reached. Screen and pack agree: income ₺39.000,00 (December included), paid ₺12.000,00, closing ₺27.000,00 ([1](screens/J-AUD-05-1.jpg)). Section 6 of the pack carries the warnings with month names; section 8 lists only billed months. The decision opens with its text and says it is not a year-end approval ([2](screens/J-AUD-05-2.jpg)).

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Karar defteri" link on Mali yıl |
| efficiency | 4 | Total of closing balances on the statements screen |
| form_and_error_prevention | 4 | Read-only |
| money_readability | 3 | D:1 statement shows "Ödenen ₺6.000,00" and ₺0,00 closing; the ₺1.335,95 advance held is not listed |
| feedback_and_states | 4 | "Taslak" explained |
| copy_and_language | 4 | Names on every flat |
| accessibility_and_layout | 4 | Labelled rows |

**Experience 71/100. Quadrant: Ship-ready.**

## Previous findings
- T4-13 (December dues with January due date, #1992): **fixed**.
- T5-09 (decision's fiscal year, owner names, #1993): **fixed**.
- T5-07 (pack section 6 omits warnings): **fixed**.

## Findings
- Advance held at year end is missing from the manager/auditor flat statement (see T5-20 for the resident statement).

## Ambiguities
- A decision recorded in the book does not approve the year; the screen now says so.
