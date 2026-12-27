# J-ACC-05: close the year through the assembly approval and issue year-end statements

Build 5cb020f8, preset F5, ACCOUNTANT, clock 2026-11-19 then 2027-01-15, 1280x800 and 375x812. Stories 07-17, 07-20, 07-26.

## Steps
"Mali yıl"; close Ekim and Kasım; close Aralık; "Yıl sonu kapanışını başlat", Kontroller, summary, two warning reasons, "Yılı kapat"; "Yıl sonu dosyasını indir", "Yıllık daire ekstreleri", "Yıl sonu denetim raporu", "Karar defteri".

Setup not done through the UI (test stack has background timers off): December accrued with the manager's API call, and the 2026 row set to CLOSING in the database (the scheduler's job).

## Result
The year was closed (database CLOSED, snapshot v1), pack and flat statements produced, statements marked "Taslak" until the assembly decision. The assembly approval (manager) and audit signature (auditor; the site has none) were not done, so statements were not made final. Execution **80/100** (with setup 20, figures 30, ledger 15, errors 15).

Figures: income 39.617,50 equals accruals plus late fees in the database. The debtor figures (9.617,50, open database total 19.617,50) are wrong because the preset's seeded receipts have an empty allocation breakdown, so the statement counts their payments twice (preset limitation, see Ambiguities; not counted against the product).

## Experience 79/100 (below the 85 execution line: Looks fine, broken)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Mali yıl" in the site header, start button on the page |
| efficiency | 4 | Short wizard |
| form_and_error_prevention | 5 | Checks, required warning reasons, confirmation, J-ACC-05-1.jpg |
| money_readability | 4 | Summary and per-flat balances clear, J-ACC-05-2.jpg |
| feedback_and_states | 4 | "Denetçiye ve yöneticiye bildirim gönderildi." |
| copy_and_language | 3 | Pre-system quarters and ISO labels in the warnings (T4-04) |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-05-3.jpg |

![warnings](screens/J-ACC-05-1.jpg)
![statements](screens/J-ACC-05-2.jpg)
![mobile](screens/J-ACC-05-3.jpg)

## Earlier findings
Mid-year sites can now close their first year (months before go-live are "Sistem öncesi"). #1787 (unexplained "Taslak", ISO dates, no total): fixed. ISO month chips: fixed.

## Findings
T4-04 (Low).

## Ambiguities
- The preset's receipts have no allocation breakdown, which doubles "Ödenen" in year statements (for example A-1 9.000,00 paid against 4.500,00 received). The seeder should record it; other testers reading year statements on F5 will see the same.
- "Close through the recorded assembly approval" includes manager and auditor steps the accountant cannot do.
