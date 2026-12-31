# J-MGR-05: clear the bank reconciliation queue

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

1 January 2027 · build 0f52fa11 · preset F9_RECON · 1280x800 and 375x812.

## Goal

Match, assign or reject unmatched transfers using payer hints.

## Steps

1. Uploaded a 7-line, ₺10.000,00 Kuveyt Türk .xlsx: 4 matched (₺6.750,00), 3 unmatched (₺3.250,00).
2. Tam Ekran Detay: approved the 4 matches (D:2 payer has no payable debt, goes to advance), assigned "3 NOLU DAIRE" to D:3 and "AHMET YILMAZ D:4" to D:4 (non-debtor warning, goes to advance), rejected ₺250,00 with a reason.
3. The same file again: "Mükerrer / Zaten Yüklendi (7)".
4. Pasted a D:3 virtual-IBAN line, a second D:1 transfer and an unreadable line; approved.
5. A .csv was refused, then a new .xlsx uploaded; phone preview; home.

## Result

Completed unaided. The first approval posted ₺6.750,00 (₺5.250,00 to debt, ₺1.500,00 advance, ₺70,00 left open). Eight receipts total ₺10.100,00 = principal ₺6.700,00 + fee ₺90,00 + advance ₺3.310,00, as on the home card. Open principal ₺3.050,00.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | approved, assigned, rejected |
| Numbers | 30/30 | totals reconcile exactly |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | no unexpected errors |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | count badge on "Aidat Yönetimi"; no queue card on home |
| Efficiency | 4 | bulk approve |
| Form and error prevention | 4 | non-debtor warning (screens/J-MGR-05-2.jpg), skipped pasted line named |
| Money readability | 3 | after pasting two lines the summary says "Eşleşen Daireler 8 İşlem ₺10.100,00" (screens/J-MGR-05-1.jpg) |
| Feedback and states | 4 | receipt line per row; refusal names the file |
| Copy and language | 4 | plain Turkish |
| Accessibility and layout | 4 | phone preview fits (screens/J-MGR-05-3.jpg); row checkboxes in the detail list have no name |

## What would make each score a 5

- Findability: a home card "N transfer eşleşme bekliyor" that opens the queue.
- Efficiency: assign the unmatched rows inside the same list without a second confirmation page.
- Form and error prevention: show the flat's current resident beside a name-only match before approval.
- Money readability: count only this import in the summary and show earlier approvals separately.
- Feedback and states: a closing "queue cleared" line with posted and advance totals.
- Copy and language: replace "Sıfır Onaylı Akıllı Eşleştirici", which reads as "no approval needed".
- Accessibility and layout: name each row checkbox with flat and amount.

## Closed findings verified

None assigned to this journey.

## Findings

- Low (fact): the analysis summary after a paste adds the rows already approved earlier to "Eşleşen Daireler" and its total.

## Ambiguities

- A virtual-IBAN transfer pays that flat's debt, while a name-only non-debtor goes to advance. Treated as intended.

## Not covered

CSV bank format, MT940, bank feed and webhook paths; "kiracı borcuna işle".

![Summary after a two-line paste](screens/J-MGR-05-1.jpg)
![Non-debtor warning](screens/J-MGR-05-2.jpg)
![Phone preview](screens/J-MGR-05-3.jpg)
