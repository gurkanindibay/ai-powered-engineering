# J-AUD-06: Trace one payment from bank line to allocation to receipt

Build `16f3ac15`, preset `F10_GOVERNANCE` with two bank lines pasted and approved on screen (₺1.500,00 and ₺500,00), role AUDITOR, 1280x800 and 375x812.

## Steps (about 14 clicks)
Tahsilat, "Ödemeler / Makbuzlar", open the receipt, download the PDF; Defter, Yevmiye kayıtları, filter "Tahsilat", expand, open the receipt link, download the PDF.

## Result
Goal reached. Receipt: date, flat, channel, bank reference, allocation (Kasım 2026: ₺1.480,00 principal + ₺20,00 late fee) and the raw bank line ([1](screens/J-AUD-06-1.jpg)). The second line paid ₺20,00 debt and ₺480,00 advance. Mizan balanced at ₺33.723,75; 102 Bankalar ₺2.000,00, equal to the two lines. Receipt PDF and the journal receipt link both work ([2](screens/J-AUD-06-2.jpg)).

**Execution 85/100** (goal 40, numbers 30, invariants 15, errors 0: a 403 is logged when the journal receipt opens).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Ödemeler / Makbuzlar" under Tahsilat, below the closed-month list |
| efficiency | 4 | Three clicks to the receipt |
| form_and_error_prevention | 4 | Read-only |
| money_readability | 5 | Allocation reconciles to the bank lines |
| feedback_and_states | 4 | PDF downloads, journal link opens |
| copy_and_language | 3 | "Banka referansı: AUTO-0586bf65286c6541" instead of the statement's own reference ([1](screens/J-AUD-06-1.jpg)) |
| accessibility_and_layout | 4 | Wraps at 375 px; long internal reference breaks over lines |

**Experience 75/100. Quadrant: Ship-ready.**

## Previous findings
- T5-04 (receipt PDF 404, #1980): **fixed**.
- T5-05 (journal receipt link 404, #1981): **fixed**.
- T5-01 (name-only bank match, #1970): **fixed**; "A-1" resolves to the flat with the real debt split.

## Findings
- New (Medium, fact): a pasted CSV without a header row loses its reference column (`REF-AUD5-001`); receipts show an internal `AUTO-...` id as the bank reference.
- New (Medium, fact): two lines for the same flat in one batch both preview the full debt ₺1.520,00 ("₺1.020,00 eksik kalır"); the second actually paid ₺20,00 debt and ₺480,00 advance.
- New (Low, fact): opening a receipt from the journal requests `bank/statements/reconciliation-queue`, which answers 403 for the auditor.

## Ambiguities
- Raw bank text including the sender IBAN is shown to the auditor; taken as intended.
