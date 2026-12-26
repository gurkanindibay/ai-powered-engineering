# J-MGR-09: chase an overdue unit

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

Build 5cb020f8 · preset F7 · 1280x800 and 375x812.

## Goal

Chase a long-overdue unit: dunning, collection case, payment plan or waiver.

## Steps

1. Finans Masası > Tahsilat > Hatırlatma planını çalıştır (preview of 7, send), history, İhtarname PDF.
2. Aidat Yönetimi > Yaşlandırma > Tahsilat çalışma alanı: Taksit planı on D:2, İcra sürecini aç on D:5.
3. Finans Masası: Yeni vazgeçme talebi, late fee on D:3.

Clicks: 3 to remind everyone, 4 for a plan, 2 for a case, 6 for a waiver.

## Result

All four work. Debts ₺4.797,50 / 3.122,50 / 1.675,00 / 1.522,50, aging total ₺10.500,00 + ₺617,50 = ₺11.117,50, plan 1.040,84 + 2 x 1.040,83 = ₺3.122,50; ledger GREEN.
Plan and waiver stay pending: the site has no second approver, and the plan screen says so.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | All four tools |
| Numbers match | 30 / 30 | Above |
| Ledger invariants | 15 / 15 | GREEN |
| Console and network | 15 / 15 | No errors during the journey |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | All actions on one debtor row; the files they create are under Finans Masası |
| Efficiency (UX-07) | 4 | Preview-and-send |
| Form and error prevention (UX-05, UX-11) | 4 | Previews and confirmations |
| Money readability (UX-08) | 4 | "+₺297,50 Gecikme zammı dahil" mixes plus and included |
| Feedback and states (UX-09) | 4 | Toasts and statuses |
| Copy and language (UX-10) | 3 | No person on case/plan cards, raw actor string (screen 2) |
| Accessibility and layout | 4 | Good at 375 px |

## Since the previous run

- Fixed: payment plan needs no typed user ID (#1802); waiver card names flat, person, month and before/after (#1803, #1851); actions are on the overdue row.

## Findings

T2-10 (logout, seen on the way), T2-11.

## Suggestions

- Warn about the missing legal basis before opening a case.

## Ambiguities

- Reminders are marked "Gönderildi" with no real delivery here.
- A single-manager site with no auditor can never activate a plan or waiver. Not filed; the screen says so.

## Screens

![Collections workspace](screens/J-MGR-09-1.jpg)

![Case and plan cards](screens/J-MGR-09-2.jpg)
