# J-ACC-04: reopen and reclose a month

Build `24e07a58`, F5, accountant and manager, Chromium desktop and 375×812.

The accountant requested reopening closed October with a reason; the period showed pending status, reason and that an auditor or, absent one, a manager would decide. A separate manager saw the request, confirmed the impact, verified a password and approved it. After reload the accountant saw “Düzeltiliyor”, the approver and reason, and a “Yeniden kapat” action. Added a change note and closed the month again; v1/v2 amounts remained ₺9.950,00 accrued, ₺6.750,00 collected and ₺3.200,00 open. Three snapshot rows existed (September and October versions 1 and 2). Five automated ledger checks passed; seven manual checks not run.

Execution 85/100: goal 40, amounts 30, automated ledger 15, console/network not independently reviewed 0. Experience 75/100 (seven dimensions 4/5). The earlier inability to reclose was not reproduced. No raw enum or English error observed. Auditor approval and a closure with actual revised financial data were not tested.
