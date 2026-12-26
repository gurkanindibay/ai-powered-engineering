# J-MGR-01: set up a new site on day one

**Execution 75/100 · Experience 50/100 · Quadrant: Rework**

24 December 2026 · build 5010196d · preset F0 · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Set up blocks and units in bulk, house types, and import residents from Excel.

## Steps taken

1. Signed in to the empty F0 site (home shows ₺0 and no setup guidance).
2. Konut Tipleri & Tarifeler: added 2+1 at ₺1.250,75 and 3+1 at ₺1.500,50.
3. Sakinler & Malikler > ⋮ > Blok & Daire Ekle: tried a conflicting amount, then created blocks A and B with 6 flats each.
4. Kişiler > İçe aktar: downloaded the Excel template, checked 12 rows (including bad ones), imported 9.
5. Assigned a new person to B-3 (refused, no e-mail).
6. Aidat Yönetimi: accrued December 2026 for all flats.
7. Looked at the flat list on a 375px phone.

Click count: about 60 including validation probes

## Result

Completed unaided. Bulk blocks, tariffs, Excel import and the first accrual work together now. Totals are exact (₺17.858,00), but four ownerless flats are charged with no debtor.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | All day-one steps done without outside help |
| Numbers match | 30 / 30 | Tariffs exact; accrual ₺17.858,00 = 7×1.250,75 + 6×1.500,50 + 99,75 override |
| Ledger invariants | 0 / 15 | pm_ledger_health RED: I6 failed (4 charges without a debtor) |
| Console and network | 5 / 15 | One 400 on flat assignment; no 5xx |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 3 | Bulk add is under the ⋮ menu; import button under the Kişiler tab (residents screen tree) |
| Efficiency (UX-07) | 3 | One block and one house type at a time; type name retyped by hand |
| Form and error prevention (UX-05, UX-11) | 2 | Conflict error hidden below the fold; person saved without e-mail then refused |
| Money readability (UX-08) | 3 | Accrual preview has no total and ignores the override |
| Feedback and states (UX-09) | 3 | Good summaries; a refused save looks like nothing happened |
| Copy and language (UX-10) | 3 | English column names, four flat label formats, %46.2 |
| Accessibility and layout (UX-01..04, 12) | 4 | Phone layout fits; person picker labels are English |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | Accrual charges ownerless vacant flats | #1712 |
| Medium | fact | Excel import corrupts XML-encoded Turkish characters | #1713 |
| Medium | fact | Person saved without e-mail is refused on assignment | #1714 |
| Medium | fact | Block form conflict message hidden below the fold | #1715 |
| Low | judgment | Day-one polish: checklist, flat labels, preview total, import notice, English labels, dot decimals | #1716 |
| Low | fact | Still open: import requires phone (and now e-mail) that the person form does not; flat 99 creates a new flat | #1688 (open) |

## Verified from earlier runs

- #1485 fixed (import accepts existing flats)
- #1486 fixed (house type preselected from the flat)
- #1687 fixed (list fresh after import)
- #1685 fixed (block "A" matched A Blok, no empty block)
- #1690 fixed (accrual works on a new site without restart)
- #1645 fixed (vacant owned flat shows its owner)

## Suggestions

- Show a day-one checklist on the empty home with a direct 'Blok & Daire Ekle' button.
- Make Konut tipi a picker in the block form.
- Show the total and the flats without an owner before accrual.
- Say on the import page that activation links will be sent.

## Ambiguities

- Should an ownerless flat be charged at all? I judged no (or only after a warning).
- Should import require e-mail and phone? The person form requires neither.

## Not covered

- Real Excel-saved files (UTF-8 shared strings) were simulated by rewriting the references, not produced by Microsoft Excel.
- Activation e-mail delivery (log-only sender).

## Screens

![Block form after a refused save: no visible message](screens/J-MGR-01-1.jpg)

![Import check with corrupted Turkish characters](screens/J-MGR-01-2.jpg)

![Accrual result: 13 of 13 flats charged](screens/J-MGR-01-3.jpg)
