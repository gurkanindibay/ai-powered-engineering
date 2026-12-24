# J-ACC-03: produce and check the monthly closing pack

Build 5010196d, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 07-14.

## Goal
Download the pack and check that it adds up.

## Steps
From the wizard result (1 click), or "Siteyi aç", "Eylül 2026 · Kapalı", scroll, "Kapanış paketi v1 (PDF)". Both paths downloaded the same file.

## Result
Completed. PDF: accrued 10.100,00, collected 6.750,00, open 3.350,00, per-flat rows, trial balance 22.250,00 = 22.250,00. Ledger GREEN, no errors. Execution **100/100**.

## Experience 71/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Offered on the result screen and in the closing history |
| efficiency | 4 | History button is below the fold |
| form_and_error_prevention | 4 | No input |
| money_readability | 3 | Trial balance cannot be reconciled, J-ACC-03-2.jpg |
| feedback_and_states | 4 | Download starts |
| copy_and_language | 4 | Turkish types and month names |
| accessibility_and_layout | 3 | Header truncated at 375 px, J-ACC-03-3.jpg |

![closed month](screens/J-ACC-03-1.jpg)
![pdf](screens/J-ACC-03-2.jpg)
![mobile](screens/J-ACC-03-3.jpg)

## Earlier findings
#1557, #1674 (raw codes), #1617 (file name), #1603: fixed. #1564 raw user id on screen: fixed (name shown).

## Findings
#1725 (Low): trial balance layout and reconciliation; e-mail instead of name in the PDF. #1719 covers the header.

## Ambiguities
The 120 balance is negative (-1.500,00) because receipts for later months are booked to receivables before accrual. It may be the seeded data or a booking rule (340 would be expected for prepayments); needs an owner decision.
