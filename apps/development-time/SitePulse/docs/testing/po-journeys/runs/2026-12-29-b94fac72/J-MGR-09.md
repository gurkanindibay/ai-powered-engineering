# J-MGR-09: chase an overdue unit

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

Build b94fac72 · preset F7 · 1280x800 and 375x812.

## Goal

Chase a long-overdue unit: dunning, collection case, payment plan or waiver.

## Steps

1. Finans Masası > Tahsilat > Hatırlatma planını çalıştır (preview of 7, send), history.
2. Aidat Yönetimi > Yaşlandırma > Tahsilat çalışma alanı: Taksit planı on D:2, İcra sürecini aç on D:5.
3. Finans Masası: plan details, Yeni vazgeçme talebi (late fee on D:3), approved as the only manager after a password step-up.
4. Profile > Denetim kayıtları > Kayıt türü.
5. Extra check: waived two more late fees (D:4, D:2), the last one on the screen opened from "İcra sürecini yönet", then went back.

## Result

All four tools work. Reminder preview ₺11.117,50; aging ₺10.500,00 + ₺617,50 = ₺11.117,50; plan 1.040,84 + 2 x 1.040,83 = ₺3.122,50 from 26.11.2026; waiver 1.675,00 -> 1.500,00 (database late fee 0,00).
After Geri Dön from the waiver approval the workspace still shows D:2 ₺3.122,50 with ₺122,50 late fee and total ₺10.920,00 (database: ₺3.022,50 and ₺10.820,00). It stays so across sub-tabs and corrects after leaving Aidat Yönetimi and returning.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | All four tools |
| Numbers match | 30 / 30 | Equal to dues_liabilities after re-entry |
| Ledger invariants | 15 / 15 | No automated check failed |
| Console and network | 15 / 15 | Only the expected 403 step-up and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | All actions on one debtor row (screen 1); the files are under Finans Masası |
| Efficiency (UX-07) | 4 | Preview-and-send |
| Form and error prevention (UX-05, UX-11) | 4 | Previews and confirmations; dates follow the site date |
| Money readability (UX-08) | 4 | "+₺297,50 Gecikme zammı dahil" mixes plus and included |
| Feedback and states (UX-09) | 3 | Workspace keeps the old debt after an approved waiver (screen 2) |
| Copy and language (UX-10) | 4 | Cards name the debtor and creator |
| Accessibility and layout | 4 | Good at 375 px |

## Since the previous run

- Fixed: none specific to this journey.
- Still open: a missing legal basis is stated only after the collection case is opened.

## Findings

(Fact, Medium, related to #2121 I1-2) Collections workspace shows pre-waiver amounts after returning from the finance screen.

## Suggestions

- Warn about the missing legal basis before opening a case.

## Ambiguities

- Reminders are marked "Gönderildi" with no real delivery here.
- Waiver request and decision dates are the server date (29.12.2026), not the site date; decided: audit timestamps, not filed.
- A single manager may approve a waiver with a password, but a payment plan needs a second person. Not filed.

## Screens

![Collections workspace](screens/J-MGR-09-1.jpg)

![Stale D:2 debt after approval](screens/J-MGR-09-2.jpg)
