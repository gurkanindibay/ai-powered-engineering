# J-ACC-07: fix a wrong tariff for several units and correct the accruals

Build 5cb020f8, preset F5 (fresh site), ACCOUNTANT, 1280x800 and 375x812. Stories 07-11, 09-08.

## Steps
Closed Eylül 2026, "Düzeltme yollarını gör", credit note, "Daire ve Borç Seç", pick A Blok D:3 (fails); typed the debt number from the database; "Finans Masası > Düzeltmeler", "Toplu Tarife Düzeltmesi".

## Result
Blocked. The flat list now opens, but picking a flat shows "İstenen kayıt veya kaynak bulunamadı." (404), so the debt cannot be chosen. Only with an internal debt number read from the database was a ₺100,00 credit note saved (PENDING) and listed. The bulk tariff button opens "Erişim Engellendi". Execution **45/100** (goal 0, figures 30, ledger 15, errors 404 and 403: 0).

## Experience 36/100 (Rework)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 3 | Entry below the fold of the closed month |
| efficiency | 1 | Cannot be completed, J-ACC-07-1.jpg |
| form_and_error_prevention | 2 | Only an unexplained "Borç No" remains |
| money_readability | 2 | No debt amount or preview on the form |
| feedback_and_states | 3 | The sent request is now listed with its status; error and 403 give no next step, J-ACC-07-2.jpg |
| copy_and_language | 3 | Paths explained plainly; requester shown by e-mail |
| accessibility_and_layout | 4 | 375 px list fits, J-ACC-07-3.jpg |

![picker error](screens/J-ACC-07-1.jpg)
![bulk denied](screens/J-ACC-07-2.jpg)
![list on phone](screens/J-ACC-07-3.jpg)

## Earlier findings
#1780 (accountant cannot pick a debt): still broken in a new form (was 403, now 404), regression. #1781 (no list or status of filed corrections): fixed.

## Findings
T4-06 (Critical), T4-07 (Medium); T4-03 also shows here.

## Ambiguities
Bulk tariff correction is stated to be the manager's, so the refusal is intended; offering the button to the accountant is not.
