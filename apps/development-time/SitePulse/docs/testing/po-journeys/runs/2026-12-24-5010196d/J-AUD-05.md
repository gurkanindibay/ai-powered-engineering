# J-AUD-05: Check year-end statements against the assembly decisions book

Build `5010196d`, role AUDITOR, 1280x800 and 375x812. Same closed-year `F2` site as J-AUD-02; the
manager recorded decision 1 through the API.

## Steps (2 clicks to the book)
Mali yıl, year summary, Yıllık daire ekstreleri, year-end pack download, Karar defteri, Karar 1.

## Result
Year figures agree across screen, pack and flat statements: income ₺39.000,00 (5 x 6.000 + 9.000),
expense ₺0,00, total debt ₺39.000,00. The comparison with the decision cannot be made: the decision
cannot be opened (#1786). Ledger health GREEN, no console errors.

The decision could not be linked to the fiscal year: that needs an audited year, which #1771 blocks.

**Execution 60/100** (goal blocked 0, numbers 30, invariants 15, no errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Karar defteri" link on Mali yıl |
| efficiency | 2 | flats must be added by hand (#1787) |
| form_and_error_prevention | 4 | read-only, no write controls |
| money_readability | 2 | "Gelir" without accrued/collected; pack shows "user:19" (#1779) |
| feedback_and_states | 2 | click on the decision does nothing (screens/J-AUD-05-1.jpg) |
| copy_and_language | 3 | "Taslak", ISO dates (screens/J-AUD-05-2.jpg) |
| accessibility_and_layout | 3 | tabs wrap to three rows at 375 px (screens/J-AUD-05-3.jpg) |

**Experience 46/100. Quadrant: Rework.**

![decision row](screens/J-AUD-05-1.jpg)
![flat statement](screens/J-AUD-05-2.jpg)
![decisions book, mobile](screens/J-AUD-05-3.jpg)

## Earlier findings
Fixed: #1618 (Mali yıl explains the tie and links to Karar defteri).

## Findings and suggestions
- #1786 (High, fact) decision text unreadable.
- #1779 (High, fact) pack says "Bağımsız denetim yok" for an audited-in-progress site, prints internal user ids.
- #1787 (Low, judgment) flat statements.
- Observation (API only, not seen on screen): `/fiscal-years/2026/management` lists the same manager
  twice (`19` and `person-19`).

## Ambiguities
- Should the auditor see an unlinked decision as year-end approval? Treated as not linked.
