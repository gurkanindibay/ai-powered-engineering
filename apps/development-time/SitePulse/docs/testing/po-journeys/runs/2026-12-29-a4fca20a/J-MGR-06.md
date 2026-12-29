# J-MGR-06: move a tenant out and a new one in

**Execution 90/100 · Experience 71/100 · Quadrant: Ship-ready**

29 December 2026 · build a4fca20a · preset F8_CAPITAL · 1280x800 and 375x812.

## Goal

A tenant moves out and a new one moves in: settle the exit balance and record the new occupancy.

## Steps

1. A-2 > Tahliye (₺3.122,50 open debt stays on the leaver), then Kiracı Girişi with a new person and an invite link.
2. A-5 > Tahsilat Gir > debtor picker > tenant: ₺5.175,00 against ₺4.797,50; "Avansa aktarılacak: ₺377,50".
3. A-5 > Kiracı Değişikliği with refund ₺377,50 (empty amount refused first) and a new tenant.
4. Finans Masası > Talepler > Çıkış avans talepleri: approved; Hesap Ekstresi at desktop and phone.
5. Around the journey: dues list, capital projects (accrual, create, edit, cancel refusal, cancel, audit CSV), D:1 paid instalment as the resident, correction cards, vendor invoice approval, one flat sale.

## Result

Exit, move-in, payment, refund and statement are right. After step 1 the November correction for A-2 gives the ₺600,00 remainder to the owner although the new tenant moved in the same day; the replace flow on A-5 gives it to the new tenant.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | exit settled, two new tenants, refund paid |
| Numbers | 20/30 | A-2 proposed split names the owner for days the new tenant occupies |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | only the two 403 step-up prompts and expected refusals |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | all actions in the flat panel |
| Efficiency | 4 | overpayment accepted in the flat collection (screens/J-MGR-06-1.jpg) |
| Form and error prevention | 4 | refund amount not prefilled; "0" budget error can sit off screen on save |
| Money readability | 4 | statement shows top-up and refund (screens/J-MGR-06-2.jpg) |
| Feedback and states | 4 | old refusal banners clear on navigation |
| Copy and language | 3 | correction card row "Kiracı ₺600,00" without a name (screens/J-MGR-06-3.jpg) |
| Accessibility and layout | 4 | phone statement and finance tabs fit |

## Since the previous run

Fixed: #2079 A3-1, #2080 A4-1 and A4-5, #2083 (all four), #2090 H1-1 and H1-3.
Partly fixed: #2086 E1-1 (Turkish reason, no ids, but the new tenant and the owner are not named).

## Findings

- Medium (fact and judgment): move-out then move-in on 19.11 leaves the November correction for A-2 as tenant ₺900,00 / Kat Maliki ₺600,00; the new tenant is not considered.
- Low (fact): #2086 E1-1 partial: share rows "Kiracı" and "Kat Maliki" have no person name.

## Suggestions

- Prefill the refund with the advance balance.

## Ambiguities

- Refund movement and correction requests are dated 29.12.2026 (host clock) while the preset date is 19.11.2026. Test-clock effect.
- A second project with an existing title is accepted; dues are matched by project link, so it was not treated as a defect.

## Not covered

PDF downloads, e-mail and WhatsApp delivery, reversal of accrued capital dues, approving the correction cards.

![Overpayment going to advance](screens/J-MGR-06-1.jpg)
![Statement with the refund](screens/J-MGR-06-2.jpg)
![Correction cards](screens/J-MGR-06-3.jpg)
