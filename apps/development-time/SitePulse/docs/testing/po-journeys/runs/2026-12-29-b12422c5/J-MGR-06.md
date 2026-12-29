# J-MGR-06: move a tenant out and a new one in

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

29 December 2026 · build b12422c5 · preset F8_CAPITAL · 1280x800 and 375x812.

## Goal

A tenant moves out and a new one moves in: settle the exit balance and record the new occupancy.

## Steps

1. A-2 > Tahliye (₺3.122,50 open debt stays on the leaver), then Kiracı Girişi 19.11 with a new person and an invite link.
2. A-5 > Tahsilat Gir > debtor picker > tenant: ₺5.175,00 against ₺4.797,50; "Avansa aktarılacak: ₺377,50".
3. A-5 > Kiracı Değişikliği with refund ₺377,50 (empty amount refused first) and a new tenant.
4. Finans Masası > Talepler > Çıkış avans talepleri: approved (password step-up).
5. Aidat Yönetimi without signing in again, A-5 Hesap Ekstresi at desktop and phone.
6. Finans Masası > Düzeltmeler: approved the A-2 split.

## Result

Completed unaided. The November corrections split ₺1.500,00 into ₺900,00 for the leaver and ₺600,00 for the new tenant, each named. The approved A-2 card posts ₺900,00 and ₺600,00 debts. The advance balance is ₺0,00 and the A-5 row shows no "Avans" after the refund.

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
| Efficiency | 4 | overpayment accepted in the flat collection (screens/J-MGR-06-1.jpg) |
| Form and error prevention | 4 | empty refund amount refused |
| Money readability | 4 | statement shows top-up and refund (screens/J-MGR-06-3.jpg) |
| Feedback and states | 4 | dues list updated after the refund (screens/J-MGR-06-2.jpg) |
| Copy and language | 4 | correction shares named |
| Accessibility and layout | 4 | phone statement fits |

## Since the previous run

Fixed: #2145 C1-2 (no departed tenant advance in the dues list after the refund was approved, same session).

## Findings

None new.

## Suggestions

- Prefill the refund with the advance balance.
- The "SAKİN" column lists debtors, so A-2 still shows the departed Selin Demir and A-5 shows only the owner although a new tenant lives there; a "Borçlu" heading would be clearer.

## Ambiguities

- Refund movement and correction requests are dated 29.12.2026 (host clock) while the preset date is 19.11.2026. Test-clock effect.

## Not covered

PDF downloads, e-mail and WhatsApp delivery, approving the A-5 split (charge already paid).

![Overpayment going to advance](screens/J-MGR-06-1.jpg)
![Dues list after the refund](screens/J-MGR-06-2.jpg)
![Statement with the refund on the phone](screens/J-MGR-06-3.jpg)
