# J-MGR-01: set up a new site on day one

**Execution 100/100 · Experience 64/100 · Quadrant: Works but painful**

30 December 2026 · build abfdfb10 · preset F0 · Turkish UI · 1280x800 and 375x812.

## Goal

Blocks and units in bulk, house types, import residents from Excel.

## Steps

1. Signed in to the empty site; setup checklist.
2. House types 1+1 ₺1.250,50 and 2+1 ₺1.750,75; adding 2+1 again at ₺900 refused.
3. A Blok 6 flats / 3 floors, B Blok 4 / 2 (no house type on the form); A/1 again refused.
4. Before any owner: Aidat Yönetimi chips, then accrued Eylül 2026 (nothing billable).
5. Downloaded both templates, checked an 8-row .xlsx (3 bad rows, 1 new flat), imported 5.
6. Accrued Eylül 2026 again. Gave A/1 the 1+1 type through "Daireye Sakin Ata" and accrued again. Phone home and dues.

## Result

Completed unaided. Eylül 2026 holds ₺1.750,75 (A/12) + ₺1.250,50 (A/1) = ₺3.001,25 on screen and in the database. Period card "2/2 aktif daire · 6 boş daire tahakkuksuz · 3 daire atlandı".

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | blocks, types, import done |
| Numbers | 30/30 | posted amounts exact |
| Ledger | 15/15 | 2 liabilities = ₺3.001,25 |
| Console/network | 15/15 | only the deliberate 409 probes and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 3 | an existing flat gets a house type only through "Daireye Sakin Ata" |
| Efficiency | 4 | bulk forms and import |
| Form and error prevention | 4 | duplicate number named (screens/J-MGR-01-3.jpg), preview warns of skips |
| Money readability | 3 | import says ₺1.400,00 applied; the flat shows ₺0,00 (screens/J-MGR-01-2.jpg) |
| Feedback and states | 3 | same false import message |
| Copy and language | 4 | Turkish, names flats |
| Accessibility and layout | 4 | phone home and dues usable; bottom-nav label truncated |

## Since the previous run

Fixed on screen: #2174 C1-1 (month still accruable after a zero attempt), C1-2 (preview says flats without tariff are skipped, screens/J-MGR-01-1.jpg), C1-3 (Tümü (10), Borcu Kalmayan (10), rows BORÇ YOK), #2179 H1-3 (duplicate refusal names block and number), #2186 item 1 (column headed BORÇLU).

## Findings

- Medium (fact, regression of #2174): the import result says for each flat without a tariff "varsayılan aylık aidat (1.400,00 TL) uygulandı"; the flat shows Aylık Aidat ₺0,00, no override is stored and accrual skips it.
- Low (judgment): accruing a month a second time, the preview's "Tahmini toplam: ₺3.001,25" includes the ₺1.750,75 already billed; the run adds ₺1.250,50.
- Low (judgment): the only way found to give an existing flat a house type is to register its resident again, with a warning that the current resident will be archived.

## Ambiguities

- Whether "Tahmini toplam" on a top-up run means the month's total or the amount this run adds. Treated as the amount the run adds.

## Not covered

A file saved by Microsoft Excel (converted with LibreOffice); activation e-mail; second-site registration; opening balances.

![Preview naming skipped flats](screens/J-MGR-01-1.jpg)
![Flat with no dues after the import said ₺1.400,00](screens/J-MGR-01-2.jpg)
![Duplicate flat refusal](screens/J-MGR-01-3.jpg)
