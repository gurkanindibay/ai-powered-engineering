# J-MGR-11: undo a wrong payment and reassign it

**Execution 100/100 · Experience 82/100 · Quadrant: Ship-ready**

Build 0f52fa11 · preset F5 (after J-MGR-10) · 1280x800 and 375x812.

## Goal

Cancel a payment recorded on the wrong flat and record it on the right one.

## Steps

1. Aidat Yönetimi > Daire Aidat Durumları, Tahsilat Gir on D:4 (wrong flat), ₺1.522,50.
2. Receipt > Ödeme aktarımı iste > D:2 > reason > Dağılımı önizle (password asked) > Onaya gönder. Tried a second request for the same receipt.
3. Recorded ₺1.000,00 from the tenant of D:5 and filed a second reassignment to D:2.
4. As the accountant > Siteyi aç > İşlem bekleyen talepler > Ödeme aktarım talepleri: approved both (the second at 375x812).

## Result

Both reassignments approved. D:4 reopened at ₺1.522,50, D:5 back to ₺4.797,50, D:2 ₺3.122,50 - ₺1.522,50 - ₺1.000,00 = ₺600,00; open total ₺8.595,00.
Preview for the first: Ekim ₺1.500,00 (1.400,00 + late 100,00, ₺100,00 left), Kasım ₺22,50 late, advance ₺0,00.
The second request is refused inline: "Bu makbuz için bekleyen veya onaylanmış bir aktarım talebi zaten var."

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reassignment completed |
| Numbers match | 30 / 30 | Database equals the expected balances |
| Ledger invariants | 15 / 15 | No inconsistency seen; no separate invariant script run |
| Console and network | 15 / 15 | Only the expected 403 step-up, 409 duplicate and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason | To get 5 |
|---|---|---|---|
| Findability (UX-06) | 4 | Queues are at the top of the site screen, but the accountant home shows nothing waiting | Pending counts on the home site card and on the queue buttons |
| Efficiency (UX-07) | 4 | A read-only preview asks for the password and needs a reason first | Show the distribution as soon as target and debtor are chosen |
| Form and error prevention (UX-05, UX-11) | 4 | Clear refusal; the receipt still offers a second request | Show "Aktarım onay bekliyor" on the receipt and hide the button |
| Money readability (UX-08) | 4 | Per-period preview (screen 1); approval card and dialog have none | Show the same distribution to the approver |
| Feedback and states (UX-09) | 4 | Toasts; the source receipt keeps no pending state | Pending chip on the receipt |
| Copy and language (UX-10) | 5 | Specific Turkish refusal | |
| Accessibility and layout | 5 | No overlap at 375 or 1280 px | |

## Since the previous run

- Fixed (#2221 G1-3): the duplicate refusal says a request already exists (screen 2).
- Fixed (#2226 UX5-3): "Dağılımı önizle" shows the per-period distribution.
- Fixed (#2225 UX4-2): "İşlem bekleyen talepler" at the top of the accountant's site screen links both queues.

## Findings

(Judgment, Low) "Dağılımı önizle", which writes nothing, asks for password step-up and stays disabled until a reason is typed.

## Ambiguities

- The preview does not count other pending reassignments to the same debtor; it states it is informative. Not filed.

## Screens

![Per-period preview](screens/J-MGR-11-1.jpg)

![Duplicate request refusal](screens/J-MGR-11-2.jpg)
