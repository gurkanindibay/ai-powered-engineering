# Agentic journey test plan

The journeys walked by [agentic screen-based journey tests](../TEST_STRATEGY.md#agentic-screen-based-journey-tests), how to run them in [the run rule](../../../../../../.agents/rules/agentic-journey-testing.md). A goal is what the tester is given; the screens are for them to find.

Viewports: desktop 1280x800 and the key screens at 375x812; resident journeys primarily at 375x812. Presets come from `scripts/pm_scenarios`, and expected amounts from the seeded manifest.

## Site manager journeys (#1440)

| ID | Persona | Preset | Goal in user words | Stories | UX focus |
| --- | --- | --- | --- | --- | --- |
| J-MGR-01 | site manager | F0 | Set up a new site on day one: blocks and units in bulk, house types, import residents from Excel | 12-11, 12-12, 12-09 | UX-05, UX-07, UX-09 |
| J-MGR-02 | site manager | F4 | Invite residents with a link, share it, and approve applications from the queue | 04-01 – 04-06 | UX-06, UX-07, UX-10 |
| J-MGR-03 | site manager | F5 | Review this month's collections, filter who is late, and send payment reminders | 02-01, 02-02, 02-04 | UX-07, UX-08 |
| J-MGR-04 | site manager | F7 | A resident paid last month in cash today: record it without silently changing the closed month | 09-01, 07-12 | UX-05, UX-08, UX-11 |
| J-MGR-05 | site manager | F9_RECON | Clear the bank reconciliation queue: match, assign or reject unmatched transfers using payer hints | 09-10, 11-09, 11-17 | UX-07, UX-08, UX-09 |
| J-MGR-06 | site manager | F8_CAPITAL | A tenant moves out and a new one moves in: settle the exit balance and record the new occupancy | 08-03, 08-04, 09-05 | UX-05, UX-08, UX-11 |
| J-MGR-07 | site manager | F8_CAPITAL | A flat is sold: record the title-deed transfer and the change of ownership | 08-05, 08-09, 09-07 | UX-08, UX-11 |
| J-MGR-08 | site manager | F8_CAPITAL | Start a capital project, schedule installments, and pay a contractor | 10-01, 10-02, 10-05, 10-07 | UX-05, UX-08 |
| J-MGR-09 | site manager | F7 | Chase a long-overdue unit: dunning, collection case, payment plan or waiver | 11-04, 11-08, 11-10, 11-15 | UX-07, UX-10, UX-11 |
| J-MGR-10 | site manager | F5 | Post an announcement to residents | 02-05 | UX-07, UX-10 |
| J-MGR-11 | site manager | F5 | Undo a payment recorded on the wrong unit and reassign it | 09-09 | UX-08, UX-11 |
| J-MGR-12 | site manager | F5 | Find a person and act on their unit from the people and unit directories | 12-02, 12-04, 12-07, 08-11 | UX-06, UX-07 |

## Resident journeys (#1441)

| ID | Persona | Preset | Goal in user words | Stories | UX focus |
| --- | --- | --- | --- | --- | --- |
| J-RES-01 | Ayşe | F5 | See what I owe this month and why, and pay it | 01-04, 07-01, 07-04 | UX-07, UX-08 |
| J-RES-02 | Ahmet | F5 | I'm late: understand the delay fee and clear my balance | 01-02, 07-04, 07-13 | UX-08, UX-10 |
| J-RES-03 | Ayşe | F5 | Pay three months ahead and see where the money went | 07-05, 01-05 | UX-08, UX-09 |
| J-RES-04 | Selin | F5, F8_CAPITAL | As a tenant, see only what I am responsible for, not the owner's share | 08-01, 09-06 | UX-08, UX-10 |
| J-RES-05 | Can / Deniz | F8_CAPITAL | Shared unit: each sees the joint balance and who paid what | 08-14, 09-11 | UX-08, UX-10 |
| J-RES-06 | Elif | F8_CAPITAL | Join the site from an invitation link and know what happens while waiting for approval | 04-03 – 04-06 | UX-05, UX-09, UX-10 |
| J-RES-07 | Ayşe | F8_CAPITAL | Find my account history and download a receipt | 01-05, 09-04 | UX-06, UX-07 |
| J-RES-08 | Ayşe | F8_CAPITAL | Understand my capital project installments and pay one | 10-02, 10-03 | UX-08 |
| J-RES-09 | Any | F8_CAPITAL | Sign in for the first time, change the temporary password, sign in with Google | 06-02, 06-03, 06-05, 06-06 | UX-05, UX-09 |
| J-RES-10 | Selin | F8_CAPITAL | Privacy: confirm I cannot see neighbours' names, balances or contact details | 11-02, 03-01 | UX-11 |

## Accountant journeys (#1442)

| ID | Persona | Preset | Goal in user words | Stories | UX focus |
| --- | --- | --- | --- | --- | --- |
| J-ACC-01 | accountant | F5 | Start the day on the accountant board: which sites and months need me? | 07-16, 07-18 | UX-06, UX-07 |
| J-ACC-02 | accountant | F5 | Close last month with the wizard, including clearing a blocked auto-close | 07-12, 07-15 | UX-07, UX-09, UX-11 |
| J-ACC-03 | accountant | F5 | Produce and check the monthly closing pack | 07-14 | UX-08 |
| J-ACC-04 | accountant | F5 | Request reopening a closed month and see the approval through | 07-19 | UX-10, UX-11 |
| J-ACC-05 | accountant | F5 | Close the year through the recorded assembly approval and issue year-end statements | 07-17, 07-20, 07-26 | UX-07, UX-08, UX-11 |
| J-ACC-06 | accountant | F5 | Work the finance desk: today's payments, exceptions, follow-ups | 11-07 | UX-06, UX-07, UX-09 |
| J-ACC-07 | accountant | F5 | Fix a wrong tariff for several units and correct the accruals | 07-11, 09-08 | UX-05, UX-08, UX-11 |
| J-ACC-08 | accountant | F5 | Understand a unit's history using the period timeline | 07-21 | UX-08, UX-10 |
| J-ACC-09 | accountant | F5 | Split the heating cost across units with the allocation keys | 11-01, 11-11 | UX-05, UX-08 |
| J-ACC-10 | accountant | F5 | Confirm I can reach the contacts I need and nothing more | 11-16 | UX-11 |

## Auditor journeys (#1443)

| ID | Persona | Preset | Goal in user words | Stories | UX focus |
| --- | --- | --- | --- | --- | --- |
| J-AUD-01 | auditor | F10_GOVERNANCE | Review a closed month and decide whether it is in order | 07-25 | UX-06, UX-08 |
| J-AUD-02 | auditor | F2 | Sign the audit report and see that it is recorded | 07-24 | UX-11, UX-09 |
| J-AUD-03 | auditor | F10_GOVERNANCE | Try to change data and get a clear, polite refusal (read-only) | 06-01, 07-22 | UX-10, UX-11 |
| J-AUD-04 | auditor | F10_GOVERNANCE | Open the closing pack and see only my assigned site | 07-14 (SC-07-14-09) | UX-11 |
| J-AUD-05 | auditor | F2 | Check year-end statements against the assembly decisions book | 07-20, 11-12 | UX-08 |
| J-AUD-06 | auditor | F10_GOVERNANCE | Trace one payment from bank line to allocation to receipt | 09-01, 09-02, 09-04 | UX-08, UX-07 |

## SaaS admin journeys (#1444)

| ID | Persona | Preset | Goal in user words | Stories | UX focus |
| --- | --- | --- | --- | --- | --- |
| J-SAAS-01 | SaaS admin | F1, F2, F5 | Onboard a new site end to end, ready for its manager | 03-03 | UX-05, UX-07, UX-09 |
| J-SAAS-02 | SaaS admin | none (made on screen) | Give the new manager credentials, and renew an expired temporary password | 03-04, 03-07 | UX-05, UX-10, UX-11 |
| J-SAAS-03 | SaaS admin | F1, F2, F5 | See platform health across sites on the SaaS dashboard and spot a problem site | 03-02 | UX-06, UX-08 |
| J-SAAS-04 | SaaS admin | none (made on screen) | Delete an inactive site, with the guardrails a destructive action needs | 03-06 | UX-11 |
| J-SAAS-05 | SaaS admin | F5 | Spot-check tenant isolation: admin views never mix one site's data into another | 03-01, 03-08 | UX-11 |
| J-SAAS-06 | SaaS admin | F2, F5 | Use the management company console to oversee several sites | 11-13 | UX-06, UX-07 |

## Cross-role chain (#1445)

`J-CHAIN-01`: one new site, no preset, from onboarding to a locked year. Each stage starts from the previous stage's end state, with ledger health after every stage.

| Stage | Persona | Goal |
| --- | --- | --- |
| 1 | SaaS admin | Onboard the site, provision the manager |
| 2 | Site manager | Set up units, import and invite residents, approve them |
| 3 | Residents (owner, tenant, shared unit) | Sign in, see dues, pay (on time, late, in advance) |
| 4 | Site manager | Reconcile bank transfers, record a cash payment, handle a move-out/move-in |
| 5 | Accountant | Close the month, produce the closing pack |
| 6 | Auditor | Review the month, sign the report |
| 7 | Accountant + manager | Year close through assembly approval, year-end statements |
| 8 | Residents | Check their year-end statement matches what they paid |

## Changing the plan

Add a journey when an epic gains a main flow or a persona. Keep the goal free of clicks and screen names, name the preset that holds the expected state, and add the journey to its role issue.
