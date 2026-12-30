# J-ACC-07: fix a wrong tariff for several units and correct the accruals

Build abfdfb10, preset F5 (Eylül closed, reclosed as v2), ACCOUNTANT, 1280x800 and 375x812. Stories 07-11, 09-08.

## Steps
Closed Eylül 2026, "Düzeltme yollarını gör", "Alacak dekontu veya iptal-yeniden düzenleme", "Daire ve Borç Seç", A Blok D:3, Eylül debt; credit note amounts -5, 0, -0,01, 0,001, abc, 5000, 1500, 1.500,00, 1499,99; "İptal ve Yeniden Düzenleme" 5, -5, 0, 0,001, abc; picked a second debt; then credit note 100 with a reason, send; "Finans Masası > Düzeltmeler".

## Result
Completed. -5, 0, -0,01, 0,001 and abc show only the inline error, no preview; 5000 and 1.500,00 are refused inline with the limit. Switching the kind empties the field and leaves no old error or preview. 100 previews ₺1.500,00 → ₺1.400,00 and is saved as pending (100.00 in the database). Bulk tariff correction is described as the site manager's. No unexpected errors. Execution **100/100**.

## Experience 75/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Düzeltme yolları" lists every path |
| efficiency | 3 | One debt per request; picking a second debt replaces the first |
| form_and_error_prevention | 5 | Every bad amount refused inline without a preview, J-ACC-07-2.jpg |
| money_readability | 4 | ₺100,00 and period on the list card, J-ACC-07-3.jpg |
| feedback_and_states | 4 | Request appears as "Onay Bekliyor" |
| copy_and_language | 4 | No internal debt number, comma decimals |
| accessibility_and_layout | 4 | 375 px list fits, J-ACC-07-3.jpg |

![preview](screens/J-ACC-07-1.jpg)
![three decimals](screens/J-ACC-07-2.jpg)
![list](screens/J-ACC-07-3.jpg)

## Earlier findings
#2176 E1-3 (preview under a refused 3-decimal amount): fixed. #2185 item 2 (one request for several debts): not changed; declined in the fix PR.

## Findings
None new.

## Ambiguities
Bulk tariff correction is the manager's by design. The request time shows the server's real date (30.12.2026) while the site clock is 19.11.2026; test-clock artefact. The declined batch request is taken as an accepted product decision.
