# J-MGR-07: title-deed transfer

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

Build 0f52fa11 · preset F8_CAPITAL · Turkish UI · 1280x800 and 375x812.

## Goal

A flat is sold: record the title-deed transfer and the change of ownership.

## Steps

1. Sakinler & Malikler > A Blok D:2 > İşlemler > Mülk Devri; empty submit, created the buyer, submitted, password step-up.
2. On 375x812 transferred D:4 with "new owner moves in", reading the split preview before confirming.
3. D:6 with "seller pays" (refused without a reason, then accepted).
4. Finans Masası > Düzeltmeler > Onayla > confirm; Talepler > Satıcı öder talepleri.
5. Sakinler > Kişiler and Aidat Yönetimi, checked against dues_liabilities.

## Result

All three transfers saved. Sale statements: D:2 ₺5.000,00; D:6 ₺5.000,00 with advance ₺1.250,00.
The D:4 form previews seller ₺900,00 + ₺13,50 late fee = ₺913,50 and buyer ₺600,00 (total ₺1.500,00). After approval the database holds 900,00 + 13,50 and 600,00; Aidat Yönetimi shows D:4 ₺6.513,50.
The people directory and person cards show the whole unit debt for the buyer (Mert Koç ₺6.513,50, owes ₺600,00) and nothing for the seller (owes ₺10.913,50 on D:2 and D:4).

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Transfer, split and dues screens equal dues_liabilities (person card issue scored under money readability) |
| Ledger invariants | 15 / 15 | No inconsistency seen; no separate invariant script run |
| Console and network | 15 / 15 | Only the expected 403 step-up and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason | To get 5 |
|---|---|---|---|
| Findability (UX-06) | 5 | "Mülk Devri" is the first action of the flat workspace, also at 375 | |
| Efficiency (UX-07) | 4 | One screen plus password; the split approval is a separate trip to Düzeltmeler with no link | Link "Onaya git" on the transfer confirmation |
| Form and error prevention (UX-05, UX-11) | 3 | Missing buyer or reason is told only by a toast after submit; with the password recently verified, "Devri Onayla" transfers at once | Inline field errors and a summary confirmation (flat, seller, buyer, date) before every transfer |
| Money readability (UX-08) | 3 | Person card puts the seller's debt on the buyer (screen 2); approval dialog shows no amounts | Show each person only their own debt; repeat ₺913,50 / ₺600,00 on the approval dialog and approved card |
| Feedback and states (UX-09) | 4 | D:6 toast is clear; the approved card gives principals only | Approved card states what each owner now owes including late fee |
| Copy and language (UX-10) | 4 | D:6 offers "Avansı kiracı hesabına aktar" with no tenant | Hide the tenant option on a flat without a tenant |
| Accessibility and layout | 4 | Fits 375 px, confirm label on one line; party tabs truncate the names | Party tabs that show the full name |

## Since the previous run

- Fixed (#2219 E1-2): the split preview states the late fee the seller keeps (screen 1).
- Fixed (#2227 UX6-6): "Devri Onayla" is one line at 375 px.
- Fixed (#2225 UX4-4): the transfer action is at the top of the flat workspace.

## Findings

1. (Fact, High) After a sale the people directory and person card show the buyer the seller's debt ("Borç ₺6.513,50" / "Bakiye borcu"), and the former owner shows no debt although ₺10.913,50 is still theirs (screen 2, taken before the split approval: ₺6.522,50).
2. (Judgment, Medium) Ownership transfer runs on one tap with no confirmation when the password was verified shortly before.

## Ambiguities

- The requester approved the split alone ("Tek yönetici onayı"). Decided: single-manager fallback by design.
- The tenant-advance option on a flat with no tenant was not submitted.

## Screens

![Split preview with the seller's late fee at 375](screens/J-MGR-07-1.jpg)

![Buyer's person card carrying the seller's debt](screens/J-MGR-07-2.jpg)
