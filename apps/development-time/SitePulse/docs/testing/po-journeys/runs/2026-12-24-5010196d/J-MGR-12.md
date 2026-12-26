# J-MGR-12: find a person and act on their flat

**Execution 100/100 · Experience 64/100 · Quadrant: Works but painful**

24 December 2026 · build 5010196d · preset F5 · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Search a person, open their flat, see balances and act.

## Steps taken

1. Sakinler & Malikler > Kişiler > search 'deniz'.
2. Opened the person card, scrolled to Daireler.
3. Opened A Blok D:5 workspace and Daire Bilgileri.
4. Checked the list at 375px.

Click count: about 6 to see the balance

## Result

Person, flat and balance found; numbers match. No money action from the flat.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Found and opened |
| Numbers match | 30 / 30 | ₺4.797,50 matches the ledger; no double count |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN |
| Console and network | 15 / 15 | No errors |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 3 | Flat is at the bottom of the person card (screen 1) |
| Efficiency (UX-07) | 3 | About 6 clicks and scrolls to a balance |
| Form and error prevention (UX-05, UX-11) | 4 | Roles keep the person fixed |
| Money readability (UX-08) | 4 | Balances clear |
| Feedback and states (UX-09) | 4 | Smooth navigation |
| Copy and language (UX-10) | 4 | Clear Turkish |
| Accessibility and layout (UX-01..04, 12) | 3 | Actions need long scrolling |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Medium | fact | No flat or balance on rows and card; no collect or remind on the flat | #1805 |

## Verified from earlier runs

- #1644 fixed (no double counted balance)
- #1645 fixed (non-resident owner shown as responsible)
- #1661 fixed (Turkish reason in the person picker)

## Suggestions

- Flat chips and balance on each person row.
- Collect and remind buttons in the flat workspace.

## Ambiguities

- Ownerless vacant flat shows 'Sorumlu: Boş Daire'; a clearer 'Malik kayıtlı değil' may be intended.

## Screens

![People list without flats](screens/J-MGR-12-1.jpg)

![Flat workspace](screens/J-MGR-12-2.jpg)
