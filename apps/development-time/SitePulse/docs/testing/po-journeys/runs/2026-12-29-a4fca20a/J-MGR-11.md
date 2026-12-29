# J-MGR-11: undo a wrong payment and reassign it

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

Build a4fca20a · preset F5 · 1280x800 and 375x812.

## Goal

Cancel a payment recorded on the wrong flat and record it on the right one.

## Steps

1. Aidat Yönetimi > Tahsilat Gir on D:4 (wrong flat), ₺1.522,50.
2. Receipt > Ödeme aktarımı iste > D:2 > reason > Onaya gönder; password asked.
3. Recorded ₺1.000,00 from the tenant of D:5 and filed a second reassignment to D:2.
4. Queue as the manager: only "Reddet", with the note that another manager or an authorised accountant must approve.
5. Signed in as the accountant > Siteyi aç > Finans Masası > Finans işlemleri > Ödeme aktarım talepleri > Onayla (both, the second at 375x812).

## Result

Both reassignments were approved. D:4 reopened at ₺1.522,50, D:5 is back to ₺4.797,50, D:2 tenant debt 3.122,50 - 1.522,50 - 1.000,00 = ₺600,00, no advance created; ledger GREEN.
The target now defaults to the tenant who owes (Kiracı · Selin Demir, open debt ₺3.122,50).

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reassignment completed |
| Numbers match | 30 / 30 | Database balances equal the expected ones |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | Only the expected 403 step-up |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Request is on the receipt; the accountant finds the queue under "Finans işlemleri" |
| Efficiency (UX-07) | 4 | One form and one approval |
| Form and error prevention (UX-05, UX-11) | 4 | Target debtor and open debt preselected; no per-period preview |
| Money readability (UX-08) | 4 | Amounts and direction are clear |
| Feedback and states (UX-09) | 4 | No button that cannot work (screen 2) |
| Copy and language (UX-10) | 5 | Names and Turkish text |
| Accessibility and layout | 3 | "Hedef borçlunun açık borcu" overlaps the payer name field label (screen 1) |

## Since the previous run

- Fixed: the target payer follows the target flat's debtor and shows the open debt (#2080 A4-2).
- Still open: none of the old findings reproduced.

## Findings

(Fact, Low) The open-debt line overlaps the "Hedef ödeyen adı" floating label.
(Fact, Low) Dues list: 'Borcu Kalmayan (2)' omits the vacant D:7 that its row marks BORÇ YOK (#2079).
(Fact, Medium, seen in follow-up check) The exit-advance queue offers Onayla to the requester and the accountant has no entry to that queue.
(Fact, Low) The same queue's empty state says "payout".

## Suggestions

- Show on the approval card which periods the target will settle.

## Ambiguities

- None.

## Screens

![Target flat and debtor](screens/J-MGR-11-1.jpg)

![Queue as requester](screens/J-MGR-11-2.jpg)

![Accountant approval at 375](screens/J-MGR-11-3.jpg)
