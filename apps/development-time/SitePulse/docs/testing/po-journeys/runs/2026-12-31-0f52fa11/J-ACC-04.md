# J-ACC-04: request reopening a closed month and see the approval through

Build 0f52fa11, preset F5 (no auditor on the site), 1280x800. Story 07-19.

## Goal
Request reopening a closed month and see the approval through.

## Steps
Accountant: closed Eylül 2026, "Yeniden açma iste", reason "kisa" (refused), then a full reason, "İstek gönder". Manager: home, "Onayınızı bekleyenler > Dönem yeniden açma talepleri 1", "Onayla", "Yeniden aç", password. Accountant: site screen, closed the month again (change note), downloaded v2.

## Result
Goal reached unaided. A short reason is refused inline; request pending, approved by the manager, period "Düzeltiliyor", then closed again as v2 with requester, approver, "Ne değişti" and zero differences against v1 (10.100,00 / 6.750,00 / 3.350,00). The one 403 is the intended password step-up; v_integrity_violations 0. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Yeniden açma iste" is under the flat list; the closed month opens far above it |
| efficiency | 4 | Manager home shows the request with a count; re-closing is a three-step wizard plus the note |
| form_and_error_prevention | 5 | 20-character rule inline, impact line, confirmation, password |
| money_readability | 4 | v2 pack shows "Toplam farkları (v1 → v2)" with ₺0,00 rows |
| feedback_and_states | 5 | "AÇMA BEKLİYOR" card names who decides and offers withdraw, screenshot 1; manager sees "Onaylandı" |
| copy_and_language | 4 | "Otomatik kapanış tamamlanmadı · Eylül 2026" appears on a month that was just reopened on purpose |
| accessibility_and_layout | 4 | Desktop walk; labelled controls, decision reason and name readable |

![pending request](screens/J-ACC-04-1.jpg)
![manager home queue](screens/J-ACC-04-2.jpg)
![reopened month](screens/J-ACC-04-3.jpg)

## What would make each score a 5
- findability (4): Put "Yeniden açma iste" next to "Kapanış geçmişine git" at the top of the closed month.
- efficiency (4): From "Yeniden açma onaylandı", offer a direct "Yeniden kapat" button beside the approval line.
- money_readability (4): Show the v1 to v2 difference on the re-close confirm step, before closing.
- copy_and_language (4): For a reopened month say "Yeniden açıldı, düzeltmeden sonra elle kapatın" instead of the failed auto-close card.
- accessibility_and_layout (4): Give the reason textarea a visible minimum-length counter that updates while typing.

## Earlier findings
Decider shown as e-mail (#2001): still fixed, "Journey Manager".

## Findings
None new.

## Ambiguities
With no auditor the single site manager decides; the screen says so, taken as intended. The "Otomatik kapanış tamamlanmadı" card on a reopened month is taken as the normal retry notice.
