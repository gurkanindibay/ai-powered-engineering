# J-ACC-07: fix a wrong tariff for several units and correct the accruals

Build b12422c5, preset F5 (Eylül closed), ACCOUNTANT, 1280x800 and 375x812. Stories 07-11, 09-08.

## Steps
Closed Eylül 2026, "Düzeltme yollarını gör", "Alacak dekontu veya iptal-yeniden düzenleme", "Daire ve Borç Seç", A Blok D:3, Eylül debt; credit note amounts -5, 0, -0,01, 0,001, abc, 5000, 1500, 1.500,00, 1499,99; "İptal ve Yeniden Düzenleme" 5, -5, 0, 0,001, abc, empty; then credit note 100 with a reason, send; "Finans Masası > Düzeltmeler".

## Result
Completed. -5, 0 and -0,01 show only the inline error, no preview; 5000 and 1.500,00 are refused inline with the limit. 100 previews ₺1.500,00 → ₺1.400,00 and is saved as pending (100.00 in the database) with flat, debtor, amount and requester. Bulk tariff correction is described as the site manager's. v_integrity_violations empty, no unexpected errors. Execution **100/100**.

## Experience 71/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Düzeltme yolları" lists every path |
| efficiency | 3 | One debt per request; several units need several requests |
| form_and_error_prevention | 4 | Inline limit, J-ACC-07-1.jpg; a 3-decimal amount still gets a preview, J-ACC-07-2.jpg |
| money_readability | 4 | ₺100,00 and period on the list card, J-ACC-07-3.jpg |
| feedback_and_states | 4 | Request appears as "Onay Bekliyor" |
| copy_and_language | 4 | No internal debt number, comma decimals |
| accessibility_and_layout | 4 | 375 px fits |

![limit](screens/J-ACC-07-1.jpg)
![three decimals](screens/J-ACC-07-2.jpg)
![list](screens/J-ACC-07-3.jpg)

## Earlier findings
#2148 F1-1: partly fixed. The reported -5 and 0 cases are fixed; an amount with three decimals still gets an effect preview.

## Findings
New (Low): an amount refused for having more than 2 decimals (0,001) still shows an effect preview: credit note "₺1.500,00 → ₺1.500,00 (fark ₺0,00)", cancel-and-reissue "₺1.500,00 → ₺0,00 (fark -₺1.500,00)". Switching the kind to cancel-and-reissue also leaves that error and preview under the then empty field.

## Ambiguities
Bulk tariff correction is the manager's by design. The request time shows the server's real date (29.12.2026) while the site clock is 19.11.2026; treated as a test-clock artefact.
