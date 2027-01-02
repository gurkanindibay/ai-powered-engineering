# J-MGR-08: capital project and contractor payment

Build `24e07a58`, F8_CAPITAL, Chromium, Turkish UI, desktop and 375×812.

Accrued the seeded project's ₺35.000 second installment; ₺1.250 advance was applied. Collected ₺11.522,50 from A-4, of which ₺10.000 paid capital debt. The capital screen incorrectly retained the old ₺1.250 collected and reserve until browser reload; after reload both were ₺11.250. Filed [#2320](https://github.com/gurkanindibay/ai-powered-engineering/issues/2320). Paid the contractor ₺4.000,50; reserve became ₺7.249,50. Created a ₺10.000,01 project with three installments: ₺3.333,33, ₺3.333,33 and ₺3.333,35; accrued the first. Five automated ledger checks passed, seven manual checks not run.

Execution 85/100: goal 40, amounts 30, automated ledger checks 15, console/network not independently reviewed 0. Experience 61/100: findability 4, efficiency 4, form prevention 4, money readability 2 and feedback 2 (stale reserve), language 4, mobile layout 4. No raw enum or English error observed. Real contractor transfer and audit CSV were not tested.
