# J-MGR-09: chase an overdue unit

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

Build a4fca20a · preset F7 · 1280x800 and 375x812.

## Goal

Chase a long-overdue unit: dunning, collection case, payment plan or waiver.

## Steps

1. Finans Masası > Tahsilat > Hatırlatma planını çalıştır (preview of 7, send), history.
2. Aidat Yönetimi > Yaşlandırma > Tahsilat çalışma alanı: Taksit planı on D:2, İcra sürecini aç on D:5.
3. Finans Masası: plan details, Yeni vazgeçme talebi (late fee on D:3), approved as the only manager after a password step-up.
4. Profile > Denetim kayıtları > Kayıt türü.

## Result

All four work. Debts ₺4.797,50 / 3.122,50 / 1.675,00 / 1.522,50, aging ₺10.500,00 + ₺617,50 = ₺11.117,50, plan 1.040,84 + 2 x 1.040,83 = ₺3.122,50 starting 26.11.2026, waiver 1.675,00 -> 1.500,00 (database penalty 0,00); ledger GREEN.
The plan stays pending (no second approver; the screen says so).

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | All four tools |
| Numbers match | 30 / 30 | Equal to dues_liabilities |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | Only the expected 403 step-up |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | All actions on one debtor row (screen 1); the files are under Finans Masası |
| Efficiency (UX-07) | 4 | Preview-and-send |
| Form and error prevention (UX-05, UX-11) | 4 | Previews and confirmations; dates follow the site date |
| Money readability (UX-08) | 4 | "+₺297,50 Gecikme zammı dahil" mixes plus and included |
| Feedback and states (UX-09) | 4 | Toasts and statuses |
| Copy and language (UX-10) | 4 | Cards name the debtor and creator (screen 2); workspace still prints "AÇIK/KAPALI" after months |
| Accessibility and layout | 4 | Good at 375 px |

## Since the previous run

- Fixed: case and plan cards name the person, plan shows "Oluşturan: Journey Manager" (#2086 E1-2); first installment date follows the site date (#2091 I1-2).
- Still open: none of the old findings reproduced.

## Findings

None new.

## Suggestions

- Warn about the missing legal basis before opening a case.

## Ambiguities

- Reminders are marked "Gönderildi" with no real delivery here.
- A single manager may approve a waiver with a password, but a payment plan needs a second person. Not filed.

## Screens

![Collections workspace](screens/J-MGR-09-1.jpg)

![Plan details](screens/J-MGR-09-2.jpg)
