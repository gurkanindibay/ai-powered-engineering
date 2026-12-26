# J-AUD-02: Sign the audit report and see that it is recorded

Build `5010196d`, role AUDITOR, 1280x800 and 375x812.

## Setup
No preset has a finished fiscal year. On a fresh `F2` site (same database) the manager accrued all
12 months of 2026, closed them through December and closed fiscal year 2026 (clock 2027-01-05),
through the API. The e2e stack runs no background scheduler, so the year was put into `CLOSING`
with one SQL row, which is what the scheduler does in production. The auditor was invited through
the professionals API and activated.

## Steps (9 clicks)
Mali yıl, Yıl sonu denetim raporu, download, İmzala, "Onay" + summary, İmzayı gönder; signed again.

## Result
The signature is listed, but the report stays "İmza bekliyor" for ever although there is exactly
one auditor (#1771). Year figures on screen (Gelir ₺39.000,00, Toplam borç ₺39.000,00) equal the
sum of the 2026 charges. Ledger health GREEN.

**Execution 80/100** (goal with recovery 20, numbers 30, invariants 15, no errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Mali yıl, then the report button |
| efficiency | 4 | 9 clicks |
| form_and_error_prevention | 2 | no figures, "Onay" preselected, no confirmation (#1773) |
| money_readability | 2 | the signed report has no amounts (screens/J-AUD-02-3.jpg) |
| feedback_and_states | 1 | "İmza bekliyor" and "İmzala" after signing (screens/J-AUD-02-2.jpg) |
| copy_and_language | 2 | "Durum PENDING" in the PDF, e-mail as signer |
| accessibility_and_layout | 4 | labelled controls, fits 375 px |

**Experience 43/100. Quadrant: Rework.**

![closed months out of order](screens/J-AUD-02-1.jpg)
![signed but pending](screens/J-AUD-02-2.jpg)
![report screen](screens/J-AUD-02-3.jpg)

## Earlier findings
Fixed: #1580 (signing flow exists and is locked with an explanation before year end), #1581.

## Findings and suggestions
- #1771 (Critical, fact) sole auditor's signature never completes the report; same root as #1717.
- #1773 (High, fact) report has no figures; raw "PENDING".
- #1766 (Medium, fact) closed months sorted alphabetically.
- #1717 also reproduced on this site (month review stays "İnceleme bekliyor").

## Ambiguities
- Should a signature with no monthly review done be allowed? All 12 months were unreviewed and
  signing was offered without any warning.
