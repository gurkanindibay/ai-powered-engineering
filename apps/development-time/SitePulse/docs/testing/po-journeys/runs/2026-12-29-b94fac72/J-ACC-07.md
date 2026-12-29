# J-ACC-07: fix a wrong tariff for several units and correct the accruals

Build b94fac72, preset F5 (Eylul closed), ACCOUNTANT, 1280x800 and 375x812. Stories 07-11, 09-08.

## Steps
Closed Eylul 2026, "Duzeltme yollarini gor", "Alacak dekontu veya iptal-yeniden duzenleme", "Daire ve Borc Sec", A Blok D:3, Eylul debt; amounts 5.000, 1.500, 1.499,99, 0, -5, then 100 with a reason, send; "Finans Masasi > Duzeltmeler".

## Result
Completed. 5.000 and 1.500,00 are refused inline with the limit ("orijinal anaparadan (₺1.500,00) dusuk olmalidir"), no advance preview, no request sent. 100,00 previews 1.500,00 -> 1.400,00 and is saved as pending with flat, debtor, amount and requester. Bulk tariff correction is described as the site manager's. v_integrity_violations empty, no unexpected errors. Execution **100/100**.

## Experience 71/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Duzeltme yollari" lists every path |
| efficiency | 3 | One debt per request; several units need several requests |
| form_and_error_prevention | 4 | Inline limit, J-ACC-07-1.jpg; a negative amount still gets a preview, J-ACC-07-2.jpg |
| money_readability | 4 | ₺100,00 and period on the list card, J-ACC-07-3.jpg |
| feedback_and_states | 4 | Request appears as "Onay Bekliyor" |
| copy_and_language | 4 | No internal debt number |
| accessibility_and_layout | 4 | 375 px fits |

![limit](screens/J-ACC-07-1.jpg)
![negative](screens/J-ACC-07-2.jpg)
![list](screens/J-ACC-07-3.jpg)

## Earlier findings
#2116 D2-1 (advance preview for an impossible amount, generic refusal): fixed.
#2086 E1-3 (debt id in picker): still fixed.

## Findings
New (Low): typing -5 shows "Tutar sifirdan buyuk olmalidir" and at the same time an effect preview "1.500,00 -> 1.505,00 (fark 5,00)". Amount 0 also shows a no-change preview.

## Ambiguities
Bulk tariff correction is the manager's by design. The request time shows the server's real date (29.12.2026) while the site clock is 19.11.2026; treated as a test-clock artefact.
