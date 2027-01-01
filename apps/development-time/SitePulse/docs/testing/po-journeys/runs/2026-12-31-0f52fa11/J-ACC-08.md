# J-ACC-08: understand a unit's history using the period timeline

Build 0f52fa11, preset F5 (Eylül closed), ACCOUNTANT, 1280x800 and 375x812. Story 07-21.

## Goal
Understand a unit's history using the period timeline.

## Steps
Closed month, A Blok D:3 row (account statement), then D:1 (receipts, receipt PDF); "Finans Masası > Defter > Yevmiye kayıtları", "Daire filtrele" D:3, expanded the late-fee row; downloaded the account report from "Defter".

## Result
Completed. D:3 statement: aging 61-90 days ₺1.500,00, late fee ₺175,00, total ₺1.675,00; Ekim and Kasım paid. Filtered journal matches: 4.500,00 accrued + 175,00 - 3.000,00 received = 1.675,00; late-fee row dated 19.11.2026 expands to 120 debit 175,00 / 642 credit 175,00. Trial balance 49.867,50 = 49.867,50 (Denk), 120 net 11.117,50 = desk overdue total. Receipt PDF TAH-2026-000003 lists the settled debt (Kasım 2026, 1.500,00). The closed month now also lists the pending credit note. No errors. Execution **100/100**.

## Experience 75/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Flat rows only on a closed month; an open month shows none |
| efficiency | 4 | Two clicks from the closed month, three from the site screen |
| form_and_error_prevention | 4 | Journal date filter shows a format hint; nothing else to enter |
| money_readability | 4 | Totals reconcile; the statement of D:3 does not mention the pending ₺175,00 waiver or ₺100,00 credit note |
| feedback_and_states | 4 | "Temizle" chip clears the unit filter |
| copy_and_language | 4 | Receipts titled by month, screenshot 1; the account report button says "2027" while the site data is 2026 |
| accessibility_and_layout | 4 | 375 px statement fits, screenshot 3; aging boxes take much of the first screen |

![receipts](screens/J-ACC-08-1.jpg)
![filtered journal](screens/J-ACC-08-2.jpg)
![statement on phone](screens/J-ACC-08-3.jpg)

## What would make each score a 5
- findability (4): Add a flat list (or "Daire ekstreleri" entry) on open months and in the site header.
- efficiency (4): Let the flat search on "Malikler ve sakinler" and the flat list open the same statement from any month.
- form_and_error_prevention (4): Refuse an end date before the start date while typing and show the number of matching rows.
- money_readability (4): Show pending waivers and corrections on the flat statement with the expected total after approval.
- feedback_and_states (4): Show a "3 tahakkuk, 2 tahsilat, 1 gecikme" summary line with the filtered balance ₺1.675,00.
- copy_and_language (4): Offer a year choice on the account report button.
- accessibility_and_layout (4): Show only non-zero aging buckets, or one compact row.

## Earlier findings
#2110 B1-2 (posting changes date): row dated 19.11.2026. No closed item from this round touches these screens.

## Findings
New (Medium, judgment): "Finans Masası > Defter" offers only the current calendar year's KMK 35 account report ("2027 hesap raporu" on 01.01.2027 device date); the 2026 report cannot be chosen there.

## Ambiguities
Receipt PDF header says "Site Yönetimi" rather than the site name; taken as acceptable. The report year follows the device date, not the site clock; scored as a product point because the same happens to a real user every January.
