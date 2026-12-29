# J-MGR-07: title-deed transfer

**Execution 100/100 · Experience 68/100 · Quadrant: Works but painful**

Build a4fca20a · preset F8_CAPITAL · Turkish UI · 1280x800 and 375x812.

## Goal

A flat is sold: record the title-deed transfer and the change of ownership.

## Steps

1. Sakinler & Malikler > A Blok D:2 > İşlemler > Mülk Devri.
2. Read the sale statement, created the buyer, ticked seller-pays, submitted without a reason (refused), then with one; password step-up.
3. On 375x812 transferred D:4 with "new owner moves in".
4. Checked Düzeltmeler (approved the split there), Talepler > Satıcı öder talepleri and the dues list.

Clicks: about 12 per transfer.

## Result

Both transfers saved. D:2 statement ₺5.000,00 and D:4 statement ₺6.522,50 (₺1.522,50 + ₺5.000,00) match the database.
The split of November is ₺900,00 / ₺600,00 with a recalculated late fee of ₺13,50; open total ₺46.108,50 equals the sum of the rows. Ledger GREEN.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Statement and dues rows equal dues_liabilities |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | Only the expected 403 step-up |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Action is low in the workspace action list |
| Efficiency (UX-07) | 4 | One screen plus password |
| Form and error prevention (UX-05, UX-11) | 4 | Reason and buyer validated; date defaults to the site date |
| Money readability (UX-08) | 3 | Sale-month split amounts are not shown before confirming (screen 1) |
| Feedback and states (UX-09) | 4 | Success and error messages are clear |
| Copy and language (UX-10) | 3 | Card is Turkish with names, but turns English and nameless right after approval (screen 2) |
| Accessibility and layout | 4 | Fits 375 px |

## Since the previous run

- Fixed: correction card shows names, a Turkish reason and dd.MM.yyyy (#2086 E1-1) on load.
- Still broken: the same card, in the state right after "Onayla", shows "Daire: 4", shares without names, the English reason with ISO dates and "Bilinmeyen kullanıcı" until a fresh load.

## Findings

1. (Fact, Medium, regression of #2086) Card after approval loses names and language (screen 2).
2. (Fact, Low) Approved card lists internal debt ids "Yeni borç: 26, 27".

## Suggestions

- Show the sale-month split amounts in the statement before confirming.

## Ambiguities

- The requester approved the split alone ("Tek yönetici onayı"), while the transfer form says it is sent for a second approval and the seller-pays queue requires another manager. Decided: single-manager fallback by design; not filed.

## Screens

![D:4 sale statement at 375](screens/J-MGR-07-1.jpg)

![Card right after approval](screens/J-MGR-07-2.jpg)
