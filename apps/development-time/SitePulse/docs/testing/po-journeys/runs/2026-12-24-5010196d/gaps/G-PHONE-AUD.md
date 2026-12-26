# G-PHONE-AUD: auditor journeys on a phone

Build 744e6567, 375x812. Presets F10_GOVERNANCE (three closed months, two bank lines) and F2 (closed fiscal year 2026); role AUDITOR, exactly one auditor per site. Setup (auditor invite, closes, year close) through the API and one SQL row for the year's CLOSING state, as in the first run. Role issue #1443.

## Verdicts

| Journey | Phone verdict | Execution | Experience | What a phone user hits |
| --- | --- | --- | --- | --- |
| J-AUD-01 review a closed month | Defect: screens fit, but the finding is silently lost and the review toast is false (#1717, commented) | 45 | 43 | Per-flat rows run on (#1844); correction paths squeezed (#1841) |
| J-AUD-02 sign the audit report | Screens fit; report stays "İmza bekliyor" after signing (#1771), no figures (#1773) | 80 | 50 | Signer shown as an e-mail |
| J-AUD-03 read-only refusals | Works; the banner fits and has "Tamam" | 100 | 75 | Tab content off screen (#1854); 30 px tabs (#1844) |
| J-AUD-04 pack and own site only | Works; pack downloads | 100 | 79 | A foreign month link shows the "yalnızca yöneticilere" banner (#1746) |
| J-AUD-05 year statements and decisions | Statements readable; the decision cannot be opened (#1786) | 60 | 54 | "Taslak" and ISO dates (#1787) |
| J-AUD-06 bank line to receipt | Works from "Tahsilat"; the receipt lacks date and flat (#1755) | - | - | Trial balance amounts break mid-number (#1840); journal receipt link 403 (#1754) not repeated here for the auditor |

J-AUD-01 execution: goal blocked (0), figures equal the snapshots (30), ledger GREEN (15), errors not awarded because the success message was false. J-AUD-06 was checked screen by screen, not as a whole task.

Experience scores (findability, efficiency, forms, money, feedback, copy, layout): 01 = 4,3,3,3,1,3,2; 02 = 4,4,2,2,1,3,5; 03 = 5,3,5,4,4,4,3; 04 = 5,5,4,4,3,4,4; 05 = 4,3,4,3,2,3,3.

## Screenshots
![tab content far down](screens/G-PHONE-AUD-1.jpg)
![trial balance](screens/G-PHONE-AUD-2.jpg)

## New issues
#1854 (Medium). Comment added on #1717: the review request replaces the pending finding and its text, and the toast says reviewed while the month stays "İnceleme bekliyor". Ledger health GREEN on both sites.

## Checked and fine
Closed month list and detail, finding form and its confirmation (buttons pinned, "geri alınamaz" readable), payments and receipts list, payment plan card, corrections, expenses, vendors, invoice limit, management terms, decision book list, access log, audit records, profile, fiscal year screen, yearly flat statements.

## Ambiguities
- The payment plan card prints "Oluşturan: manager · Onaylayan: board_president"; these are strings written by the F10 seed, so it is not judged. A real plan may show ids; not tested.
