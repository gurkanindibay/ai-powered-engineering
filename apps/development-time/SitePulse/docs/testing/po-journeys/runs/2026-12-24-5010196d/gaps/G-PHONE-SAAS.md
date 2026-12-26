# G-PHONE-SAAS: SaaS admin journeys on a phone

Build 744e6567, 375x812, presets F5, F2, F1, clock 2026-11-19, SaaS admin then a new site manager. Role issue #1444.

## Verdicts

| Journey | Phone verdict | Execution | Experience | What a phone user hits |
| --- | --- | --- | --- | --- |
| J-SAAS-01 onboard a site | Works; buttons pinned, one-time password screen fits | 100 | 75 | Clipped helper text and two-line button (#1708) |
| J-SAAS-02 credentials and renewal | Renewal works (confirm, step-up, new password). The manager's forced password change fails after one wrong try (#1797, commented) | 60 | 50 | Field keeps one character or none after the banner |
| J-SAAS-03 health across sites | Works; KPIs reconcile and fit | 100 | 79 | Three stacked filters push the first card below the fold; manager name and e-mail cut (#1723) |
| J-SAAS-04 delete an empty site | Works; search, typed name, toast | 100 | 86 | Name to type cut off in the field label (#1708); 29 px "Sil" (#1844) |
| J-SAAS-05 isolation and audit records | Works; detail screen fits | 100 | 71 | Filters take half the first screen; relative time only (#1750) |
| J-SAAS-06 management company | Works: create, bind, invoice, open invoice, delete dialog | 100 | 68 | Company and invoice titles cut off (#1763); members not listed (#1764); delete dialog does not name the company |

J-SAAS-02 execution: the admin part works, but the manager did not get in (goal 0), figures correct (30), ledger GREEN (15), no console errors (15) = 60.
J-SAAS-06: adding a member was opened but not saved.

Experience scores (findability, efficiency, forms, money, feedback, copy, layout): 01 = 5,5,3,4,4,3,4; 02 = 5,3,2,4,2,4,1; 03 = 5,5,4,4,4,4,3; 04 = 5,5,5,4,5,4,3; 05 = 4,4,4,4,4,4,3; 06 = 5,4,3,4,3,4,3.

## Screenshots
![site card](screens/G-PHONE-SAAS-1.jpg)
![company portfolio](screens/G-PHONE-SAAS-2.jpg)

## New issues
None. Comments added on #1797, #1723 and #1844. Ledger health GREEN.

## Checked and fine
Sign-in, home KPIs, search, site detail, edit form, delete dialog and result, company form, site picker, portfolio numbers (receivables ₺11.117,50, fee ₺3.500,00, invoice ₺4.200,00 with ₺700,00 VAT), audit event detail, "Siteler" tab, Kuveyt Türk screen (buttons only, not exercised), profile.

## Ambiguities
- The company delete dialog says site links and memberships are removed but shows no name; judged a small copy gap, not filed.
