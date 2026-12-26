# J-AUD-01: Review a closed month and decide whether it is in order

Build `5010196d`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800 and 375x812.

## Setup
F10_GOVERNANCE has no auditor and no closed month. The manager invited an auditor in the app
(profile, "Muhasebeci ve denetçi"); the activation token was swapped in the test DB because no
e-mail is sent. Two bank transfers (1.500,00 and 500,00) were imported and approved, Eylül and Ekim
were accrued, and Haziran to Ekim were closed through the API.

## Steps (11 clicks from sign-in to a recorded decision)
Sign in, open Ekim, mark reviewed, open Eylül, raise a finding, confirm, mark it resolved, open the
correction paths, download the pack, open Haziran and its pack.

## Result
Goal reached. Screen totals equal the close snapshots: Haziran ₺1.850,00, Eylül ₺9.750,00,
Ekim ₺9.750,00 (collected ₺0,00). Ledger health GREEN (5 passed, 0 failed, 7 need GUI journeys).

**Execution 100/100** (goal 40, numbers 30, invariants 15, no unexpected errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Kapalı dönemler" is the first block on the auditor home (screens/J-AUD-01-1.jpg) |
| efficiency | 4 | 11 clicks; review and finding are on the month itself |
| form_and_error_prevention | 3 | resolve and review are one click, no confirmation (#1720) |
| money_readability | 3 | late fee inside "Tahakkuk" does not tie to the pack's Mizan (#1721) |
| feedback_and_states | 3 | no reviewer, resolver or date shown (screens/J-AUD-01-3.jpg) |
| copy_and_language | 4 | Turkish throughout; e-mail printed in the PDF |
| accessibility_and_layout | 3 | static tags read as unchecked checkboxes (#1722) |

**Experience 64/100. Quadrant: Works but painful.**

![home](screens/J-AUD-01-1.jpg)
![detail](screens/J-AUD-01-2.jpg)
![resolved](screens/J-AUD-01-3.jpg)

## Earlier findings
Fixed: #1575, #1576, #1577 (totals, pills, per-unit breakdown, site name), #1583, #1617, #1675, #1683.

## Findings and suggestions
- #1720 (Medium, judgment) one-click resolve/review without attribution.
- #1721 (Medium, fact) late fee not reconciled; thin evidence in the pack.
- #1722 (Low, fact) checkbox semantics on correction paths.
- #1717 (filed by the accountant tester, finding silently lost with one auditor) did **not**
  reproduce here: the finding was applied at once.
- Suggestion: show on each closed month which close checks passed and which warnings were accepted,
  so "is it in order" has an answer on screen.

## Ambiguities
- May the auditor who raised a finding also mark it resolved, or should the manager answer first?
- A page reload signs the user out on this stack (cross-port API); treated as a test-environment
  artefact, not verified on a same-origin deployment.
