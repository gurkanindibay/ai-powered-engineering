# J-SAAS-06: management company console across several sites

Build 5010196d, SaaS admin, 1280x800 and 375x812, company "PO Test Yönetim A.Ş." with sites F5 and F2, simulated clock 2026-11-19 (invoice date follows the real date 24.12.2026). Role issue #1444.

**Goal:** register a management company, bind its sites, add a member and bill the service fee.

## Steps
"Yönetim şirketleri", "Şirket ekle" (empty, invalid tax number, duplicate), "Site bağla" twice, open a site row, "Üye ekle", "Hizmet faturası düzenle" (empty, bad period, calendar, repeat), open an invoice, "Şirketi sil".

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: receivables ₺11.117,50 = ₺10.500,00 principal + ₺617,50 late fee, fees ₺8.500,00, invoices ₺6.000,00 and ₺4.200,00, collection %53,85 and 7 overdue items all match the database; ledger GREEN 15; no unexpected errors 15: the 400/409 responses were deliberate probes).
Experience **64**. Quadrant: **Works but painful**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the landing screen |
| efficiency | 4 | Short flows; member list missing forces guessing |
| form_and_error_prevention | 2 | One-press invoicing, no preview (#1763); VAT not validated (#1762) |
| money_readability | 4 | KPI cards reconcile ([1](screens/J-SAAS-06-1.jpg)) |
| feedback_and_states | 2 | Generic errors ([2](screens/J-SAAS-06-2.jpg)); no result after invoice or member (#1763, #1764) |
| copy_and_language | 4 | "Devam et" used for save; no required markers |
| accessibility_and_layout | 4 | Invoice title and period cut off on phone ([3](screens/J-SAAS-06-3.jpg)) |

## Verified fixes
#1613 tax number validation in Turkish: fixed. #1614 KPI cards, clickable site rows: fixed. #1615 routing and edit/unbind/delete actions: fixed. #1616 bound sites filtered from the picker: fixed. #1689 invoice labels and opening an invoice: fixed.

## Findings
- #1757 (bug, Medium, fact): duplicate tax number gives a generic message.
- #1762 (bug, Medium, fact): delete refusal and invalid VAT give a generic message.
- #1763 (enhancement, High, fact): invoicing without preview or result.
- #1764 (enhancement, Medium, fact): members invisible, no feedback.

## Suggestions
- Invoice detail: seller, buyer, period, VAT rate and PDF download.
- Link a portfolio site row to its health summary.

## Ambiguities
- Invoice period can be the current month before it ends. Assumed allowed.
- The portfolio "açık alacak" includes late fees while the dashboard "Gecikmiş" is principal only. Assumed intended, but the two screens differ by ₺617,50.

## Also checked
Company edit (address saved), fee update (₺3.500,00 to ₺4.000,50, total ₺9.000,50, old invoice unchanged) and unbinding with confirmation (total back to ₺5.000,00, invoices kept). Delete of a company without invoices was not run.
