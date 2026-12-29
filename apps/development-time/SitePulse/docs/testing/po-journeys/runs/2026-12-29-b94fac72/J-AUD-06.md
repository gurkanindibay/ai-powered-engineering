# J-AUD-06: Trace one payment from bank line to allocation to receipt

Build `b94fac72`, preset `F10_GOVERNANCE` with headerless bank lines pasted and approved on screen (₺1.500,00 and ₺500,00 for A Blok D:1), role AUDITOR, 1280x800 and 375x812.

## Steps (about 14 clicks)
Tahsilat, "Ödemeler / Makbuzlar", open the receipt ([1](screens/J-AUD-06-1.jpg)), download the PDF; Defter, Yevmiye kayıtları, filter "Tahsilat", expand, open the receipt link (twice), download the PDF; mizan.

## Result
Goal reached. Receipt: date, flat, channel, bank reference `REF-AUD5-001`, allocation (Kasım 2026: ₺1.477,50 principal + ₺22,50 late fee) and the raw bank line; PDF agrees. The second line paid ₺22,50 debt and ₺477,50 advance, later set off against Eylül (TAH-2026-000003). Mizan balanced at ₺33.723,75; 102 Bankalar ₺2.000,00; 120 open ₺29.246,25 equals the manager home, the accountant total and the accountant site card. Journal at 375 px ([2](screens/J-AUD-06-2.jpg)).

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

**Experience 86/100. Quadrant: Ship-ready.**

## Previous findings
- B3-1 (#2112, accountant total omits ₺123,75 late fees): **fixed**, ₺29.246,25 for manager, accountant and ledger.
- E1-1 (#2117, second bank card ignores the first): **fixed**, the second card shows ₺22,50 debt and ₺477,50 advance ([3](screens/J-AUD-06-3.jpg)).
- I1-1 (#2121, 403 on the reconciliation queue from the journal receipt): **fixed**, two receipts opened with no failed request.

## Findings
- None new.

## Ambiguities
- Raw bank text is shown to the auditor; taken as intended.
- The manager's Aidat page totals the months only (₺29.122,50, "Tüm dönemler bugün açık") while the home shows ₺29.246,25 with the off-period ₺123,75 named. Read as a per-month figure, not filed.
