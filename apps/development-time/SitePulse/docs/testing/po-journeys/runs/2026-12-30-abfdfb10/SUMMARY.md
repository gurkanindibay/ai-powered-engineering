# Journey run 2026-12-30-abfdfb10

All 45 journeys on master `abfdfb10`, local stack with test data, six parallel testers.

The "Previous" column is `b12422c5`, the run whose findings were closed before this one. It ran after `b94fac72`, although
HISTORY.md, which orders same-day runs by build id, lists `b94fac72` next to this run.

| Measure | This run | Previous (`b12422c5`) |
|---|---|---|
| UX grade (mean experience) | **81** | 80 |
| Execution (mean) | 99.7 | 97.7 |
| Ship-ready journeys | 43 of 45 (96%) | 41 of 45 (91%) |
| Filed issues | 1 High, 3 Medium, 3 Low | 4 High, 3 Medium, 1 Low |
| Defect score | 78 | 50 |
| Quality index | **89** | 82 |

Below ship-ready: J-MGR-01 (experience 64) and J-CHAIN-01 (experience 68).

Quality index = 30% UX grade + 30% execution + 20% ship-ready share + 20% defect score. Defect score = 100 minus
25 per Critical, 10 per High, 3 per Medium and 1 per Low filed issue (floor 0). Issues group several findings
(20 findings in this run: 1 High, 5 Medium, 14 Low); counted per finding the defect score would be 61 and the index 86.

## Readiness for production: not ready

| Gate | Result |
|---|---|
| Must: no open Critical or High defect | **Fail** (#2215) |
| Must: money on screen matches, ledger checks hold | **Not met** (#2216 figures disagree between statements and packs) |
| Must: no data visible to the wrong role or site | No leak observed |
| Must: no journey blocked or untestable | Pass |
| Must: CI green on the build | Not met on `abfdfb10` (run cancelled); green on `97426e9d`, the next commit |
| Target: execution at least 95 | Pass (99.7) |
| Target: UX grade at least 80 | Pass (81) |
| Target: at least 90% ship-ready, none below 60 experience | Pass (96%, lowest 64) |

Not covered by journeys: load, penetration testing, backup and restore, monitoring, real e-mail, Google sign-in and card payments.

## Findings by category
Tracker: #2222.

- #2215 (A1, High): a moved-out tenant still cannot pay the debt for the past unit (#2173 item B1-2)
- #2216 (B1, Medium): period packs and year statements show figures that do not explain or match each other
- #2217 (C1, Medium): resident import says a 1.400,00 TL default due was applied when none was
- #2218 (D1, Medium): the join application of a manager-added tenant cannot be approved
- #2219 (E1, Low): previews and warnings leave out or misorder amounts and periods
- #2220 (F1, Low): raw codes in the year-end PDF and the sign-in error
- #2221 (G1, Low): forms keep stale errors, lose edits or give no way forward

## Closed issues from the last run
The 12 findings closed since `b12422c5` (#2172-#2179, #2184-#2186, #2203) were walked again. Not fully fixed:
#2173 B1-2 (#2215), #2172 A1-2 (partial, #2216) and #2177 F1-2 (partial, #2218). #2174 is fixed but left the old
import message behind (#2217). #2185 UX2-2 is unchanged by decision of PR #2209.

## How to read this
- A finding was checked against code only where its issue says so; the rest are tester observations on screen.
- Some testers set up state through the API or directly in their own test databases; each journey report says where.
- Ambiguities are in [AMBIGUITIES.md](AMBIGUITIES.md).

## Not tested

- Tester 1: J-MGR-01: Microsoft Excel-saved file, activation e-mail, opening balances; #2179 H1-1 (J-ACC-07), H1-4 (J-MGR-08/10), #2185 items 1 and 2 (J-ACC-09, J-ACC-07): outside tester 1 journeys; J-MGR-02: WhatsApp hand-off, clipboard content; J-MGR-03: e-mail delivery; J-MGR-05: CSV bank format, MT940, bank feed, webhook; J-MGR-06: PDF downloads, e-mail/WhatsApp, A-5 split approval
- Tester 2: J-MGR-08 audit CSV download (file downloads need the user's permission); #2179 H1-1, H1-2 (J-ACC-07/J-CHAIN-01 screens, not in tester 2 journeys); #2179 H1-3 (J-MGR-01, not in tester 2 journeys); #2184 item 4 (J-ACC-09, not in tester 2 journeys); Approval of the pending D:2 payment plan (needs a second manager)
- Tester 3: Dispute ('İtiraz et'), autopay and virman for a moved-out tenant; Desktop 1280x800 layout of resident screens; Linking Google from the profile (not offered); #2177 F1-2 via the invite on the tenant-change success screen
- Tester 4: #2176 E1-1 and E1-2, #2179 H1-2/H1-3/H1-4, #2184 items 1-3, #2185 item 3: on J-AUD/J-CHAIN/J-MGR screens, outside J-ACC-01..10; Existing foreign-site data in J-ACC-10 (the stack holds one site); 375 px for J-ACC-04 forms
- Tester 5: D1-2 server-side API validation of kotu@; clipboard behaviour (not applicable); 375 px check of J-AUD-04
- Tester 6: Production scheduler loop; Bank workbook file upload; Auditor finding; KVKK; D:3 credit note; Virman screens; Cancellation after year end without a state reload
