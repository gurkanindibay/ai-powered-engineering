# J-ACC-03: produce and check the monthly closing pack

Build 0f52fa11, preset F5, ACCOUNTANT, 1280x800 and 375x812. Story 07-14.

## Goal
Download the pack and check that it adds up.

## Steps
Downloaded the pack from the wizard result (1 click); then opened the closed month, used "Kapanış geçmişine git" and downloaded "Kapanış paketi v1 (PDF)". Both files have identical text.

## Result
Completed. PDF: accrued ₺10.100,00 (₺9.750,00 dues + ₺350,00 late fee), collected ₺6.750,00, open ₺3.350,00; flat rows 1.500,00 x3 + 1.675,00 x2 + 2.250,00 = 10.100,00 (D:7 "Tahakkuk yok"); trial balance 22.250,00 = 22.250,00; reconciliation difference 4.850,00 shown as a calculation "₺3.350,00 - (-₺1.500,00) = ₺4.850,00" followed by the reason text. Execution **100/100**.

## Experience 86/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Offered on the result screen and in the closing history |
| efficiency | 5 | "Kapanış geçmişine git" at the top of the closed month jumps to the download, screenshot 1 |
| form_and_error_prevention | 4 | No input; the download itself asks for nothing |
| money_readability | 5 | Rows, totals and the difference calculation reconcile |
| feedback_and_states | 4 | Only the browser download shows that something happened |
| copy_and_language | 4 | "Kapanışta (sabit)" and "Kapanıştan sonra (güncel)" repeat "Tahsil" and "Düzeltme" |
| accessibility_and_layout | 4 | 375 px fits; the figures are plain left-aligned text lines on the phone |

![closing history](screens/J-ACC-03-1.jpg)
![closed month on phone](screens/J-ACC-03-2.jpg)

## What would make each score a 5
- form_and_error_prevention (4): Name the version and month on a short in-app confirmation so the wrong pack is not taken for the current one.
- feedback_and_states (4): Show a toast with the downloaded file name.
- copy_and_language (4): Label the second block as changes since closing ("Kapanıştan sonra tahsil edilen").
- accessibility_and_layout (4): Put the two closing blocks in cards with right-aligned amounts, like the flat rows.

## Earlier findings
Two closing times (#2003): still fixed. #2225 UX4-6 (history button at the bottom): fixed, "Kapanış geçmişine git" sits above the closing record. #2226 UX5-4 (difference in words only): fixed, the pack now prints the "Hesap" line with the amounts.

## Findings
None new.

## Ambiguities
Account 120 is negative (-₺1.500,00) because receipts for months not yet accrued are booked to receivables; the pack explains it in words but does not split ₺4.850,00 by cause. Booking rule needs an owner decision; not scored against the journey.
