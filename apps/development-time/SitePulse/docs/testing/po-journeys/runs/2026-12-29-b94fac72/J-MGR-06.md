# J-MGR-06: move a tenant out and a new one in

**Execution 90/100 · Experience 71/100 · Quadrant: Ship-ready**

29 December 2026 · build b94fac72 · preset F8_CAPITAL · 1280x800 and 375x812.

## Goal

A tenant moves out and a new one moves in: settle the exit balance and record the new occupancy.

## Steps

1. A-2 > Tahliye (₺3.122,50 open debt stays on the leaver), then Kiracı Girişi 19.11 with a new person and an invite link.
2. A-5 > Tahsilat Gir > debtor picker > tenant: ₺5.175,00 against ₺4.797,50; "Avansa aktarılacak: ₺377,50".
3. A-5 > Kiracı Değişikliği with refund ₺377,50 (empty amount refused first) and a new tenant.
4. Finans Masası > Talepler > Çıkış avans talepleri: approved; Hesap Ekstresi at desktop and phone.
5. Finans Masası > Düzeltmeler: read the cards and approved the A-2 split.

## Result

Completed unaided. Both November corrections split ₺1.500,00 into ₺900,00 for the leaver (1-18) and ₺600,00 for the new tenant (19-30), each share named. The approved A-2 card posts ₺900,00 and ₺600,00 debts and stays in Turkish with names.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | exit settled, two new tenants, refund paid |
| Numbers | 20/30 | splits and payment exact; dues list kept "Avans ₺377,50" on D:5 after the advance had left |
| Ledger | 15/15 | pm_ledger_health GREEN, advance balance ₺0,00 |
| Console/network | 15/15 | only the two 403 step-up prompts and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | all actions in the flat panel |
| Efficiency | 4 | overpayment accepted in the flat collection (screens/J-MGR-06-2.jpg) |
| Form and error prevention | 4 | empty refund amount refused |
| Money readability | 4 | statement shows top-up and refund (screens/J-MGR-06-3.jpg) |
| Feedback and states | 3 | dues list shows a refunded advance until signing in again |
| Copy and language | 4 | correction shares named (screens/J-MGR-06-1.jpg) |
| Accessibility and layout | 4 | phone statement fits |

## Since the previous run

Fixed: #2114 C2-2 (the same-day new tenant carries ₺600,00; the earlier tenant/owner request is closed as superseded), #2115 D1-2 ("Kiracı · Yeni Kiracı İki ₺600,00", "Kat Maliki · Ahmet Yılmaz ₺600,00").

## Findings

- Low (fact): after the payment, Kiracı Değişikliği and approved refund, Aidat Yönetimi still shows "Avans ₺377,50" on A-5 (database ₺0,00); it disappears only after signing in again.

## Suggestions

- Prefill the refund with the advance balance.
- A superseded request reads "Reddedildi" and counts under "Reddedilen"; a "Yerine yenisi geldi" state would be clearer.

## Ambiguities

- Refund movement and correction requests are dated 29.12.2026 (host clock) while the preset date is 19.11.2026. Test-clock effect.

## Not covered

PDF downloads, e-mail and WhatsApp delivery, approving the A-5 split (already paid charge). The capital-project, vendor-invoice and sale side trips of the previous run were left to their own journeys.

![Approved split with names](screens/J-MGR-06-1.jpg)
![Overpayment going to advance](screens/J-MGR-06-2.jpg)
![Statement with the refund on the phone](screens/J-MGR-06-3.jpg)
