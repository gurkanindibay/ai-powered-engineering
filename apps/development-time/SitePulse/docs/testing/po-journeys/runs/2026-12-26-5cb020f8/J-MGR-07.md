# J-MGR-07: title-deed transfer

**Execution 95/100 · Experience 64/100 · Quadrant: Works but painful**

Build 5cb020f8 · preset F8_CAPITAL · Turkish UI · 1280x800 and 375x812.

## Goal

A flat is sold: record the title-deed transfer and the change of ownership.

## Steps

1. Sakinler & Malikler > A Blok D:2 > İşlemler > Mülk Devri.
2. Read the sale statement, created the buyer, ticked seller-pays (reason asked), password step-up.
3. Checked Finans Masası > Talepler > Satıcı öder talepleri and > Düzeltmeler.
4. On 375x812 transferred D:4 with "new owner moves in".

Clicks: about 12 for the first transfer (21 with exploration).

## Result

Both transfers saved. Ownership history and seller exit balance (₺6.522,50 = ₺1.522,50 + ₺5.000,00) are correct; pm_ledger_health GREEN.
The follow-up correction requests contradict the sale statement (T2-01).

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Statement equals seed balances |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 10 / 15 | One null-check console error (T2-05); expected 403 step-up |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Action is well down the workspace action list |
| Efficiency (UX-07) | 4 | One screen plus password |
| Form and error prevention (UX-05, UX-11) | 4 | Reason and buyer validated, future dates blocked |
| Money readability (UX-08) | 3 | Statement says debt stays; requests move it (screens 1, 2) |
| Feedback and states (UX-09) | 3 | False "closed month" toast (T2-02); stale error on step-up |
| Copy and language (UX-10) | 3 | "Kişi #11" and English reason (screen 2) |
| Accessibility and layout | 4 | Fits 375 px; long success toast covers the lower screen |

## Since the previous run

- Fixed: transfer date field (#1799); seller-pays card shows names, amounts and reason, and no approve button for the requester (#1858); statement itemised; CSV download present (language not rechecked).
- Still broken: internal ids and English text on correction cards (#1859 family).

## Findings

T2-01, T2-02, T2-03, T2-04, T2-05, T2-21, T2-22.

## Suggestions

- List the charges that will move to the buyer in the statement, before confirming.

## Ambiguities

- An installment accrued on the sale day and due later: seller's or buyer's? Decided: the screen's promise ("stays with seller") is what the user was told, so the mismatch is a defect.
- The date field shows the browser's today (26.12.2026) but the server used its simulated today (19.11.2026) because the field was left at its default. Treated as a test-clock artefact, not a bug.

## Screens

![Sale statement](screens/J-MGR-07-1.jpg)

![Correction requests](screens/J-MGR-07-2.jpg)
