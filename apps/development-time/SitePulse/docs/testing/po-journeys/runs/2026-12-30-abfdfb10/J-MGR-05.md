# J-MGR-05: clear the bank reconciliation queue

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

30 December 2026 · build abfdfb10 · preset F9_RECON · 1280x800 and 375x812.

## Goal

Match, assign or reject unmatched transfers using payer hints.

## Steps

1. Uploaded a 7-line, ₺10.000,00 Kuveyt Türk .xlsx: 4 matched (₺6.750,00), 3 unmatched (₺3.250,00).
2. Tam Ekran Detay: approved the 4 matches (D:5 switched to "kiracı borcuna işle"), assigned "3 NOLU DAİRE" to D:3 and "AHMET YILMAZ D:4" to D:4 (non-debtor warning, goes to advance), rejected ₺250,00 with a reason.
3. The same file again: "Mükerrer / Zaten Yüklendi (7)"; the detail screen then lists 7 rows.
4. Pasted a D:3 virtual-IBAN line with the text in the same column, a second D:1 transfer and an unreadable line; approved; rejected an unknown sender.
5. A .csv was refused, then a good .xlsx uploaded; phone preview.

## Result

Completed unaided. The first approval posted ₺6.750,00 (₺5.250,00 to debt, ₺1.500,00 advance, ₺78,75 left open). Eight receipts total ₺11.350,00 = principal ₺6.693,75 + fee ₺101,25 + advance ₺4.555,00 = the stored advance balances. Open principal ₺3.056,25.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | approved, assigned, rejected |
| Numbers | 30/30 | totals reconcile exactly |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | no unexpected errors |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | all chips visible (screens/J-MGR-05-1.jpg) |
| Efficiency | 4 | bulk approve |
| Form and error prevention | 4 | non-debtor warning, skipped pasted line named with its reason |
| Money readability | 4 | split per line (screens/J-MGR-05-2.jpg) |
| Feedback and states | 4 | receipt line per row; refusal names the file |
| Copy and language | 4 | plain Turkish |
| Accessibility and layout | 4 | confirm action stays visible (screens/J-MGR-05-3.jpg) |

## Since the previous run

Fixed: #2178 G1-1 (chips wrap), G1-2 (text starting with the IBAN is kept and matches D:3 at 90%), G1-3 (7 rows after a re-upload), #2186 item 2 (confirm buttons visible at 1280x800).

## Findings

None new.

## Ambiguities

- A virtual-IBAN transfer from another flat's owner pays that flat's debt, while a name-only non-debtor goes to advance. Treated as intended.

## Not covered

CSV bank format, MT940, bank feed and webhook paths.

![All chips after one rejection](screens/J-MGR-05-1.jpg)
![Pasted IBAN line matched](screens/J-MGR-05-2.jpg)
![Confirm button above the fold](screens/J-MGR-05-3.jpg)
