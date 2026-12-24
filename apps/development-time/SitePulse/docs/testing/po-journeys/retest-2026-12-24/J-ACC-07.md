# J-ACC-07: fix a wrong tariff for several units and correct the accruals

Build 5010196d, preset F5 (second seeded site), ACCOUNTANT, 1280x800 and 375x812. Stories 07-11, 09-08.

## Steps
Closed Eylül 2026, "Düzeltme yollarını gör", credit note, "Daire ve Borç Seç", pick a flat.

## Result
Blocked. The debt picker is refused (403), and the only other field is an internal debt number. With the number read from the database a ₺100,00 credit note was saved as PENDING, which shows that only the picker stops the path. The bulk tariff fix is stated to be the manager's. Execution **45/100** (goal blocked 0, figures 30, ledger GREEN 15, 403 and 404: 0).

## Experience 32/100 (Rework)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 3 | Entry below the fold of the closed month |
| efficiency | 1 | Cannot be completed, J-ACC-07-2.jpg |
| form_and_error_prevention | 2 | Unknown number only fails after send, J-ACC-07-3.jpg |
| money_readability | 2 | No debt amount or preview |
| feedback_and_states | 2 | No trace of the pending request |
| copy_and_language | 3 | Paths explained plainly, J-ACC-07-1.jpg; non-clickable pills look like buttons |
| accessibility_and_layout | 3 | Header truncated at 375 px |

![paths](screens/J-ACC-07-1.jpg)
![403](screens/J-ACC-07-2.jpg)
![submit](screens/J-ACC-07-3.jpg)

## Earlier findings
#1677 (entry to corrections): entry added, but it does not work (#1780). #1675 (rule codes): fixed. #1631: codes gone. #1630 (preview): none seen on this form.

## Findings
#1780 (Critical), #1781 (High).

## Ambiguities
Whether the accountant may start the bulk tariff correction. The screen says the site manager does, while the journey is assigned to the accountant.
