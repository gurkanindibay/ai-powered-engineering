# J-ACC-05: close the year through the assembly approval and issue year-end statements

Build abfdfb10, preset F5 (fresh), ACCOUNTANT, clock 2027-01-15, 1280x800 and 375x812. Stories 07-17, 07-20, 07-26.

## Steps
Clock to 2027-01-15 and tick. Manager drafts the 2027 işletme projesi (₺84.000,00). Accountant closes Eylül, Ekim, Kasım and Aralık with the wizard; "Mali yıl"; "Yıl sonu kapanışını başlat", checks, summary, one warning reason, "Yılı kapat"; year pack, flat statements (list across widths 375/768/1280), audit report. A-5 tenant opens the yearly statement and downloads it. Auditor signs; manager records the assembly approval.

Setup not done through the UI (test-stack timers are off): the 2026 year row inserted as CLOSING in the database and state reloaded; auditor added by API; test users' passwords reset to a throwaway test value in the test database.

## Result
Closed, signed and locked (database LOCKED, "Karar #1 · 15.01.2027 · Onaylandı"). Screen, year pack, audit report and tenant statement agree: late fee 1.352,50, income 40.352,50, receivables 21.602,50 = 1.500,00 + 4.832,50 + 3.280,00 + 3.127,50 + 6.612,50 + 2.250,00; A-5 late fee 612,50, closing 6.612,50. The year pack prints the budget status as "Taslak" and the 642 label beside its amount. v_integrity_violations 0. Execution **100/100**.

## Experience 79/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Mali yıl" in the site header |
| efficiency | 4 | Short wizard |
| form_and_error_prevention | 5 | Checks, required warning reason, confirmation, J-ACC-05-1.jpg |
| money_readability | 4 | Yearly statement is labelled and sits above the live total 8.225,00, J-ACC-05-2.jpg |
| feedback_and_states | 4 | "Denetçiye ve yöneticiye bildirim gönderildi." |
| copy_and_language | 3 | Year pack part 7 prints the raw code CLEANING twice, J-ACC-05-3.jpg |
| accessibility_and_layout | 4 | 375 px fits |

![confirm](screens/J-ACC-05-1.jpg)
![tenant yearly statement](screens/J-ACC-05-2.jpg)
![year pack part 7](screens/J-ACC-05-3.jpg)

## Earlier findings
#2203 (raw budget status DRAFT): fixed, "Durum Taslak". #2176 E1-4 (642 label over its amount): fixed. #2110 B1-1 (year-end late fee): still fixed. #2090 H1-3 (width change drops the statements list): still fixed.

## Findings
New (Low): year pack part 7 prints the expense category code instead of the Turkish name: "Kategori CLEANING · Kalem CLEANING" (the form calls it "Temizlik").

## Ambiguities
December dues are accrued by the tick on 15.01, so the pack shows their nominal due date 15.12.2026 with "16 gün" overdue and no late fee; taken as an artefact of the test clock. Execution does not deduct for the scripted setup.
