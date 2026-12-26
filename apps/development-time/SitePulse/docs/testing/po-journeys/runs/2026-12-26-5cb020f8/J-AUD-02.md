# J-AUD-02: Sign the audit report and see that it is recorded

Build `5cb020f8`, preset `F2`, role AUDITOR, 1280x800 and 375x812.

## Setup
The manager (API) accrued 2026 (charges Eylül to Aralık, ₺39.000,00), recorded two cash payments
(₺6.000,00 and ₺2.500,00), closed all months and fiscal year 2026 with reasons for the two warnings.
The E2E stack runs no scheduler, so the fiscal year row was inserted as `CLOSING` with one SQL
statement. The auditor was invited in the app.

## Steps (6 clicks)
Mali yıl, Yıl sonu denetim raporu, İmzala, summary, İmzayı gönder, confirm; download.

## Result
Goal reached. Status "İmzalandı" with signer, vote and date, on screen and in the PDF. Gelir
₺39.000,00, Gider ₺0,00, Daire alacakları ₺30.500,00 (39.000 - 8.500). Ledger health GREEN.

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Mali yıl, then the report button (screens/J-AUD-02-1.jpg) |
| efficiency | 5 | six clicks |
| form_and_error_prevention | 4 | figures and confirmation; vote preselected (screens/J-AUD-02-2.jpg) |
| money_readability | 4 | totals shown; no accrued versus collected line |
| feedback_and_states | 4 | "İmzalandı" at once; warnings vanish after signing (screens/J-AUD-02-3.jpg) |
| copy_and_language | 3 | "Oy", "[Uyarı]", five repeated rows |
| accessibility_and_layout | 5 | fits 375 px |

**Experience 79/100. Quadrant: Ship-ready.**

## Previous run
Fixed: #1771 (sole auditor's signature completes the report), #1773 (figures in screen and PDF, no
"PENDING").

## Findings
T5-07 (Medium), T5-08 (Low).

## Ambiguities
- Signing with no monthly review done is allowed; warnings are shown before signing. Accepted.
- Reloading the page signs the user out with an explanation; treated as intended (test stack is
  cross-port).
