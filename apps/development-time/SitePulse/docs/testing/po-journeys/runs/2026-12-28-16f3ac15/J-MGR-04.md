# J-MGR-04: record late cash for a closed month

**Execution 90/100 · Experience 71/100 · Quadrant: Ship-ready**

28 December 2026 · build 16f3ac15 · preset F7 · 1280x800 and 375x812.

## Goal

A resident paid last month in cash today: record it without silently changing the closed month.

## Steps

1. Geciken > A Blok D:3 > Tahsilat Gir: closed-month card shown; saved ₺1.675,00 cash; receipt carries the note.
2. D:4: dated the cash 1 November with the picker. The prefilled ₺1.522,50 was refused as ₺22,50 too much; changed it to ₺1.500,00 and saved (fee ₺0,00).
3. D:5: dated it 30 September (closed): notice, button "Bugünün tarihiyle kaydet"; receipt shows Valör 30.09.2026.
4. Checked the cash desk list and the form on 375px.

## Result

Completed unaided. The September snapshot is unchanged (same hash before and after).

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | cash recorded three times |
| Numbers | 30/30 | ₺11.117,50 - ₺1.675,00 = ₺9.442,50; then ₺7.920,00; D:5 ₺4.500,00 + ₺297,50 = ₺4.797,50 |
| Ledger | 15/15 | pm_ledger_health GREEN; snapshot unchanged |
| Console/network | 5/15 | 409 on preview for a closed-month date, 400 on saving the over-amount (both explained on screen) |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | action on the late row |
| Efficiency | 4 | amount, payer, channel prefilled |
| Form and error prevention | 4 | closed-month card (screens/J-MGR-04-1.jpg); changing the date does not refresh the prefilled amount |
| Money readability | 4 | allocation preview; amount field without thousands separator |
| Feedback and states | 4 | receipt states month and note |
| Copy and language | 3 | "2026-09 kapalı" (screens/J-MGR-04-2.jpg); "use general collection" inside the general collection form |
| Accessibility and layout | 4 | phone form fits (screens/J-MGR-04-3.jpg) |

## Since the previous run

Fixed: #1989 T1-10 (the row action takes the flat's whole open debt, ₺4.797,50), #2002 T2-17 and T5-12 on receipt, form and cash desk (dd.MM.yyyy). Unchanged: the closed-month path works.

## Findings

- Low (fact): the closed-month notice prints the raw period key "2026-09".
- Low (judgment): after changing the collection date the prefilled amount stays, and the refusal text tells the user to "use general collection" although the form already is "Genel tahsilat".

## Ambiguities

- A payment with a value date of 30.09 is still allocated to October and November debts with their fees up to the booking date. Treated as intended (booking date rules).

![Closed-month card](screens/J-MGR-04-1.jpg)
![Closed value date](screens/J-MGR-04-2.jpg)
![Phone form](screens/J-MGR-04-3.jpg)
