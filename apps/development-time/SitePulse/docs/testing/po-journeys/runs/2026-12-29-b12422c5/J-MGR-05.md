# J-MGR-05: clear the bank reconciliation queue

**Execution 100/100 · Experience 68/100 · Quadrant: Works but painful**

29 December 2026 · build b12422c5 · preset F9_RECON · 1280x800 and 375x812.

## Goal

Match, assign or reject unmatched transfers using payer hints.

## Steps

1. Uploaded a 7-line, ₺10.000,00 Kuveyt Türk .xlsx: 4 matched (₺6.750,00), 3 unmatched (₺3.250,00).
2. Tam Ekran Detay: approved the 4 matches, assigned "3 NOLU DAİRE" to D:3 and "AHMET YILMAZ D:4" to D:4 (non-debtor warning, goes to advance), rejected ₺250,00 with a reason; read the chips.
3. The same file again: "Mükerrer / Zaten Yüklendi (7)".
4. Pasted a D:3 virtual-IBAN line (sender owns another flat) and a second D:1 transfer, approved; rejected one unreadable pasted line.
5. A .csv was refused, then a good .xlsx uploaded; phone preview.

## Result

Completed unaided (one pasted line had to be retyped with the IBAN in its own column). Receipts total ₺12.750,00 = principal ₺5.216,25 + fee ₺78,75 + advance ₺7.455,00 = the stored advance balances. Open principal ₺4.533,75.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | approved, assigned, rejected |
| Numbers | 30/30 | totals reconcile exactly |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | one 401 on the bank account read after a reload, otherwise the known 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 3 | the new "Reddedilenler" chip is cut off at 1280px (screens/J-MGR-05-2.jpg) |
| Efficiency | 4 | bulk approve |
| Form and error prevention | 4 | non-debtor warning (screens/J-MGR-05-1.jpg) |
| Money readability | 4 | split per line |
| Feedback and states | 4 | receipt line per row; refusal names the file |
| Copy and language | 4 | plain Turkish |
| Accessibility and layout | 3 | clipped chip; confirm buttons below the fold |

## Since the previous run

Fixed: #2145 C1-3 (chips add up: after one rejection Tümü (7) = Eşleşenler (6) + Reddedilenler (1)).

## Findings

- Medium (fact): at 1280x800 the "Reddedilenler (n)" chip is clipped to "Re" outside the card, with no visible way to scroll the chip row (regression of the #2145 C1-3 fix).
- Medium (fact): a pasted line whose column holds "TR65... AYŞE KAYA AİDAT" loses that text: the description becomes the reference "T1-101", no sender, unmatched. With the IBAN in its own column the same transfer matches D:3 at 90%.
- Low (fact): after uploading the same file again, the detail screen lists 13 rows ("Eşleşenler (6)" plus "Zaten Yüklenenler (6)" plus 1 rejected) for a 7-line queue, the same transfers twice.

## Ambiguities

- A virtual-IBAN transfer from another flat's owner pays that flat's debt, while a name-only non-debtor goes to advance. Treated as intended.

## Not covered

CSV bank format, MT940, bank feed and webhook paths.

![Assignment to a non-debtor](screens/J-MGR-05-1.jpg)
![Clipped rejected chip](screens/J-MGR-05-2.jpg)
