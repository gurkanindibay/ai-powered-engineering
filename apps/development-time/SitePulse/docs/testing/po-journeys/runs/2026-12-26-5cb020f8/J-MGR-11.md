# J-MGR-11: undo a wrong payment and reassign it

**Execution 75/100 · Experience 61/100 · Quadrant: Rework**

Build 5cb020f8 · preset F5 · 1280x800 and 375x812.

## Goal

Cancel a payment recorded on the wrong flat and record it on the right one.

## Steps

1. Aidat Yönetimi > Tahsilat Gir on D:4 (wrong flat), ₺1.522,50.
2. Receipt > Ödeme aktarımı iste > D:2 > Onaya gönder: refused (password needed, none asked).
3. Receipt > İptal / iade > reason > password: (redacted) (IAD-2026-000001).
4. Tahsilat Gir on D:2, ₺1.522,50 (payer role defaulted to Kiracı).
5. Canlı Kasa and the cancelled receipt.
6. Extra: recorded ₺1.000,00 on D:5, filed a reassignment inside the 5-minute password window, tried to approve it.

Clicks: about 10 to cancel and re-record.

## Result

Goal reached by cancel and re-record. The dedicated reassignment could not be completed.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 20 / 40 | With recovery |
| Numbers match | 30 / 30 | D:4 reopened, D:2 November paid; total ₺8.595,00 matches |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 10 / 15 | 403 and 409 on the reassignment |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 5 | Both actions are on the receipt |
| Efficiency (UX-07) | 3 | Failed reassignment, then cancel and re-record |
| Form and error prevention (UX-05, UX-11) | 2 | Wrong default payer; request form has no password step (screen 1) |
| Money readability (UX-08) | 5 | Cancelled struck through, reversal negative (screen 3) |
| Feedback and states (UX-09) | 2 | Generic refusal on approval (screen 2) |
| Copy and language (UX-10) | 3 | "Talep eden: 18", mixed dates |
| Accessibility and layout | 4 | Readable at 375 px |

## Since the previous run

- Fixed: cancelled receipt is marked and has no cancel button, reversal shown as money out (#1804); collection from a flat defaults the tenant (#1800); a reassignment screen now exists (#1860).
- Broken: that new screen cannot complete the job (T2-13 to T2-16).

## Findings

T2-13, T2-14, T2-15, T2-16, T2-17.

## Suggestions

- Offer "move to another flat" as one step with a preview of both flats after the move.

## Ambiguities

- Should an accountant be a valid second approver for reassignments? Decided: a request nobody can approve is a defect.

## Screens

![Request refused](screens/J-MGR-11-1.jpg)

![Approval refused](screens/J-MGR-11-2.jpg)

![Cancelled and reversal entries](screens/J-MGR-11-3.jpg)
