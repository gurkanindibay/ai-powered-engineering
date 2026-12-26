# J-MGR-01: set up a new site on day one

**Execution 100/100 · Experience 61/100 · Quadrant: Works but painful**

26 December 2026 · build 5cb020f8 · preset F0 · Turkish UI · 1280x800 and 375x812.

## Goal

Blocks and units in bulk, house types, import residents from Excel.

## Steps

1. Signed in to the empty site; a 4-step setup checklist is on the home screen.
2. Step 1: added house types 1+1 ₺1.250,50 and 2+1 (₺1.750,75, then re-added at ₺900,00 as a probe).
3. Step 2 (opens residents; ⋮ > Blok & Daire Ekle): A Blok 6 flats, B Blok 4 flats; probed a duplicate number (clear refusal).
4. Step 3: downloaded both templates, checked an 8-row .xlsx (two bad rows, one new flat), imported 6.
5. Step 4: accrued December 2026.

Clicks: 65 including probes.

## Result

Completed unaided. ₺6.101,00 charged to the 6 flats with a person, as expected from the tariffs; ledger health GREEN.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | all steps done |
| Numbers | 30/30 | tariffs and period total exact (the preview estimate is wrong, T1-03) |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | only the deliberate 409 probe and known 404s |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 3 | checklist step 2 lands on the residents list (T1-05) |
| Efficiency | 4 | checklist and bulk forms; one block per form |
| Form and error prevention | 3 | duplicate type name silently replaces the tariff (screens/J-MGR-01-2.jpg) |
| Money readability | 3 | preview total ₺11.652,50 vs charged ₺6.101,00 |
| Feedback and states | 3 | stale flat list after import (screens/J-MGR-01-1.jpg); import check itself is excellent |
| Copy and language | 4 | English column names in the template |
| Accessibility and layout | 4 | phone home and residents fit; role chips truncate |

## Since the previous run

Fixed: #1712 (ownerless flats no longer charged), #1713 (encoded Turkish characters read correctly), #1714 not retested, #1715 (conflict message visible), #1716 (checklist, import notice, house-type picker), #1688 (phone optional), #1817 (owner of two flats imports), #1816 (land-share warning shown).

## Findings

T1-01, T1-02, T1-03, T1-04, T1-05, T1-06.

## Suggestions

- Refuse a duplicate house-type name and point to Edit.
- Preview the chargeable flats and their total only.
- Let checklist step 2 open the block form.

## Ambiguities

- A new flat created by the import (B Blok D:9) is accepted because the check warns about it first.

## Not covered

- A file saved by Microsoft Excel itself; activation e-mail delivery.

![Accrual form after import](screens/J-MGR-01-1.jpg)
![House types after the duplicate add](screens/J-MGR-01-2.jpg)
![Import check](screens/J-MGR-01-3.jpg)
