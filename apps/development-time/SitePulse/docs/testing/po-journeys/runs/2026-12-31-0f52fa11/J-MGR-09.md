# J-MGR-09: chase an overdue unit

**Execution 100/100 · Experience 79/100 · Quadrant: Ship-ready**

Build 0f52fa11 · preset F7 · 1280x800 and 375x812.

## Goal

Chase a long-overdue unit: dunning, collection case, payment plan or waiver.

## Steps

1. Finans Masası > Tahsilat > Hatırlatma planını çalıştır (preview of 7, send), history.
2. Aidat Yönetimi > Yaşlandırma > Tahsilat çalışma alanı: İcra sürecini aç on D:5 (warning read); it landed on the case.
3. On 375x812: Taksit planı on D:2, tried a second plan for the same debt.
4. Finans Masası: plan details, late-fee waiver on D:3 and on D:2 Ekim ₺100,00, approved as the only manager with password step-up.
5. İcra sürecini yönet on D:5, then back to the workspace and aging.

## Result

All four tools work. Start ₺11.117,50 (4.797,50 + 3.122,50 + 1.675,00 + 1.522,50). Plan 1.040,84 + 2 x 1.040,83 = ₺3.122,50. After the two waivers D:2 ₺3.022,50, D:3 ₺1.500,00, total ₺10.842,50 on screen; late fees 0,00 in the database for both waived months. A second plan is refused inline: "Bu borç için yürürlükte veya onay bekleyen bir plan var."

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | All four tools |
| Numbers match | 30 / 30 | Screen figures equal the expected sums |
| Ledger invariants | 15 / 15 | No inconsistency seen; no separate invariant script run |
| Console and network | 15 / 15 | Only the expected 403 step-up, 409 second plan and dev-users 404 |

## Experience score

| Dimension | 1-5 | Reason | To get 5 |
|---|---|---|---|
| Findability (UX-06) | 4 | The workspace with the actions is below a second debtor list | Put the actions on the first debtor list, or the workspace first |
| Efficiency (UX-07) | 4 | Long scroll to act on a debtor | Same as above |
| Form and error prevention (UX-05, UX-11) | 4 | Legal-basis warning and waiver before/after are good; the plan form shows no installment amounts | List each installment and date before "Onaya gönder" |
| Money readability (UX-08) | 4 | Pending plan stays ₺3.122,50 after the debt fell to ₺3.022,50 | Flag or recalculate a pending plan when the debt changes |
| Feedback and states (UX-09) | 4 | Debtor row does not show the pending plan and still offers "Taksit planı" | "Plan onay bekliyor" chip on the row |
| Copy and language (UX-10) | 4 | "KAPALI/AÇIK" beside a month needs interpretation (it means the month's books) | "Ay kapalı" / "Ay açık" |
| Accessibility and layout | 5 | No clipping at 375 or 1280 | |

## Since the previous run

- Fixed (#2219 E1-4): the warning lists Eylül, Ekim, Kasım in date order (screen 1).
- Fixed (#2225 UX4-10): the legal file opens from the debtor row ("İcra sürecini aç/yönet").
- Fixed (#2226 UX5-1): "Gecikme zammı dahil: ₺297,50" without a plus sign.

## Findings

None new above suggestion level.

## Ambiguities

- Reminders are marked "Gönderildi" with no real delivery here.
- A single manager may approve a waiver with a password, but a payment plan needs a second person. Not filed.
- The pending D:2 plan keeps the old total after the waiver; approval could not be tried with one manager. Not filed.

## Screens

![Warning with periods in date order](screens/J-MGR-09-1.jpg)

![Workspace after the two waivers](screens/J-MGR-09-2.jpg)
