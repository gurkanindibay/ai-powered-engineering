# J-ACC-07: fix a wrong tariff for several units and correct the accruals

Build 0f52fa11, preset F5 (Eylül closed as v2), ACCOUNTANT, 1280x800 and 375x812. Stories 07-11, 09-08.

## Goal
Fix a wrong tariff for several units and correct the accruals.

## Steps
Closed Eylül 2026, "Düzeltme yollarını gör", "Alacak dekontu veya iptal-yeniden düzenleme", "Daire ve Borç Seç", A Blok D:3, Eylül debt; credit note amounts -5, 0, -0,01, 0,001, abc, 5000, 1500, 1.500,00, 1499,99; "İptal ve Yeniden Düzenleme" 5, -5, 0, 0,001, abc; picked a second debt (D:5); then credit note 100 with a reason, send; "Finans Masası > Düzeltmeler".

## Result
Completed. -5, 0, -0,01, 0,001 and abc show only the inline error, no preview; 5000, 1500 and 1.500,00 are refused inline with the limit. 1499,99 previews ₺0,01. Reissue at 5 previews ₺1.500,00 → ₺5,00 with "İptal edilecek gecikme tazminatı: ₺175,00". Credit note 100 previews ₺1.500,00 → ₺1.400,00 and is saved as pending (100.00 in the database). Bulk tariff correction is described as the site manager's. No unexpected errors; v_integrity_violations 0. Execution **100/100**.

## Experience 75/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Düzeltme yolları" lists every path, but it sits below the flat list of the closed month |
| efficiency | 3 | One debt per request; picking D:5 replaces D:3, and bulk correction is the manager's |
| form_and_error_prevention | 5 | Every bad amount refused inline without a preview, screenshot 1 |
| money_readability | 4 | Card shows ₺100,00 and period but not the debt before and after |
| feedback_and_states | 4 | The request appears as "Onay Bekliyor" with a counter |
| copy_and_language | 4 | The requester's own pending request offers "Reddet"; request time 01.01.2027 is the server clock |
| accessibility_and_layout | 4 | 375 px list fits, screenshot 3; seven tab chips take three rows |

![impact preview](screens/J-ACC-07-1.jpg)
![correction paths](screens/J-ACC-07-2.jpg)
![list on phone](screens/J-ACC-07-3.jpg)

## What would make each score a 5
- findability (4): Put "Düzeltme yollarını gör" at the top of the closed month next to the history link.
- efficiency (3): Allow selecting several debts with one reason, each with its own preview line and a total.
- money_readability (4): Show "₺1.500,00 → ₺1.400,00" on the list card.
- feedback_and_states (4): Say on the card who must approve it.
- copy_and_language (4): Label the requester's own action "Geri çek".
- accessibility_and_layout (4): On a phone make the desk tabs one scrollable row.

## Earlier findings
#2176 E1-3 (preview under a refused 3-decimal amount): still fixed. #2227 UX6-9 (one debt per request): unchanged, declined in PR #2209.

## Findings
None new.

## Ambiguities
Bulk tariff correction is the manager's by design. The request time shows the server's real date while the site clock is 19.11.2026; test-clock artefact.
