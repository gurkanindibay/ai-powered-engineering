# J-MGR-03: collections, late payers and reminders

**Execution 100/100 · Experience 68/100 · Quadrant: Works but painful**

26 December 2026 · build 5cb020f8 · preset F5 · 1280x800 and 375x812.

## Goal

Review this month's collections, filter who is late, send reminders.

## Steps

1. Home: November ₺5.250,00 / ₺9.750,00, all periods ₺11.117,50.
2. Aidat Yönetimi > Geciken: 4 flats with total owed and older debt; opened the A-5 statement.
3. Hatırlat on D:2, then again (refused as already sent today).
4. Yaşlandırma > Toplu Hatırlat (blank confirmation) > Tümüne Gönder: 3 sent, 1 already sent.
5. Checked the list on 375px.

Clicks about 12.

## Result

Completed; but the bulk confirmation shows nothing to confirm (T1-09).

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | reviewed, filtered, single and bulk sent |
| Numbers | 30/30 | ₺4.567,50 overdue, ₺1.250,00 advance, ₺11.117,50 = ₺10.500,00 + ₺617,50; A-5 ₺4.797,50 |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | no errors beyond the known 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | bulk action on the aging tab |
| Efficiency | 4 | filter and row actions |
| Form and error prevention | 2 | blank bulk confirmation (screens/J-MGR-03-2.jpg) |
| Money readability | 4 | per-flat totals now shown (screens/J-MGR-03-1.jpg) |
| Feedback and states | 5 | sent / already sent / mixed all explicit |
| Copy and language | 4 | plain |
| Accessibility and layout | 3 | confirmation content invisible at both widths |

## Since the previous run

Fixed: total owed per late flat shown. Regressed: the bulk preview (#1504) is blank since #1951.

## Findings

T1-09 (High).

## Ambiguities

None.

## Not covered

E-mail delivery (log-only).

![Late list](screens/J-MGR-03-1.jpg)
![Blank bulk confirmation](screens/J-MGR-03-2.jpg)
![Phone list](screens/J-MGR-03-3.jpg)
