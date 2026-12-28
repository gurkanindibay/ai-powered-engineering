# J-MGR-12: find a person and act on their flat

**Execution 100/100 · Experience 89/100 · Quadrant: Ship-ready**

Build 16f3ac15 · preset F5 (fresh) · 1280x800 and 375x812.

## Goal

Find a person and act on their unit from the people and unit directories.

## Steps

1. Sakinler & Malikler > Kişiler > search "deniz".
2. Deniz Arslan > A Blok D:5 > workspace.
3. Tahsilat Gir (inspected, not saved), then Hatırlat (sent).
4. People list and search on 375x812.

Clicks: 3 to the flat and its balance, 2 more to remind.

## Result

Found and acted. ₺4.797,50 = ₺1.675,00 + ₺1.600,00 + ₺1.522,50 on the row, collection form, confirmation and ledger; the flat collection now covers all open months. Ledger GREEN.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reminder sent |
| Numbers match | 30 / 30 | ₺4.797,50 everywhere |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | No errors |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 5 | Flats and debt on the row (screen 1) |
| Efficiency (UX-07) | 5 | Three clicks |
| Form and error prevention (UX-05, UX-11) | 4 | Collection prefills all open months (screen 2); an overpayment is still refused (J-MGR-08 finding) |
| Money readability (UX-08) | 5 | Month-by-month allocation |
| Feedback and states (UX-09) | 4 | Confirmation and toast |
| Copy and language (UX-10) | 4 | Clear |
| Accessibility and layout | 5 | Rows readable on phone |

## Since the previous run

- Fixed: flat collection covers all open months (T2-18); no "Daire / rol yok" on the accountant (T2-19).

## Findings

None new.

## Suggestions

- Keep the search text when returning from a person.

## Ambiguities

- Whether the owner (Can Öztürk) of a tenant-debt flat should show that debt on their row.

## Screens

![Search at 375](screens/J-MGR-12-1.jpg)

![Collection from the flat](screens/J-MGR-12-2.jpg)
