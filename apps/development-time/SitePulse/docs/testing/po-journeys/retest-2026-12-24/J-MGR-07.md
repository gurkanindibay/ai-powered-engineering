# J-MGR-07: title-deed transfer

**Execution 95/100 · Experience 75/100 · Quadrant: Ship-ready**

24 December 2026 · build 5010196d · preset F8_CAPITAL · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Transfer the flat to a new owner; debt stays with the right party.

## Steps taken

1. A Blok 2 > İşlemler > Mülk Devri.
2. Read the sale statement, downloaded the CSV, created the buyer.
3. Ticked 'seller pays remaining installments'; validation asked for a reason.
4. Password step-up, saved.
5. Finans Masası > Talepler > Satıcı öder talepleri; tried to approve as the requester.

Click count: about 10

## Result

Saved: owner changed, tenant kept, ₺5.000,00 debt stayed with the seller, seller-pays request pending and visible in the queue.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Transfer saved with override request |
| Numbers match | 30 / 30 | Seller debt and future installments match the ledger |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN |
| Console and network | 10 / 15 | Expected 403 step-up and four-eyes refusals |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 4 | Action on the flat; queue under Finans Masası |
| Efficiency (UX-07) | 4 | One screen plus password |
| Form and error prevention (UX-05, UX-11) | 4 | Reason validated, step-up asked |
| Money readability (UX-08) | 5 | Statement shows debt, advance and future installments |
| Feedback and states (UX-09) | 4 | Clear refusals |
| Copy and language (UX-10) | 3 | English CSV; raw actor string |
| Accessibility and layout (UX-01..04, 12) | 4 | Readable |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Medium | fact | No transfer date; approval card lacks context; CSV in English | #1799 |

## Verified from earlier runs

- #1662 seller-pays queue opens and lists the request
- #1663 seller-pays override saves
- Sale clearance statement present
- Four-eyes rule enforced with a Turkish message

## Suggestions

- Add the registry date.
- Show seller, buyer and amounts on the approval card.

## Ambiguities

- Who is the second approver in a single-manager site? Not discoverable in the UI.

## Not covered

- Approval by a second manager.

## Screens

![Sale statement](screens/J-MGR-07-1.jpg)

![Approval card and four-eyes refusal](screens/J-MGR-07-2.jpg)
