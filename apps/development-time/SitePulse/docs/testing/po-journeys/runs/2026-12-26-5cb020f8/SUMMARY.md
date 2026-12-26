# Journey retest 2026-12-26, build 5cb020f8

All 45 journeys walked in headless Chromium, desktop 1280x800 and key screens at 375x812.

| | 2026-12-24 (5010196d) | 2026-12-26 (5cb020f8) |
| --- | --- | --- |
| Overall UX grade (/100) | 64 | 75 |
| Execution (/100) | 85 | 92 |
| Ship-ready | 19 | 32 |
| Works but painful | 9 | 4 |
| Looks fine but broken | 1 | 2 |
| Rework | 16 | 7 |

## Scorecard

| Journey | Execution | Experience | Before (execution / experience) | Quadrant |
| --- | --- | --- | --- | --- |
| [J-ACC-01](J-ACC-01.md) | 100 | 83 | 100 / 79 | Ship-ready |
| [J-ACC-02](J-ACC-02.md) | 100 | 79 | 100 / 75 | Ship-ready |
| [J-ACC-03](J-ACC-03.md) | 100 | 79 | 100 / 71 | Ship-ready |
| [J-ACC-04](J-ACC-04.md) | 100 | 79 | 65 / 46 | Ship-ready |
| [J-ACC-05](J-ACC-05.md) | 80 | 79 | 60 / 64 | Looks fine but broken |
| [J-ACC-06](J-ACC-06.md) | 100 | 82 | 100 / 71 | Ship-ready |
| [J-ACC-07](J-ACC-07.md) | 45 | 36 | 45 / 32 | Rework |
| [J-ACC-08](J-ACC-08.md) | 100 | 75 | 80 / 43 | Ship-ready |
| [J-ACC-09](J-ACC-09.md) | 65 | 75 | 50 / 61 | Looks fine but broken |
| [J-ACC-10](J-ACC-10.md) | 100 | 79 | 100 / 71 | Ship-ready |
| [J-AUD-01](J-AUD-01.md) | 100 | 79 | 100 / 64 | Ship-ready |
| [J-AUD-02](J-AUD-02.md) | 100 | 79 | 80 / 43 | Ship-ready |
| [J-AUD-03](J-AUD-03.md) | 100 | 86 | 100 / 82 | Ship-ready |
| [J-AUD-04](J-AUD-04.md) | 100 | 79 | 100 / 79 | Ship-ready |
| [J-AUD-05](J-AUD-05.md) | 100 | 75 | 60 / 46 | Ship-ready |
| [J-AUD-06](J-AUD-06.md) | 85 | 71 | 50 / 54 | Ship-ready |
| [J-CHAIN-01](J-CHAIN-01.md) | 35 | 50 | 15 / 50 | Rework |
| [J-MGR-01](J-MGR-01.md) | 100 | 61 | 75 / 50 | Works but painful |
| [J-MGR-02](J-MGR-02.md) | 65 | 68 | 100 / 68 | Rework |
| [J-MGR-03](J-MGR-03.md) | 100 | 68 | 100 / 71 | Works but painful |
| [J-MGR-04](J-MGR-04.md) | 90 | 79 | 95 / 61 | Ship-ready |
| [J-MGR-05](J-MGR-05.md) | 80 | 50 | 80 / 43 | Rework |
| [J-MGR-06](J-MGR-06.md) | 75 | 61 | 60 / 54 | Rework |
| [J-MGR-07](J-MGR-07.md) | 95 | 64 | 95 / 75 | Works but painful |
| [J-MGR-08](J-MGR-08.md) | 100 | 61 | 70 / 46 | Works but painful |
| [J-MGR-09](J-MGR-09.md) | 100 | 71 | 75 / 61 | Ship-ready |
| [J-MGR-10](J-MGR-10.md) | 100 | 75 | 100 / 71 | Ship-ready |
| [J-MGR-11](J-MGR-11.md) | 75 | 61 | 100 / 61 | Rework |
| [J-MGR-12](J-MGR-12.md) | 100 | 79 | 100 / 64 | Ship-ready |
| [J-RES-01](J-RES-01.md) | 100 | 82 | 100 / 79 | Ship-ready |
| [J-RES-02](J-RES-02.md) | 100 | 75 | 30 / 29 | Ship-ready |
| [J-RES-03](J-RES-03.md) | 100 | 93 | 100 / 71 | Ship-ready |
| [J-RES-04](J-RES-04.md) | 100 | 79 | 100 / 79 | Ship-ready |
| [J-RES-05](J-RES-05.md) | 65 | 68 | 55 / 61 | Rework |
| [J-RES-06](J-RES-06.md) | 100 | 82 | 100 / 68 | Ship-ready |
| [J-RES-07](J-RES-07.md) | 100 | 79 | 100 / 68 | Ship-ready |
| [J-RES-08](J-RES-08.md) | 100 | 75 | 100 / 57 | Ship-ready |
| [J-RES-09](J-RES-09.md) | 100 | 79 | 80 / 71 | Ship-ready |
| [J-RES-10](J-RES-10.md) | 100 | 75 | 100 / 71 | Ship-ready |
| [J-SAAS-01](J-SAAS-01.md) | 100 | 82 | 100 / 75 | Ship-ready |
| [J-SAAS-02](J-SAAS-02.md) | 100 | 89 | 100 / 89 | Ship-ready |
| [J-SAAS-03](J-SAAS-03.md) | 100 | 86 | 100 / 82 | Ship-ready |
| [J-SAAS-04](J-SAAS-04.md) | 100 | 93 | 100 / 89 | Ship-ready |
| [J-SAAS-05](J-SAAS-05.md) | 100 | 79 | 100 / 79 | Ship-ready |
| [J-SAAS-06](J-SAAS-06.md) | 85 | 86 | 100 / 64 | Ship-ready |

## What to fix first

Grouped findings, severity counts and why earlier fixes did not hold:
[FINDINGS_GROUPS.md](FINDINGS_GROUPS.md). Filed as 39 issues; tracker #2007.

## Suggestions

1. Say what a money action will do before it runs and what it did after (partial payment, advance, reassigned flat).
2. Never offer an action the server will refuse; where a small team has no second approver, give a way through.
3. Prefill collections with the flat's oldest open debt, not the month selected elsewhere on screen.
4. Use one shared formatter for names, dates and labels, so ids, e-mails and ISO dates stop reaching users.
5. Confirm every write with a visible message and clear old error toasts.

## Ambiguities

Each journey report lists its own. These need a product decision:

- Should a moved-out tenant keep access to their own receipts and year statement?
- Should late fees booked after a month is locked appear in the auditor figures for that month?
- The accountant journey has the accountant run the heating split, but the app gives it to the manager.
- On a one-manager site, payment plans, waivers and contractor payments can stay pending. Is that intended?
- Should a backdated move-in charge the month already accrued?

## Not tested

- Real e-mail, SMS, WhatsApp and Google sign-in (stubbed); a configured bank connection; CSV, MT940 and bank-feed imports.
- Background scheduler behaviour, as timers are off in the test stack. Some month-close, year-close and capture steps
  were driven by API, SQL or clock changes, as noted in the journey reports.
- The card provider page (approved over HTTP).
- Second-manager approvals, meeting attendance and votes.
- New features were checked as extra paths ([gaps/](gaps/)) and have no catalogue journey yet.
