# J-ACC-05: close the year through the assembly approval and issue year-end statements

Build 0f52fa11, preset F5 (fresh), ACCOUNTANT, clock 2027-01-15 (device date 01.01.2027), 1280x800 and 375x812. Stories 07-17, 07-20, 07-26.

## Goal
Close the year through the recorded assembly approval and issue year-end statements.

## Steps
Clock to 2027-01-15 and tick. Manager drafts the 2027 işletme projesi (Temizlik ₺84.000,00). Accountant closes Eylül, Ekim, Kasım and Aralık with the wizard; "Mali yıl" > 2026 > "Yıl sonu kapanışını başlat", checks, summary, one warning reason, "Yılı kapat"; year pack, flat statements (widths 375/768/1280), audit report. A-5 tenant opens the yearly statement and downloads it. Auditor signs; manager records the assembly approval on "Mali yıl".

Setup not done through the UI (test-stack scheduler does not move the year): 2026 year row inserted as CLOSING and state reloaded; auditor invited by API and activated with a planted token.

## Result
Closed, signed and locked (database LOCKED, "Karar #1 · 15.01.2027 · Onaylandı"). Screen, year pack, audit report and tenant statement agree: late fee 1.352,50, income 40.352,50 = 39.000,00 + 1.352,50, receivables 21.602,50 = 1.500,00 + 4.832,50 + 3.280,00 + 3.127,50 + 6.612,50 + 2.250,00; A-5 late fee 612,50, closing 6.612,50; live total 8.225,00. v_integrity_violations 0. Execution **100/100**.

## Experience 75/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Mali yıl" in the site header; board chip "Yıl sonu (1)" |
| efficiency | 4 | Four month closes of three steps each before the five-step year wizard |
| form_and_error_prevention | 4 | Year close has checks, a required warning reason and a confirmation; "Kararı kaydet" locks the year with "Onayla ve kilitle" preselected and no confirmation |
| money_readability | 4 | Yearly statement 6.612,50 sits above a live total of 8.225,00; a sentence says later charges change it but no amounts bridge the two, screenshot 2 |
| feedback_and_states | 4 | "Denetçiye ve yöneticiye bildirim gönderildi."; after signing the manager home shows no task to record the assembly decision |
| copy_and_language | 3 | Internal state codes in labels: "Onayla ve kilitle (Y4)", "Reddet (Y6)", report title "DENETİM RAPORU (Y3)" |
| accessibility_and_layout | 4 | 375 px fits; the month chips wrap into many rows |

![year close confirmation](screens/J-ACC-05-1.jpg)
![tenant yearly statement](screens/J-ACC-05-2.jpg)
![year pack part 7](screens/J-ACC-05-3.jpg)

## What would make each score a 5
- efficiency (4): Offer "Bekleyen 4 ayı sırayla kapat" from the year page, keeping one confirmation per month.
- form_and_error_prevention (4): Add a confirmation before the assembly decision locks the year, and preselect neither approve nor reject.
- money_readability (4): Add a line "Kapanıştan sonra: Ocak 2027 aidatı ₺1.500,00 + gecikme ₺112,50 = güncel borç ₺8.225,00".
- feedback_and_states (4): Put "Genel kurul kararını kaydet" in the manager's waiting list.
- copy_and_language (3): Remove the (Y3)/(Y4)/(Y6) codes from screens and PDFs.
- accessibility_and_layout (4): On a phone collapse the eight "Sistem öncesi" months into one chip.

## Earlier findings
#2220 F1-1 (raw category code CLEANING): fixed, part 7 prints "Temizlik" / "Temizlik". #2226 UX5-5 (yearly statement above a different live total): partly fixed, a sentence now explains the difference but no amounts link 6.612,50 to 8.225,00. #2203, #2176 E1-4, #2110 B1-1, #2090 H1-3: still fixed.

## Findings
- Medium (judgment): "Kararı kaydet" locks the year without a confirmation.
- Low (fact): internal codes (Y3), (Y4), (Y6) in labels and the audit report PDF.
- Low (judgment, UX5-5 remainder): no amounts bridge the year-end and live totals.

## Ambiguities
December dues are accrued by the tick on 15.01, so they carry due date 15.12.2026 and count as not yet due; test-clock artefact. The accountant board shows "Denetçi bekliyor" after the lock while the four months still await monthly review; taken as intended. Execution does not deduct for the scripted setup.
