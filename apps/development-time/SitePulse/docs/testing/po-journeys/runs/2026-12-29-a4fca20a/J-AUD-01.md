# J-AUD-01: Review a closed month and decide whether it is in order

Build `a4fca20a`, preset `F10_GOVERNANCE` (plus an `F7` site), role AUDITOR, 1280x800 and 375x812, simulated clock 2026-11-19.

## Setup
As the manager, on screen: added a bank account, pasted three headerless lines (₺1.500,00 and ₺500,00 for A-1, ₺777,77 unmatched), approved two, invited the auditor (activation token swapped in the test DB, no e-mail), closed Haziran, Eylül and Ekim. Eylül and Ekim were accrued by API.

## Steps (about 14 clicks)
Mark Ekim reviewed; raise a finding on Eylül (confirm); resolve it with a note (confirm); open Eylül and its correction paths; download the Eylül and Haziran packs.

## Result
Goal reached ([1](screens/J-AUD-01-1.jpg), [2](screens/J-AUD-01-2.jpg)). Screen and PDF totals agree: Haziran ₺1.850,00 (₺1.500,00 dues + ₺350,00 late fee); Eylül ₺9.750,00, collected ₺477,50, open ₺9.272,50; Ekim ₺9.750,00, collected ₺0,00. Waiting badge went 3, 2, 1.

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15: the auditor session logged no failed request).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Kapalı dönemler" first on the auditor home |
| efficiency | 4 | Older months behind "Tüm kapalı dönemler" |
| form_and_error_prevention | 4 | Finding and resolution ask for a note and a confirmation |
| money_readability | 4 | Totals clear; the Haziran screen does not split the ₺350,00 late fee (PDF does) |
| feedback_and_states | 5 | Reporter, resolver, note and date shown |
| copy_and_language | 5 | "1 dönem işlem bekliyor" matches |
| accessibility_and_layout | 4 | Fits 375 px; icon-only PDF button |

**Experience 86/100. Quadrant: Ship-ready.**

## Previous findings
- Badge count (#1994) stays right.
- F1-5 (yearly statement at the bottom of Hesap Ekstresi, #2088) is a resident screen: checked in J-AUD-05.

## Findings
- New (Low, fact): the closing pack's "Daire bazında" table lists flats out of order (D:3, D:4, D:5, D:6, D:1, D:2, D:7).

## Suggestions
- Show the finding text above its resolution on the month screen (today the resolution comes first).

## Ambiguities
- May the auditor who raised a finding resolve it? Accepted as designed.
- The waiting badge is hidden while the month list is expanded. Assumed intended.
