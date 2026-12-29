# J-SAAS-06: management company console across several sites

Build `b12422c5`, SaaS admin, 1280x800 and 375x812, company "PO Test Yönetim A.Ş." with sites F5 and F2, simulated clock 2026-12-02.

**Goal:** register a management company, bind its sites, add a member and bill the service fee.

## Steps
"Yönetim şirketleri", "Şirket ekle" (empty, short tax number, save, duplicate, "Geri Dön" and open the company), "Site bağla" twice, "Üye ekle", "Hizmet faturası düzenle" for Kasım (preview [1](screens/J-SAAS-06-1.jpg), issue, repeat), open an invoice, update a fee, unbind a site, create and delete a company without invoices (wrong length and check digit refused); company screen at 375 px ([2](screens/J-SAAS-06-2.jpg)).

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: receivables ₺11.117,50; fees ₺8.500,00, then ₺9.000,50, then ₺5.000,00 after unbinding F2; invoices ₺5.000,00 + ₺1.000,00 = ₺6.000,00 and ₺3.500,00 + ₺700,00 = ₺4.200,00, total ₺10.200,00, unchanged after the fee update and unbind; ledger 15; no unexpected errors 15: the 409 was deliberate).
Experience **89**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the landing screen |
| efficiency | 5 | Short flows with pickers |
| form_and_error_prevention | 5 | Inline tax-number errors, preview with period and total ([1](screens/J-SAAS-06-1.jpg)) |
| money_readability | 4 | KPI cards reconcile |
| feedback_and_states | 4 | Success and "nothing to invoice" messages |
| copy_and_language | 4 | "Devam et" still used before saving; "7 gecikmiş borç" counts debts, not flats |
| accessibility_and_layout | 5 | Company screen wraps at 375 px ([2](screens/J-SAAS-06-2.jpg)) |

## Previous findings
- None open for this journey.

## Findings
- None new.

## Suggestions
- Invoice detail with seller, buyer and PDF.

## Ambiguities
- Future months (up to Ocak 2027) can be invoiced. Assumed allowed.
- The invoice issue date is the real date (29.12.2026), not the simulated clock. Taken as a test-clock limit.
