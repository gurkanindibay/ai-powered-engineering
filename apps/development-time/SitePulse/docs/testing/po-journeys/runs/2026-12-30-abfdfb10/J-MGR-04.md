# J-MGR-04: record late cash for a closed month

**Execution 95/100 · Experience 79/100 · Quadrant: Ship-ready**

30 December 2026 · build abfdfb10 · preset F7 · 1280x800 and 375x812.

## Goal

A resident paid last month in cash today: record it without silently changing the closed month.

## Steps

1. Geciken > A Blok D:3 > Tahsilat Gir: closed-month card; saved ₺1.675,00 cash.
2. D:4: dated the cash 1 November with the picker; the amount followed (₺1.500,00, fee ₺0,00) and saved.
3. D:5: dated it 30 September: "Eylül 2026 kapalı" notice, "Bugünün tarihiyle kaydet"; receipt shows Valör Tarihi 30.09.2026.
4. Cash desk list, the form at 375px, then an Aralık accrual to read the automatic advance offset entry.

## Result

Completed unaided. D:3 = ₺1.500,00 + ₺175,00; D:5 = ₺4.500,00 + ₺297,50 = ₺4.797,50. Open debt left only on D:2 (₺3.000,00 principal + ₺122,50 = ₺3.122,50). The September snapshot is unchanged (same digest before and after).

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | cash recorded three times |
| Numbers | 30/30 | exact as above |
| Ledger | 15/15 | database open debt matches; snapshot unchanged |
| Console/network | 10/15 | 409 on the preview for a closed-month date (explained on screen) |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | action on the late row |
| Efficiency | 4 | amount, payer, channel prefilled |
| Form and error prevention | 5 | closed-month card; amount follows the date |
| Money readability | 4 | allocation preview; amount field without thousands separator |
| Feedback and states | 4 | receipt states month and note |
| Copy and language | 4 | month named in words (screens/J-MGR-04-1.jpg) |
| Accessibility and layout | 4 | phone form fits (screens/J-MGR-04-2.jpg) |

## Since the previous run

Nothing regressed. The automatic advance offset now reads "Kat maliki avansı açık borca mahsup edildi" instead of the OWNER code (#2179 H1-2, screens/J-MGR-04-3.jpg).

## Findings

None new.

## Ambiguities

- A value date of 30.09 is still allocated to October and November debts with fees to the booking date. Treated as intended.

![Closed value date](screens/J-MGR-04-1.jpg)
![Phone form](screens/J-MGR-04-2.jpg)
![Advance offset entry](screens/J-MGR-04-3.jpg)
