# J-MGR-07: title-deed transfer

**Execution 100/100 · Experience 68/100 · Quadrant: Works but painful**

Build 16f3ac15 · preset F8_CAPITAL · Turkish UI · 1280x800 and 375x812.

## Goal

A flat is sold: record the title-deed transfer and the change of ownership.

## Steps

1. Sakinler & Malikler > A Blok D:2 > İşlemler > Mülk Devri.
2. Read the sale statement, created the buyer, ticked seller-pays, submitted without a reason, then with one; password step-up.
3. On 375x812 transferred D:4 with "new owner moves in".
4. Checked Talepler > Satıcı öder talepleri, Düzeltmeler and the dues list.

Clicks: about 12 per transfer.

## Result

Both transfers saved. The D:2 statement (₺5.000,00 seller debt) and D:4 statement (₺6.522,50 = ₺1.522,50 + ₺5.000,00) match the database.
The accrued installment 1 stays with the seller: no capital correction request was filed. Ledger GREEN.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Statement equals dues_liabilities |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | Only the expected 403 step-up |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Action is well down the workspace action list |
| Efficiency (UX-07) | 4 | One screen plus password |
| Form and error prevention (UX-05, UX-11) | 4 | Reason and buyer validated; the date defaults to the site date |
| Money readability (UX-08) | 3 | Statement is clear; the sale-month split amounts are not shown before confirming |
| Feedback and states (UX-09) | 4 | Success toast is accurate; old error clears on step-up |
| Copy and language (UX-10) | 2 | "Kişi #4", "Kişi #11" and an English reason on the correction card (screen 2) |
| Accessibility and layout | 4 | Fits 375 px |

## Since the previous run

- Fixed: accrued installment no longer moved to the buyer (#1983); false closed-month toast (T2-02); stale error on step-up (T2-04); null-check console error (T2-05); transfer date default (T2-21); dues list names the former owner on D:4 (T2-22).
- Still broken: correction card shares show internal person ids and an English reason with an ISO date (T2-03, #2001).

## Findings

T2-03 (not fixed).

## Suggestions

- Show the sale-month split amounts (₺900,00 / ₺600,00) in the statement before confirming.

## Ambiguities

- The D:4 statement says existing debt stays with the seller, while "new owner moves in" sends a day split of November's operating charge for approval. Decided: the checkbox text announces the split, so not a new defect.

## Screens

![Transfer saved](screens/J-MGR-07-1.jpg)

![Correction card](screens/J-MGR-07-2.jpg)
