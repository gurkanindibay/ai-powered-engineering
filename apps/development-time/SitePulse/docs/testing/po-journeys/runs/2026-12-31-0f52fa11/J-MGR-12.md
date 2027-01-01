# J-MGR-12: find a person and act on their flat

**Execution 100/100 · Experience 86/100 · Quadrant: Ship-ready**

Build 0f52fa11 · preset F5 (fresh) · 1280x800 and 375x812.

## Goal

Find a person and act on their unit from the people and unit directories.

## Steps

1. Sakinler & Malikler > Kişiler > search "deniz" and "can", at 1280 and 375.
2. Deniz Arslan > A Blok D:5 > workspace.
3. Tahsilat Gir (₺4.797,50 preview, not saved), then Hatırlat (sent).
4. Returned from a person to check the search.
5. Extra check: Finans Masası > Defter.

## Result

Found and acted. ₺4.797,50 = ₺1.675,00 + ₺1.600,00 + ₺1.522,50 on the list, person page, collection form and reminder confirmation. Trial balance ₺49.867,50 both sides, late-fee income ₺617,50.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reminder sent |
| Numbers match | 30 / 30 | ₺4.797,50 everywhere it is shown |
| Ledger invariants | 15 / 15 | Trial balance is balanced; no separate invariant script run |
| Console and network | 15 / 15 | No unexpected errors seen |

## Experience score

| Dimension | 1-5 | Reason | To get 5 |
|---|---|---|---|
| Findability (UX-06) | 5 | Flat and debt on the person row (screen 1) | |
| Efficiency (UX-07) | 5 | Three clicks | |
| Form and error prevention (UX-05, UX-11) | 4 | The rare, irreversible "Mülk Devri" is now the first action, above the daily ones (screen 2) | Daily actions first; sale lower or visually separated |
| Money readability (UX-08) | 4 | The flat workspace shows no debt figure beside Tahsilat Gir and Hatırlat (screen 2) | Show the open debt on the workspace header |
| Feedback and states (UX-09) | 4 | Toast; the workspace keeps no trace of the reminder | "Son hatırlatma" date on the workspace |
| Copy and language (UX-10) | 5 | Turkish number formats | |
| Accessibility and layout | 4 | Party tabs truncate both names at 375 px | Wrap or shorten the tab labels |

## Since the previous run

- The search is still kept after returning from a person.
- "Mülk Devri" moved to the top of the workspace (#2225 UX4-4), above the daily actions of this journey.

## Findings

(Judgment, Low) The flat workspace offers Tahsilat Gir and Hatırlat without showing how much the flat owes.

## Ambiguities

- "Geri" on a workspace opened from a person card returns to the flat list, not the person. Decided: not filed.
- A reminder sent from the flat workspace is dated with the server date. Decided: simulated-clock limitation.

## Screens

![Search at 375](screens/J-MGR-12-1.jpg)

![Workspace with the reminder toast](screens/J-MGR-12-2.jpg)
