# J-MGR-01: set up a new site on day one

**Execution 100/100 · Experience 68/100 · Quadrant: Works but painful**

29 December 2026 · build b94fac72 · preset F0 · Turkish UI · 1280x800 and 375x812.

## Goal

Blocks and units in bulk, house types, import residents from Excel.

## Steps

1. Signed in to the empty site; 4-step setup checklist plus opening balances.
2. House types 1+1 ₺1.250,50 and 2+1 ₺1.750,75; adding 2+1 again at ₺900 refused.
3. A Blok 6 flats / 3 floors, B Blok 4 / 2; duplicate numbers refused on the form.
4. Downloaded both templates, checked an 8-row .xlsx (3 bad rows, 1 new flat), imported 5.
5. Accrued Eylül 2026 (5 flats; 6 ownerless not charged). Phone home and dues.

## Result

Completed unaided. Charged ₺7.253,00 = 2 x ₺1.750,75 + 3 x ₺1.250,50, equal to the preview and the DB (5 liabilities).
The period card reads "5/5 aktif daire · 6 boş daire tahakkuksuz".

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | all steps done |
| Numbers | 30/30 | money and flat counts exact |
| Ledger | 15/15 | 5 liabilities = ₺7.253,00 |
| Console/network | 15/15 | only the deliberate 409 probes and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | checklist steps open the right forms |
| Efficiency | 4 | bulk forms; one block per form |
| Form and error prevention | 4 | duplicate type and unit refused; import check names each row |
| Money readability | 4 | preview matches posting |
| Feedback and states | 3 | success toast lists six English reasons (screens/J-MGR-01-1.jpg) |
| Copy and language | 3 | English toast text; "Blok A içinde" for "A Blok"; "Tipsiz daire" twice in the preview |
| Accessibility and layout | 4 | phone home and dues fit |

## Since the previous run

Fixed: #2118 F1-1 ("5/5 aktif daire"), F1-5 (the new-flat warning now says the ₺1.250,50 is flat-specific and the 2+1 type amount is ₺1.750,75; screens/J-MGR-01-2.jpg).

## Findings

- Medium (fact): the accrual toast says "6 daire atlandı: A Blok D:4: Unit 4 has no per-unit tariff and no house-type tariff; ..." in English with internal unit ids, after a preview that gave "no registered owner" as the reason.
- Low (fact): the import check row for the new flat is exposed to assistive technology as "6. satır, B Blok D:9, Efe Deneme, hata yok"; the new-flat warning is missing from the label.

## Ambiguities

- "Owner and tenant on one flat" is refused because is_resident defaults to yes. Treated as correct.

## Not covered

A file saved by Microsoft Excel; activation e-mail; second-site registration as platform admin; opening balances.

![Accrual result](screens/J-MGR-01-1.jpg)
![Import check](screens/J-MGR-01-2.jpg)
