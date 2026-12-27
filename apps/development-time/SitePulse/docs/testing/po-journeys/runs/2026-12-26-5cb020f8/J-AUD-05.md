# J-AUD-05: Check year-end statements against the assembly decisions book

Build `5cb020f8`, preset `F2`, role AUDITOR, 1280x800. Same closed and signed 2026 as J-AUD-02; the
manager recorded decision 1 through the API.

## Steps (7 clicks)
Mali yıl, Yıllık daire ekstreleri, flat D:3, year-end pack download, Karar defteri, Karar 1.

## Result
Goal reached. Screen, pack and flat statements agree: income ₺39.000,00, paid ₺8.500,00, closing
₺30.500,00 (0 + 6.000 + 3.500 + 6.000 + 6.000 + 9.000). The decision text is readable and quotes
the same income. Ledger health GREEN.

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Karar defteri" link on Mali yıl |
| efficiency | 4 | total of closing balances on the statements screen (screens/J-AUD-05-1.jpg) |
| form_and_error_prevention | 4 | read-only |
| money_readability | 4 | statement breakdown clear (screens/J-AUD-05-2.jpg) |
| feedback_and_states | 4 | "Taslak" now explained |
| copy_and_language | 4 | local dates; no internal ids in the pack |
| accessibility_and_layout | 4 | labelled rows |

**Experience 75/100. Quadrant: Ship-ready.**

## Previous run
Fixed: #1786 (decision opens with its text), #1779 (no user ids), #1787 (totals, local dates,
"Taslak" explained).

## Findings
T5-09 (Low), T5-07 (pack section 6 also omits the warnings).

## Ambiguities
- A decision recorded in the book does not approve the year until linked with release decisions for
  each manager; the auditor cannot see that difference. Treated as UX, not a defect.
