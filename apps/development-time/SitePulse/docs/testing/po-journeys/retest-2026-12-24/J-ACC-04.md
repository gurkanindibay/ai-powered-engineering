# J-ACC-04: request reopening a closed month and see the approval through

Build 5010196d, preset F5 (plus one auditor added by the manager), 1280x800 and 375x812. Story 07-19.

## Steps
Accountant: closed month, "Yeniden açma iste", reason, "İstek gönder", reopen the screen, send again. Manager: looked for the decision. Auditor: "Talepler", "Onayla". Accountant: checked the result.

## Result
Goal reached, but the outcome had to be worked out from a status chip and the database. Request PENDING, then APPROVED by the auditor; period REOPENED. Execution **65/100** (approval reached with recovery 20, figures 30, ledger GREEN 15, a 409 from a repeat send: 0). The reopened month cannot be closed again (#1758).

## Experience 46/100 (Rework)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Button is below the fold on the closed month |
| efficiency | 2 | Approval cannot be followed on the accountant screens |
| form_and_error_prevention | 3 | Minimum length shown only after send; approve without confirmation |
| money_readability | 4 | Month figures shown before the request |
| feedback_and_states | 1 | No pending state; misleading "try again", J-ACC-04-1.jpg |
| copy_and_language | 3 | Toast names a manager who cannot decide, J-ACC-04-3.jpg |
| accessibility_and_layout | 3 | Reopened view has no action, J-ACC-04-2.jpg |

![409](screens/J-ACC-04-1.jpg)
![reopened](screens/J-ACC-04-2.jpg)
![manager view](screens/J-ACC-04-3.jpg)

## Earlier findings
#1677 (no reopen entry on the accountant screens): fixed. #1623 (auditor Talepler tab): fixed. #1624 and #1622: request shows "Onay bekliyor"; the requester is still shown by e-mail to the decider.

## Findings
#1744 (High), #1745 (Medium), #1758 (Critical: a reopened month can never be closed again). One console "Null check operator used on a null value" seen once when clicking the request row on the manager's Talepler tab; not reproduced.

## Ambiguities
Whether a single manager may decide an accountant's reopen request. The toast says yes, the manager screen says auditor or second manager.
