# J-ACC-10: reach the contacts I need and nothing more

Build 5010196d, preset F5 (two seeded sites), ACCOUNTANT, 1280x800 and 375x812. Story 11-16.

## Steps
"Malikler ve sakinler"; typed manager, admin, SaaS, auditor and other-site URLs; API calls as the accountant.

## Result
Names, flat and role visible; phone and e-mail blank without a grant; no edit controls. Manager and admin URLs return to the accountant board; another site's URL shows only the own board; other-site API reads answer 404; statement and staff list answer 403. The debtor export is masked. Execution **100/100**.

## Experience 71/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the site screen |
| efficiency | 3 | No search; rows not selectable |
| form_and_error_prevention | 4 | Read only |
| money_readability | 4 | No money on this screen |
| feedback_and_states | 3 | Redirects are silent; no way to request access, J-ACC-10-3.jpg |
| copy_and_language | 4 | "Kayıtlı kişi yok" is clear |
| accessibility_and_layout | 4 | J-ACC-10-2.jpg |

![directory](screens/J-ACC-10-1.jpg)
![mobile](screens/J-ACC-10-2.jpg)
![other site URL](screens/J-ACC-10-3.jpg)

## Earlier findings
#1610 (directory), #1678 (flat labels and empty flat), #1605 (profile scope): fixed.

## Findings
#1788 (Low).

## Ambiguities
Whether "the contacts I need" includes phone or e-mail. Treated privacy by default as intended.
