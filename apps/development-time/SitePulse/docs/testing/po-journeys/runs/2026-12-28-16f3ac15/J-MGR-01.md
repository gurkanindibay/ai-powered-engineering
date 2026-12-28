# J-MGR-01: set up a new site on day one

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

28 December 2026 · build 16f3ac15 · preset F0 · Turkish UI · 1280x800 and 375x812.

## Goal

Blocks and units in bulk, house types, import residents from Excel.

## Steps

1. Signed in to the empty site; a 4-step setup checklist (plus opening balances) is on the home screen.
2. Step 1: added house types 1+1 ₺1.250,50 and 2+1 ₺1.750,75; re-adding 2+1 at ₺900 was refused (409).
3. Step 2 opens the block form: A Blok 6 flats / 3 floors, B Blok 4 flats / 2 floors; duplicate number refused on the form.
4. Step 3: downloaded both templates, checked an 8-row .xlsx (two bad rows, one new flat), imported 6; "Kişilere dön" returned to the person list.
5. Step 4: accrued December 2026 (6 chargeable flats, 5 ownerless listed as not charged).
6. Extra: as platform admin registered a second site with city Ankara and searched for it.

## Result

Completed unaided. Charged ₺9.003,75 = 3 x ₺1.750,75 + 3 x ₺1.250,50, matching the preview exactly; ledger health GREEN.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | all steps done |
| Numbers | 30/30 | preview total = posted total |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | only the deliberate 409 probes and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | checklist steps open the right forms |
| Efficiency | 4 | bulk forms; one block per form |
| Form and error prevention | 4 | duplicate type and unit refused; import check excellent |
| Money readability | 4 | preview matches; refusal prints "₺1750.75" (screens/J-MGR-01-1.jpg) |
| Feedback and states | 4 | dues screen still reads "₺0 Borç — Güncel" before the first accrual (screens/J-MGR-01-2.jpg) |
| Copy and language | 3 | "₺1750.75", "Blok A içinde" for the block named "A Blok", English column names (screens/J-MGR-01-3.jpg) |
| Accessibility and layout | 4 | phone home and dues fit; role chips truncate |

## Since the previous run

Fixed: #1995 (duplicate house type refused), #1996 T6-01, T1-02, T1-03, T1-05, T1-04, #1997 (one setup list, "Kişilere dön"), #1741 on the home screen.

## Findings

- Low (fact): the dues screen of a never-billed site still shows "₺0 Borç — Güncel" (#1741, partial).
- Low (fact): duplicate house-type message formats the amount as "₺1750.75".

## Suggestions

- On the dues screen with no period, say nothing is billed yet instead of "Güncel".

## Ambiguities

- A new flat created by the import (B Blok D:9, floor 5 above the block's 2 floors) is accepted because the check lists it first.

## Not covered

- A file saved by Microsoft Excel itself; activation e-mail delivery.

![Duplicate house type refused](screens/J-MGR-01-1.jpg)
![Dues screen before the first accrual](screens/J-MGR-01-2.jpg)
![Import check](screens/J-MGR-01-3.jpg)
