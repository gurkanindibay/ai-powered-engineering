# J-MGR-09: chase an overdue unit

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

Build b12422c5 · preset F7 · 1280x800 and 375x812.

## Goal

Chase a long-overdue unit: dunning, collection case, payment plan or waiver.

## Steps

1. Finans Masası > Tahsilat > Hatırlatma planını çalıştır (preview of 7, send), history.
2. Aidat Yönetimi > Yaşlandırma > Tahsilat çalışma alanı: Taksit planı on D:2, İcra sürecini aç on D:5.
3. Finans Masası: plan details, late-fee waiver on D:3, approved as the only manager with password step-up.
4. From the workspace, "İcra sürecini yönet" on D:5, waived D:2 Ekim ₺100,00 on that screen, then Geri Dön.
5. Profile > Denetim kayıtları > Kayıt türü.

## Result

All four tools work. Aging ₺10.500,00 + ₺617,50 = ₺11.117,50; plan 1.040,84 + 2 x 1.040,83 = ₺3.122,50 from 26.11.2026; D:3 waiver 1.675,00 -> 1.500,00 (total ₺10.942,50).
After Geri Dön the workspace and aging show D:2 ₺3.022,50 with ₺22,50 late fee and total ₺10.842,50 at once.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | All four tools |
| Numbers match | 30 / 30 | Equal to dues_liabilities |
| Ledger invariants | 15 / 15 | No inconsistency seen; no separate invariant script run |
| Console and network | 15 / 15 | Only the expected 403 step-up and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | All actions on one debtor row (screen 1); the files are under Finans Masası |
| Efficiency (UX-07) | 4 | Preview-and-send |
| Form and error prevention (UX-05, UX-11) | 4 | Previews and confirmations; dates follow the site date |
| Money readability (UX-08) | 4 | "+₺297,50 Gecikme zammı dahil" mixes plus and included |
| Feedback and states (UX-09) | 4 | Figures refresh after the waiver (screen 2) |
| Copy and language (UX-10) | 4 | Cards name the debtor and creator |
| Accessibility and layout | 4 | Good at 375 px |

## Since the previous run

- Fixed: the workspace shows post-waiver amounts after returning from the finance screen (#2145 C1-1).
- Still open (suggestion): a missing legal basis is stated only after the collection case is opened.

## Findings

None new.

## Suggestions

- Warn about the missing legal basis before opening a case.

## Ambiguities

- Reminders are marked "Gönderildi" with no real delivery here.
- Waiver request and audit dates are the server date (29.12.2026), not the site date; decided: audit timestamps.
- A single manager may approve a waiver with a password, but a payment plan needs a second person. Not filed.

## Screens

![Collections workspace](screens/J-MGR-09-1.jpg)

![Figures after the waiver](screens/J-MGR-09-2.jpg)
