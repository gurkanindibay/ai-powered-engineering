# J-MGR-04: record late cash for a closed month

**Execution 95/100 · Experience 79/100 · Quadrant: Ship-ready**

29 December 2026 · build a4fca20a · preset F7 · 1280x800 and 375x812.

## Goal

A resident paid last month in cash today: record it without silently changing the closed month.

## Steps

1. Geciken > A Blok D:3 > Tahsilat Gir: closed-month card; saved ₺1.675,00 cash (receipt carries the note).
2. D:4: dated the cash 1 November with the picker. The amount followed (₺1.500,00, fee ₺0,00) and saved.
3. D:5: dated it 30 September: "Eylül 2026 kapalı" notice, "Bugünün tarihiyle kaydet"; receipt shows the value date.
4. Cash desk list, and the form at 375px.

## Result

Completed unaided. D:3 = ₺1.500,00 + ₺175,00; D:5 = ₺4.500,00 + ₺297,50 = ₺4.797,50. Open debt left only on D:2 (₺3.122,50). The September snapshot hash is unchanged.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | cash recorded three times |
| Numbers | 30/30 | exact as above |
| Ledger | 15/15 | DB open debt matches; snapshot unchanged |
| Console/network | 10/15 | 409 on the preview for a closed-month date (explained on screen) |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | action on the late row |
| Efficiency | 4 | amount, payer, channel prefilled |
| Form and error prevention | 5 | closed-month card (screens/J-MGR-04-1.jpg); amount follows the date |
| Money readability | 4 | allocation preview; amount field without thousands separator |
| Feedback and states | 4 | receipt states month and note |
| Copy and language | 4 | month named in words (screens/J-MGR-04-2.jpg) |
| Accessibility and layout | 4 | phone form fits (screens/J-MGR-04-3.jpg) |

## Since the previous run

Fixed: #2092 J1-2 ("Eylül 2026 kapalı"), #2080 A4-4 (changing the date updates the amount).

## Findings

None new.

## Ambiguities

- A value date of 30.09 is still allocated to October and November debts with fees to the booking date. Treated as intended.

![Closed-month card](screens/J-MGR-04-1.jpg)
![Closed value date](screens/J-MGR-04-2.jpg)
![Phone form](screens/J-MGR-04-3.jpg)
