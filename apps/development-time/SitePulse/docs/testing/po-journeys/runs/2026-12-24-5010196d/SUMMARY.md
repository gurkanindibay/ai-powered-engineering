# Agentic journey retest: 2026-12-24

**Overall user experience: 64 / 100.** Mean execution 85 / 100. 45 journeys walked: 19 ship-ready, 9 work but are painful, 1 looks fine but is broken, 16 need rework.

Build `5010196d` (the fixes of #1704), headless Chromium, Turkish UI, one isolated database per tester, testers on Claude Sonnet. Testing only: no product code was changed. Plan: [JOURNEY_PLAN.md](../../JOURNEY_PLAN.md). Unclear requirements: [AMBIGUITIES.md](AMBIGUITIES.md).

## How to read the grade

The grade is the plain mean of the 45 experience scores. Each is one agent's single judgement on seven rubric dimensions, so treat a difference of about 10 points as noise, and none of it as a substitute for human usability sessions.

| Role | Journeys | Experience | Execution | Ship-ready |
| --- | ---: | ---: | ---: | ---: |
| SaaS admin | 6 | 80 | 100 | 5 |
| Resident | 10 | 65 | 87 | 4 |
| Accountant | 10 | 61 | 80 | 5 |
| Auditor | 6 | 61 | 82 | 2 |
| Site manager | 12 | 60 | 88 | 3 |
| Cross-role chain | 1 | 50 | 15 | 0 |

## What to fix first

95 issues were filed (60 bugs, 35 UX improvements): 5 critical, 25 high, 40 medium, 25 low.

| Critical | What happens |
| --- | --- |
| [#1711](https://github.com/gurkanindibay/ai-powered-engineering/issues/1711) | An owner of two flats sees only one and is told nothing is owed while the other is overdue |
| [#1717](https://github.com/gurkanindibay/ai-powered-engineering/issues/1717) | With one auditor, raising a finding reports success and records nothing (seen on two sites, not on a third) |
| [#1758](https://github.com/gurkanindibay/ai-powered-engineering/issues/1758) | A reopened month can never be closed again, which blocks all later months |
| [#1771](https://github.com/gurkanindibay/ai-powered-engineering/issues/1771) | The only auditor's year-end signature is accepted but the report stays unsigned (did not reproduce on the chain's new site) |
| [#1780](https://github.com/gurkanindibay/ai-powered-engineering/issues/1780) | The accountant cannot pick a debt to correct (403) |

The cross-role chain shows what single-role journeys miss: the first month works, but the year cannot be completed from the screens ([#1811](https://github.com/gurkanindibay/ai-powered-engineering/issues/1811), [#1812](https://github.com/gurkanindibay/ai-powered-engineering/issues/1812), [#1813](https://github.com/gurkanindibay/ai-powered-engineering/issues/1813), [#1815](https://github.com/gurkanindibay/ai-powered-engineering/issues/1815)), and the auditor sees more collected than charged ([#1810](https://github.com/gurkanindibay/ai-powered-engineering/issues/1810)).

Other sessions started fixing some of these while the run was still going (issues labelled `in progress`); their work was not tested here.

## Suggestions to make the experience better, in order of value

1. **Make preview equal posting.** Every collection preview should use the debtor and allocation rules of the posting, default the payer from the flat's debts, and say why an amount is refused ([#1774](https://github.com/gurkanindibay/ai-powered-engineering/issues/1774), [#1800](https://github.com/gurkanindibay/ai-powered-engineering/issues/1800), [#1761](https://github.com/gurkanindibay/ai-powered-engineering/issues/1761)).
2. **Never confirm what did not happen.** Show success only after the write is verified, refresh the summaries, and clear old error banners ([#1717](https://github.com/gurkanindibay/ai-powered-engineering/issues/1717), [#1771](https://github.com/gurkanindibay/ai-powered-engineering/issues/1771), [#1776](https://github.com/gurkanindibay/ai-powered-engineering/issues/1776)).
3. **Give the server's reason, in Turkish, on the field.** Replace "İşlem gerçekleştirilemedi" everywhere ([#1757](https://github.com/gurkanindibay/ai-powered-engineering/issues/1757), [#1762](https://github.com/gurkanindibay/ai-powered-engineering/issues/1762), [#1791](https://github.com/gurkanindibay/ai-powered-engineering/issues/1791)).
4. **Show people what they filed and what waits on whom.** Reopen requests, corrections and approvals need a list with status, approver by name, flat and amount ([#1744](https://github.com/gurkanindibay/ai-powered-engineering/issues/1744), [#1781](https://github.com/gurkanindibay/ai-powered-engineering/issues/1781), [#1802](https://github.com/gurkanindibay/ai-powered-engineering/issues/1802)).
5. **One home for a person with several flats.** A working flat switcher, one total, and who paid what on joint debt ([#1711](https://github.com/gurkanindibay/ai-powered-engineering/issues/1711), [#1768](https://github.com/gurkanindibay/ai-powered-engineering/issues/1768)).
6. **Put the action where the number is.** Collect, remind, plan and history on the flat and person screens, and a per-flat timeline for the accountant ([#1805](https://github.com/gurkanindibay/ai-powered-engineering/issues/1805), [#1785](https://github.com/gurkanindibay/ai-powered-engineering/issues/1785)).
7. **Treat a tenant change and a year end as one guided step each**, carrying debt, advance, date and decision along ([#1790](https://github.com/gurkanindibay/ai-powered-engineering/issues/1790), [#1811](https://github.com/gurkanindibay/ai-powered-engineering/issues/1811)).
8. **Confirm irreversible actions with their content**: invoices to all sites, audit signature, closing a finding ([#1763](https://github.com/gurkanindibay/ai-powered-engineering/issues/1763), [#1773](https://github.com/gurkanindibay/ai-powered-engineering/issues/1773), [#1720](https://github.com/gurkanindibay/ai-powered-engineering/issues/1720)).
9. **Plain Turkish and names everywhere**: no `user:19`, `PENDING`, internal codes, ISO dates or repeated "AÇIK" ([#1779](https://github.com/gurkanindibay/ai-powered-engineering/issues/1779), [#1710](https://github.com/gurkanindibay/ai-powered-engineering/issues/1710)).
10. **Give residents a year page**: opening balance, charges, fees, paid, closing balance and PDF ([#1813](https://github.com/gurkanindibay/ai-powered-engineering/issues/1813)).

## Earlier findings

Most fixes from the previous run hold; each journey report lists what was verified. Still broken or only partly fixed at this build: #1646, #1667 and #1688 (still open), #1676 (now [#1804](https://github.com/gurkanindibay/ai-powered-engineering/issues/1804)), #1662 (now [#1794](https://github.com/gurkanindibay/ai-powered-engineering/issues/1794)), #1587 (now [#1754](https://github.com/gurkanindibay/ai-powered-engineering/issues/1754)), #571 (now [#1724](https://github.com/gurkanindibay/ai-powered-engineering/issues/1724)), and #1653 (partly, [#1760](https://github.com/gurkanindibay/ai-powered-engineering/issues/1760)).

A tester saw that a page reload signs the user out. The chain tester traced it to the E2E web build, which skips session restore; a normal build stayed signed in, so [#1798](https://github.com/gurkanindibay/ai-powered-engineering/issues/1798) and [#1748](https://github.com/gurkanindibay/ai-powered-engineering/issues/1748) should be re-checked before anyone works on them.

## Scorecard

| Journey | Task | Execution | Experience | Verdict |
| --- | --- | ---: | ---: | --- |
| [J-MGR-01](J-MGR-01.md) | set up a new site on day one | 75 | 50 | Rework |
| [J-MGR-02](J-MGR-02.md) | invite residents and approve applications | 100 | 68 | Works but painful |
| [J-MGR-03](J-MGR-03.md) | collections, late payers and reminders | 100 | 71 | Ship-ready |
| [J-MGR-04](J-MGR-04.md) | record late cash for a closed month | 95 | 61 | Works but painful |
| [J-MGR-05](J-MGR-05.md) | clear the bank reconciliation queue | 80 | 43 | Rework |
| [J-MGR-06](J-MGR-06.md) | move a tenant out and a new one in | 60 | 54 | Rework |
| [J-MGR-07](J-MGR-07.md) | title-deed transfer | 95 | 75 | Ship-ready |
| [J-MGR-08](J-MGR-08.md) | capital project, installments, contractor payment | 70 | 46 | Rework |
| [J-MGR-09](J-MGR-09.md) | chase an overdue unit | 75 | 61 | Rework |
| [J-MGR-10](J-MGR-10.md) | publish an announcement | 100 | 71 | Ship-ready |
| [J-MGR-11](J-MGR-11.md) | undo a wrong payment and reassign it | 100 | 61 | Works but painful |
| [J-MGR-12](J-MGR-12.md) | find a person and act on their flat | 100 | 64 | Works but painful |
| [J-RES-01](J-RES-01.md) | See what I owe this month and why, and pay it | 100 | 79 | Ship-ready |
| [J-RES-02](J-RES-02.md) | I'm late: understand the delay fee and clear my balance | 30 | 29 | Rework |
| [J-RES-03](J-RES-03.md) | Pay three months ahead and see where the money went | 100 | 71 | Ship-ready |
| [J-RES-04](J-RES-04.md) | As a tenant, see only what I am responsible for | 100 | 79 | Ship-ready |
| [J-RES-05](J-RES-05.md) | Shared unit: each sees the joint balance and who paid what | 55 | 61 | Rework |
| [J-RES-06](J-RES-06.md) | Join the site from an invitation link and know what happens while waiting | 100 | 68 | Works but painful |
| [J-RES-07](J-RES-07.md) | Find my account history and download a receipt | 100 | 68 | Works but painful |
| [J-RES-08](J-RES-08.md) | Understand my capital project installments and pay one | 100 | 57 | Works but painful |
| [J-RES-09](J-RES-09.md) | Sign in for the first time, change the temporary password, sign in with Google | 80 | 71 | Looks fine, broken |
| [J-RES-10](J-RES-10.md) | Privacy: confirm I cannot see neighbours' names, balances or contact details | 100 | 71 | Ship-ready |
| [J-ACC-01](J-ACC-01.md) | start the day on the accountant board | 100 | 79 | Ship-ready |
| [J-ACC-02](J-ACC-02.md) | close last month with the wizard | 100 | 75 | Ship-ready |
| [J-ACC-03](J-ACC-03.md) | produce and check the monthly closing pack | 100 | 71 | Ship-ready |
| [J-ACC-04](J-ACC-04.md) | request reopening a closed month and see the approval through | 65 | 46 | Rework |
| [J-ACC-05](J-ACC-05.md) | close the year through the assembly approval and issue year-end statements | 60 | 64 | Rework |
| [J-ACC-06](J-ACC-06.md) | work the finance desk | 100 | 71 | Ship-ready |
| [J-ACC-07](J-ACC-07.md) | fix a wrong tariff for several units and correct the accruals | 45 | 32 | Rework |
| [J-ACC-08](J-ACC-08.md) | understand a unit's history using the period timeline | 80 | 43 | Rework |
| [J-ACC-09](J-ACC-09.md) | split the heating cost across units with the allocation keys | 50 | 61 | Rework |
| [J-ACC-10](J-ACC-10.md) | reach the contacts I need and nothing more | 100 | 71 | Ship-ready |
| [J-AUD-01](J-AUD-01.md) | Review a closed month and decide whether it is in order | 100 | 64 | Works but painful |
| [J-AUD-02](J-AUD-02.md) | Sign the audit report and see that it is recorded | 80 | 43 | Rework |
| [J-AUD-03](J-AUD-03.md) | Try to change data and get a clear, polite refusal | 100 | 82 | Ship-ready |
| [J-AUD-04](J-AUD-04.md) | Open the closing pack and see only my assigned site | 100 | 79 | Ship-ready |
| [J-AUD-05](J-AUD-05.md) | Check year-end statements against the assembly decisions book | 60 | 46 | Rework |
| [J-AUD-06](J-AUD-06.md) | Trace one payment from bank line to allocation to receipt | 50 | 54 | Rework |
| [J-SAAS-01](J-SAAS-01.md) | onboard a new site end to end | 100 | 75 | Ship-ready |
| [J-SAAS-02](J-SAAS-02.md) | give the manager credentials and renew an expired temporary password | 100 | 89 | Ship-ready |
| [J-SAAS-03](J-SAAS-03.md) | platform health across sites and spotting a problem site | 100 | 82 | Ship-ready |
| [J-SAAS-04](J-SAAS-04.md) | delete an inactive site with guardrails | 100 | 89 | Ship-ready |
| [J-SAAS-05](J-SAAS-05.md) | spot-check tenant isolation in admin views | 100 | 79 | Ship-ready |
| [J-SAAS-06](J-SAAS-06.md) | management company console across several sites | 100 | 64 | Works but painful |
| [J-CHAIN-01](J-CHAIN-01.md) | one new site through all eight stages (cross-role) | 15 | 50 | Rework |

## Follow-up: untested paths

Bank imports, second-person approvals and full phone walks were tested afterwards: see [the gap run](gaps/SUMMARY.md). It found 5 more critical defects. The list below is what this first run did not cover.

## What was not tested

- Real e-mail, SMS, Google sign-in, bank feeds and payment providers.
- 375 px was checked on key screens, not on every step; no real phone, other browser or screen reader.
- Where a screen path was blocked or no scheduler runs, some setup used the API or one SQL row; each report says where. Scores for those journeys count the block.
- CSV, MT940, pasted-text and webhook bank imports, and clipboard copy.
- Ledger invariants were checked with `pm_ledger_health.py`; its manual checks were not all run.
- Every journey ran once, so intermittent defects can be missing.
