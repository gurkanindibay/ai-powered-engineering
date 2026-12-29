# J-ACC-05: close the year through the assembly approval and issue year-end statements

Build a4fca20a, preset F5 (fresh), ACCOUNTANT, clock 2027-01-15, 1280x800 and 375x812. Stories 07-17, 07-20, 07-26.

## Steps
Close Eylul, Ekim, Kasim and Aralik with the wizard; "Mali yil"; "Yil sonu kapanisini baslat", checks, summary, two warning reasons, "Yili kapat"; year pack, flat statements (list across widths 1280/375/768), audit report. Auditor (added for this run) signs; manager records the assembly approval. Resident A-5 tenant opens the yearly statement.

Setup not done through the UI (test-stack timers are off): December accrual by a clock tick, the 2026 year row inserted as CLOSING in the database, auditor password set in the test database, state reloaded.

## Result
Closed, signed and locked ("2026 · Kilitli", "Karar #1 · Onaylandi"). Screen, pack and audit report agree with each other: income 39.752,50, receivables 21.002,50, flats 1.500,00 + 4.715,00 + 3.107,50 + 3.107,50 + 6.322,50 + 2.250,00. They do not agree with the late fees accrued by 31.12.2026: 1.352,50 in the accrual rows, 752,50 in the year-end figures (600,00 missing; A-5 shows 322,50 instead of 612,50). Execution **50/100** (with setup 20, figures 0, ledger 15, errors 15).

## Experience 75/100 (Looks fine, broken)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Mali yil" in the site header |
| efficiency | 4 | Short wizard |
| form_and_error_prevention | 5 | Checks, required warning reasons, confirmation, J-ACC-05-1.jpg |
| money_readability | 2 | Yearly statement 6.322,50 sits above a live total of 8.225,00 and omits 290,00 of 2026 late fee, J-ACC-05-2.jpg |
| feedback_and_states | 4 | "Denetciye ve yoneticiye bildirim gonderildi." |
| copy_and_language | 4 | Months by name; decision line shows "2027-01-15" |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-05-3.jpg |

![confirm](screens/J-ACC-05-1.jpg)
![tenant yearly statement](screens/J-ACC-05-2.jpg)
![statements on phone](screens/J-ACC-05-3.jpg)

## Earlier findings
#2090 H1-3 (width change drops the year statements list): fixed. #2088 F1-3 (duplicate warning, "[Uyari]" and ISO months in the audit report): fixed on screen and PDF. #2088 F1-5 (yearly statement at the bottom): fixed, it is above the debt cards. #2090 H1-2 and H1-4 (auditor banner and receipt 403): fixed. #2088 F1-1 and F1-4: fixed. #2088 F1-2: partial, see findings. #2006 (preset breakdown amounts): fixed.

## Findings
1. High: year-end figures omit late fee accrued before the first daily accrual row (600,00 on this data).
2. Medium: that opening late-fee posting moves to the latest accrual date every day; on 19.11 the journal showed 175,00 dated 19.11.2026, after 15.01.2027 it shows 2,50 on 19.11 and 175,00 on 15.01.2027.
3. Low: ISO date in the assembly decision line.

## Ambiguities
The year-end pack still tags warnings "[Uyari]" in its mixed warnings-and-findings section; taken as intended. The auditor-signature and assembly steps are not the accountant's.
