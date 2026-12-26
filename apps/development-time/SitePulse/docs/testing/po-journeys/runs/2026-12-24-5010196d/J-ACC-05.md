# J-ACC-05: close the year through the assembly approval and issue year-end statements

Build 5010196d, preset F5, ACCOUNTANT, clock 2026-11-19 and 2027-01-15, 1280x800 and 375x812. Stories 07-17, 07-20, 07-26.

## Steps
Site, "Mali yıl", "Ara hesap raporu (KMK 35) ve bütçe", download "2026 hesap raporu (KMK 35)", "Karar defteri".

## Result
Statement issued; year close blocked. The close needs 12 closed months; this site has no periods for January to August, and the reopened September cannot be closed (#1758). The PDF reads: collections 20.000,00, accrued 29.250,00, late fees 617,50, receivables 11.117,50, advances 1.250,00, trial balance "Denk", all equal to the ledger. Execution **60/100** (goal blocked 0, figures 30, ledger 15, errors 15).

## Experience 64/100 (Rework)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Mali yıl" in the site header |
| efficiency | 2 | Close cannot be completed, J-ACC-05-1.jpg |
| form_and_error_prevention | 4 | No premature close offered |
| money_readability | 5 | Statement reconciles, J-ACC-05-2.jpg |
| feedback_and_states | 3 | Preconditions listed, no progress toward them |
| copy_and_language | 3 | ISO months |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-05-3.jpg |

![year](screens/J-ACC-05-1.jpg)
![ledger](screens/J-ACC-05-2.jpg)
![mobile](screens/J-ACC-05-3.jpg)

## Earlier findings
#1628 (open year and prerequisites), #1629 (Karar defteri), #1618 (cross-link), #1619: fixed. Month chips still ISO.

## Findings
#1765 (Low).

## Ambiguities
- How a site onboarded mid-year closes its first year.
- Recording the assembly decision is a manager task; the accountant only reads it.

## Not tested
The year close itself, the auditor signature after it, and locking.
