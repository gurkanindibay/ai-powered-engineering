# J-MGR-12: find a person and act on their flat

**Execution 100/100 · Experience 79/100 · Quadrant: Ship-ready**

Build 5cb020f8 · preset F5 (after J-MGR-10/11) · 1280x800 and 375x812.

## Goal

Find a person and act on their unit from the people and unit directories.

## Steps

1. Sakinler & Malikler > Kişiler > search "deniz".
2. Deniz Arslan > A Blok D:5 > workspace.
3. Tahsilat Gir (inspected, not saved), then Hatırlat (sent).
4. People list and search on 375x812.

Clicks: 3 to the flat and its balance, 2 more to remind.

## Result

Found and acted. ₺3.797,50 on the row, card, confirmation and ledger.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reminder sent |
| Numbers match | 30 / 30 | ₺3.797,50 everywhere |
| Ledger invariants | 15 / 15 | GREEN (checked after J-MGR-11) |
| Console and network | 15 / 15 | No errors |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 5 | Flats and debt on the row |
| Efficiency (UX-07) | 5 | Three clicks |
| Form and error prevention (UX-05, UX-11) | 3 | Flat collection defaults to one month (screen 2) |
| Money readability (UX-08) | 4 | Clear |
| Feedback and states (UX-09) | 4 | Confirmation and toast |
| Copy and language (UX-10) | 4 | "Daire / rol yok" on the accountant (screen 1) |
| Accessibility and layout | 4 | Rows readable on phone |

## Since the previous run

- Fixed: flat and balance on rows and card; collect and remind in the flat workspace (#1805); phone rows readable (#1833).

## Findings

T2-18, T2-19.

## Suggestions

- Let the flat's collect action cover all open months.

## Ambiguities

- Whether the owner (Can Öztürk) of a tenant-debt flat should show that debt on their row.

## Screens

![Search results](screens/J-MGR-12-1.jpg)

![Collection from the flat](screens/J-MGR-12-2.jpg)
