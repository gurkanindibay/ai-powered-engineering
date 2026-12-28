# J-ACC-10: reach the contacts I need and nothing more

Build 16f3ac15, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 11-16.

## Steps
"Siteyi aç", "Malikler ve sakinler", open two rows; typed manager, admin, SaaS, resident and foreign-site URLs; API reads of a foreign site and unit as the accountant.

## Result
Names, flat, role and flat debt visible; no phone or e-mail without a grant; no edit controls. Manager, admin, SaaS and resident URLs return to the accountant board; foreign-site URLs show only the own board; foreign API reads answer 404 (house types 403). Debts: A-2 3.122,50, A-3 1.675,00, A-4 1.522,50, A-5 4.797,50 = 11.117,50, equal to the board. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the site screen |
| efficiency | 5 | Search, debt filter, rows open the statement, J-ACC-10-1.jpg |
| form_and_error_prevention | 4 | Read only |
| money_readability | 4 | "Daire borcu" on the owner row; statement separates personal and joint debt, J-ACC-10-2.jpg |
| feedback_and_states | 4 | Says how to get contact access |
| copy_and_language | 4 | Third person ("Borç yok", "Kişisel borç yok.") |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-10-3.jpg |

![directory](screens/J-ACC-10-1.jpg)
![statement](screens/J-ACC-10-2.jpg)
![mobile](screens/J-ACC-10-3.jpg)

## Earlier findings
T4-10 (#1999): fixed; the statement no longer speaks as if to the resident and the directory labels the figure as the flat's debt.

## Findings
None new.

## Ambiguities
Whether "the contacts I need" includes phone or e-mail; privacy by default treated as intended. Foreign-site and other-role URLs redirect silently. A tenant-debt flat still shows the figure only on the owner row; taken as acceptable because it is labelled as the flat's debt.
