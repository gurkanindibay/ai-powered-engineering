# J-MGR-06: move a tenant out and a new one in

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

30 December 2026 · build abfdfb10 · preset F8_CAPITAL · 1280x800 and 375x812.

## Goal

A tenant moves out and a new one moves in: settle the exit balance and record the new occupancy.

## Steps

1. A-2 > Tahliye (₺3.122,50 open debt stays on the leaver), then Kiracı Girişi 19.11 with a new person and an invite link.
2. A-5 > Tahsilat Gir > debtor picker > tenant: ₺5.175,00 against ₺4.797,50; "Avansa aktarılacak: ₺377,50".
3. A-5 > Kiracı Değişikliği > Ödeme iadesi: the amount is prefilled with ₺377,50; cleared it (refused), typed it back, new tenant.
4. Finans Masası > Talepler > Çıkış avans talepleri: approved (password step-up).
5. Aidat Yönetimi without signing in again, A-5 Hesap Ekstresi at desktop and phone.
6. Finans Masası > Düzeltmeler: approved the A-2 split.

## Result

Completed unaided. The November split posts ₺900,00 for the leaver and ₺600,00 for the new tenant; the ₺1.500,00 debt is cancelled. The advance balance is ₺0,00 and the A-5 row shows no "Avans" after the refund.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | exit settled, two new tenants, refund paid |
| Numbers | 30/30 | splits, payment and refund exact |
| Ledger | 15/15 | pm_ledger_health GREEN, advance ₺0,00 |
| Console/network | 15/15 | only the 403 step-up prompt and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | all actions in the flat panel |
| Efficiency | 4 | refund prefilled (screens/J-MGR-06-1.jpg) |
| Form and error prevention | 4 | empty refund amount refused |
| Money readability | 4 | statement shows top-up and refund (screens/J-MGR-06-3.jpg) |
| Feedback and states | 4 | superseded split marked rejected with the reason |
| Copy and language | 4 | correction shares named |
| Accessibility and layout | 4 | phone statement fits |

## Since the previous run

Fixed: #2185 item 3 (refund amount prefilled), #2186 item 1 (column headed BORÇLU, screens/J-MGR-06-2.jpg).

## Findings

None new.

## Ambiguities

- Refund movement and correction requests are dated 30.12.2026 (host clock) while the preset date is 19.11.2026. Test-clock effect.

## Not covered

PDF downloads, e-mail and WhatsApp delivery, approving the A-5 split (charge already paid).

![Prefilled refund amount](screens/J-MGR-06-1.jpg)
![Dues list under the BORÇLU heading](screens/J-MGR-06-2.jpg)
![Statement with the refund on the phone](screens/J-MGR-06-3.jpg)
