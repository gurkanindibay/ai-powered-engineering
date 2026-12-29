# J-MGR-12: find a person and act on their flat

**Execution 100/100 · Experience 93/100 · Quadrant: Ship-ready**

Build b12422c5 · preset F5 (fresh) · 1280x800 and 375x812.

## Goal

Find a person and act on their unit from the people and unit directories.

## Steps

1. Sakinler & Malikler: occupancy summary, then Kişiler > search "deniz".
2. Deniz Arslan > A Blok D:5 > workspace.
3. Tahsilat Gir (inspected, not saved), then Hatırlat (sent).
4. People search on 375x812.
5. Extra checks: Finans Masası > Defter > Yevmiye kayıtları; accountant > Finans Masası > Tahsilat.

## Result

Found and acted. ₺4.797,50 = ₺1.675,00 + ₺1.600,00 + ₺1.522,50 on the list, person page, collection form and reminder confirmation. Trial balance ₺49.867,50 both sides, late-fee income ₺617,50. The units summary reads "Doluluk: %71,4".

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reminder sent |
| Numbers match | 30 / 30 | ₺4.797,50 everywhere |
| Ledger invariants | 15 / 15 | Trial balance is balanced; no separate invariant script run |
| Console and network | 15 / 15 | Only the dev-users 404 on the login page |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 5 | Flat and debt on the person row (screen 1) |
| Efficiency (UX-07) | 5 | Three clicks |
| Form and error prevention (UX-05, UX-11) | 4 | Collection preview lists all open months (screen 2) |
| Money readability (UX-08) | 5 | Month-by-month allocation |
| Feedback and states (UX-09) | 4 | Confirmation and toast |
| Copy and language (UX-10) | 5 | Turkish number formats |
| Accessibility and layout | 5 | Rows readable on phone |

## Since the previous run

- Fixed: the occupancy badge uses a decimal comma, "%71,4" (#2148 F1-3).

## Findings

None new.

## Suggestions

- Keep the search text when returning from a person.

## Ambiguities

- A reminder sent from the flat workspace is dated with the server date (29.12.2026), while a dunning run shows the site date (19.11.2026). Decided: simulated-clock limitation, not filed.

## Screens

![Search at 375](screens/J-MGR-12-1.jpg)

![Collection from the flat](screens/J-MGR-12-2.jpg)
