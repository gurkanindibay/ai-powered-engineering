# J-MGR-07: title-deed transfer

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

Build abfdfb10 · preset F8_CAPITAL · Turkish UI · 1280x800 and 375x812.

## Goal

A flat is sold: record the title-deed transfer and the change of ownership.

## Steps

1. Sakinler & Malikler > A Blok D:2 > İşlemler > Mülk Devri; created the buyer, submitted, password step-up.
2. On 375x812 transferred D:4 with "new owner moves in", reading the split preview before confirming.
3. D:6 with "seller pays" (refused without a reason, then accepted).
4. Finans Masası > Düzeltmeler > Onayla > confirm; Talepler > Satıcı öder talepleri and Çıkış avans talepleri.
5. Aidat Yönetimi, checked against dues_liabilities.

## Result

All three transfers saved. Sale statements: D:2 ₺5.000,00; D:4 ₺6.522,50 (₺1.522,50 + ₺5.000,00); D:6 ₺5.000,00 with advance ₺1.250,00.
The D:4 form previewed seller 18 days ₺900,00 and buyer 12 days ₺600,00 (total ₺1.500,00). After approval: ₺900,00 (+₺13,50 late fee) and ₺600,00; period card ₺9.750,00 + ₺58,50 = ₺9.808,50, open ₺4.558,50.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Screen equals dues_liabilities |
| Ledger invariants | 15 / 15 | No inconsistency seen; no separate invariant script run |
| Console and network | 15 / 15 | Only the expected 403 step-up and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Action is low in the flat workspace list |
| Efficiency (UX-07) | 4 | One screen plus password |
| Form and error prevention (UX-05, UX-11) | 4 | Seller-pays reason is enforced; date defaults to the site date |
| Money readability (UX-08) | 4 | Split shown before confirming (screen 1); the seller's late fee is left out |
| Feedback and states (UX-09) | 4 | Approved card states the cancelled late fee and new debts (screen 2) |
| Copy and language (UX-10) | 4 | Names and Turkish text |
| Accessibility and layout | 4 | Fits 375 px; the confirm button label wraps to two lines |

## Since the previous run

- Fixed: the sale-month split amounts are shown on the transfer form (#2184 item 1).

## Findings

(Judgment, Low) The split preview shows the seller's principal ₺900,00 only; after approval the seller owes ₺913,50 (₺13,50 late fee) and the approved card lists "Yeni borç ... ₺900,00" next to "İptal gecikme: ₺22,50".

## Suggestions

- State the late fee that stays with the seller in the split preview.

## Ambiguities

- The requester approved the split alone ("Tek yönetici onayı"). Decided: single-manager fallback by design.

## Screens

![Split preview on the transfer form at 375](screens/J-MGR-07-1.jpg)

![Approved split card](screens/J-MGR-07-2.jpg)
