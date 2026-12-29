# Journey run 2026-12-29-b94fac72

All 45 journeys on master `b94fac72`, local stack with test data, six parallel testers. **Overall UX grade 81/100** (previous 81), mean execution 99/100 (previous 96). The scorecard is in the per-journey reports and `run.json`.

**Not ready to ship** while #2143 is open, whatever the averages say.

## Findings by category
Tracker: #2150.

### A. Dues accrual and advances
- #2143 (A1, Critical): scheduled accrual no longer applies advances, so a resident with credit is charged late fees

### B. Accrual feedback
- #2144 (B1, Medium): accrual that skips flats shows a success message with English reasons and internal unit ids

### C. Figures not refreshed
- #2145 (C1, Medium): regression: screens keep old figures after a waiver, a refund or a rejected bank line

### D. Move-out
- #2146 (D1, Medium): regression: a moved-out tenant still sees "Blok D:0" and an empty receipts list

### E. Money figures that disagree
- #2147 (E1, Medium): statements and totals show different figures for the same flat or period

### F. Amounts and number format
- #2148 (F1, Low): negative credit note is previewed, and some amounts use a decimal point

### G. Screen and report text
- #2149 (G1, Low): year-end pack tags, truncated titles and a missing import warning label

### H. Privacy decision
- #2152 (H1, Low): decide whether residents may see contractor tax number, IBAN and collected total

## Closed issues from the last run
42 items were rechecked on screen: 41 fixed, 1 partly. #2108 to #2113 and #2115 to #2121 are fixed. #2114 is partly fixed: item C2-1 continues in #2146.

## How to read this
- Mean execution is not fully comparable with the previous run: J-ACC-05 needed scripted setup and was not deducted here (100). Under the previous run's convention it scores 80, and the mean would be 98, not 99.
- A finding was checked against code only where its issue says so; the rest are tester observations on screen.
- Some testers set up state through the API or directly in their own test databases (activation tokens, year status, clock tick); each journey report says where.
- Ambiguities are in [AMBIGUITIES.md](AMBIGUITIES.md).

## Not tested
- PDF downloads, e-mail and WhatsApp delivery
- WhatsApp hand-off and clipboard content (J-MGR-02)
- CSV file, MT940, bank feed and webhook import paths (J-MGR-05)
- A file saved by Microsoft Excel, opening balances, activation e-mail (J-MGR-01)
- Approving the A-5 split of an already paid charge; capital-project/vendor/sale side trips of the previous J-MGR-06 run
- Ledger invariants I2, I3, I5, I7, I8, I9, I12 (manual in pm_ledger_health)
- J-MGR-12 journal late-fee rows: six of seven seen on screen, total checked from the trial balance
- Whether a second reassignment can be filed on a receipt that already has one pending
- J-MGR-09 Denetim kayıtları: opened the Kayıt türü list only, no filtered export
- POST/PUT routes with a tenant token (only GET routes probed)
- Real Google sign-in (test stub only; account linked by database edit)
- The UI-approved Ece Yıldız account was not signed into; a second same-name applicant approved through the API was used for J-RES-09
- Desktop 1280x800 layout of resident screens (resident journeys walked at 375x812)
- J-ACC-10: no second existing site, so cross-site reads were probed with non-existent ids only
- F1-2 retry case on a unit with an owner but a house type without tariff (tested with flats that had neither)
- Manager-side payer_role default for API cash payments (setup only)
- The all-flats PDF on the statements screen
- Year start by scheduler (e2e tick does not run it; status set in test DB)
- Advance offset on manual accrual
- Bank file upload
- Resident year-statement PDF
- Auditor finding flow
- New tenant sign-in
