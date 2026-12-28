# J-ACC-04: request reopening a closed month and see the approval through

Build 16f3ac15, preset F5 (no auditor on the site), 1280x800 and 375x812. Story 07-19.

## Steps
Accountant: closed month, "Yeniden açma iste", reason, "İstek gönder". Manager: home, "Dönem yeniden açma talepleri", "Onayla", "Yeniden aç", password. Accountant: site screen, then closed the month again (change note and warning reason).

## Result
Goal reached unaided. Request pending, approved by the manager, period "Düzeltiliyor", then closed again as v2 with "Ne değişti" and a zero difference against v1. The only 403 is the intended password step-up and only the expected dev-users 404. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Button is below the fold of the closed month |
| efficiency | 4 | Approval is followed on the same screens |
| form_and_error_prevention | 5 | 20-character rule, impact line, confirmation |
| money_readability | 4 | v2 shows the difference to v1, J-ACC-04-3.jpg |
| feedback_and_states | 5 | "Açma bekliyor" card names who decides and offers withdraw, J-ACC-04-1.jpg |
| copy_and_language | 4 | Requester and approver shown by name, J-ACC-04-2.jpg |
| accessibility_and_layout | 4 | 375 px wraps |

![pending](screens/J-ACC-04-1.jpg)
![manager](screens/J-ACC-04-2.jpg)
![v2](screens/J-ACC-04-3.jpg)

## Earlier findings
T4-03 (#2001, decider shown as e-mail): fixed, "Onaylayan: Journey Manager".

## Findings
None new.

## Ambiguities
With no auditor the single site manager decides the accountant's request; the screen says so, taken as intended. After reopening, the "Otomatik kapanış tamamlanmadı" card shows for the reopened month again; taken as acceptable.
