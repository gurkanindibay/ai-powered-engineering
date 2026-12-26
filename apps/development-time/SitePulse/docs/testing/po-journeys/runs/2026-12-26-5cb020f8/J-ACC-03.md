# J-ACC-03: produce and check the monthly closing pack

Build 5cb020f8, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 07-14.

## Goal
Download the pack and check that it adds up.

## Steps
From the wizard result (1 click), and again from the closed month (chip, scroll, "Kapanış paketi v1 (PDF)", 3 clicks). Both files have identical text.

## Result
Completed. PDF: accrued 10.100,00 (9.750,00 dues + 350,00 late fee), collected 6.750,00, open 3.350,00, per-flat rows, trial balance 22.250,00 = 22.250,00, reconciliation difference 4.850,00 explained. Equal to the database. No errors. Execution **100/100**.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Offered on the result screen and in the closing history |
| efficiency | 4 | History button is below the fold, J-ACC-03-2.jpg |
| form_and_error_prevention | 4 | No input |
| money_readability | 4 | Difference is explained in words; reader still has to work it through |
| feedback_and_states | 4 | Download starts |
| copy_and_language | 4 | Turkish; two different close times on one screen (T4-02) |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-03-3.jpg |

![closed month](screens/J-ACC-03-1.jpg)
![history](screens/J-ACC-03-2.jpg)
![mobile](screens/J-ACC-03-3.jpg)

## Earlier findings
#1725 (trial balance layout and reconciliation, e-mail in the PDF): fixed. #1719 header: fixed.

## Findings
T4-02 (Low).

## Ambiguities
The 120 balance is still negative (-1.500,00) because receipts for months not yet accrued are booked to receivables; the pack now says so. Booking rule needs an owner decision.
