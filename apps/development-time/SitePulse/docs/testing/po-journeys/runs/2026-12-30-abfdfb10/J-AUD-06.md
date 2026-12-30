# J-AUD-06: Trace one payment from bank line to allocation to receipt

Build `abfdfb10`, preset `F10_GOVERNANCE` with headerless bank lines pasted and approved on screen (₺1.500,00 and ₺500,00 for A Blok D:1), role AUDITOR, 1280x800 and 375x812.

## Steps
Manager setup: paste, check the preview, unselect and reselect the first line, approve ([3](screens/J-AUD-06-3.jpg)). Auditor: Tahsilat, "Ödemeler / Makbuzlar", open the receipts ([1](screens/J-AUD-06-1.jpg)), download the PDF; Defter, Yevmiye kayıtları, filter "Tahsilat", expand, open the receipt; mizan ([2](screens/J-AUD-06-2.jpg)).

## Result
Goal reached. Receipt 1: allocation Kasım 2026 ₺1.485,00 principal + ₺15,00 late fee, raw bank line shown, PDF agrees. Receipt 2: ₺15,00 + ₺0,02 debt and ₺484,98 advance, later set off against Eylül (TAH-2026-000003). Mizan balanced at ₺44.151,99; 102 Bankalar ₺2.000,00; 120 open ₺39.667,01 equals the manager home and the database (simulated date 2026-12-02).

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Ödemeler / Makbuzlar" under Tahsilat, below the closed-month list |
| efficiency | 4 | Three clicks to the receipt |
| form_and_error_prevention | 4 | Read-only |
| money_readability | 5 | Allocation reconciles to the bank lines |
| feedback_and_states | 4 | PDF downloads, journal link opens |
| copy_and_language | 4 | The statement's own reference on list, receipt and PDF |
| accessibility_and_layout | 4 | Wraps at 375 px |

**Experience 82/100. Quadrant: Ship-ready.**

## Previous findings
- E1-1 (#2176, approval preview split): **fixed**. The second line previews "₺15,02 borç + ₺484,98 avans", which is what was booked; with the first line unselected it previews ₺500,00 against ₺1.517,50.

## Findings
- None new.

## Suggestions
- The receipt opened from the journal omits the flat and the raw bank line that the collections receipt shows.

## Ambiguities
- Raw bank text is shown to the auditor; taken as intended.
