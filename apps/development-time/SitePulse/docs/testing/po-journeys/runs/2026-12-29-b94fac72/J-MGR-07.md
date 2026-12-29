# J-MGR-07: title-deed transfer

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

Build b94fac72 · preset F8_CAPITAL · Turkish UI · 1280x800 and 375x812.

## Goal

A flat is sold: record the title-deed transfer and the change of ownership.

## Steps

1. Sakinler & Malikler > A Blok D:2 > İşlemler > Mülk Devri; created the buyer, submitted, password step-up.
2. On 375x812 transferred D:4 with "new owner moves in".
3. Finans Masası > Düzeltmeler > Onayla > confirm; checked the card right after approval.
4. D:6 with "seller pays" (refused without a reason, then accepted), then Talepler > Satıcı öder talepleri and the empty Çıkış avans talepleri queue.

## Result

All three transfers saved. D:2 statement ₺5.000,00 and D:4 statement ₺6.522,50 (₺1.522,50 + ₺5.000,00).
November on D:4 split into ₺900,00 (+₺13,50 late fee) and ₺600,00; period card ₺9.750,00 + ₺58,50 = ₺9.808,50, open ₺4.558,50. Ledger checks I1, I4, I6, I10, I11 pass.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Statement and dues rows equal dues_liabilities |
| Ledger invariants | 15 / 15 | No automated check failed |
| Console and network | 15 / 15 | Only the expected 403 step-up and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Action is low in the workspace action list |
| Efficiency (UX-07) | 4 | One screen plus password |
| Form and error prevention (UX-05, UX-11) | 4 | Seller-pays reason validated inline; date defaults to the site date |
| Money readability (UX-08) | 3 | Sale-month split amounts are not shown before confirming (screen 1) |
| Feedback and states (UX-09) | 4 | Success and error messages are clear |
| Copy and language (UX-10) | 4 | Approved card keeps names and Turkish text (screen 2) |
| Accessibility and layout | 4 | Fits 375 px |

## Since the previous run

- Fixed: the card right after approval keeps names, Turkish reason and dates (#2115 D1-1); no internal debt ids, "Yeni borç" names debtor and amount (#2115 D1-3).
- Still open: none.

## Findings

None new.

## Suggestions

- Show the sale-month split amounts in the statement before confirming.

## Ambiguities

- The requester approved the split alone ("Tek yönetici onayı"). Decided: single-manager fallback by design; not filed.

## Screens

![D:4 sale statement at 375](screens/J-MGR-07-1.jpg)

![Card right after approval](screens/J-MGR-07-2.jpg)
