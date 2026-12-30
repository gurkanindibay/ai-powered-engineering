# J-ACC-04: request reopening a closed month and see the approval through

Build abfdfb10, preset F5 (no auditor on the site), 1280x800. Story 07-19.

## Steps
Accountant: closed month, "Yeniden açma iste", too-short reason, then a full one, "İstek gönder". Manager: home, "Dönem yeniden açma talepleri 1", "Onayla", "Yeniden aç", password. Accountant: site screen, closed the month again (change note), downloaded v2.

## Result
Goal reached unaided. A short reason is refused inline; request pending, approved by the manager, period "Düzeltiliyor", then closed again as v2 with requester, approver, "Ne değişti" and a zero difference against v1 (10.100,00 / 6.750,00 / 3.350,00). The one 403 is the intended password step-up; v_integrity_violations 0. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Button is at the bottom of the closed month |
| efficiency | 4 | Manager home shows the request with a count |
| form_and_error_prevention | 5 | 20-character rule, impact line, confirmation |
| money_readability | 4 | v2 pack shows the difference to v1 |
| feedback_and_states | 5 | "Açma bekliyor" card names who decides and offers withdraw, J-ACC-04-1.jpg |
| copy_and_language | 4 | Requester and approver shown by name, J-ACC-04-2.jpg |
| accessibility_and_layout | 4 | Desktop walk only for this journey's forms |

![pending](screens/J-ACC-04-1.jpg)
![manager](screens/J-ACC-04-2.jpg)
![reopened](screens/J-ACC-04-3.jpg)

## Earlier findings
Decider shown as e-mail (#2001): still fixed, "Journey Manager".

## Findings
None new.

## Ambiguities
With no auditor the single site manager decides the accountant's request; the screen says so, taken as intended. While Eylül is "Düzeltiliyor" the site shows "Otomatik kapanış tamamlanmadı · Eylül 2026"; taken as the normal retry notice for a reopened month.
