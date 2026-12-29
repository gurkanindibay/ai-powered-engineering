# J-ACC-05: close the year through the assembly approval and issue year-end statements

Build b94fac72, preset F5 (fresh), ACCOUNTANT, clock 2027-01-15, 1280x800 and 375x812. Stories 07-17, 07-20, 07-26.

## Steps
On 19.11.2026 read the D:3 journal; clock to 2027-01-15 and tick; read it again. Close Eylul, Ekim, Kasim and Aralik with the wizard; "Mali yil"; "Yil sonu kapanisini baslat", checks, summary, two warning reasons, "Yili kapat"; year pack, flat statements (list across widths 375/768/1280), audit report. Resident A-5 tenant opens the yearly statement and downloads it. Auditor (added for this run) signs; manager records the assembly approval.

Setup not done through the UI (test-stack timers are off): December accrual by a clock tick, the 2026 year row inserted as CLOSING in the database, auditor password set in the test database, state reloaded.

## Result
Closed, signed and locked ("2026 · Kilitli", "Karar #1 · 15.01.2027 · Onaylandi"). Screen, year pack, audit report and tenant statement agree with the late fees accrued by 31.12.2026: late fee 1.352,50, income 40.352,50, receivables 21.602,50 = 1.500,00 + 4.832,50 + 3.280,00 + 3.127,50 + 6.612,50 + 2.250,00; A-5 late fee 612,50, closing 6.612,50. v_integrity_violations empty; only the dev-users 404. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Mali yil" in the site header |
| efficiency | 4 | Short wizard |
| form_and_error_prevention | 5 | Checks, required warning reasons, confirmation, J-ACC-05-1.jpg |
| money_readability | 4 | Yearly statement is labelled and sits above the live total 8.225,00, J-ACC-05-2.jpg |
| feedback_and_states | 4 | "Denetciye ve yoneticiye bildirim gonderildi." |
| copy_and_language | 4 | Months and dates in Turkish format |
| accessibility_and_layout | 4 | 375 px fits, J-ACC-05-3.jpg |

![confirm](screens/J-ACC-05-1.jpg)
![tenant yearly statement](screens/J-ACC-05-2.jpg)
![statements on phone](screens/J-ACC-05-3.jpg)

## Earlier findings
#2110 B1-1 (year-end omits late fee before the first daily accrual row): fixed, all figures above. #2110 B1-2 (posting changes date): fixed, the D:3 Eylul row stays 175,00 on 19.11.2026 and later days are separate 2,50 rows up to 15.01.2027 (175,00 + 57 x 2,50 = 317,50). #2119 G1-3 (ISO date in the decision line): fixed. #2090 H1-3 (width change drops the year statements list): still fixed.

## Findings
None new.

## Ambiguities
December dues are accrued by the tick on 15.01, so the pack shows their nominal due date 15.12.2026 with "16 gun" overdue and no late fee; taken as an artefact of the test clock. Execution does not deduct for the scripted setup (the previous run scored it as recovery, which would give 80).
