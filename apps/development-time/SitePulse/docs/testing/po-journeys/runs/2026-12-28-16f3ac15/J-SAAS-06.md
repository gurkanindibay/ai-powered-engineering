# J-SAAS-06: management company console across several sites

Build `16f3ac15`, SaaS admin, 1280x800 and 375x812, company "PO Test Yönetim A.Ş." with sites F5 and F2, simulated clock 2026-11-23.

**Goal:** register a management company, bind its sites, add a member and bill the service fee.

## Steps
"Yönetim şirketleri", "Şirket ekle" (empty, short tax number, duplicate, then leave with "Geri Dön" and open the first company), "Site bağla" twice, "Üye ekle", "Hizmet faturası düzenle" (preview [1](screens/J-SAAS-06-1.jpg), issue, repeat), open an invoice, update a fee, unbind, create and delete a company without invoices; company screen at 375 px ([2](screens/J-SAAS-06-2.jpg)).

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: receivables ₺11.117,50; fees ₺8.500,00 then ₺9.000,50; invoices ₺5.000,00 + ₺1.000,00 = ₺6.000,00 and ₺3.500,00 + ₺700,00 = ₺4.200,00, total ₺10.200,00; ledger 15; no unexpected errors 15: the 409 was deliberate).
Experience **89**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the landing screen |
| efficiency | 5 | Short flows with pickers |
| form_and_error_prevention | 5 | Tax number checksum, preview with period and total ([1](screens/J-SAAS-06-1.jpg)) |
| money_readability | 4 | KPI cards reconcile |
| feedback_and_states | 4 | Success and "nothing to invoice" messages |
| copy_and_language | 4 | "Devam et" still used for save |
| accessibility_and_layout | 5 | Company screen wraps at 375 px ([2](screens/J-SAAS-06-2.jpg)) |

## Previous findings
- T6-06 (stale error toast on the next company, #2004): **fixed**.
- T6-07 (preview omits period and total, #2005): **fixed**.
- T6-08 (console "Null check operator", site attach): not seen.

## Findings
- None new.

## Suggestions
- Invoice detail with seller, buyer and PDF.

## Ambiguities
- Future or unfinished months (up to Ocak 2027) can be invoiced. Assumed allowed.
