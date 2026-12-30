# J-MGR-11: undo a wrong payment and reassign it

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

Build abfdfb10 · preset F5 · 1280x800 and 375x812.

## Goal

Cancel a payment recorded on the wrong flat and record it on the right one.

## Steps

1. Aidat Yönetimi > Daire Aidat Durumları, Tahsilat Gir on D:4 (wrong flat), ₺1.522,50.
2. Receipt > Ödeme aktarımı iste > D:2 > reason > Onaya gönder; password asked. Tried a second request for the same receipt.
3. Recorded ₺1.000,00 from the tenant of D:5 and filed a second reassignment to D:2.
4. Queue as the manager: only "Reddet", with the note that someone else must approve.
5. D:6 title transfer with "Ödeme iadesi talep et" ₺1.250,00; checked Çıkış avans talepleri as the requester.
6. As the accountant > Siteyi aç > Finans Masası > Finans işlemleri: approved the refund (with a payment reference) and both reassignments (the second at 375x812).

## Result

Refund and both reassignments approved. D:4 reopened at ₺1.522,50, D:5 is back to ₺4.797,50, D:2 is 3.122,50 - 1.522,50 - 1.000,00 = ₺600,00; open total ₺8.595,00 in the database.
The second request for the same receipt was refused (409) with only "İşlem gerçekleştirilemedi. Bilgileri kontrol edip tekrar deneyin."

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reassignment completed |
| Numbers match | 30 / 30 | Database equals the expected balances |
| Ledger invariants | 15 / 15 | No inconsistency seen; no separate invariant script run |
| Console and network | 15 / 15 | Only the expected 403 step-up, the 409 duplicate refusal and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Request is on the receipt; the accountant has both queues under "Finans işlemleri" |
| Efficiency (UX-07) | 4 | One form and one approval |
| Form and error prevention (UX-05, UX-11) | 3 | Target debtor and open debt preselected (screen 1); the receipt still offers a second request and the refusal gives no reason |
| Money readability (UX-08) | 4 | Amounts and direction are clear; no per-period preview |
| Feedback and states (UX-09) | 4 | No button that cannot work in the queue (screen 2) |
| Copy and language (UX-10) | 4 | Generic refusal text |
| Accessibility and layout | 5 | No overlap at 375 or 1280 px |

## Since the previous run

- No regression seen.

## Findings

(Fact, Low) A second reassignment request for a receipt that already has one pending is refused with a generic message that does not say a request is pending.

## Suggestions

- Show on the source receipt that a reassignment is pending, and hide the request button.
- Show on the approval card which periods the target will settle.

## Ambiguities

- The title transfer of the owner-occupied D:6 offers "Avansı kiracı hesabına aktar" although the flat has no tenant. Decided: not filed, the option was not submitted.

## Screens

![Target flat and debtor](screens/J-MGR-11-1.jpg)

![Reassignment queue as requester](screens/J-MGR-11-2.jpg)
