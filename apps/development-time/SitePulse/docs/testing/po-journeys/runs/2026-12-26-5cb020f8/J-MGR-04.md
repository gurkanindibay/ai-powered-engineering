# J-MGR-04: record late cash for a closed month

**Execution 90/100 · Experience 79/100 · Quadrant: Ship-ready**

26 December 2026 · build 5cb020f8 · preset F7 · 1280x800 and 375x812.

## Goal

A resident paid last month in cash today: record it without silently changing the closed month.

## Steps

1. Geciken > A Blok D:3 > Tahsilat Gir: closed-month card shown; saved ₺1.675,00 cash; receipt carries the note.
2. D:4: dated the cash 1 November with the picker; saved (fee ₺0,00).
3. D:5: dated it 30 September (closed): notice, button "Bugünün tarihiyle kaydet", receipt shows Valör 30.09.2026.
4. Typed ₺4.797,50 on D:5: clear excess message.

Clicks about 14 including probes.

## Result

Completed unaided. September snapshot unchanged (same hash before and after).

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | cash recorded |
| Numbers | 30/30 | ₺1.675,00 = ₺1.500,00 + ₺175,00; open ₺11.117,50 - ₺1.675,00 = ₺9.442,50 |
| Ledger | 15/15 | pm_ledger_health GREEN; snapshot unchanged |
| Console/network | 5/15 | 409 on preview when a closed-month date is picked (handled on screen) |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | action on the late row |
| Efficiency | 4 | amount, payer, channel pre-filled |
| Form and error prevention | 5 | closed-month card and value-date path (screens/J-MGR-04-1.jpg) |
| Money readability | 4 | allocation preview; amount field without thousands separator |
| Feedback and states | 4 | receipt states month and note |
| Copy and language | 4 | plain |
| Accessibility and layout | 4 | phone form fits |

## Since the previous run

Fixed: #1760 (closed-month notice before saving), #1761 (backdated cash saves; reason shown).

## Findings

T1-10 (Low).

## Ambiguities

- A payment with a value date in a closed month still charges the late fee up to today (₺22,50 on D:5). Treated as intended (booking date rules).
- The form defaults to the browser date while the preset clock is 19.11.2026; receipt shows 19.11. Test-clock artefact.

![Closed-month card](screens/J-MGR-04-1.jpg)
![Excess amount message](screens/J-MGR-04-2.jpg)
![Phone form](screens/J-MGR-04-3.jpg)
