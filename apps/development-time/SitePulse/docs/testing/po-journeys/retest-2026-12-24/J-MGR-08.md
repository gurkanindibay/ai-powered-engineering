# J-MGR-08: capital project, installments, contractor payment

**Execution 70/100 · Experience 46/100 · Quadrant: Rework**

24 December 2026 · build 5010196d · preset F8_CAPITAL · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Create/accrue installments, collect from owners, pay the contractor from the reserve.

## Steps taken

1. Demirbaş & Yatırım tab: plan, owners, payments.
2. Accrued installment 2 of the seeded project.
3. Collected ₺11.522,50 from A Blok D:4.
4. Paid ₺4.000,50 to the contractor; downloaded the audit CSV.
5. Created a ₺10.000,01 project in 3 installments and accrued the first.

Click count: about 3 to accrue, 8 to pay the contractor

## Result

Goal completed with recovery: collection from a month row and the default payer role both fail first. Reserve = collected - paid (11.250,00 - 4.000,50 = 7.249,50); ₺3.333,33 split as 7 x ₺476,19.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 20 / 40 | Collection needed two workarounds |
| Numbers match | 30 / 30 | Reserve, installments and owner table match the ledger |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN |
| Console and network | 5 / 15 | 400s on collection; console null-check errors |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 3 | Capital tab clear; no way to collect from it |
| Efficiency (UX-07) | 2 | Three tries to take an owner's capital payment |
| Form and error prevention (UX-05, UX-11) | 2 | Payer role defaults to tenant; generic refusal |
| Money readability (UX-08) | 4 | Figures and progress clear; raw '35000.00' in a toast |
| Feedback and states (UX-09) | 3 | Good refusal for overdrawing the reserve; stale banners |
| Copy and language (UX-10) | 3 | Turkish CSV; tab heavy with dues summary above |
| Accessibility and layout (UX-01..04, 12) | 3 | Capital content is several screens down |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | General collection defaults payer role to tenant | #1800 |
| Medium | fact | Raising a month-row amount fails with a generic error | #1761 (comment) |
| Low | fact | Capital screen points | #1801 |

## Verified from earlier runs

- #1657 fixed (owner table shows paid)
- #1658 fixed (rounding wording)
- #1659 fixed (Turkish CSV with owner lines)
- Contractor payment above the reserve refused

## Suggestions

- Add 'Tahsil et' on each owner row.
- Default payer role from the debts.
- Put the capital tab content above the dues summary.

## Ambiguities

- Should a contractor payment need a second approver or password? None is asked.
- Percent labels (33,34) beside equal ₺35.000,00 amounts on the seeded project may be seed data.

## Not covered

- Equal-split allocation and unequal land shares (all flats have share 1).

## Screens

![Tenant role on an owner-occupied flat](screens/J-MGR-08-1.jpg)

![Month-row amount raise: preview fails](screens/J-MGR-08-2.jpg)

![Contractor payment and reserve](screens/J-MGR-08-3.jpg)
