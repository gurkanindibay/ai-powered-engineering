# J-MGR-03: collections, late payers and reminders

**Execution 100/100 · Experience 79/100 · Quadrant: Ship-ready**

29 December 2026 · build a4fca20a · preset F5 · 1280x800 and 375x812.

## Goal

Review this month's collections, filter who is late, send reminders.

## Steps

1. Home: November ₺5.250,00 of ₺9.750,00, 4 late flats.
2. Aidat Yönetimi > Geciken (4): flats with total owed and older debt.
3. Hatırlat on D:2 (confirmation, sent), then again ("Bugün zaten hatırlatma gönderildi").
4. Yaşlandırma > Toplu Hatırlat: 4 flats with amounts and total; Tümüne Gönder: 3 sent, 1 already sent.
5. D:5: "Tahsilat Gir" opens a form for ₺4.797,50 over three months (not saved); the row opens the statement.
6. Accrued Aralık 2026 and compared late counts again.

## Result

Completed unaided. ₺3.122,50 + ₺1.522,50 + ₺4.797,50 + ₺1.675,00 = ₺11.117,50 = ₺10.500,00 principal + ₺617,50 fee. After the December accrual the open total is ₺19.617,50 with 6 debtors (DB the same) and 4 late.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | reviewed, filtered, single and bulk sent |
| Numbers | 30/30 | exact as above |
| Ledger | 15/15 | DB open total equals the screen |
| Console/network | 15/15 | no errors beyond the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | bulk action on the aging tab |
| Efficiency | 4 | filter and row actions |
| Form and error prevention | 5 | confirmation before single and bulk send |
| Money readability | 4 | per-flat totals with older debt (screens/J-MGR-03-1.jpg) |
| Feedback and states | 4 | "Borcu Kalmayan (0)" while D:7 reads "BORÇ YOK" |
| Copy and language | 4 | late rows read "Ödeme Bekliyor" like not-yet-due ones, told apart by colour and icon |
| Accessibility and layout | 3 | the payer role selector has no accessible name; long dues page before the list |

## Since the previous run

No change in the flow; not-yet-due flats still are not counted as late.

## Findings

- Low (fact): chip "Borcu Kalmayan (0)" beside a row (ownerless D:7) marked "BORÇ YOK".

## Ambiguities

- Whether an ownerless flat belongs in "Borcu Kalmayan". Taken as a label inconsistency, Low.

## Not covered

E-mail delivery (log only).

![Late list](screens/J-MGR-03-1.jpg)
![Bulk confirmation on the phone](screens/J-MGR-03-2.jpg)
