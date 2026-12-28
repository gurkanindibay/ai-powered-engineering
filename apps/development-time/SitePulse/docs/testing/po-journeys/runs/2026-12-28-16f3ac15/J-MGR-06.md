# J-MGR-06: move a tenant out and a new one in

**Execution 80/100 · Experience 61/100 · Quadrant: Rework**

28 December 2026 · build 16f3ac15 · preset F8_CAPITAL · 1280x800 and 375x812.

## Goal

A tenant moves out and a new one moves in: settle the exit balance and record the new occupancy.

## Steps

1. A-2 > Tahliye with ₺3.122,50 open debt, approved; Kiracı Girişi with a new person; "Uygulama daveti oluştur" opened the link.
2. A-5 > Tahsilat Gir: ₺5.175,00 against ₺4.797,50 was refused. Imported it as a pasted bank line: ₺4.797,50 to debt, ₺377,50 to advance.
3. A-5 > Kiracı Değişikliği with "Ödeme iadesi talep et" ₺377,50 and a new tenant (an empty amount was refused first).
4. Finans Masası > Talepler > Çıkış avans talepleri: approved as the only manager after password step-up.
5. Hesap Ekstresi for A-5, desktop and phone.
6. Around the journey: vendor invoice approval, capital projects (duplicate title, accrual, edit, cancel, audit CSV), three flat sales, dues list.

## Result

The move-out, move-in, payment and refund all complete and the ledger is right. The statement does not show the refund, and the dues screen says "BORÇ YOK" for flats that owe ₺6.000,00 not yet due.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | exit settled, two new tenants recorded, refund paid |
| Numbers | 10/30 | refund missing on statement; "BORÇ YOK" beside ₺6.000,00; cancelled project in budget total |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | only expected 403 step-up and 400/409 refusals |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | all actions in the flat panel |
| Efficiency | 3 | overpayment needs the bank import path |
| Form and error prevention | 3 | refund amount not prefilled (screens/J-MGR-06-1.jpg shows the collection refusal) |
| Money readability | 3 | statement and dues status (screens/J-MGR-06-3.jpg) |
| Feedback and states | 3 | old error banner over success screen (screens/J-MGR-06-2.jpg) |
| Copy and language | 4 | English reason and "Kişi #8" on correction cards |
| Accessibility and layout | 4 | phone statement readable |

## Since the previous run

Fixed: sole manager can approve expense and exit refund, move-in invite, date defaults, sale message, audit CSV for sold flats, land share, duplicate project titles, project edit/cancel/dates.

## Findings

- High (fact): dues screen shows "BORÇ YOK" and counts "Borcu Kalmayan" for flats with ₺6.000,00 open capital debt not yet due.
- Medium (fact): Hesap Ekstresi "Avans hareketleri" shows +₺377,50 but not the ₺377,50 refund.
- Medium (fact): a cancelled capital project looks active and stays in "Toplam Bütçe" (₺113.400,00 instead of ₺112.000,00).
- Medium (fact): correction cards show "Kişi #8", "Kişi #11" and "Occupancy changed during open period 2026-11".
- Low (fact): error banners stay over later screens.
- Low (fact): accrual result prints "1.250,00" without ₺.
- Low (fact): instalment label %33,34 beside ₺35.000,00 of ₺105.000,00.

## Ambiguities

- New capital project dates default from the device date (28.01.2027), not the site date. Treated as a test-clock effect.

## Not covered

PDF downloads, e-mail and WhatsApp delivery, reversal of accrued capital dues.

![Overpayment refused in manual collection](screens/J-MGR-06-1.jpg)
![Error banner over the success screen](screens/J-MGR-06-2.jpg)
![Statement without the refund movement](screens/J-MGR-06-3.jpg)
