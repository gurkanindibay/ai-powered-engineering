# J-ACC-07: fix a wrong tariff for several units and correct the accruals

Build a4fca20a, preset F5 (Eylul closed), ACCOUNTANT, 1280x800 and 375x812. Stories 07-11, 09-08.

## Steps
Closed Eylul 2026, "Duzeltme yollarini gor", "Alacak dekontu veya iptal-yeniden duzenleme", "Daire ve Borc Sec", A Blok D:3, Eylul debt; first ₺5.000,00 (refused), then ₺100,00 and reason, send; "Finans Masasi > Duzeltmeler".

## Result
Completed. Debts listed by period, debtor and amount; request saved as pending and listed with flat, debtor, amount and requester name. Bulk tariff correction is described as the site manager's. Execution **100/100** (the 409 came from a deliberately wrong amount).

## Experience 71/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Duzeltme yollari" lists every path |
| efficiency | 3 | One debt per request; several units need several requests |
| form_and_error_prevention | 3 | Preview accepts an impossible amount and promises an advance, J-ACC-07-2.jpg |
| money_readability | 4 | ₺100,00 and period on the list card, J-ACC-07-3.jpg |
| feedback_and_states | 3 | Generic refusal "Islem gerceklestirilemedi"; stale banner cleared on success |
| copy_and_language | 4 | No internal debt number, J-ACC-07-1.jpg |
| accessibility_and_layout | 4 | 375 px fits |

![debt picker](screens/J-ACC-07-1.jpg)
![refused amount](screens/J-ACC-07-2.jpg)
![list](screens/J-ACC-07-3.jpg)

## Earlier findings
#2086 E1-3 (debt id in picker and "Borc No" field): fixed, no number in the picker and no such field.
#2090 H1-1 (error banner over later screens): fixed on this flow, banner gone after the successful send.

## Findings
New (Medium): a credit note of ₺5.000,00 on an unpaid ₺1.500,00 debt previews "Avansa aktarilacak: ₺3.500,00", then is refused with a generic message. The server says the credit note must be below the principal.

## Ambiguities
Bulk tariff correction is the manager's by design. The request time shows the server's real date (29.12.2026) while the site clock is 19.11.2026; treated as a test-clock artefact.
