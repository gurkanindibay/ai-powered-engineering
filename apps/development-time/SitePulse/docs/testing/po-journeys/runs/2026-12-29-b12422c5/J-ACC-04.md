# J-ACC-04: request reopening a closed month and see the approval through

Build b12422c5, preset F5 (no auditor on the site), 1280x800 and 375x812. Story 07-19.

## Steps
Accountant: closed month, "Yeniden açma iste", reason, "İstek gönder". Manager: home, "Dönem yeniden açma talepleri 1", "Onayla", "Yeniden aç", password. Accountant: site screen, then closed the month again (change note, one warning reason).

## Result
Goal reached unaided. Request pending, approved by the manager, period "Düzeltiliyor", then closed again as v2 with "Ne değişti" and a zero difference against v1 (10.100,00 / 6.750,00 / 3.350,00). PDF v2 carries reason, requester, approver and the accepted warning (the pending credit note from J-ACC-07). The 403 is the intended password step-up; one 401 on a duplicated site switch after sign-in was refreshed automatically, with nothing visible. v_integrity_violations empty. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Button is at the bottom of the closed month |
| efficiency | 4 | Manager home shows the request with a count |
| form_and_error_prevention | 5 | 20-character rule, impact line, confirmation |
| money_readability | 4 | v2 pack shows the difference to v1 |
| feedback_and_states | 5 | "Açma bekliyor" card names who decides and offers withdraw, J-ACC-04-1.jpg |
| copy_and_language | 4 | Requester and approver shown by name, J-ACC-04-2.jpg |
| accessibility_and_layout | 4 | 375 px wraps |

![pending](screens/J-ACC-04-1.jpg)
![manager](screens/J-ACC-04-2.jpg)
![v2](screens/J-ACC-04-3.jpg)

## Earlier findings
Decider shown as e-mail (#2001): still fixed, "Journey Manager". #2166: no decimal-point amounts.

## Findings
None new.

## Ambiguities
With no auditor the single site manager decides the accountant's request; the screen says so, taken as intended. While Eylül is "Düzeltiliyor" the site shows "Otomatik kapanış tamamlanmadı · Eylül 2026"; taken as the normal retry notice for a reopened month.
