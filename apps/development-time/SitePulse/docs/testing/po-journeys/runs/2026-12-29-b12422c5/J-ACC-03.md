# J-ACC-03: produce and check the monthly closing pack

Build b12422c5, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 07-14.

## Goal
Download the pack and check that it adds up.

## Steps
From the wizard result (1 click); then again from "Kapanış geçmişi" on the closed month (same text).

## Result
Completed. PDF: accrued ₺10.100,00 (₺9.750,00 dues + ₺350,00 late fee), collected ₺6.750,00, open ₺3.350,00; flat rows 1.500,00 x3 + 1.675,00 x2 + 2.250,00 = 10.100,00 (D:7 "Tahakkuk yok"); trial balance 22.250,00 = 22.250,00; reconciliation difference 4.850,00 (3.350,00 - (-1.500,00)) explained. All amounts use a decimal comma. Execution **100/100**.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Offered on the result screen and in the closing history |
| efficiency | 4 | History button is at the bottom of the closed month, J-ACC-03-1.jpg |
| form_and_error_prevention | 4 | No input |
| money_readability | 4 | Difference is explained in words; reader still has to work it through |
| feedback_and_states | 4 | Download starts |
| copy_and_language | 4 | Turkish; explains how late fees are dated |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-03-2.jpg |

![history](screens/J-ACC-03-1.jpg)
![mobile](screens/J-ACC-03-2.jpg)

## Earlier findings
Two closing times (#2003): still fixed.

## Findings
None new.

## Ambiguities
Account 120 is negative (-₺1.500,00) because receipts for months not yet accrued are booked to receivables; the pack explains it. Booking rule needs an owner decision.
