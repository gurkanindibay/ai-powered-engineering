# J-AUD-01: Review a closed month and decide whether it is in order

Build `5cb020f8`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800 and 375x812.

## Setup
The preset has no auditor, payment or closed month. The manager invited an auditor in the app
(activation token swapped in the test DB, no e-mail), imported two bank lines (1.500,00 and 500,00),
accrued Eylül and Ekim (API) and closed Haziran to Ekim (API).

## Steps (about 14 clicks)
Open Ekim, mark reviewed, raise a finding on Eylül (confirm), open Eylül, resolve it with a note
(confirm), open correction paths, download the pack; open Haziran and its pack.

## Result
Goal reached. Screen and PDF totals equal the close snapshots: Haziran ₺1.850,00 (₺1.500,00 dues +
₺350,00 late fee), Eylül and Ekim ₺9.750,00, collected ₺0,00. Ledger health GREEN.

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Kapalı dönemler" first on the auditor home (screens/J-AUD-01-1.jpg) |
| efficiency | 4 | older months behind "Tüm kapalı dönemler" |
| form_and_error_prevention | 4 | finding and resolution now ask for a note and a confirmation |
| money_readability | 4 | totals clear; on screen Haziran does not show the ₺350 late fee inside "Tahakkuk" (PDF does) |
| feedback_and_states | 4 | reviewer, reporter, resolver and date shown (screens/J-AUD-01-2.jpg) |
| copy_and_language | 4 | "2 dönem işlem bekliyor" while 3 months await review (T5-03) |
| accessibility_and_layout | 4 | fits 375 px, labelled actions (screens/J-AUD-01-3.jpg) |

**Experience 79/100. Quadrant: Ship-ready.**

## Previous run
Fixed: #1720 (note, confirmation, attribution), #1721 (pack splits late fee and explains the
reconciliation gap), #1722.

## Findings
T5-02 (history, review and finding times are 3 hours off the header), T5-03 (waiting badge count).

## Suggestions
- State on the closed month which close checks passed, not only "no accepted warnings".
- The pack footer says it excludes later activity but lists findings raised after the close; say so.

## Ambiguities
- May the auditor who raised a finding resolve it? Accepted as designed.
