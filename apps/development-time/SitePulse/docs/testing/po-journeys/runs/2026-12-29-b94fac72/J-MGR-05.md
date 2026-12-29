# J-MGR-05: clear the bank reconciliation queue

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

29 December 2026 · build b94fac72 · preset F9_RECON · 1280x800 and 375x812.

## Goal

Match, assign or reject unmatched transfers using payer hints.

## Steps

1. Uploaded a 7-line, ₺10.000,00 Kuveyt Türk .xlsx: 4 matched (₺6.750,00), 3 unmatched (₺3.250,00).
2. Tam Ekran Detay: approved the 4 matches, assigned "3 NOLU DAİRE" to D:3 and "AHMET YILMAZ D:4" to D:4 (non-debtor warning, goes to advance), rejected ₺250,00 with a reason.
3. A new D:5 transfer of ₺1.520,00 was booked; the same file again: "Mükerrer / Zaten Yüklendi".
4. With Eylül selected, pasted a D:3 virtual-IBAN line (sender owns another flat) and a second D:1 transfer, approved.
5. A wrong file was refused, then a good one uploaded. Phone preview.

## Result

The queue is cleared and every approval posted what the screen said. 9 receipts total ₺12.870,00 = principal ₺9.743,75 + fee ₺21,28 + advance ₺3.104,97.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | approved, assigned, rejected |
| Numbers | 30/30 | receipts equal previews (e.g. D:3 ₺5,00 + ₺0,03 + ₺94,97; D:5 ₺1.500,00 + ₺10,00 + ₺10,00) |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | none unexpected |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | upload button on the dues screen; D:4 suggested by flat number |
| Efficiency | 4 | bulk approve |
| Form and error prevention | 4 | non-debtor warning and redirect (screens/J-MGR-05-1.jpg) |
| Money readability | 4 | split per line |
| Feedback and states | 4 | receipt line per row; refusal names the file |
| Copy and language | 4 | plain Turkish |
| Accessibility and layout | 4 | confirmation buttons are below the fold at 1280x800 (screens/J-MGR-05-2.jpg) |

## Since the previous run

No findings were open for this journey; nothing regressed in the flow.

## Findings

- Low (fact): after a rejection the chips read "Tümü (11)", "Eşleşenler (10)", "Zaten Yüklenenler (0)", "Eşleşmeyenler (0)", "Giderler (0)": no chip holds the rejected line.

## Ambiguities

- A virtual-IBAN transfer from another flat's owner pays the flat's debt (D:3), while a name-only non-debtor goes to advance. Treated as intended: the virtual IBAN identifies the flat.

## Not covered

CSV file, MT940, bank feed and webhook paths.

![Manual assignment to a non-debtor](screens/J-MGR-05-1.jpg)
![Approval confirmation](screens/J-MGR-05-2.jpg)
