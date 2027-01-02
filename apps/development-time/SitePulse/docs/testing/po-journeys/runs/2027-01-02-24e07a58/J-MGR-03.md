# J-MGR-03: collections and reminders

Build `24e07a58`, F5, Turkish UI, Chromium, 1280×800 and 375×812.

## Result

The manager opened November collections, selected the overdue filter and confirmed a reminder for A-2. The confirmation showed the recipient and ₺3.122,50, including ₺1.600,00 earlier debt. The screen reported success and the backend recorded an email notification request (the test sender logs rather than delivering mail). A-4 showed ₺1.522,50, matching the preset's November amount. The mobile list retained the selected overdue filter. Five automated ledger checks passed; seven manual checks were not run.

Execution 100/100: goal 40, observed expected amount 30, automated ledger checks 15, no unexpected application errors observed 15. Experience 75/100 (seven dimensions 4/5).

## Findings and limits

No confirmed product defect, exposed enum or English error was observed. Real email delivery and each individual row were not checked.

## Ambiguities

The backend logged the notification title as October while November was selected and the displayed total included older debt. It is unclear whether the title is intended to identify the oldest included period; message content and intended naming need product clarification. No defect is asserted on this evidence.
