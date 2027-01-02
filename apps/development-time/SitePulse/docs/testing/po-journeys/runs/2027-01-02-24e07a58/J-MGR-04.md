# J-MGR-04: closed-month cash 

Build `24e07a58`, F7, Chromium, Turkish UI, desktop and mobile.

Selected A-3 and recorded ₺1.675,00 cash against September debt. Before saving, the preview warned that the closed September report would not change and that the receipt would be recorded in November. The receipt showed ₺1.500,00 principal plus ₺175,00 late fee and repeated the warning. Five automated ledger checks passed; seven manual checks were not run. The form was also viewed at 375×812.

A second isolated F7 run compared all `dues_period_snapshots` rows before and after the payment: their digest was unchanged. The prior missing-warning finding is not reproduced on this path. Backdated save and real receipt delivery were not tested. No exposed enum or English error observed.

Execution 100/100: goal 40, receipt amounts 30, five automated ledger checks and unchanged snapshot 15, no unexpected errors 15. Experience 75/100 (seven dimensions 4/5).
