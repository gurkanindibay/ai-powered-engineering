# J-ACC-10: reach the contacts I need and nothing more

Build b12422c5, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 11-16.

## Steps
"Siteyi aç", "Malikler ve sakinler", open the A-2 owner and tenant rows; typed manager, admin, SaaS, resident and other-site URLs; API calls as the accountant (switch to site 2 and 999, owner list, admin and SaaS reads).

## Result
Names, flat, role and flat debt visible; no phone or e-mail without a grant (empty in the API answer too); no edit controls. Manager, admin, SaaS and resident URLs return to the accountant board; other-site URLs show only the own board; switching to site 2 or 999 answers 403, SaaS and unit administration reads 403. The stack holds one site, so no existing foreign site's data was probed. Debts A-2 3.122,50 + A-3 1.675,00 + A-4 1.522,50 + A-5 4.797,50 = 11.117,50, equal to the board. A-2 statement: personal 0,00, joint 1.600,00 + 1.522,50 = 3.122,50. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the site screen |
| efficiency | 5 | Search, debt filter, rows open the statement, J-ACC-10-1.jpg |
| form_and_error_prevention | 4 | Read only |
| money_readability | 4 | "Daire borcu" on the owner row; statement separates personal and joint debt, J-ACC-10-2.jpg |
| feedback_and_states | 4 | Says how to get contact access |
| copy_and_language | 4 | Turkish, third person |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-10-3.jpg |

![directory](screens/J-ACC-10-1.jpg)
![statement](screens/J-ACC-10-2.jpg)
![mobile](screens/J-ACC-10-3.jpg)

## Earlier findings
Statement speaking to the resident and unlabelled debt figure (#1999): still fixed. #2166: no decimal-point amounts.

## Findings
None new.

## Ambiguities
Whether "the contacts I need" includes phone or e-mail; privacy by default treated as intended. Other-site and other-role URLs redirect or show the own board silently.
