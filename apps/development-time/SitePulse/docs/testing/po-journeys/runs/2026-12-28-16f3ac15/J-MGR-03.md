# J-MGR-03: collections, late payers and reminders

**Execution 100/100 · Experience 82/100 · Quadrant: Ship-ready**

28 December 2026 · build 16f3ac15 · preset F5 · 1280x800 and 375x812.

## Goal

Review this month's collections, filter who is late, send reminders.

## Steps

1. Home: November collection, all periods ₺11.117,50, 4 late flats.
2. Aidat Yönetimi > Geciken (4): flats with total owed and older debt.
3. Hatırlat on D:2, then again (refused as already sent today).
4. Yaşlandırma > Toplu Hatırlat: confirmation lists 4 flats, amounts and total; Tümüne Gönder: 3 sent, 1 already sent.
5. D:5: row "Tahsilat Gir" and the unit panel's "Tahsilat Gir" both open a form for ₺4.797,50 split over three months (not saved).
6. Accrued December (due 15.01.2027) and compared the late counts again.

## Result

Completed unaided. Amounts agree across home, list, aging and confirmation: ₺3.122,50 + ₺1.522,50 + ₺4.797,50 + ₺1.675,00 = ₺11.117,50 = ₺10.500,00 principal + ₺617,50 fee. After the December accrual the open total is ₺19.617,50 with 6 debtors, and both home and dues still say 4 late.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | reviewed, filtered, single and bulk sent |
| Numbers | 30/30 | exact as above |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | no errors beyond the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | bulk action on the aging tab |
| Efficiency | 4 | filter and row actions |
| Form and error prevention | 5 | full bulk confirmation (screens/J-MGR-03-2.jpg) |
| Money readability | 4 | per-flat totals with older debt (screens/J-MGR-03-1.jpg); amount field without thousands separator |
| Feedback and states | 5 | sent / already sent / mixed all explicit |
| Copy and language | 4 | plain |
| Accessibility and layout | 4 | confirmation fits the phone (screens/J-MGR-03-3.jpg); long dues page before the list |

## Since the previous run

Fixed: #1988 (bulk confirmation visible at both widths), #1989 T2-18, T1-16, T1-10, #1726 (not-yet-due debt is not counted as late).

## Findings

None new.

## Ambiguities

None.

## Not covered

E-mail delivery (log-only).

![Late list](screens/J-MGR-03-1.jpg)
![Bulk confirmation](screens/J-MGR-03-2.jpg)
![Bulk confirmation on the phone](screens/J-MGR-03-3.jpg)
