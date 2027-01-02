# J-MGR-06: tenancy change and exit balance

Build `24e07a58`, F8_CAPITAL, Chromium, Turkish UI, desktop and 375×812.

Moved Selin Demir out of A-2 effective 19 November. The screen showed her ₺3.122,50 debt, ₺0 advance and explained the debt remains hers. Created a new tenant and moved them in on the same date. History showed Selin ended with ₺3.122,50 debt and the new tenancy active. In collections, the debtor picker separately listed Selin; collected ₺3.122,50 and the receipt identified Selin, with ₺3.000 principal and ₺122,50 late fee. After reload the new tenant remained visible. Five automated ledger checks passed; seven manual checks not run.

Execution 100/100 (goal 40, amounts 30, automated invariants 15, no unexpected errors 15); experience 75/100 (seven dimensions 4/5). No raw enum or English error observed. The exiting tenant had no advance; advance refund and transfer, including the earlier advance-related findings, remain unverified. No ambiguity encountered on the exercised debt path.
