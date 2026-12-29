# J-MGR-03: collections, late payers and reminders

**Execution 100/100 · Experience 79/100 · Quadrant: Ship-ready**

29 December 2026 · build b94fac72 · preset F5 · 1280x800 and 375x812.

## Goal

Review this month's collections, filter who is late, send reminders.

## Steps

1. Home: November ₺5.250,00 of ₺9.750,00, open ₺4.567,50, 4 late flats.
2. Aidat Yönetimi > Geciken (4): flats with total owed and older debt.
3. Hatırlat on D:2 (confirmation, sent), then again ("Bugün zaten hatırlatma gönderildi").
4. Yaşlandırma > Toplu Hatırlat: 4 flats with amounts and total; Tümüne Gönder: 3 sent, 1 already sent.
5. D:5: "Tahsilat Gir" shows ₺4.797,50 over three months (not saved).
6. Accrued Aralık 2026 and compared chips with rows.

## Result

Completed unaided. ₺4.797,50 + ₺3.122,50 + ₺1.675,00 + ₺1.522,50 = ₺11.117,50 = ₺10.500,00 principal + ₺617,50 fee. After the December accrual the open total is ₺19.617,50 with 6 debtors (DB ₺19.000,00 + ₺617,50) and 4 late.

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
| Money readability | 4 | per-flat totals with older debt |
| Feedback and states | 5 | chip counts match the row marks; send results say what was skipped |
| Copy and language | 4 | late rows read "Ödeme Bekliyor" like not-yet-due ones after the December accrual |
| Accessibility and layout | 3 | the payer role selector has no accessible name; long dues page before the list |

## Since the previous run

Fixed: #2118 F1-3 ("Borcu Kalmayan (1)" equals the one row marked "BORÇ YOK", the ownerless D:7; before the accrual 3 = D:1, D:6, D:7).

## Findings

None new.

## Ambiguities

None new.

## Not covered

E-mail delivery (log only).

![Bulk confirmation on the phone](screens/J-MGR-03-1.jpg)
