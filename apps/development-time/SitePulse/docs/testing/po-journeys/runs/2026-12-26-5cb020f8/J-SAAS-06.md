# J-SAAS-06: management company console across several sites

Build 5cb020f8, SaaS admin, 1280x800 and 375x812, company "PO Test Yönetim A.Ş." with sites F5 and F2, simulated clock 2026-11-19 (invoice date and period list follow the real date 26.12.2026).

**Goal:** register a management company, bind its sites, add a member and bill the service fee.

## Steps
"Yönetim şirketleri", "Şirket ekle" (empty, short tax number, duplicate), "Site bağla" twice (empty, VAT 150), open a site row, "Üye ekle", "Hizmet faturası düzenle" (preview, issue, repeat), open an invoice, update a fee, unbind, create and delete a company without invoices.

**Result:** goal completed unaided ([1](screens/J-SAAS-06-1.jpg)).

## Scores
Execution **85** (goal 40; numbers 30: receivables ₺11.117,50 = ₺10.500,00 + ₺617,50 late fee, fees ₺8.500,00 then ₺9.000,50, invoices ₺6.000,00 and ₺4.200,00 match the database; ledger 15; errors 0: one console "Null check operator" exception, T6-08; the 409 was deliberate).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the landing screen |
| efficiency | 5 | Short flows with pickers |
| form_and_error_prevention | 4 | Invoice preview before issue ([2](screens/J-SAAS-06-2.jpg)); period and total missing in it (T6-07) |
| money_readability | 4 | KPI cards reconcile |
| feedback_and_states | 4 | Success and "nothing to invoice" messages; stale error toast follows to the next screen (T6-06) |
| copy_and_language | 4 | "Devam et" still used for save |
| accessibility_and_layout | 5 | Company screen and invoice titles wrap at 375 px ([3](screens/J-SAAS-06-3.jpg)) |

## Previous findings
- #1757 (duplicate tax number), #1762 (VAT, delete refusal): fixed.
- #1763 (preview and result of invoicing): fixed. #1764 (member list, feedback): fixed.
- #1613-#1616, #1689: still fixed.

## Findings
- T6-06, T6-07, T6-08.

## Suggestions
- Invoice detail with seller, buyer and PDF.

## Ambiguities
- Future or unfinished months (up to Ocak 2027) can be invoiced. Assumed allowed.
- Portfolio receivables include late fees, the dashboard shows principal only. Assumed intended.
