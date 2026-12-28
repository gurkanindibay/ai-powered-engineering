# J-ACC-05: close the year through the assembly approval and issue year-end statements

Build 16f3ac15, preset F5 (fresh), ACCOUNTANT, clock 2027-01-15 then 2027-01-21, 1280x800 and 375x812. Stories 07-17, 07-20, 07-26.

## Steps
Close Eylül, Ekim, Kasım and Aralık with the wizard; "Mali yıl"; "Yıl sonu kapanışını başlat", checks, summary, two warning reasons, "Yılı kapat"; year pack, flat statements, audit report. Then auditor (added to the site for this run) signs, and the manager records the meeting and the assembly approval.

Setup not done through the UI (test-stack timers are off): the December accrual by a clock tick and the 2026 row set to CLOSING in the database.

## Result
The year was closed, signed and locked ("2026 · Kilitli", "Karar #2 · Onaylandı"). Income 39.752,50. The debtor and paid figures are wrong: A Blok D:1 shows ₺9.000,00 paid against ₺4.500,00 received and closes at -₺3.000,00; total debt reads ₺9.752,50 while open debt due in 2026 is ₺20.615,00. Cause is the preset data (T4-05 is still broken), so it is not counted against the product. Execution **80/100** (with setup 20, figures 30, ledger 15, errors 15).

## Experience 79/100 (Looks fine, broken)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Mali yıl" in the site header |
| efficiency | 4 | Short wizard |
| form_and_error_prevention | 5 | Checks, required warning reasons, confirmation, J-ACC-05-1.jpg |
| money_readability | 4 | Per-flat balances with owner and tenant names, J-ACC-05-2.jpg |
| feedback_and_states | 4 | "Denetçiye ve yöneticiye bildirim gönderildi." |
| copy_and_language | 3 | Audit report screen and PDF show "(2026-09, 2026-12)" |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-05-3.jpg |

![warnings](screens/J-ACC-05-1.jpg)
![statements](screens/J-ACC-05-2.jpg)
![mobile](screens/J-ACC-05-3.jpg)

## Earlier findings
T5-19 (#1982): fixed, the manager gets no start button. T5-07 (#1992): fixed, warnings stay in the signed report and PDF. T5-08 (#1993): fixed. T5-09 (#1993): fixed on screen. T4-04 (#1992): partial, pre-system quarters gone but ISO months remain. T4-05 (#2006): not fixed.

## Findings
T4-05 still broken (seeded breakdown amounts are JSON numbers, the backend reads only strings and drops them). Low: changing the viewport width drops the open sub-screen.

## Ambiguities
"Close through the recorded assembly approval" includes manager and auditor steps the accountant cannot do.
