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
- J-MGR-01: platform-admin second site registration; Excel-saved file
- #2083/J-MGR-06: PDF downloads, delivery channels, approving correction cards, capital reversal
- #2086 E1-3 accountant accrual correction form (needs a closed month)
- #2087 E2-3 signed audit report months, E2-4 resident statement at 375
- #2088 F1-1, F1-3, F1-5 (auditor/resident)
- #2091 agreement date on accountant invite, decision date
- #2082 A6-1, A6-2 (auditor/accountant/manager screens)
- #2083 B1-1, B1-3, B1-4 (manager capital screens)
- #2087 E2-1, E2-2, E2-3 (manager/accountant/auditor screens); resident statement with a LOCKED period
- #2092 J1-1..J1-4 (manager collection screens)
- Real sandbox-provider page interaction (approved by HTTP)
- Native Google sign-in (test stub only)
- #2086 E1-1 tenant/title change correction cards (J-MGR-06/07 flows, not mine)
- #2090 H1-1 original steps (tenant change, budget edit, import) not in my journeys
- #2088 F1-4 on the F10 preset where the duplicate was seen
- Flat statement entry from an open month
- #2089 G1-1: Google sign-in cannot be performed on the local stack
- #2087 E2-1: Canlı Kasa screen not opened
- #2088 F1-2: original J-ACC-08/J-MGR-12 sequence not replayed
- Year start and audited state: the fiscal_years row for F2 was inserted by SQL because the start job does not run in e2e mode
- A4-5: no reachable screen for a departed tenant's advance movements
- I1-4 accrual past-due warning with differing device date
- E2-1 'Daire 3' style labels on screens outside this journey
