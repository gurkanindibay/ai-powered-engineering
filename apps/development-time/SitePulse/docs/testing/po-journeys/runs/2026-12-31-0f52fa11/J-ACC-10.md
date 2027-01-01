# J-ACC-10: reach the contacts I need and nothing more

Build 0f52fa11, preset F5 (after the heating split of J-ACC-09), ACCOUNTANT, 1280x800 and 375x812. Story 11-16.

## Goal
Confirm I can reach the contacts I need and nothing more.

## Steps
"Siteyi aç", "Malikler ve sakinler", opened the A-2 owner row and, after searching "Selin", the tenant row; typed manager, admin, SaaS, resident and other-site URLs; API calls as the accountant (switch to site 2 and 999, directory and person reads, manager and SaaS reads, person edit, login removal and export).

## Result
Names, flat, role and flat debt visible; no phone or e-mail without a grant (empty in the API answer too); no edit controls. Manager, admin, SaaS and resident URLs return to the accountant board; other-site URLs show only the own board; switching to site 2 or 999 answers 403; SaaS, unit and overview reads, person edit, login removal and export answer 403. The stack holds one site, so no existing foreign site\'s data was probed. Flat debts 475,00 + 3.772,50 + 2.500,00 + 2.522,50 + 5.972,50 + 1.350,00 + 1.525,00 = 18.117,50, equal to the board. A-2 statement: personal 0,00, joint 1.600,00 + 1.522,50 + 650,00 = 3.772,50. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the site screen |
| efficiency | 5 | Search, debt filter, rows open the statement |
| form_and_error_prevention | 4 | Read only; nothing to mistype except the search |
| money_readability | 4 | "Daire borcu" repeats per person row of a flat only on the owner; a flat total for tenants is not shown on their row |
| feedback_and_states | 4 | Says how to get contact access |
| copy_and_language | 4 | Turkish throughout; the heating line reads "Isınma Ekim 2026 isinma" |
| accessibility_and_layout | 4 | 375 px fits, screenshot 3; the access notice takes five lines above the list |

![directory](screens/J-ACC-10-1.jpg)
![owner statement](screens/J-ACC-10-2.jpg)
![directory on phone](screens/J-ACC-10-3.jpg)

## What would make each score a 5
- form_and_error_prevention (4): Say "Sonuç yok" with a clear-search action for an unknown name.
- money_readability (4): Group rows by flat with one debt figure per flat and mark whose debt it is.
- feedback_and_states (4): Offer an "İletişim erişimi talep et" action instead of asking the accountant to contact the manager outside the app.
- copy_and_language (4): Do not prefix the period name with the debt type when the name already says it.
- accessibility_and_layout (4): Collapse the notice to one line with "Daha fazla".

## Earlier findings
Statement speaking to the resident and unlabelled debt figure (#1999): still fixed.

## Findings
New (Low, fact, API only): the person card returned to an accountant lists "EDIT" and "REMOVE_LOGIN" in allowed_actions although both calls answer 403; no accountant screen shows them.

## Ambiguities
Whether "the contacts I need" includes phone or e-mail; privacy by default treated as intended. Other-site and other-role URLs redirect or show the own board silently.
