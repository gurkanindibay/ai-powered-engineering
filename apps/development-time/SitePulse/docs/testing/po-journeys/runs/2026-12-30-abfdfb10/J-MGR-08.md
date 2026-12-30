# J-MGR-08: capital project, installments, contractor payment

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

Build abfdfb10 · preset F8_CAPITAL (after the J-MGR-07 sales) · 1280x800 and 375x812.

## Goal

Start a capital project, schedule installments, and pay a contractor.

## Steps

1. Aidat Yönetimi > Demirbaş & Yatırım > Yeni Proje Başlat (empty submit, then ₺10.000,01 in 3 installments).
2. Accrued installment 1 with its confirmation.
3. Kat Malikleri > Tahsil Et on D:2, saved ₺476,19.
4. Hakedişler > Hakediş Kaydet: empty submit, short IBAN, ₺20.000,00 (refused), then ₺476,19.
5. Repeated the view on 375x812.
6. Extra check: flat Tahsilat Gir on D:3 with ₺9.000,00 (preview only, not saved).

## Result

Goal completed. Installments 3.333,33 + 3.333,33 + 3.333,35 = 10.000,01, and the preview names the last one. Owner shares 2 x ₺1.428,58 + 5 x ₺1.428,57 = ₺10.000,01. Collected ₺476,19, paid ₺476,19, reserve ₺0,00.
The contractor payment is dated 19.11.2026 (site date) on screen and in the database.
The payment form shows the project's available balance ₺476,19, the excess ₺19.523,81 while typing, and the refusal names ₺476,19.
D:3 preview: 1.675,00 + 5.000,00 + 476,19 + advance 1.848,81 = 9.000,00.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Shares, receipt and payment equal the database and expected sums |
| Ledger invariants | 15 / 15 | No inconsistency seen; no separate invariant script run |
| Console and network | 15 / 15 | Only the expected 409 over-reserve refusal |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 4 | Collect button on each owner row |
| Efficiency (UX-07) | 4 | Short paths |
| Form and error prevention (UX-05, UX-11) | 3 | Payment form keeps "zorunludur" errors under filled fields (screen 2) |
| Money readability (UX-08) | 4 | Last installment and project balance are shown (screen 1) |
| Feedback and states (UX-09) | 4 | Clear messages |
| Copy and language (UX-10) | 5 | Refusal states the available amount |
| Accessibility and layout | 4 | Fits 375 px |

## Since the previous run

- Fixed: project form errors clear once the field is valid (#2179 H1-4).
- Fixed: the payment form and refusal show the project balance, and the preview shows the differing last installment (#2184 item 2).

## Findings

(Fact, Low) On Müteahhit Hakediş, after an empty submit the errors "Aşama tanımı zorunludur", "Geçerli tutar girin", "Alıcı zorunludur" and "IBAN gerekli." stay under filled fields until the next submit (same pattern as #2179 H1-4, on a form it did not list).

## Suggestions

- Clear field errors on the payment form as the user types.

## Ambiguities

- Project start date defaults to the first due date (19.12.2026), not the site date; decided: intended.
- The audit CSV was not downloaded in this run (file downloads need the user's permission).

## Screens

![Project form with the last installment](screens/J-MGR-08-1.jpg)

![Stale errors on the payment form](screens/J-MGR-08-2.jpg)
