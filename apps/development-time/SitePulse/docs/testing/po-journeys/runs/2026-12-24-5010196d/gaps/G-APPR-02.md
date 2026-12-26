# G-APPR-02: month reopen requested by the accountant, decided by the manager

Build 744e6567, preset F5, 1280x800.

**Verdict: works.** Execution 90/100, experience 57/100 (Works but painful).

## Steps and results
- Accountant closed Eylül 2026 (wizard, 10 checks) and requested a reopen; success toast names who decides.
- Requester cannot decide: the accountant finance desk has no "Talepler" tab (verified on screen).
- Manager found it under Finans Masası > Talepler (nothing on home). Rejected the first request, approved the second, each with a password step.
- Money: reopening changes no amounts; the period is open again. Re-closing was not retried here (#1758, open).

## Scores
Execution: goal 40, numbers 30, ledger 15, console 5 (step-up shows as 403).
Experience (1-5): findability 3, efficiency 4, form 3, money_readability 3, feedback 3, copy 3, layout 4.

## Findings
- #1839 silent rejection, no impact on the approver card, wrong password-step text
- #1744 (open, not in this build): the accountant still sees no pending request after sending it
- #1745 (open): no close action/history after reopen

## Ambiguities
- Should the manager see reopen requests on the home screen? Judged yes (#1863).

![Approval card](screens/G-APPR-02-1.jpg)
![Password step for a second-person approval](screens/G-APPR-02-2.jpg)
![Accountant after rejection](screens/G-APPR-02-3.jpg)
