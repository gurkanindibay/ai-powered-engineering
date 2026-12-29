# J-MGR-01: set up a new site on day one

**Execution 90/100 · Experience 71/100 · Quadrant: Ship-ready**

29 December 2026 · build a4fca20a · preset F0 · Turkish UI · 1280x800 and 375x812.

## Goal

Blocks and units in bulk, house types, import residents from Excel.

## Steps

1. Signed in to the empty site; 4-step setup checklist plus opening balances.
2. House types 1+1 ₺1.250,50 and 2+1 ₺1.750,75; adding 2+1 again at ₺900 refused.
3. A Blok 6 flats / 3 floors, B Blok 4 / 2; duplicate numbers refused on the form.
4. Downloaded both templates, checked an 8-row .xlsx (3 bad rows, 1 new flat), imported 5.
5. Accrued Eylül 2026 (5 flats; 6 ownerless listed as not charged).

## Result

Completed unaided. Charged ₺7.253,00 = 2 x ₺1.750,75 + 3 x ₺1.250,50, equal to the preview and the DB.
The period card then reads "5/-1 aktif daire".

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | all steps done |
| Numbers | 20/30 | money exact; flat count "5/-1" is wrong |
| Ledger | 15/15 | 5 liabilities = ₺7.253,00 |
| Console/network | 15/15 | only the deliberate 409 probes |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | checklist steps open the right forms |
| Efficiency | 4 | bulk forms; one block per form |
| Form and error prevention | 4 | duplicate type and unit refused; import check names each row |
| Money readability | 4 | preview matches posting |
| Feedback and states | 3 | "5/-1 aktif daire" (screens/J-MGR-01-1.jpg) |
| Copy and language | 3 | "Blok A içinde" for "A Blok"; "Tipsiz daire" twice in the preview |
| Accessibility and layout | 4 | phone home and dues fit; role chips are cut off |

## Since the previous run

Fixed: #2092 J1-1 ("₺1.750,75" in the duplicate message), #2084 C1-5 (never-billed dues screen says "Henüz tahakkuk yok").

## Findings

- Medium (fact): Eylül 2026 period card shows "Aktif daireler tahakkuk edildi · 5/-1 aktif daire · 6 boş daire tahakkuksuz · 6 daire atlandı" (11 flats).
- Low (judgment): import of new flat B Blok D:9 says "2+1 tipinde yeni bir daire eklenir (aylık aidat ₺1.250,50)" although 2+1 is ₺1.750,75 and the template has no type column.

## Suggestions

- Name the block as entered in refusals.

## Ambiguities

- "Owner and tenant on one flat" is refused because is_resident defaults to yes; the message says what to change. Treated as correct.

## Not covered

A file saved by Microsoft Excel; activation e-mail; second-site registration as platform admin.

![Negative flat count](screens/J-MGR-01-1.jpg)
