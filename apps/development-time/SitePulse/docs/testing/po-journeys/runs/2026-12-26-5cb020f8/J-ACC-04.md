# J-ACC-04: request reopening a closed month and see the approval through

Build 5cb020f8, preset F5 (no auditor on the site), 1280x800 and 375x812. Story 07-19.

## Steps
Accountant: closed month, "Yeniden açma iste", reason, "İstek gönder". Manager: home, "Onayınızı bekleyenler", "Onayla", "Yeniden aç", password. Accountant: site screen, then closed the month again (change note).

## Result
Goal reached unaided. Request PENDING, APPROVED by the manager, period REOPENED, then CLOSED again. Ledger GREEN; the only 403 is the intended password step-up and only the expected dev-users 404. Execution **100/100**.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Button is below the fold of the closed month; the manager's waiting card is far down the home screen |
| efficiency | 4 | Approval is followed on the same screens |
| form_and_error_prevention | 5 | 20-character rule shown before sending, impact line, confirmation |
| money_readability | 4 | Month figures on the closed month |
| feedback_and_states | 5 | "Açma bekliyor" card names who decides and offers withdraw, J-ACC-04-1.jpg |
| copy_and_language | 3 | People shown as e-mail addresses, J-ACC-04-3.jpg |
| accessibility_and_layout | 4 | 375 px wraps, J-ACC-04-3.jpg |

![pending](screens/J-ACC-04-1.jpg)
![manager](screens/J-ACC-04-2.jpg)
![reopened on phone](screens/J-ACC-04-3.jpg)

## Earlier findings
#1744, #1745 (no pending state, 409 on repeat): fixed. #1758 (reopened month can never be closed again): fixed. #1863: the manager now has a waiting-approvals card.

## Findings
T4-03 (Low).

## Ambiguities
With no auditor the single site manager decides the accountant's request; the screen says so, taken as intended.
