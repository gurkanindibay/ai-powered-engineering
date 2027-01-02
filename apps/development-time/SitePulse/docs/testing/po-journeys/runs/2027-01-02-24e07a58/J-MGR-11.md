# J-MGR-11: reverse and re-record a payment

Build `24e07a58`, F5, Chromium, Turkish UI, desktop and 375×812.

Recorded ₺1.522,50 on A-4; cancelled the receipt with a reason and password verification. A-4 returned to ₺1.522,50 overdue. The live cash list showed the original as “İptal edildi” and the reversal as “-₺1.522,50 İptal (iade) kaydı”, with Turkish reason. Recorded the same amount on A-2; the receipt identified its tenant and allocated ₺1.500,00 to October and ₺22,50 to November. After reload A-4 still showed ₺1.522,50. Five automated ledger checks passed; seven manual checks not run.

Execution 85/100 (goal 40, amounts 30, automated ledger 15, console/network not independently reviewed 0). Experience 75/100 (seven dimensions 4/5). The prior unmarked/positive reversal finding was not reproduced in the live cash list; the original receipt after cancellation was not reopened. No raw enum or English error observed.
