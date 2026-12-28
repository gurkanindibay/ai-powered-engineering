# J-MGR-11: undo a wrong payment and reassign it

**Execution 85/100 · Experience 75/100 · Quadrant: Ship-ready**

Build 16f3ac15 · preset F5 · 1280x800 and 375x812.

## Goal

Cancel a payment recorded on the wrong flat and record it on the right one.

## Steps

1. Aidat Yönetimi > Tahsilat Gir on D:4 (wrong flat), ₺1.522,50.
2. Receipt > Ödeme aktarımı iste > D:2 > reason > Onaya gönder; password asked, request saved.
3. Recorded ₺1.000,00 from the tenant of D:5 and filed a second reassignment to D:2 (payer defaulted to Kiracı · Selin Demir).
4. Queue as the manager: only "Reddet", with the note that another manager or an authorised accountant must approve.
5. Signed in as the accountant > Finans Masası > Finans işlemleri > Ödeme aktarım talepleri > Onayla (both, the second at 375x812).

## Result

Both reassignments were approved. D:5 is back to ₺4.797,50, D:2 tenant debt 3.122,50 - 1.000,00 = ₺2.122,50, D:4 reopened at ₺1.522,50.
The D:4 to D:2 transfer defaulted to "Kat Maliki", so ₺1.522,50 became an owner advance and the tenant's debt stayed.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reassignment completed |
| Numbers match | 15 / 30 | Totals are correct, but the first transfer did not pay the intended debt |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | Only the expected 403 step-up |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Request is on the receipt; the accountant finds the queue under "Finans işlemleri" |
| Efficiency (UX-07) | 4 | One form and one approval |
| Form and error prevention (UX-05, UX-11) | 3 | No preview of the debts the target will settle (screen 2) |
| Money readability (UX-08) | 4 | Amounts and direction are clear |
| Feedback and states (UX-09) | 4 | No button that cannot work (screen 1) |
| Copy and language (UX-10) | 5 | Names and Turkish text |
| Accessibility and layout | 4 | Readable at 375 px (screen 3) |

## Since the previous run

- Fixed: password prompt on request (#1976); accountant can approve and the requester gets no "Onayla" (#1977); requester shown by name (T2-16); Turkish dates on receipts (T2-17).
- Partly fixed: payer now follows the source receipt and fills the name (#1985), but not the target flat's debtor, and there is no debt preview.

## Findings

New: owner-paid receipt moved to a tenant-occupied flat defaults to the owner and leaves the tenant's debt open.

## Suggestions

- Show which open debts the target will settle before "Onaya gönder" and on the approval card.

## Ambiguities

- Owner-sourced money moved to a tenant-debt flat: follow the source role or the debtor? Decided: at least warn that no debt will be settled.

## Screens

![Queue as requester](screens/J-MGR-11-1.jpg)

![Target payer default](screens/J-MGR-11-2.jpg)

![Accountant approval at 375](screens/J-MGR-11-3.jpg)
