# J-AUD-01: Review a closed month and decide whether it is in order

Build `b94fac72`, preset `F10_GOVERNANCE` (plus an `F7` site), role AUDITOR, 1280x800 and 375x812, simulated clock 2026-11-19.

## Setup
As the manager, on screen: added a bank account, pasted three headerless lines (₺1.500,00 and ₺500,00 for A-1, ₺777,77 unmatched) and approved the two matched ones. By API: invited an auditor and an accountant (activation tokens swapped in the test DB), the accountant closed Haziran, then Eylül and Ekim were accrued and closed.

## Steps (about 14 clicks)
Mark Ekim reviewed; raise a finding on Eylül (confirm); resolve it with a note (confirm); open Eylül and its correction paths; download the Eylül and Haziran packs.

## Result
Goal reached ([1](screens/J-AUD-01-1.jpg), [2](screens/J-AUD-01-2.jpg)). Screen and PDF totals agree: Haziran ₺1.850,00 (₺1.500,00 dues + ₺350,00 late fee); Eylül ₺9.750,00, collected ₺477,50, open ₺9.272,50; Ekim ₺9.750,00, collected ₺0,00. Waiting badge went 3, 2.

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15: no failed request).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Kapalı dönemler" first on the auditor home |
| efficiency | 4 | Older months behind "Tüm kapalı dönemler" |
| form_and_error_prevention | 4 | Finding and resolution ask for a note and a confirmation |
| money_readability | 4 | Totals clear; the Haziran screen does not split the ₺350,00 late fee (PDF does) |
| feedback_and_states | 5 | Reporter, resolver, note and date shown |
| copy_and_language | 5 | Badge and states in plain Turkish |
| accessibility_and_layout | 4 | Fits 375 px; icon-only PDF button |

**Experience 86/100. Quadrant: Ship-ready.**

## Previous findings
- H1-3 (#2120, closing pack lists flats out of order): **fixed**, D:1 to D:7 in order in the Eylül and Haziran packs.

## Findings
- None new.

## Suggestions
- Show the finding text above its resolution on the month screen (today the resolution comes first).

## Ambiguities
- May the auditor who raised a finding resolve it? Accepted as designed.
- The waiting badge is hidden while the month list is expanded. Assumed intended.
