# J-SAAS-06: management company console across several sites

Build `0f52fa11`, SaaS admin, 1280x800 and 375x812, company "PO Test Yönetim A.Ş." with sites F5 and F2, simulated clock 2026-12-02 (wall clock 01.01.2027 00:2x, Europe/Istanbul).

**Goal:** register a management company, bind its sites, add a member and bill the service fee.

## Steps
"Yönetim şirketleri", "Şirket ekle" (empty, short tax number, save, duplicate tax number refused on the field), "Site bağla" twice, "Üye ekle", "Hizmet faturası düzenle" for Kasım (preview [1](screens/J-SAAS-06-1.jpg), issue, repeat), open an invoice, update a fee, unbind a site, create and delete a company without invoices (bad check digit refused); company screen at 375 px ([2](screens/J-SAAS-06-2.jpg)).

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: receivables ₺19.845,00 + ₺9.750,00 = ₺29.595,00; fees ₺8.500,00, then ₺9.000,50, then ₺5.500,50 after unbinding F2; invoices ₺5.000,00 + ₺1.000,00 = ₺6.000,00 and ₺3.500,00 + ₺700,00 = ₺4.200,00, total ₺10.200,00, unchanged after the fee update and unbind; ledger 15; no unexpected errors 15: the 409 was deliberate).
Experience **82**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the landing screen |
| efficiency | 5 | Short flows with pickers |
| form_and_error_prevention | 4 | Inline tax-number errors and an invoice preview; fee and member sheets say "Devam et" but save at once |
| money_readability | 4 | KPI cards reconcile; the amount at the right of a site row has no label and "7 gecikmiş borç" counts debts, not flats |
| feedback_and_states | 4 | Success and "nothing to invoice" messages; a binding saved gives no confirmation |
| copy_and_language | 4 | "Devam et" used to save; invoice shows "Düzenleme tarihi: 31.12.2026" at 00:2x on 01.01.2027 |
| accessibility_and_layout | 4 | At 375 px the member e-mail breaks mid-word and the site row is a long run of separators |

## What would make each score a 5
- form_and_error_prevention (4): Label the button that saves "Kaydet", "Bağla" or "Ekle".
- money_readability (4): Label the row amount "Açık alacak" and say how many flats owe.
- feedback_and_states (4): Show a success message after binding a site and updating a fee.
- copy_and_language (4): Show the invoice date in the site's time zone.
- accessibility_and_layout (4): At 375 px put the row figures on separate lines and truncate the e-mail instead of breaking it.

## Previous findings
- None open for this journey.

## Findings
- New (Medium, fact): the service-fee invoice date is taken from the UTC instant. An invoice issued between 00:00 and 03:00 Turkish time is dated the previous day; here 31.12.2026 instead of 01.01.2027, the previous fiscal year.

## Suggestions
- Invoice detail with seller, buyer and PDF.

## Ambiguities
- The invoice issue date ignores the simulated clock. Taken as a test-clock limit; the time-zone shift above is separate and also happens with a real clock.
