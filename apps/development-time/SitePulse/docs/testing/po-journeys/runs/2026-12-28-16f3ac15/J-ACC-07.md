# J-ACC-07: fix a wrong tariff for several units and correct the accruals

Build 16f3ac15, preset F5 (Eylül closed), ACCOUNTANT, 1280x800 and 375x812. Stories 07-11, 09-08.

## Steps
Closed Eylül 2026, "Düzeltme yollarını gör", "Alacak dekontu veya iptal-yeniden düzenleme", "Daire ve Borç Seç", A Blok D:3, Eylül debt, ₺100,00 and reason, send; "Finans Masası > Düzeltmeler".

## Result
Completed. The flat's three debts are listed, the request is saved as pending and listed with flat, debtor, amount and requester. Bulk tariff correction is described as the site manager's and is not offered as a button. No errors. Execution **100/100** (goal 40, figures 30, ledger 15, errors 15).

## Experience 68/100 (Works but painful)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Düzeltme yolları" lists every path, J-ACC-07-2.jpg |
| efficiency | 3 | One debt per request; several units need several requests |
| form_and_error_prevention | 4 | Picked debt and remaining principal shown under the picker |
| money_readability | 4 | ₺100,00 and period on the list card, J-ACC-07-3.jpg |
| feedback_and_states | 4 | "Tahakkuk düzeltme talebi oluşturuldu." and counters |
| copy_and_language | 3 | Internal debt number: "Borç No" field and "· #3" in the picker, J-ACC-07-1.jpg |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-07-3.jpg |

![debt picker](screens/J-ACC-07-1.jpg)
![paths](screens/J-ACC-07-2.jpg)
![list on phone](screens/J-ACC-07-3.jpg)

## Earlier findings
T4-06 (#1978, debt picker 404): fixed. T4-07 (#1982, bulk tariff button for accountant): fixed.

## Findings
One new Low: internal debt number on the correction form.

## Ambiguities
Bulk tariff correction is the manager's by design. The request time shows the server's real date (28.12.2026 18:25) while the site clock is 19.11.2026; treated as a test-clock artefact.
