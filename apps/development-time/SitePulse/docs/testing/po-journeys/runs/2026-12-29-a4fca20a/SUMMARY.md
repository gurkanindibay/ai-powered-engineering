# Journey run 2026-12-29-a4fca20a

All 45 journeys on master `a4fca20a`, local stack with test data, six parallel testers. **Overall UX grade 81/100** (previous 79), mean execution 96/100 (previous 97). The scorecard is in the per-journey reports and `run.json`.

## Findings by category
Tracker: #2122.

## A. Access and sign-in
- #2108 (A1, High): privacy: a resident can read other owners' capital balances through the API
- #2109 (A2, Low): password equal to the account name is accepted when Turkish letters are typed as ASCII

## B. Year-end and money figures
- #2110 (B1, High): year-end figures omit late fee accrued before the first daily accrual row, and posted journal rows move date
- #2111 (B2, High): year statement shows an advance that was already refunded
- #2112 (B3, Medium): the same debt or rate reads differently on different screens

## C. Move-out and exit refunds
- #2113 (C1, High): a one-manager site cannot approve an exit refund
- #2114 (C2, Medium): a moved-out tenant loses all receipts and history, and a same-day move leaves the days on the owner

## D. Corrections and reassignment
- #2115 (D1, Medium): correction cards lose names, turn English after approval and show debt ids
- #2116 (D2, Medium): impossible credit notes and reassignments are accepted, then fail with a generic message

## E. Bank import
- #2117 (E1, Low): review cards ignore an earlier line of the batch, and a short bank reference is replaced

## F. Dues status, counts and accrual
- #2118 (F1, Medium): dues counts, import preview and empty accrual are wrong

## G. Dates
- #2119 (G1, Medium): device date on contractor payments, and ISO or truncated dates on screen

## H. Reports, packs and audit trail
- #2120 (H1, Low): year-end packs print internal tags, list flats out of order and omit advances; scheduler rows show unknown user

## I. Screen leftovers
- #2121 (I1, Low): auditor 403 on a journal receipt, stale banners, misleading placeholder and English word

## Closed issues from the last run
| Issue | Verdict | Follow-up |
|---|---|---|
| #2077 | fixed |  |
| #2078 | fixed |  |
| #2079 | partly fixed | #2118 (F1) |
| #2080 | fixed |  |
| #2081 | partly fixed | #2117 (E1) |
| #2082 | fixed |  |
| #2083 | fixed |  |
| #2084 | partly fixed | #2112 (B3) |
| #2085 | fixed |  |
| #2086 | partly fixed | #2115 (D1) |
| #2087 | fixed |  |
| #2088 | partly fixed | #2110 (B1), #2120 (H1) |
| #2089 | partly fixed | #2109 (A2) |
| #2090 | partly fixed | #2121 (I1) |
| #2091 | fixed |  |
| #2092 | fixed |  |
| #2093 | partly fixed | #2112 (B3) |
| #2094 | fixed |  |

## How to read this
- A High finding was checked against code only where its issue says so; the rest are tester observations on screen.
- Some testers set up state directly in their own test databases (clock tick, year status, a second manager); each journey report says where.
- Ambiguities are in [AMBIGUITIES.md](AMBIGUITIES.md).

## Not tested
Each line names what no journey in this run reached, or what one journey left to another.

### Not reached in this run
- J-MGR-01: platform-admin registration of a second site; an Excel-saved import file.
- #2083 (J-MGR-06): PDF downloads, delivery channels, approval of correction cards, capital reversal.
- #2086 E1-3: accountant accrual correction form (needs a closed month).
- #2091 I1-3: agreement date on the accountant invite and the decision date.
- #2091 I1-4: past-due warning on accrual when the device date differs.
- #2080 A4-5: no reachable screen for a departed tenant's advance movements.
- #2087 E2-1: Canlı Kasa screen; "Daire 3" style labels on screens outside the journeys that checked them.
- #2087 E2-4: resident statement with a locked period.
- #2088 F1-2: the original J-ACC-08 / J-MGR-12 sequence was not replayed.
- #2088 F1-4: the F10 preset data where the duplicate was first seen.
- #2089 G1-1: Google sign-in on the local stack (test stub only).
- J-RES: the real sandbox payment provider page (approved through HTTP).
- J-RES: opening the flat statement from an open month.

### Setup done outside the app
- J-AUD (preset F2): the `fiscal_years` row was inserted by SQL because the year-start job does not run in e2e mode.

### Left by one journey and covered by another
Sub-findings that one tester could not reach and another journey checked are reported in the verdict table above: #2082, #2083, #2086, #2087, #2088, #2090 and #2092.
