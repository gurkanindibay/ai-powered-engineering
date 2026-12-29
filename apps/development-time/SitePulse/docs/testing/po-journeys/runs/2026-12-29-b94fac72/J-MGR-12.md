# J-MGR-12: find a person and act on their flat

**Execution 100/100 · Experience 89/100 · Quadrant: Ship-ready**

Build b94fac72 · preset F5 (fresh) · 1280x800 and 375x812.

## Goal

Find a person and act on their unit from the people and unit directories.

## Steps

1. Sakinler & Malikler > Kişiler > search "deniz".
2. Deniz Arslan > A Blok D:5 > workspace.
3. Tahsilat Gir (inspected, not saved), then Hatırlat (sent).
4. People search on 375x812.
5. Extra checks: Finans Masası > Defter > Yevmiye kayıtları; accountant > Finans Masası > Tahsilat.

## Result

Found and acted. ₺4.797,50 = ₺1.675,00 + ₺1.600,00 + ₺1.522,50 on the list, person page, collection form and reminder confirmation. Late-fee journal rows are one per flat and month; late-fee income ₺617,50. Trial balance ₺49.867,50 both sides.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reminder sent |
| Numbers match | 30 / 30 | ₺4.797,50 everywhere |
| Ledger invariants | 15 / 15 | No automated check failed |
| Console and network | 15 / 15 | Only the dev-users 404 on the login page |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 5 | Flat and debt on the person row (screen 1) |
| Efficiency (UX-07) | 5 | Three clicks |
| Form and error prevention (UX-05, UX-11) | 4 | Collection preview lists all open months (screen 2) |
| Money readability (UX-08) | 5 | Month-by-month allocation |
| Feedback and states (UX-09) | 4 | Confirmation and toast |
| Copy and language (UX-10) | 4 | Occupancy badge reads "%71.4" instead of "%71,4" |
| Accessibility and layout | 5 | Rows readable on phone |

## Since the previous run

- Fixed: the accountant's overdue list shows the last reminder as 29.12.2026, not ISO (#2119 G1-2).
- Still open: none.

## Findings

(Fact, Low) The units directory shows "Doluluk: %71.4" with a decimal point.

## Suggestions

- Keep the search text when returning from a person.

## Ambiguities

- A reminder sent from the flat workspace is dated with the server date (29.12.2026), while a dunning run shows the site date (19.11.2026). Decided: simulated-clock limitation, not filed.

## Screens

![Search at 375](screens/J-MGR-12-1.jpg)

![Collection from the flat](screens/J-MGR-12-2.jpg)
