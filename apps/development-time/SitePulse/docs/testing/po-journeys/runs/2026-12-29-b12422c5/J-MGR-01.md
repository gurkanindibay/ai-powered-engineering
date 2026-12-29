# J-MGR-01: set up a new site on day one

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

29 December 2026 · build b12422c5 · preset F0 · Turkish UI · 1280x800 and 375x812.

## Goal

Blocks and units in bulk, house types, import residents from Excel.

## Steps

1. Signed in to the empty site; 4-step setup checklist plus opening balances.
2. House types 1+1 ₺1.250,50 and 2+1; adding 2+1 again at ₺900 refused.
3. A Blok 6 flats / 3 floors, B Blok 4 / 2; an existing number refused.
4. Downloaded both templates, checked an 8-row .xlsx (3 bad rows, 1 new flat), imported 5.
5. Accrued Eylül 2026. Phone home and dues.
6. Side probe on a second fresh stack: 3 flats without house type or tariff, 2 owners imported without monthly dues, accrual.

## Result

Completed unaided. Charged ₺7.253,00 = 2 x ₺1.750,75 + 3 x ₺1.250,50, equal to the preview and the DB (5 liabilities). Period card "5/5 aktif daire · 6 boş daire tahakkuksuz".

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | all steps done |
| Numbers | 30/30 | main flow exact (the side probe below is a finding) |
| Ledger | 15/15 | 5 liabilities = ₺7.253,00 |
| Console/network | 15/15 | only the deliberate 409 probes and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | checklist steps open the right forms |
| Efficiency | 4 | bulk forms; one block per form |
| Form and error prevention | 3 | preview promises an amount that accrual cannot post (screens/J-MGR-01-1.jpg) |
| Money readability | 4 | preview matches posting in the main flow |
| Feedback and states | 4 | skip and failure messages are Turkish and name flats (screens/J-MGR-01-3.jpg) |
| Copy and language | 4 | "Tipsiz daire" listed twice; help says "A Blok 1", preview "A Blok D:1" |
| Accessibility and layout | 4 | phone home and dues usable; bottom-nav label truncated |

## Since the previous run

Fixed: #2144 B1-1 (warning style, Turkish reason, labels only), B1-2 (Turkish, no ids), #2149 G1-2 (the new-flat warning is now in the row label; screens/J-MGR-01-2.jpg).

## Findings

- High (fact): with flats that have no house type or per-flat tariff, the accrual preview shows "Tipsiz daire: ₺1.400,00 × 2 daire, Tahmini toplam: ₺2.800,00"; "Tahakkuk Ettir" then creates nothing ("Daireye özel aidat tutarı veya daire tipi tarifesi tanımlı değil").
- Low (fact): before the first accrual the chip reads "Borcu Kalmayan (0)" while every row is marked "BORÇ YOK" (related to #2118 F1-3).
- Low (judgment): adding an existing flat number says only "Bu işlem mevcut kayıtla veya durumla çakışıyor.", without naming the number.

## Ambiguities

- "Owner and tenant on one flat" is refused because is_resident defaults to yes. Treated as correct.

## Not covered

A file saved by Microsoft Excel (converted with LibreOffice); activation e-mail; second-site registration; opening balances.

![Preview promising an amount](screens/J-MGR-01-1.jpg)
![Import check](screens/J-MGR-01-2.jpg)
![Zero accrual warning](screens/J-MGR-01-3.jpg)
