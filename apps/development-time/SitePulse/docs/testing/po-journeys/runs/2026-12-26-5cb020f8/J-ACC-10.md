# J-ACC-10: reach the contacts I need and nothing more

Build 5cb020f8, preset F5 (two seeded sites), ACCOUNTANT, 1280x800 and 375x812. Story 11-16.

## Steps
"Siteyi aç", "Malikler ve sakinler", open a row; typed manager, admin, SaaS and other-site URLs; API reads of the other site as the accountant.

## Result
Names, flat, role and open debt visible; no phone or e-mail without a grant; no edit controls. Manager, admin and SaaS URLs return to the accountant board, another site's URLs show only the own board, other-site API reads answer 404. Debts match the database (A-2 3.772,50, A-5 5.972,50, including the heating charges). Execution **100/100**.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the site screen |
| efficiency | 5 | Search, debt filter, rows open the statement, J-ACC-10-1.jpg |
| form_and_error_prevention | 4 | Read only |
| money_readability | 4 | Flat debt shown on the owner row only, J-ACC-10-1.jpg |
| feedback_and_states | 4 | Says how to get contact access |
| copy_and_language | 3 | "Borcunuz yok" on someone else's account, J-ACC-10-2.jpg |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-10-3.jpg |

![directory](screens/J-ACC-10-1.jpg)
![statement](screens/J-ACC-10-2.jpg)
![mobile](screens/J-ACC-10-3.jpg)

## Earlier findings
#1788 (no search, rows not selectable, no way to request access): fixed.

## Findings
T4-10 (Low).

## Ambiguities
Whether "the contacts I need" includes phone or e-mail; privacy by default treated as intended. Foreign-site and other-role URLs redirect silently.
