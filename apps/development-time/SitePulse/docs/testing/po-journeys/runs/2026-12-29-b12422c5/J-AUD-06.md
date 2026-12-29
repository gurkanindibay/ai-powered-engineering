# J-AUD-06: Trace one payment from bank line to allocation to receipt

Build `b12422c5`, preset `F10_GOVERNANCE` with headerless bank lines pasted and approved on screen (₺1.500,00 and ₺500,00 for A Blok D:1), role AUDITOR, 1280x800 and 375x812.

## Steps (about 14 clicks)
Tahsilat, "Ödemeler / Makbuzlar", open the receipt ([1](screens/J-AUD-06-1.jpg)), download the PDF; Defter, Yevmiye kayıtları, filter "Tahsilat", expand, open the receipt links, download the PDF; mizan.

## Result
Goal reached. Receipt 1: date, flat, channel, `REF-AUD5-001`, allocation (Kasım 2026: ₺1.485,00 principal + ₺15,00 late fee) and the raw bank line; PDF agrees. Receipt 2: ₺15,00 + ₺0,02 debt and ₺484,98 advance, later set off against Eylül (TAH-2026-000003). Mizan balanced at ₺33.723,75; 102 Bankalar ₺2.000,00; 120 open ₺29.238,77 equals the manager home, the accountant total and the accountant site card. Journal at 375 px ([2](screens/J-AUD-06-2.jpg)).

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15: no failed request).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Ödemeler / Makbuzlar" under Tahsilat, below the closed-month list |
| efficiency | 4 | Three clicks to the receipt |
| form_and_error_prevention | 4 | Read-only |
| money_readability | 5 | Allocation reconciles to the bank lines |
| feedback_and_states | 4 | PDF downloads, journal link opens |
| copy_and_language | 4 | The statement's own reference on list, receipt and PDF |
| accessibility_and_layout | 4 | Wraps at 375 px ([2](screens/J-AUD-06-2.jpg)) |

**Experience 82/100. Quadrant: Ship-ready.**

## Previous findings
- B3-1 (#2112), E1-1 (#2117), I1-1 (#2121): still fixed.

## Findings
- New (Medium, fact), seen in the manager setup: the approval preview for the second line of the same flat says "₺17,50 borç + ₺482,50 avans" (debt ₺17,50) ([3](screens/J-AUD-06-3.jpg)); the approval books ₺15,02 debt and ₺484,98 advance. The preview charges a day's late fee on the full ₺1.500,00 as if the first line in the batch had not been paid.

## Suggestions
- The receipt opened from the journal omits the flat and the raw bank line that the collections receipt shows.

## Ambiguities
- Raw bank text is shown to the auditor; taken as intended.
