# J-MGR-06: move a tenant out and a new one in

**Execution 50/100 · Experience 54/100 · Quadrant: Rework**

1 January 2027 · build 0f52fa11 · preset F8_CAPITAL · 1280x800 and 375x812.

## Goal

A tenant moves out and a new one moves in: settle the exit balance and record the new occupancy.

## Steps

1. A-2 > Tahliye (₺3.122,50 open debt stays on the leaver), then Kiracı Girişi 19.11 with a new person and an invite link.
2. A-5 > Tahsilat Gir > debtor picker > tenant: ₺5.175,00 against ₺4.797,50; "Avansa aktarılacak: ₺377,50".
3. A-5 > Kiracı Değişikliği > Ödeme iadesi (prefilled ₺377,50): cleared it (refused), typed ₺500,00, then ₺377,50.
4. Finans Masası > Talepler > Çıkış avans talepleri: approved with password step-up.
5. Finans Masası > Düzeltmeler: approved the A-2 split, then also the A-5 split (the previous run stopped before this).
6. A-5 and A-2 Hesap Ekstresi, desktop and phone.

## Result

Both move-ins and the refund were completed. The A-5 split approval then moved the departed tenant's paid money to the new tenant: Deniz Arslan, who paid November in full (₺1.522,50), is shown owing ₺913,50, and the new tenant has "Borç yok", "Avans bakiyesi ₺913,50" and a ₺609,00 share paid automatically from that money (screens/J-MGR-06-1.jpg). The advance ledger shows KOR-3 credit ₺1.522,50 and an automatic "Kiracı avansı açık borca mahsup edildi" debit ₺609,00 on the same tenant balance.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | exit settled, two new tenants, refund paid |
| Numbers | 0/30 | departed tenant shown in debt, her money shown as the new tenant's advance |
| Ledger | 0/15 | money of one person pays another's charge (pm_ledger_health still says GREEN) |
| Console/network | 10/15 | 409 from the over-balance refund; 403 step-up prompt and dev/users 404 expected |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | actions in the flat panel; approvals under Finans Masası tabs |
| Efficiency | 4 | refund prefilled (screens/J-MGR-06-3.jpg) |
| Form and error prevention | 2 | ₺500,00 saves the move-in and then fails; correction approval shows no amounts |
| Money readability | 1 | A-5 statement assigns ₺913,50 advance to the wrong person |
| Feedback and states | 3 | "Giriş kaydedildi. Avans talebi oluşturulamadı: İşlem gerçekleştirilemedi" on a form that stays open |
| Copy and language | 4 | correction shares named (screens/J-MGR-06-2.jpg) |
| Accessibility and layout | 4 | phone statement fits |

## What would make each score a 5

- Findability: a count on the Talepler and Düzeltmeler tabs and on home for waiting approvals.
- Efficiency: offer both approvals from the move-in result page.
- Form and error prevention: check the refund against the advance before saving anything, and show before/after balances in the correction approval.
- Money readability: keep each person's advance under that person's name; net the departed tenant's payment against her own share.
- Feedback and states: name the reason ("Tutar avans bakiyesini aşıyor: ₺377,50") and move to the saved state.
- Copy and language: "Bölerek Yeniden Düzenleme" explained as "Kira dönemine göre paylaştır".
- Accessibility and layout: keep the statement totals visible without long scrolling at 375 px.

## Closed findings verified

None assigned to this journey.

## Findings

- Critical (fact): approving the move-out split of a month the leaver already paid uses that money to pay the new tenant's share and leaves the leaver in debt (with the flat owner jointly liable).
- Medium (fact): a refund amount above the advance is accepted by the form; the tenant change is saved, the refund request fails with a generic message.
- Medium (judgment): the new tenant's share keeps the 10.11 due date, so a tenant who moved in on 19.11 is charged ₺9,00 late fee for "9 gün gecikme" (A-2 and A-5).
- Low (judgment): the correction approval dialog shows no amounts or effect on balances.

## Ambiguities

- Refund movement and correction requests are dated 01.01.2027 (host clock) while the preset date is 19.11.2026. Test-clock effect.
- Whether a split share should inherit the original due date. Treated as wrong for a tenant who was not there on that date.

## Not covered

PDF downloads, e-mail and WhatsApp delivery.

![A-5 statement after the split approval](screens/J-MGR-06-1.jpg)
![Pending splits](screens/J-MGR-06-2.jpg)
![Refund form](screens/J-MGR-06-3.jpg)
