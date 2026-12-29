# J-AUD-06: Trace one payment from bank line to allocation to receipt

Build `a4fca20a`, preset `F10_GOVERNANCE` with headerless bank lines pasted and approved on screen (₺1.500,00 and ₺500,00 for A Blok D:1), role AUDITOR, 1280x800 and 375x812.

## Steps (about 14 clicks)
Tahsilat, "Ödemeler / Makbuzlar", open the receipt, download the PDF; Defter, Yevmiye kayıtları, filter "Tahsilat", expand, open the receipt link, download the PDF; hesap raporu and mizan.

## Result
Goal reached. Receipt: date, flat, channel, bank reference `REF-AUD5-001`, allocation (Kasım 2026: ₺1.477,50 principal + ₺22,50 late fee) and the raw bank line ([1](screens/J-AUD-06-1.jpg)); PDF agrees. The second line paid ₺22,50 debt and ₺477,50 advance, later set off against Eylül (TAH-2026-000003). Mizan balanced at ₺33.723,75; 102 Bankalar ₺2.000,00; 120 open ₺29.246,25 equals the manager home.

**Execution 85/100** (goal 40, numbers 30, invariants 15, errors 0: a 403 is logged when the journal receipt opens).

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
- A5-2 (headerless reference lost, `AUTO-...` id, #2081): **fixed**.
- A5-1 (second line of a batch ignores the first, #2081): **partly fixed**, only the confirm dialog is right.
- H1-4 (403 on `bank/statements/reconciliation-queue` from the journal receipt, #2090): **not fixed**.

## Findings
- H1-4 returns (Low, fact).

## Ambiguities
- Raw bank text is shown to the auditor; taken as intended.
