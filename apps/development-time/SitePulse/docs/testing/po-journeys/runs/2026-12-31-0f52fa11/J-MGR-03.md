# J-MGR-03: collections, late payers and reminders

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

1 January 2027 · build 0f52fa11 · preset F5 · 1280x800 and 375x812.

## Goal

Review this month's collections, filter who is late, send reminders.

## Steps

1. Home: November ₺5.250,00 of ₺9.750,00, open ₺4.567,50, advance ₺1.250,00, 4 late flats.
2. Aidat Yönetimi > Geciken (4): flats with total owed; "₺1.600,00 eski borç dahil" opens the flat's statement.
3. Hatırlat on D:2 (confirmation, sent), then again ("Bugün zaten hatırlatma gönderildi").
4. Yaşlandırma > Toplu Hatırlat at 375 px: 4 flats, total ₺11.117,50; Tümüne Gönder: 3 sent, 1 already sent.
5. D:5: "Tahsilat Gir" prefills ₺4.797,50 over three months (not saved).
6. Accrued Aralık 2026 and compared the chips, rows, aging boxes and database.

## Result

Completed unaided. ₺4.797,50 + ₺3.122,50 + ₺1.675,00 + ₺1.522,50 = ₺11.117,50. After the December accrual the open total is ₺19.617,50 (database: principal ₺19.000,00 in 6 flats + ₺617,50 fee).

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | reviewed, filtered, single and bulk sent |
| Numbers | 30/30 | exact as above |
| Ledger | 15/15 | database open principal matches the screen |
| Console/network | 15/15 | no errors beyond the known 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | "Toplu Hatırlat" is on the Yaşlandırma tab, not on the Geciken list |
| Efficiency | 4 | filter and row actions |
| Form and error prevention | 5 | confirmation before single and bulk send |
| Money readability | 4 | older debt traceable (screens/J-MGR-03-3.jpg); home "Kalan Borç ₺4.567,50" is November only while the rows total ₺11.117,50 |
| Feedback and states | 3 | accrual result says a flat was closed from advance although ₺1.000,00 is still open (screens/J-MGR-03-1.jpg) |
| Copy and language | 4 | "gecikme zammı" on the aging tab, "gecikme tazminatı" on the statement |
| Accessibility and layout | 4 | phone list starts on the first screen (screens/J-MGR-03-2.jpg); the last filter chip is cut |

## What would make each score a 5

- Findability: a "Toplu Hatırlat" button on the Geciken filter.
- Efficiency: send the bulk reminder from home or the Geciken list in two taps.
- Money readability: label home "Kalan Borç (Kasım)" and show older debt beside it.
- Feedback and states: say "1 dairede avans kısmen mahsup edildi (₺1.250,00), ₺1.000,00 açık".
- Copy and language: one term for the late fee everywhere.
- Accessibility and layout: wrap the filter chips at 375 px.

## Closed findings verified

| Item | Verdict | Seen |
|---|---|---|
| #2225 UX4-5 | FIXED | at 375 px the first late flat is on the first screen of the dues page |
| #2227 UX6-3 | FIXED | the selector is exposed as "Ödeyen Rolü" with value Kiracı |

## Findings

- Medium (fact): after the December accrual the message reads "1 daire avanstan otomatik kapatıldı", but that flat (A Blok D:6) is only partly paid: ₺1.250,00 of ₺2.250,00, row "₺1.000,00 · Ödeme Bekliyor".
- Also seen (reported in J-MGR-01, regression of #2219): the accrual preview for the already accrued Kasım shows "Tahmini toplam: ₺9.750,00" with only A Blok D:7 (no owner) unbilled, so the run would add nothing.

## Ambiguities

None new.

## Not covered

E-mail delivery (log only).

![Accrual result](screens/J-MGR-03-1.jpg)
![Phone dues](screens/J-MGR-03-2.jpg)
![Statement behind the older debt](screens/J-MGR-03-3.jpg)
