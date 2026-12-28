# J-AUD-01: Review a closed month and decide whether it is in order

Build `16f3ac15`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800 and 375x812.

## Setup
The manager invited an auditor in the app (activation token swapped in the test DB, no e-mail), imported two bank lines (1.500,00 and 500,00), accrued Eylül and Ekim (API) and closed Haziran, Eylül and Ekim (API).

## Steps (about 14 clicks)
Open Ekim, mark reviewed; raise a finding on Eylül (confirm); open Eylül, resolve it with a note (confirm); open correction paths; download the Eylül and Haziran packs.

## Result
Goal reached ([1](screens/J-AUD-01-1.jpg), [2](screens/J-AUD-01-2.jpg)). Screen and PDF totals agree: Haziran ₺1.850,00 (₺1.500,00 dues + ₺350,00 late fee); Eylül ₺9.750,00, collected ₺480,00, open ₺9.270,00; Ekim ₺9.750,00, collected ₺0,00.

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Kapalı dönemler" first on the auditor home |
| efficiency | 4 | Older months behind "Tüm kapalı dönemler" |
| form_and_error_prevention | 4 | Finding and resolution ask for a note and a confirmation |
| money_readability | 4 | Totals clear; the Haziran screen does not split the ₺350,00 late fee (PDF does) |
| feedback_and_states | 5 | Reporter, resolver, note and date shown ([2](screens/J-AUD-01-2.jpg)) |
| copy_and_language | 5 | "3 dönem işlem bekliyor" matches the three months |
| accessibility_and_layout | 4 | Fits 375 px; icon-only PDF button |

**Experience 86/100. Quadrant: Ship-ready.**

## Previous findings
- T5-02 (closing time shown as 03:00 and 00:00, #2003): **fixed**, 19.11.2026 03:00 everywhere.
- T5-03 (badge says 2 for three months, #1994): **fixed**.

## Findings
- None new.

## Suggestions
- State on the closed month which close checks passed.

## Ambiguities
- May the auditor who raised a finding resolve it? Accepted as designed.
- The waiting badge is hidden while the month list is expanded. Assumed intended.
