# J-ACC-02: close last month with the wizard (starred)

Build 0f52fa11, preset F5, ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Stories 07-12, 07-15.

## Goal
Close the oldest finished month, including clearing a blocked automatic close.

## Steps
"Ayı kapat", "Devam", "Dönemi kapat", "Eylül 2026 kapanış paketi (PDF)", "Tamam", "Siteyi aç"; opened the two new "İşlem bekleyen talepler" queues. Eylül 2026 closed; Ekim and Kasım left open.

## Result
Closed unaided; v_integrity_violations 0. Accrued ₺10.100,00, collected ₺6.750,00, open ₺3.350,00, 2 flats; the pack agrees. Board then shows 1 waiting month, Ekim ₺6.750,00 / ₺9.950,00 collected, ₺3.200,00 open, 9 days late; total debt stays ₺11.117,50. Only the expected dev-users 404. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | "Ayı kapat" on the board card and site screen |
| efficiency | 5 | 3 clicks to closed |
| form_and_error_prevention | 4 | Totals and rules before the final button, screenshot 1 |
| money_readability | 5 | 10.100,00 - 6.750,00 = 3.350,00, same in the pack |
| feedback_and_states | 4 | Result screen names the next step; card moves to Ekim with "Otomatik kapanış tamamlanmadı" |
| copy_and_language | 3 | Attention card: "Kapanış hatırlatması gönderildikten 3 gün sonra otomatik kapanış yeniden denenir": relative rule, no date, no reason; rules are one dense paragraph (screenshots 1 and 3) |
| accessibility_and_layout | 4 | 375 px fits; "İşlem bekleyen talepler" shows two buttons with no count although nothing waits |

![confirm step](screens/J-ACC-02-1.jpg)
![site screen after close](screens/J-ACC-02-2.jpg)
![board on phone](screens/J-ACC-02-3.jpg)

## What would make each score a 5
- form_and_error_prevention (4): Show which two flats keep the ₺3.350,00 open (flat, name, amount) on the confirm step.
- feedback_and_states (4): Say on the attention card why the automatic close did not complete.
- copy_and_language (3): Name the retry date ("22.11.2026 tarihinde yeniden denenecek") and the reason, and split the confirm-step rules into short bullets.
- accessibility_and_layout (4): Show a count on each queue button and hide the "waiting" heading (or say "Bekleyen talep yok") when both are zero.

## Earlier findings
Card without month or next step (#1993): still fixed.

## Findings
New (Low, judgment): the site screen heading "İşlem bekleyen talepler" lists "Çıkış avans talepleri" and "Ödeme aktarım talepleri" when both queues are empty; no counts.

## Ambiguities
"Clearing a blocked auto-close" has no accountant control; taken to mean being told why and closing manually.
