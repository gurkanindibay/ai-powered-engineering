# J-ACC-07: tariff and accrual corrections

Build `24e07a58`, F5, accountant and manager, Chromium desktop and mobile.

The accountant selected A-2 and its October tenant debt without a 403 or internal ID, saw a ₺1.500 → ₺1.400 preview and submitted a ₺100 credit. A separate manager approved it. After the accountant closed September, the manager's bulk tariff screen previewed two affected debts totaling ₺3.000 → ₺2.800 and created two requests; the accountant approved both. After reload the desk total was ₺10.787,49, down ₺330,01 from ₺11.117,50 (₺300 principal plus ₺30,01 fee reductions). Five automated ledger checks passed; seven manual checks not run. The earlier debt-picker 403 was not reproduced.

The bulk result showed English “Liability is already PAID” messages, internal IDs and CR-4/CR-5 codes for four skipped paid debts. Filed [#2323](https://github.com/gurkanindibay/ai-powered-engineering/issues/2323). Execution 85/100: goal 40, amounts 30, automated ledger 15, console/network not independently reviewed 0. Experience 68/100: language 2 for the result, other dimensions 4. Bulk submission is manager-only; the accountant approved it. No separate permanent tariff change was tested.
