# Journey run 2026-12-31-0f52fa11

All 45 journeys on master `0f52fa11`, local stack with test data, six parallel testers.

| Measure | This run | Previous (`abfdfb10`) |
|---|---|---|
| UX grade (mean experience) | **82** | 81 |
| Execution (mean) | 98.8 | 99.7 |
| Ship-ready journeys | 44 of 45 (98%) | 43 of 45 (96%) |
| Journeys with experience below 80 | 16 | 19 |
| Filed issues | 1 Critical, 1 High, 3 Medium, 2 Low | 1 High, 3 Medium, 3 Low |
| Defect score | 54 | 78 |
| Quality index | **85** | 89 |

Below ship-ready: J-MGR-06 (execution 50, experience 54, #2254). The previous run did not approve that split, so the
defect is not necessarily new in this build.

Quality index = 30% UX grade + 30% execution + 20% ship-ready share + 20% defect score. Defect score = 100 minus
25 per Critical, 10 per High, 3 per Medium and 1 per Low filed issue (floor 0). Issues group several findings
(34 defects: 1 Critical, 1 High, 10 Medium, 22 Low); counted per finding the defect score would be 13 and the
index 76. Seven further notes were UX suggestions and are in the UX issues.

## Readiness for production: not ready

| Gate | Result |
|---|---|
| Must: no open Critical or High defect | **Fail** (#2254, #2255) |
| Must: money on screen matches, ledger checks hold | **Fail** (#2254; the integrity view stays empty, so it does not catch it) |
| Must: no data visible to the wrong role or site | No leak observed |
| Must: no journey blocked or untestable | Pass |
| Must: CI green on the build | **Fail** (#2267) |
| Target: execution at least 95 | Pass (98.8) |
| Target: UX grade at least 80 | Pass (82) |
| Target: at least 90% ship-ready, none below 60 experience | **Fail** (98% ship-ready, lowest 54) |

Not covered by journeys: load, penetration testing, backup and restore, monitoring, real e-mail, Google sign-in and card payments.

## Findings by category
Tracker: #2268.

- #2254 (A1, **Critical**): approving a move-out split gives the departed tenant's money to the new tenant
- #2255 (B1, **High**): after a sale the people directory shows the buyer the seller's debt
- #2256 (R1, Medium): items still open after #2219, #2221, #2226 and #2227 were closed
- #2257 (D1, Medium): an irreversible or half-saved action is not guarded
- #2258 (E1, Medium): money messages, statements, dates and reports are wrong or incomplete
- #2259 (F1, Low): internal codes and misleading wording on screen and in PDFs
- #2260 (G1, Low): small form, navigation, download and accessibility defects

## Ranked UX suggestions
Filed as:

- #2261 [UX7] show waiting work and put main actions where users look
- #2262 [UX8] make totals and amounts readable and traceable
- #2263 [UX9] preview, confirm and report what an action does
- #2264 [UX10] stop form mistakes before they are sent
- #2265 [UX11] use plain, consistent wording
- #2266 [UX12] improve phone layout and accessibility

| Rank | Change | Draft item | Journeys helped | Rubric points | Experience points (sum over journeys) |
|---|---|---|---|---|---|
| 1 | One counted waiting list per role home, approve in one tap | UX7-1 | 8: J-CHAIN-01, J-MGR-06, J-MGR-05, J-MGR-11, J-ACC-02, J-SAAS-02, J-ACC-05, J-AUD-01 | 10 | 36 |
| 2 | Chips, tabs and dates wrap or scroll at 375 px | UX12-1 | 7: J-MGR-03, J-MGR-07, J-MGR-08, J-MGR-10, J-MGR-12, J-ACC-06, J-ACC-07 | 7 | 25 |
| 3 | Reopen, correction and finance entries at the top of the closed month | UX7-2 | 4: J-ACC-04, J-ACC-07, J-AUD-03, J-AUD-06 | 6 | 21 |
| 4 | Home shortcuts for reminder, collection, projects and announcements | UX7-4 | 4: J-MGR-03, J-MGR-04, J-MGR-08, J-MGR-10 | 6 | 21 |
| 5 | Platform admin: totals that open to their parts | UX8-1 | 6: J-SAAS-01, J-SAAS-03, J-SAAS-05, J-SAAS-06, J-SAAS-04, J-SAAS-02 | 6 | 21 |
| 6 | Platform admin phone layout: results first, filters collapsed | UX12-2 | 6: J-SAAS-01, J-SAAS-02, J-SAAS-03, J-SAAS-05, J-SAAS-06, J-SAAS-04 | 6 | 21 |
| 7 | Correction and split approval shows before and after amounts | UX9-4 | 3: J-MGR-06, J-CHAIN-01, J-MGR-07 | 5 | 18 |
| 8 | Plain Turkish labels instead of internal or unclear terms | UX11-2 | 4: J-MGR-06, J-MGR-05, J-ACC-01, J-AUD-02 | 5 | 18 |
| 9 | Grouped, right-aligned figures on audit and closing screens | UX12-3 | 5: J-ACC-03, J-AUD-02, J-AUD-05, J-AUD-06, J-AUD-03 | 5 | 18 |
| 10 | Audit screens: late fee, month totals and labelled figures | UX8-2 | 4: J-AUD-01, J-AUD-02, J-AUD-03, J-AUD-05 | 5 | 18 |

**Journeys below 80 today: 16. With all ten done, 8 of them reach 80** (J-MGR-03 75 to 86, J-MGR-04 79 to 83, J-ACC-07 75 to 82, J-SAAS-05 79 to 86, J-AUD-02 79 to 93, J-AUD-05 79 to 86, J-AUD-06 79 to 90, J-CHAIN-01 75 to 86).

Still below 80: J-MGR-01 71 to 71, J-MGR-05 71 to 78, J-MGR-06 54 to 75, J-MGR-07 71 to 78, J-MGR-09 79 to 79, J-ACC-08 75 to 75, J-ACC-09 75 to 75, J-ACC-05 75 to 79.

With every item in all six drafts, 15 of 16 reach 80. These estimates exclude gains from fixing the separately filed defects.

Scores moved both ways: 19 journeys went up, 13 went down. Testers scored against the rubric anchors, so part of a
single point of movement is judgment.

## Closed issues from the last run
45 items from #2215-#2221 and #2225-#2227 were checked on screen: 39 fixed, 3 partial, 2 not fixed, 1 declined.
Not fully fixed: #2219 E1-1, #2221 G1-6, #2226 UX5-2 and UX5-5, #2227 UX6-7 (all in #2256). #2227 UX6-9 stays
declined (PR #2209).

## How to read this
- Checked against code or database: #2254 (reproduced twice, database rows), #2255 (code). The rest are tester
  observations on screen.
- Some testers set up state through the API or directly in their own test databases; each journey report says where.
- Tester 5's browser helper was briefly overwritten by tester 6, causing a few stray sign-in attempts against
  tester 6's stack. No result depends on them.
- Ledger points: tester 2 (J-MGR-07..12) did not run the ledger invariant script; those points rest on on-screen and
  database reconciliation. Read execution scores with that in mind when comparing testers.
- Ambiguities are in [AMBIGUITIES.md](AMBIGUITIES.md).

## Not tested

- Tester 1: J-MGR-01: Microsoft Excel saved file, activation e-mail, opening balances; J-MGR-02: WhatsApp hand-off, clipboard content; J-MGR-03: e-mail delivery; J-MGR-05: CSV bank format, MT940, bank feed, webhook, 'kiracı borcuna işle'; J-MGR-06: PDF downloads, e-mail/WhatsApp delivery
- Tester 2: J-MGR-08 audit CSV download (needs user permission); J-MGR-12 accountant-side view of the same debtors; Real e-mail delivery of reminders; Ledger invariant script was not run for any journey
- Tester 3: Desktop 1280x800 for resident screens: only home and statement were spot-checked; all resident journeys ran at 375x812; Dark theme; Sandbox provider page UI (approved by HTTP POST; the popup cannot be driven); Virtual IBAN / FAST payment path and 'Otomatik ödeme'; J-RES-06: repeat application while one is pending; J-RES-04 extra check: Dekontlar tile is not offered to the moved-out tenant home; receipts were checked on the past-unit statement only
- Tester 4: Probing data of a real second site (stack holds one site); Production scheduler loop (year start, auto-close retry); Reopen rejection and withdrawal; correction approval by a second person; Exit-advance and reassignment queues with waiting items (accountant home queue with a pending request); Mobile walk of the manager-side forms in J-ACC-04 and J-ACC-05
- Tester 5: J-AUD-05: 'Tum daireleri indir (PDF)' was not downloaded in this run.; J-AUD-02/05: the automatic year-end start job does not run in e2e mode; the fiscal year row was set to CLOSING by SQL.; J-SAAS and J-AUD: no screen-reader or full keyboard-only pass.
- Tester 6: Production scheduler loop (year start set in the test DB); Real bank workbook; Auditor finding, KVKK, credit note, virman, month reopen; Selin Yurt first password change
