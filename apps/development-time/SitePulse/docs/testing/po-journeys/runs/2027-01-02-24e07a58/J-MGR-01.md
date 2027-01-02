# J-MGR-01: site setup

Build `24e07a58`, F0, Turkish UI, Chromium, 1280×800 and 375×812.

## Result

Goal completed: created two house types with exact monthly prices ₺1.250,75 and ₺1.500,50, created block A with six units, and imported one resident by CSV and one by an XLSX file, including Turkish characters. After reload and sign-in, the residents screen showed six units and two owner-occupied units. A duplicate unit was rejected with the Turkish message “A Blok D:1 zaten var”. The day-one checklist links to the setup steps.

Execution: 70/100 (goal 40, observed prices 30, ledger invariants not checked 0, unexpected network error 0). The E2E build requested `/api/v1/dev/users` and received 404; this stack explicitly disables development routes, so it is not recorded as a product defect.

Experience: 75/100 (all seven rubric dimensions 4/5; checklist, picker, confirmation, mobile layout and localized feedback observed; not a human usability study).

## Findings and limitations

No confirmed product defects or raw enum values were observed in these steps. CSV and one generated XLSX were tested; delivery of activation email, first accrual, ledger invariants, and more complex import cases were not tested. No conclusion about the previously reported ownerless-unit accrual defect is possible. Reload signs out in the E2E build and displays an explanation; do not treat this as evidence of production session behavior.

## Ambiguities

None encountered for the exercised path.
