# J-MGR-06: move a tenant out and a new one in

**Execution 60/100 · Experience 54/100 · Quadrant: Rework**

24 December 2026 · build 5010196d · preset F8_CAPITAL · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

End the current tenancy, settle the exit balance, record the new tenant.

## Steps taken

1. Sakinler & Malikler > A Blok 2 > İşlemler > Tahliye; first try refused (date), picked 19 Nov.
2. Kiracı Girişi > Yeni kişi oluştur > Girişi Tamamla.
3. Opened Tahliye and Kiracı Değişikliği for tenants with debt and credit; requested a ₺377,50 refund.
4. Finans Masası > Talepler > Çıkış avans talepleri.

Click count: about 7 for move-out, 7 for move-in

## Result

Tenancy change works and history is correct (old occupancy closed, new one active, old dues stay on the old person). The exit balance cannot be settled: the credit passes to the new tenant and the approval queue is blank.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 20 / 40 | Move-out and move-in done; settlement cannot be finished |
| Numbers match | 15 / 30 | Debt figures right; ₺377,50 shown as the new tenant's |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN |
| Console and network | 10 / 15 | One 400 on the default date |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 4 | All actions listed under the flat |
| Efficiency (UX-07) | 4 | Short flows, inline person creation |
| Form and error prevention (UX-05, UX-11) | 2 | Generic refusal on move-out; no date on move-in |
| Money readability (UX-08) | 3 | Debt shown on move-out but not on tenant change |
| Feedback and states (UX-09) | 2 | Blank approval page (screen 3) |
| Copy and language (UX-10) | 4 | Turkish, clear |
| Accessibility and layout (UX-01..04, 12) | 3 | Phone layout fine; action list needs long scroll |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | New tenant inherits the previous tenant's advance, refundable to the wrong person | #1789 |
| High | fact | Exit-advance approval queue blank with a pending request | #1794 |
| Medium | fact | Tenant change hides debt and settlement | #1790 |
| Medium | fact | Move-out refusal has no reason; move-in has no date or invite | #1791 |

## Verified from earlier runs

- #1662 partly: the queue now opens from the app, but is blank with a pending item (#1794)
- #1661: the person picker explains in Turkish why the owner cannot be tenant
- History preserved after the change

## Suggestions

- Make settlement a required, person-bound step of every tenant change.
- Show the server's reason on the date field and default to the server date.
- Offer an app invite after move-in.

## Ambiguities

- May a new tenant move in while the previous tenant still has credit or debt? I treated money as belonging to the person, not the flat.

## Not covered

- The refund date default is the browser date; the test server clock was behind, so the refusal itself is partly a test artefact.

## Screens

![New tenant offered the previous tenant's ₺377,50](screens/J-MGR-06-1.jpg)

![Tenant change shows no money](screens/J-MGR-06-2.jpg)

![Approval queue blank](screens/J-MGR-06-3.jpg)
