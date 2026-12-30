# J-AUD-01: Review a closed month and decide whether it is in order

Build `abfdfb10`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800 and 375x812, simulated clock 2026-11-19, then 2026-12-02.

## Setup
As the manager, on screen: added a bank account, pasted three headerless lines (₺1.500,00 and ₺500,00 for A-1, ₺777,77 unmatched) and approved the two matched ones. By API: invited an auditor and an accountant (activation tokens swapped in the test database), the accountant closed Haziran, then Eylül and Ekim were accrued and closed.

## Steps
Mark Ekim reviewed; raise a finding on Eylül (confirm); resolve it with a note (confirm); open Eylül and its correction paths; download the Eylül, Haziran and Ekim packs. Then move to 2026-12-02, run the scheduler and read the closed months again.

## Result
Goal reached ([1](screens/J-AUD-01-1.jpg), [375 px](screens/J-AUD-01-2.jpg)). Screen and PDF totals agree: Haziran ₺1.850,00 (₺1.500,00 dues + ₺350,00 late fee); Eylül ₺9.750,00, collected ₺484,98, open ₺9.265,02; Ekim ₺9.750,00, collected ₺0,00. Waiting badge went 3, 2.

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Kapalı dönemler" first on the auditor home |
| efficiency | 4 | Older months behind "Tüm kapalı dönemler" |
| form_and_error_prevention | 4 | Finding and resolution ask for a note and a confirmation |
| money_readability | 3 | After late fees accrue, the month screen's "after close" column does not add up |
| feedback_and_states | 5 | Reporter, resolver, note and date shown |
| copy_and_language | 5 | Badge and states in plain Turkish |
| accessibility_and_layout | 4 | Fits 375 px; icon-only PDF button on the list |

**Experience 82/100. Quadrant: Ship-ready.**

## Previous findings
- E1-2 (#2176, list line mixing live and frozen figures): **fixed**. After ₺200,74 of late fees on Eylül the list still shows open ₺9.265,02, as in the pack.

## Findings
- New (Medium, fact): Eylül month screen on 02.12: "Kapanıştan sonra (güncel)" reads "Tahsil: ₺0,00 · Gecikme bedeli: ₺0,00 · Düzeltme: ₺0,00 · Bugün açık: ₺9.465,76" against ₺9.265,02 at close. The ₺200,74 of late fees charged since close has no line; "Gecikme bedeli" counts only late fees collected.

## Suggestions
- Show the finding text above its resolution on the month screen.
- Order the pack's "Yevmiye kayıtları" by flat.

## Ambiguities
- May the auditor who raised a finding resolve it? Accepted as designed.
