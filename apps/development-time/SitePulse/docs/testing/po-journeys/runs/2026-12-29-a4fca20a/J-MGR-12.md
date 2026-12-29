# J-MGR-12: find a person and act on their flat

**Execution 100/100 · Experience 89/100 · Quadrant: Ship-ready**

Build a4fca20a · preset F5 (fresh) · 1280x800 and 375x812.

## Goal

Find a person and act on their unit from the people and unit directories.

## Steps

1. Sakinler & Malikler > Kişiler > search "deniz".
2. Deniz Arslan > A Blok D:5 > workspace.
3. Tahsilat Gir (inspected, not saved), then Hatırlat (sent).
4. People search on 375x812.
5. Extra check: Finans Masası > Defter > Yevmiye kayıtları, late-fee rows.

Clicks: 3 to the flat and its balance, 2 more to remind.

## Result

Found and acted. ₺4.797,50 = ₺1.675,00 + ₺1.600,00 + ₺1.522,50 on the list, person page, collection form and reminder confirmation. Late-fee journal has one row per flat and month (7 rows, ₺617,50). Ledger GREEN.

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
| Findability (UX-06) | 5 | Flat and debt on the person row (screen 1) |
| Efficiency (UX-07) | 5 | Three clicks |
| Form and error prevention (UX-05, UX-11) | 4 | Collection prefills all open months (screen 2) |
| Money readability (UX-08) | 5 | Month-by-month allocation |
| Feedback and states (UX-09) | 4 | Confirmation and toast |
| Copy and language (UX-10) | 4 | Clear |
| Accessibility and layout | 5 | Rows readable on phone |

## Since the previous run

- Fixed: the flat collection accepts an overpayment as advance (#2080 A4-1, checked in J-MGR-08); late fee no longer splits into two same-day journal rows (#2088 F1-2, on the seeded data).
- Still open: none.

## Findings

(Fact, Low, seen in follow-up check) The accountant's overdue list shows the last reminder as an ISO date (2026-12-29).

## Suggestions

- Keep the search text when returning from a person.

## Ambiguities

- Whether the owner (Can Öztürk) of a tenant-debt flat should show that debt on their row.

## Screens

![Search at 375](screens/J-MGR-12-1.jpg)

![Collection from the flat](screens/J-MGR-12-2.jpg)
