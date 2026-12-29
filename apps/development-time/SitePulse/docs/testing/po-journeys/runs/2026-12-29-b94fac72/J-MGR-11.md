# J-MGR-11: undo a wrong payment and reassign it

**Execution 100/100 · Experience 79/100 · Quadrant: Ship-ready**

Build b94fac72 · preset F5 · 1280x800 and 375x812.

## Goal

Cancel a payment recorded on the wrong flat and record it on the right one.

## Steps

1. Aidat Yönetimi > Daire Aidat Durumları (checked the chips), Tahsilat Gir on D:4 (wrong flat), ₺1.522,50.
2. Receipt > Ödeme aktarımı iste > D:2 > reason > Onaya gönder; password asked.
3. Recorded ₺1.000,00 from the tenant of D:5 and filed a second reassignment to D:2.
4. Queue as the manager: only "Reddet", with the note that another manager or an authorised accountant must approve.
5. Extra: D:6 title transfer with "Ödeme iadesi talep et" ₺1.250,00; checked Çıkış avans talepleri as the requester.
6. Signed out, signed in as the accountant > Siteyi aç > Finans Masası > Finans işlemleri: approved the refund (with a payment reference) and both reassignments (the second at 375x812).

## Result

Both reassignments and the refund were approved. D:4 reopened at ₺1.522,50, D:5 is back to ₺4.797,50, D:2 is 3.122,50 - 1.522,50 - 1.000,00 = ₺600,00, D:6 advance 0,00; open total ₺8.595,00.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reassignment completed |
| Numbers match | 30 / 30 | Screen and database balances equal the expected ones |
| Ledger invariants | 15 / 15 | No automated check failed |
| Console and network | 15 / 15 | Only the expected 403 step-up and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Request is on the receipt; the accountant has both queues under "Finans işlemleri" |
| Efficiency (UX-07) | 4 | One form and one approval |
| Form and error prevention (UX-05, UX-11) | 4 | Target debtor and open debt preselected (screen 1); no per-period preview |
| Money readability (UX-08) | 4 | Amounts and direction are clear |
| Feedback and states (UX-09) | 4 | No button that cannot work (screen 2) |
| Copy and language (UX-10) | 5 | Names and Turkish text |
| Accessibility and layout | 4 | No overlap at 375 or 1280 px |

## Since the previous run

- Fixed: the open-debt line no longer overlaps the field label (#2116 D2-3); "Borcu Kalmayan (3)" lists D:1, D:6 and D:7 (#2118 F1-4); the requester no longer gets "Onayla" on the refund and the accountant has the queue (#2113 C1-2, screens 2 and 3); the empty state no longer says "payout" (#2113 C1-3, #2121 I1-4).
- Still open: none of the old findings reproduced.

## Findings

None new.

## Suggestions

- Show on the approval card which periods the target will settle.
- Show on the source receipt that a reassignment is already pending.

## Ambiguities

- None.

## Screens

![Target flat and debtor at 375](screens/J-MGR-11-1.jpg)

![Refund queue as requester](screens/J-MGR-11-2.jpg)

![Refund queue as accountant](screens/J-MGR-11-3.jpg)
