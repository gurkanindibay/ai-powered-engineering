# J-MGR-06: move a tenant out and a new one in

**Execution 75/100 · Experience 61/100 · Quadrant: Rework**

26 December 2026 · build 5cb020f8 · preset F8_CAPITAL · 1280x800 and 375x812.

## Goal

End a tenancy, settle the exit balance, record the new tenant.

## Steps

1. Sakinler > A-2 > İşlemler > Tahliye (debt ₺3.122,50 shown) > Tahliyeyi Onayla.
2. Kiracı Girişi > Yeni kişi oluştur > Girişi Tamamla.
3. Imported a ₺5.175,00 transfer for A-5 (₺4.797,50 debt, ₺377,50 advance).
4. A-5 > Kiracı Değişikliği > Ödeme iadesi talep et ₺377,50 > new person > Girişi Tamamla.
5. Finans > Talepler > Çıkış avans talepleri > Onayla; checked the unit statement and the phone layout.

Click count: about 4 move-out, 5 move-in, 8 tenant change.

## Result

Occupancy changes and money ownership are correct. The refund cannot be approved because the site has one manager (T1-15).

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 20/40 | Both tenancy changes done; refund stuck |
| Numbers | 30/30 | ₺3.122,50; receipt ₺4.797,50 + ₺377,50; new tenant ₺0 |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 10/15 | 403 on the offered "Onayla" |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 3 | unit actions need a long scroll; queue buried under Finans > Talepler; collect action disappears (T1-16) |
| Efficiency | 4 | short flows, inline person creation |
| Form and error prevention | 3 | approve offered to the requester (screens/J-MGR-06-1.jpg) |
| Money readability | 4 | debt and advance shown before confirming, held advance named on the statement |
| Feedback and states | 3 | clear completion page; dead-end refusal |
| Copy and language | 3 | T1-17 |
| Accessibility and layout | 4 | phone layout fine |

## Since the previous run

Fixed: #1789 (new tenant does not inherit the advance, screens/J-MGR-06-2.jpg), #1790 (tenant change shows debt, advance and settlement choices), #1791 (server date default, invite button), #1794 (queue shows the pending request).

## Findings

T1-15 (High), T1-16 (Medium, screens/J-MGR-06-3.jpg), T1-17 (Low).

## Ambiguities

- Four-eyes on refunds is deliberate; the finding is the missing path for a single-manager site.

## Not covered

- Move-out refusal message (no refusal occurred), transfer-to-owner option, sending the invite.
