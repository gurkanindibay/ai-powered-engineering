# J-MGR-04: record late cash for a closed month

**Execution 95/100 · Experience 61/100 · Quadrant: Works but painful**

24 December 2026 · build 5010196d · preset F7 · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

A resident paid last month in cash today: record it without silently changing the closed month.

## Steps taken

1. Home shows Eyl 2026 KAPALI.
2. Aidat Yönetimi > Geciken > A Blok D:3 > Tahsilat Gir (general collection).
3. Saved ₺1.675,00 cash; read the receipt; checked the closed-month snapshot in the database.
4. A Blok D:4: backdated the cash to 1 November; preview and save refused.
5. Opened the form for D:5 on a 375px phone.

Click count: about 10

## Result

The payment was recorded correctly and the closed snapshot did not change. The form gave no closed-month notice; it appears only on the receipt. Backdated cash cannot be saved with the pre-filled amount and the reason is hidden.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Cash recorded unaided |
| Numbers match | 30 / 30 | ₺1.675,00 = ₺1.500,00 + ₺175,00 fee; open total 11.117,50 - 1.675,00 = 9.442,50 |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN; September snapshot byte-identical |
| Console and network | 10 / 15 | 400 on the backdated preview and save |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 4 | Collect button on the late row (j04 dues list) |
| Efficiency (UX-07) | 4 | Amount, payer and channel pre-filled |
| Form and error prevention (UX-05, UX-11) | 2 | No closed-month notice before saving; backdating loses the input (screens 1, 3) |
| Money readability (UX-08) | 4 | Preview shows the month and amount that will be paid |
| Feedback and states (UX-09) | 2 | Generic 'İşlem gerçekleştirilemedi' for a knowable reason |
| Copy and language (UX-10) | 4 | Plain Turkish; dropdowns have empty accessible names in the tree |
| Accessibility and layout (UX-01..04, 12) | 4 | Phone form fits (screen j04-m-form) |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | General collection settles a closed month with no notice before saving | #1760 |
| High | fact | Backdated collection fails with a generic error | #1761 |

## Verified from earlier runs

- #1647 fixed (blank payer becomes the registered owner)
- #1648 fixed (list and totals refresh after payment)
- #1653 only partly fixed (receipt and month-targeted form, not general collection)
- Closed-month snapshot unchanged

## Suggestions

- Show the closed-month card whenever any allocated debt belongs to a closed month.
- Recalculate the pre-filled amount from the chosen date.
- Keep the form open with the server's reason on refusal.

## Ambiguities

- The date field defaults to the browser date (2026-12-24) while the server clock is 2026-11-19, and the receipt shows 19.11.2026. I treated this as a simulated-clock artefact.

## Screens

![No closed-month notice on the form](screens/J-MGR-04-1.jpg)

![Receipt carries the note afterwards](screens/J-MGR-04-2.jpg)

![Generic refusal after backdating](screens/J-MGR-04-3.jpg)
