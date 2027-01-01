# J-MGR-08: capital project, installments, contractor payment

**Execution 100/100 · Experience 82/100 · Quadrant: Ship-ready**

Build 0f52fa11 · preset F8_CAPITAL (after the J-MGR-07 sales) · 1280x800 and 375x812.

## Goal

Start a capital project, schedule installments, and pay a contractor.

## Steps

1. Aidat Yönetimi > Demirbaş & Yatırım > Yeni Proje Başlat (empty submit, then ₺10.000,01 in 3 installments).
2. Taksit Planı > Tahakkuk Ettir on installment 1 with its confirmation.
3. Kat Malikleri > Tahsil Et on D:2, saved ₺476,19, receipt.
4. Hakedişler > Hakediş Kaydet: empty submit, typed field by field, short IBAN, ₺20.000,00 (refused), then ₺476,19.
5. Repeated the view on 375x812.

## Result

Goal completed. Installments 2 x ₺3.333,33 + ₺3.333,35 = ₺10.000,01. Owner shares 2 x ₺1.428,58 + 5 x ₺1.428,57 = ₺10.000,01. Seven installment-1 liabilities of ₺476,19 in the database (₺3.333,33). Collected ₺476,19, paid ₺476,19, reserve ₺0,00.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Unaided |
| Numbers match | 30 / 30 | Preview, shares, receipt and payment match |
| Ledger invariants | 15 / 15 | No inconsistency seen; no separate invariant script run |
| Console and network | 15 / 15 | Only the expected 409 over-reserve refusal |

## Experience score

| Dimension | 1-5 | Reason | To get 5 |
|---|---|---|---|
| Findability (UX-06) | 4 | The project sits behind the fifth tab of Aidat Yönetimi | A capital-project entry on the home page |
| Efficiency (UX-07) | 4 | Installments and collection need a scroll and sub-tab switch after creating | Land on the new project's installment plan |
| Form and error prevention (UX-05, UX-11) | 4 | Errors clear as fields fill; over-reserve refusal is a toast, the amount field stays unmarked; category silently defaults to "Asansör & Revizyon" | Error on the amount field; category with no default |
| Money readability (UX-08) | 4 | Last installment and balance shown; the collection preview reads "Kalan: ₺0,00" beside "Ödenecek: ₺476,19" | Label it "Kalan (ödeme sonrası)" or show open amount and payment separately |
| Feedback and states (UX-09) | 5 | Success toast after each write (screen 2 shows validation) | |
| Copy and language (UX-10) | 5 | Refusal states the available amount | |
| Accessibility and layout | 4 | At 375 px the second project chip is cut off; the payment page has an empty header bar | Wrapping project chips; page title in the header |

## Since the previous run

- Fixed (#2221 G1-1): each required error on the contractor payment form clears once its field is filled.

## Findings

None new above suggestion level.

## Suggestions

- Mark the amount field when the amount exceeds the project balance.

## Ambiguities

- Project start date defaults to the first due date (19.12.2026), not the site date; decided: intended.
- The audit CSV was not downloaded (file downloads need the user's permission).

## Screens

![Project form with the last installment](screens/J-MGR-08-1.jpg)

![Payment form after typing: only the IBAN error remains](screens/J-MGR-08-2.jpg)
