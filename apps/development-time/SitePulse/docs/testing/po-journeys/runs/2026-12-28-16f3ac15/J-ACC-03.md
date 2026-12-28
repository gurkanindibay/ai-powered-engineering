# J-ACC-03: produce and check the monthly closing pack

Build 16f3ac15, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 07-14.

## Goal
Download the pack and check that it adds up.

## Steps
From the wizard result (1 click); the closed month also offers "Kapanış paketi v1 (PDF)" under "Kapanış geçmişi".

## Result
Completed. PDF: accrued 10.100,00 (9.750,00 dues + 350,00 late fee), collected 6.750,00, open 3.350,00, per-flat rows, trial balance 22.250,00 = 22.250,00, reconciliation difference 4.850,00 explained. Equal to the screen. No errors. Execution **100/100**.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Offered on the result screen and in the closing history |
| efficiency | 4 | History button is below the fold, J-ACC-03-1.jpg |
| form_and_error_prevention | 4 | No input |
| money_readability | 4 | Difference is explained in words; reader still has to work it through |
| feedback_and_states | 4 | Download starts |
| copy_and_language | 4 | Turkish; one close time (19.11.2026 03:00) in both places |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-03-2.jpg |

![history](screens/J-ACC-03-1.jpg)
![mobile](screens/J-ACC-03-2.jpg)

## Earlier findings
T4-02 (#2003, two closing times): fixed.

## Findings
None new.

## Ambiguities
Account 120 is still negative (-1.500,00) because receipts for months not yet accrued are booked to receivables; the pack explains it. Booking rule needs an owner decision.
