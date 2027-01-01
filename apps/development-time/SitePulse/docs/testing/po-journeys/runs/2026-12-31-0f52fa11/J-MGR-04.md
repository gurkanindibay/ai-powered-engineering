# J-MGR-04: record late cash for a closed month

**Execution 95/100 · Experience 79/100 · Quadrant: Ship-ready**

1 January 2027 · build 0f52fa11 · preset F7 · 1280x800 and 375x812.

## Goal

A resident paid last month in cash today: record it without silently changing the closed month.

## Steps

1. Geciken > A Blok D:3 > Tahsilat Gir: closed-month card; typed an over-amount to see the advance line, saved ₺1.675,00 cash.
2. D:4: dated the cash 1 November with the picker; the amount followed (₺1.500,00, fee ₺0,00) and saved.
3. D:5: dated it 30 September: "Eylül 2026 kapalı" notice, "Bugünün tarihiyle kaydet"; receipt shows Valör Tarihi.
4. Canlı Kasa, the form at 375 px, then an Aralık accrual to read the automatic advance offset entry.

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
| Form and error prevention | 5 | closed-month card; amount follows the date (screens/J-MGR-04-1.jpg) |
| Money readability | 4 | prefill is grouped; a typed amount stays "12345,5" (screens/J-MGR-04-2.jpg) |
| Feedback and states | 4 | receipt states month, value date and note |
| Copy and language | 4 | "Kalan: ₺0,00" means what stays open after this payment |
| Accessibility and layout | 4 | phone form fits (screens/J-MGR-04-3.jpg) |

## What would make each score a 5

- Findability: a "Tahsilat gir" shortcut on the home collection card.
- Efficiency: a "dün / geçen ay" date shortcut instead of paging the picker twice.
- Money readability: group thousands while typing or on leaving the field.
- Feedback and states: the cash list entry also shows the value date.
- Copy and language: "Ödeme sonrası kalan".
- Accessibility and layout: show the site name in the phone header without truncation.

## Closed findings verified

| Item | Verdict | Seen |
|---|---|---|
| #2226 UX5-2 | PARTIAL | prefilled "1.675,00", "4.797,50"; typed "12345,5" and "1675,00" stay ungrouped, also after leaving the field |

## Findings

- Low (judgment, regression of #2226): a typed collection amount has no thousands separator.
- Also seen (J-MGR-03): the December accrual again says "1 daire avanstan otomatik kapatıldı" while the advance paid ₺1.250,00 of ₺2.250,00 on D:6.

## Ambiguities

- A value date of 30.09 is still allocated to October and November debts with fees to the booking date. Treated as intended.

![Closed value date](screens/J-MGR-04-1.jpg)
![Typed amount](screens/J-MGR-04-2.jpg)
![Phone form](screens/J-MGR-04-3.jpg)
