# Ambiguities, run 2026-12-29-b12422c5

Requirements that were unclear, with the decision the tester took. These are not filed as defects.

| # | Question | Decision |
|---|---|---|
| 1.1 | Is owner plus tenant on one flat with is_resident unspecified/yes an error? | Refusal treated as correct |
| 1.2 | Decision dates use the host clock, not the preset date | Test-clock effect, not a defect |
| 1.3 | Value date 30.09 still allocates to Oct/Nov debts with fees to booking date | Intended |
| 1.4 | Virtual-IBAN transfer from another flat's owner pays that flat's debt while a name-only non-debtor goes to advance | Intended |
| 1.5 | Refund and correction requests dated by host clock | Test-clock effect |
| 1.6 | Dues list SAKİN column lists debtors, not current occupants | Intended; recorded as UX suggestion |
| 2.1 | Single manager approves own sale-month split (Tek yönetici onayı) | Single-manager fallback by design; not filed |
| 2.2 | Project start date defaults to the first due date, not the site date | Intended; not filed |
| 2.3 | Single manager may approve a waiver but a payment plan needs a second person | Not filed |
| 2.4 | Announcement publish dates use the server date, not the simulated site date | Test-clock limitation |
| 2.5 | Title transfer of owner-occupied D:6 offers 'Avansı kiracı hesabına aktar' though there is no tenant | Not filed; option not submitted |
| 2.6 | Reminder from the flat workspace is dated with the server date, dunning run with the site date | Simulated-clock limitation; not filed |
| 3.1 | May residents see the site's collected total? | Yes, decided in EPIC-10 requirement (#2152); not a defect. |
| 3.2 | Ayşe owes nothing in F5; who walks the payment in J-RES-01? | Selin (tenant). |
| 3.3 | Sandbox provider tab cannot be driven | Approved by HTTP; its CSP console error not counted. |
| 3.4 | Household invite creates an account without manager approval | Intended. |
| 3.5 | Fault report stamped with real clock | Test-clock artefact. |
| 3.6 | Owner with advance 1.250 still shows capital debt 5.000 (advance not auto-offset) | Taken as intended for capital installments. |
| 4.1 | J-ACC-02 'clearing a blocked auto-close' has no accountant control | Means being told why and closing manually |
| 4.2 | Account 120 negative in the closing pack trial balance | Explained in the pack; booking rule needs an owner decision |
| 4.3 | Bulk tariff correction is manager-only | By design |
| 4.4 | Correction request timestamp shows real date 29.12.2026 while site clock is 19.11.2026 | Test-clock artefact |
| 4.5 | Should the accountant be able to run the heating split | Read-only is intended |
| 4.6 | Does J-ACC-05 scripted setup count as recovery | No deduction (previous run's convention) |
| 5.1 | Is the account name plus a digit ('Mert Deneme 1') an acceptable password? | Accepted as before; suggestion only |
| 5.2 | Should a month with only vacant flats be recorded? | Intended; blocking a later accrual is the defect |
| 5.3 | Edit form strips ', <city>' from the address and saving stores the stripped value | Treated as intended (city is stored separately) |
| 5.4 | Year rows for fiscal_years are not created in e2e mode (start job does not run) | Inserted the CLOSING row for my own test database, then closed the year on screen; not filed |
| 6.1 | Decisions and refunds are stamped with the real clock, not the site date | Test-clock effect |
| 6.2 | December close omits the 500,00 collected on a debt cancelled before that close | Recorded within the #2165 regression, not separately |
| 6.3 | Departed tenant is told to get an invite link and home shows no movements | Acceptable |
