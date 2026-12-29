# J-MGR-05: clear the bank reconciliation queue

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

29 December 2026 · build a4fca20a · preset F9_RECON · 1280x800 and 375x812.

## Goal

Match, assign or reject unmatched transfers using payer hints.

## Steps

1. Uploaded a 7-line, ₺10.000,00 Kuveyt Türk .xlsx: 4 matched, 3 unmatched.
2. Tam Ekran Detay: approved the 4 matches, assigned "3 NOLU DAİRE" to D:3 and "AHMET YILMAZ D:4" to D:4, rejected ₺250,00 with a reason.
3. A new D:5 transfer of ₺1.520,00 was booked; the same file again: "Mükerrer / Zaten Yüklendi".
4. With Eylül selected, pasted a D:3 virtual-IBAN line (sender owns another flat) and a second D:1 transfer, approved.
5. A wrong file was refused, then a good one uploaded. Phone preview.

## Result

The queue is cleared and every approval posted what the screen said. Selin (moved out, D:2), Can (owner, D:5) and Ahmet (not D:4's debtor) went to advance as previewed, each with a redirect button.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | approved, assigned, rejected |
| Numbers | 30/30 | receipts equal previews (e.g. D:3 ₺22,50 + ₺1.477,50; D:2 ₺0,00 + ₺1.500,00) |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | none unexpected |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | upload button on the dues screen; D:4 suggested by flat number |
| Efficiency | 4 | bulk approve |
| Form and error prevention | 4 | non-debtor warning and redirect (screens/J-MGR-05-1.jpg, J-MGR-05-3.jpg) |
| Money readability | 4 | split per line; confirmation list uses the page (screens/J-MGR-05-2.jpg) |
| Feedback and states | 4 | receipt line per row; refusal banner cleared by the next import |
| Copy and language | 4 | plain Turkish |
| Accessibility and layout | 4 | confirmation buttons are below the fold at 1280x800 |

## Since the previous run

Fixed: #2078 A2-1, #2092 J1-3 and J1-4, #2090 H1-1 (import screen).

## Findings

None new.

## Ambiguities

- A virtual-IBAN transfer from another flat's owner pays the flat's debt (D:3), while a name-only non-debtor goes to advance. Treated as intended: the virtual IBAN identifies the flat, and the receipt names the debtor.

## Not covered

CSV, MT940, bank feed and webhook paths.

![Non-debtor warning in the preview](screens/J-MGR-05-1.jpg)
![Approval confirmation](screens/J-MGR-05-2.jpg)
![Manual assignment to a non-debtor](screens/J-MGR-05-3.jpg)
